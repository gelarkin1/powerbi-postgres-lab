// goFlowWorks lab version of "let - PowerBI Data Transformation"
// Only line 2 changed vs. Habib's original: server -> localhost (lab PostgreSQL).
// In Power BI Desktop: Get Data > Blank Query > Advanced Editor > paste this.
let
    Source = PostgreSQL.Database("localhost", "vconsole"),
    public_alert_log = Source{[Schema="public",Item="alert_log"]}[Data],
    #"Added Custom" = Table.AddColumn(public_alert_log, "New DateTIme", each #datetime(1970, 1, 1, 0, 0, 0)
    + #duration(0, 0, 0, [stimestamp])),
    #"Inserted Date" = Table.AddColumn(#"Added Custom", "Date", each DateTime.Date([New DateTIme]), type date),
    #"Inserted Time" = Table.AddColumn(#"Inserted Date", "Time", each DateTime.Time([New DateTIme]), type time),
    #"Filtered Rows" = Table.SelectRows(#"Inserted Time", each [Date] > #date(2026, 5, 1)),
 // Ensure alerts are sorted chronologically within each device
  Sorted = Table.Sort(#"Filtered Rows", {{"device_id", Order.Ascending}, {"stimestamp", Order.Ascending}, {"id", Order.Ascending}}),
  // Add a simple integer index to use as "next row" pointer
  Indexed = Table.AddIndexColumn(Sorted, "RowIndex", 0, 1, Int64.Type),
  // Add a column classifying each alert as "Down" / "Up" / "Other"
  Classified = Table.AddColumn(Indexed, "AlertState", each let
                msg = Text.Lower(Text.From([alert_message]))
            in
                if Text.Contains(msg, " is down") then "Down"
                else if Text.Contains(msg, " is up") then "Up"
                else "Other", type text),
  // Split into separate tables for down and up events
  DownOnly = Table.SelectRows(Classified, each [AlertState] = "Down"),
  UpOnly = Table.SelectRows(Classified, each [AlertState] = "Up"),
  // For each "down" event, find the first later "up" for same device_id
  DownWithMatchIndex = Table.AddColumn(
        DownOnly,
        "MatchedUpRowIndex",
        (downRow as record) as nullable number =>
            let
                devId       = downRow[device_id],
                downIndex   = downRow[RowIndex],
                // Candidate "up" rows for same device, occurring after this one
                candidates  = Table.SelectRows(
                    UpOnly,
                    each [device_id] = devId and [RowIndex] > downIndex
                ),
                // Take the earliest candidate if any
                firstMatch  =
                    if Table.RowCount(candidates) = 0 then null
                    else candidates{0}[RowIndex]
            in
                firstMatch,
        Int64.Type
    ),
  // Remove "down" rows that do not have a matching "up" event
  DownPaired = Table.SelectRows(DownWithMatchIndex, each [MatchedUpRowIndex] <> null),
  // Prepare the "up" table for joining by RowIndex
  UpForJoin = Table.SelectColumns(UpOnly, {"RowIndex", "stimestamp", "New DateTIme", "Date", "Time", "alert_message", "alert_id"}),
  UpRenamed = Table.RenameColumns(UpForJoin, {{"stimestamp", "Up_stimestamp"}, {"New DateTIme", "Up_NewDateTime"}, {"Date", "Up_Date"}, {"Time", "Up_Time"}, {"alert_message", "Up_alert_message"}, {"alert_id", "Up_alert_id"}}),
  // Join down events with their matched up events
  Merged = Table.NestedJoin(DownPaired, {"MatchedUpRowIndex"}, UpRenamed, {"RowIndex"}, "UpEvent", JoinKind.LeftOuter),
  Expanded = Table.ExpandTableColumn(Merged, "UpEvent", {"Up_stimestamp", "Up_NewDateTime", "Up_Date", "Up_Time", "Up_alert_message", "Up_alert_id"}, {"Up_stimestamp", "Up_NewDateTime", "Up_Date", "Up_Time", "Up_alert_message", "Up_alert_id"}),
  // Compute duration in seconds between down and up
  WithDurationSeconds = Table.AddColumn(Expanded, "DurationSeconds", each if [Up_stimestamp] = null
             then null
             else Number.From([Up_stimestamp]) - Number.From([stimestamp]), type number),
  // If New DateTime is a text-ISO string, convert to datetime and compute duration as TimeSpan
  WithDateTimes = Table.TransformColumns(WithDurationSeconds, {{"New DateTIme", each try DateTime.From(_) otherwise _, type datetime}, {"Up_NewDateTime", each try DateTime.From(_) otherwise _, type datetime}}),
  WithDuration = Table.AddColumn(WithDateTimes, "Duration", each let
                startDT = [New DateTIme],
                endDT   = [Up_NewDateTime]
            in
                if (startDT = null or endDT = null) then null else endDT - startDT, type duration),
  // Final incident table with key fields
  Result = Table.SelectColumns(WithDuration, {"device_id", "id", "alert_id", "alert_message", "New DateTIme", "Date", "Time", "Up_alert_id", "Up_alert_message", "Up_NewDateTime", "Up_Date", "Up_Time", "DurationSeconds", "Duration"})
in
  Result
