# Power BI + PostgreSQL → Microsoft Fabric Lab

Build a **Device Outage Dashboard** in Power BI Desktop that reads from a local PostgreSQL database, then publish it to Microsoft Fabric (or Power BI Service) with a data gateway for scheduled refresh.

## What You'll Build

A Power BI report that:

- Connects to a PostgreSQL `alert_log` table containing device up/down alerts
- Uses a Power Query (M) transformation to **pair each "is down" alert with the next "is up" alert** for the same device
- Computes **outage duration** per incident
- Displays KPI cards, bar charts, trend lines, and a detail table
- Publishes to Microsoft Fabric with an on-premises data gateway for refresh

---

## Prerequisites

| Requirement | Notes |
|-------------|-------|
| **Windows 10/11** | This guide uses PowerShell commands |
| **Power BI Desktop** | [Download here](https://powerbi.microsoft.com/desktop/) (free) |
| **PostgreSQL 15+** | Installed in Step 1 below |
| **Microsoft Fabric or Power BI Service account** | Free trial works for publishing |

---

## Step 1: Install PostgreSQL

Open **PowerShell as Administrator** and run:

```powershell
winget install PostgreSQL.PostgreSQL.17 --accept-package-agreements --accept-source-agreements
```

During installation, you'll set:

- **Superuser password:** Choose a password you'll remember (e.g., `LabPassw0rd!`)
- **Port:** `5432` (default)
- **Locale:** Default

After installation completes, add `psql` to your PATH for the current session:

```powershell
$env:Path += ';C:\Program Files\PostgreSQL\17\bin'
```

> **Verify it works:**
> ```powershell
> psql --version
> ```
> You should see something like `psql (PostgreSQL) 17.x`

---

## Step 2: Create the Database and Table

Set the password as an environment variable so `psql` doesn't prompt each time:

```powershell
$env:PGPASSWORD = 'LabPassw0rd!'
```

Run the schema script to create the `vconsole` database and the `alert_log` table:

```powershell
psql -U postgres -h localhost -f "sql/01_schema.sql"
```

**What this creates:**

- Database: `vconsole`
- Table: `public.alert_log` with columns:
  - `id` — auto-incrementing primary key
  - `device_id` — integer identifying the device (1=PUMP-A1, 2=PUMP-B2, 3=TANK-C3, 4=COMP-D4)
  - `alert_id` — unique alert identifier
  - `stimestamp` — Unix epoch timestamp in **seconds**
  - `alert_message` — text like `"PUMP-A1 is down"` or `"TANK-C3 is up"`

---

## Step 3: Load the Sample Data

```powershell
psql -U postgres -h localhost -f "sql/02_seed.sql"
```

This inserts **59 synthetic rows** covering:

- ✅ **27 matched outage pairs** (Down → Up for the same device) — these will appear in the final report
- ⚠️ **1 unmatched Down** (PUMP-B2 goes down, never comes back up) — should be dropped by the transformation
- ℹ️ **2 "Other" alerts** (temperature warning, pressure threshold) — classified as "Other" and ignored
- 🚫 **2 pre-cutoff rows** (before May 1, 2026) — filtered out by the date filter

---

## Step 4: Validate the Data (Optional but Recommended)

Run the validation query to see the expected output:

```powershell
psql -U postgres -h localhost -d vconsole -f "sql/03_validate.sql"
```

This runs a pure-SQL version of the same pairing logic the Power Query uses. Note the **`matched_incident_count`** — your Power BI Result table should have exactly this many rows (27).

---

## Step 5: Open Power BI Desktop and Create a Blank Query

1. Open **Power BI Desktop**
2. Click **Home → Get Data → Blank Query**
3. In the Query Editor, click **View → Advanced Editor**
4. **Delete** everything in the editor
5. Open the file [`powerquery/alert_incidents.pq`](powerquery/alert_incidents.pq) from this repo and **copy the entire contents**
6. **Paste** into the Advanced Editor and click **Done**

### Understanding the Power Query (M) Script

The script does the following:

| Step | Variable Name | What It Does |
|------|--------------|--------------|
| 1 | `Source` | Connects to PostgreSQL at `localhost`, database `vconsole` |
| 2 | `public_alert_log` | Pulls the `alert_log` table from the `public` schema |
| 3 | `#"Added Custom"` | Converts Unix epoch seconds → a proper DateTime column (`New DateTIme`) using `#datetime(1970,1,1,0,0,0) + #duration(0,0,0,[stimestamp])` |
| 4 | `#"Inserted Date"` | Extracts the Date portion from the DateTime |
| 5 | `#"Inserted Time"` | Extracts the Time portion |
| 6 | `#"Filtered Rows"` | Keeps only rows after May 1, 2026 |
| 7 | `Sorted` | Sorts by device_id → stimestamp → id (chronological per device) |
| 8 | `Indexed` | Adds a sequential RowIndex (0, 1, 2…) for row matching |
| 9 | `Classified` | Classifies each alert: "Down", "Up", or "Other" based on alert_message text |
| 10 | `DownOnly` / `UpOnly` | Splits into separate Down and Up tables |
| 11 | `DownWithMatchIndex` | **Core logic:** For each Down alert, finds the first Up alert for the same device with a higher RowIndex |
| 12 | `DownPaired` | Drops any Down alert with no matching Up (open outages) |
| 13 | `UpForJoin` / `UpRenamed` | Prepares Up columns with `Up_` prefix for joining |
| 14 | `Merged` / `Expanded` | Joins each Down row to its matched Up row |
| 15 | `WithDurationSeconds` | Calculates `Up_stimestamp - stimestamp` = outage duration in seconds |
| 16 | `WithDuration` | Computes a Duration type column for nice hh:mm:ss formatting |
| 17 | `Result` | Final output with only the meaningful columns |

> **To point at a different server:** Only **line 2** needs to change. Replace `"localhost"` with your actual server hostname.

---

## Step 6: Enter Database Credentials

When Power BI prompts for credentials:

1. Select the **Database** tab (not Windows)
2. **User name:** `postgres`
3. **Password:** `LabPassw0rd!` (or whatever you set during installation)
4. Click **Connect**

> **If you see an encryption warning** ("unable to connect using an encrypted connection"), click **OK** to accept an unencrypted connection. This is fine for a local lab.

---

## Step 7: Verify the Data Loaded

After credentials are accepted:

1. You should see a preview of the Result table in the Query Editor
2. Check that you have **27 rows** (visible in the status bar at bottom-left)
3. Click **Close & Apply** to load the data into the report

> **Troubleshooting:** If you get 0 rows, check that the date filter in line 8 of the M script (`#date(2026, 5, 1)`) makes sense for your seed data. The sample data uses dates in May–July 2026.

---

## Step 8: Create DAX Measures

In **Report view** (bar chart icon, top-left sidebar):

1. In the **Data** pane on the right, find your table (it may be called `Query1` or `Result`)
2. **Right-click** the table name → **New measure**
3. Create these three measures one at a time:

```dax
Total Incidents = COUNTROWS('Query1')
```

```dax
Total Downtime (hrs) = DIVIDE(SUM('Query1'[DurationSeconds]), 3600, 0)
```

```dax
Avg Resolution Time (min) = DIVIDE(SUM('Query1'[DurationSeconds]), COUNTROWS('Query1'), 0) / 60
```

> **Important:** If your table is named `Result` instead of `Query1`, replace `'Query1'` with `'Result'` in all three measures. You can check the table name in the Data pane on the right.

> **Tip:** To rename the table, go to **Model view** (diagram icon in the left sidebar), right-click the table → **Rename**.

---

## Step 9: Build the Dashboard Visuals

### Visual 1 — KPI Cards (top row)

1. Click on empty canvas area
2. From the **Visualizations** pane, select **Card**
3. Drag `Total Incidents` into the **Fields** well
4. Repeat for `Total Downtime (hrs)` and `Avg Resolution Time (min)`
5. Arrange all three across the top of the page

### Visual 2 — Incidents by Device (bar chart)

1. Click on empty canvas area
2. Select **Clustered bar chart**
3. **Y-axis:** drag `device_id`
4. **X-axis:** drag `Total Incidents`

### Visual 3 — Downtime Over Time (line chart)

1. Click on empty canvas area
2. Select **Line chart**
3. **X-axis:** drag `Date`
4. **Y-axis:** drag `Total Downtime (hrs)`
5. *(Optional)* Drag `device_id` to **Legend** for per-device trend lines

### Visual 4 — Incident Detail Table

1. Click on empty canvas area
2. Select **Table** visual
3. Add these columns: `device_id`, `Date`, `Time`, `alert_message`, `Up_alert_message`, `Duration`

### Polish

- Add a **Text box** (Insert → Text box) at the top: **"Device Outage Dashboard"**
- Select each card → **Format** pane → increase font size
- Try a theme: **View → Themes** → pick one

---

## Step 10: Save the Report

1. **File → Save As**
2. Name it something like `Device Outage Dashboard.pbix`
3. Choose a location you'll remember

---

## Step 11: Publish to Microsoft Fabric / Power BI Service

1. In Power BI Desktop, click **Home → Publish**
2. Sign in with your Microsoft account if prompted
3. Select a **workspace** (e.g., "My workspace" or a Fabric workspace)
4. Click **Select** and wait for the publish to complete
5. Click the link to open the report in the browser

---

## Step 12: Configure a Data Gateway for Refresh

Since the PostgreSQL database is on your local machine, you need an **on-premises data gateway** so the Power BI Service can reach it for scheduled refresh.

### 12a — Install the Gateway

1. Go to [Download the on-premises data gateway](https://learn.microsoft.com/en-us/data-integration/gateway/service-gateway-install)
2. Download and run the installer
3. Sign in with the same Microsoft account you used to publish
4. Name the gateway (e.g., `MyLaptop-Gateway`)
5. Set a recovery key (save it somewhere safe)

> **For a personal lab**, you can also use the **Personal mode** gateway (simpler, single-user only). During install, select "On-premises data gateway (personal mode)".

### 12b — Add the PostgreSQL Data Source

1. In the Power BI Service, go to **Settings** (gear icon) → **Manage connections and gateways**
2. Click **+ New** to add a new connection
3. Choose **On-premises** and select your gateway
4. **Connection type:** PostgreSQL
5. **Server:** `localhost`
6. **Database:** `vconsole`
7. **Authentication method:** Basic
8. **Username:** `postgres`
9. **Password:** `LabPassw0rd!`
10. Click **Create**

### 12c — Map the Connection to Your Semantic Model

1. In your workspace, find the **Semantic model** (same name as your report, but with a database icon)
2. Click **⋯ (More options)** → **Settings**
3. Expand **Gateway and cloud connections**
4. Under the PostgreSQL source, select the gateway connection you just created
5. Click **Apply**

### 12d — Test a Manual Refresh

1. Back in the workspace, hover over the semantic model
2. Click the **Refresh** icon (circular arrow)
3. Wait for it to complete — check **Refresh history** if it fails

> **Common issue:** If refresh fails with a credentials error, go back to the gateway connection settings and re-enter the password.

---

## Connecting to Your Own PostgreSQL Database

> **If you already have a PostgreSQL server with your own data, skip Steps 1–4 entirely and start here.** You do not need to install PostgreSQL locally or load sample data.

### What Your Database Needs

The Power Query transformation expects a table with these characteristics:

| Requirement | Details |
|-------------|---------|
| **Table** | `public.alert_log` (schema `public`, table name `alert_log`) |
| **Columns** | `id` (integer), `device_id` (integer), `alert_id` (integer), `stimestamp` (bigint — Unix epoch in **seconds**), `alert_message` (text) |
| **Alert message format** | Down alerts must contain `" is down"` and up alerts must contain `" is up"` (case-insensitive) |
| **Network access** | Power BI Desktop must be able to reach the PostgreSQL server on its configured port (default 5432) |

> **Different table name or schema?** You can change line 3 of the M script:
> ```m
> // Default:
> public_alert_log = Source{[Schema="public",Item="alert_log"]}[Data],
>
> // Your schema/table:
> public_alert_log = Source{[Schema="myschema",Item="my_alerts"]}[Data],
> ```

> **Different column names?** You'll need to update the column references throughout the M script. The key columns referenced are: `stimestamp`, `device_id`, `id`, `alert_id`, and `alert_message`.

### Step A: Get Your Connection Details

You'll need these from your database administrator:

| Detail | Example | Where It Goes |
|--------|---------|---------------|
| **Server hostname** | `vhodcnecd01.shaleinland.net` | Line 2 of the M script |
| **Database name** | `vconsole` | Line 2 of the M script |
| **Port** | `5432` (default) | Power BI connection dialog |
| **Username** | `readonly_user` | Power BI credential prompt |
| **Password** | *(your password)* | Power BI credential prompt |
| **SSL required?** | Yes/No | Power BI encryption setting |

### Step B: Open Power BI Desktop and Create the Query

1. Open **Power BI Desktop**
2. Click **Home → Get Data → Blank Query**
3. In the Query Editor, click **View → Advanced Editor**
4. **Delete** everything in the editor
5. Paste the contents of [`powerquery/alert_incidents.pq`](powerquery/alert_incidents.pq)
6. **Change line 2** to point to your server:

```m
// Change this line:
Source = PostgreSQL.Database("localhost", "vconsole"),

// To your server and database:
Source = PostgreSQL.Database("your-server.example.com", "your_database"),
```

7. Click **Done**

### Step C: Enter Your Database Credentials

When prompted:

1. Select the **Database** tab (not Windows)
2. Enter the **username** and **password** provided by your DBA
3. Click **Connect**

**If your server requires SSL:**
- Power BI's PostgreSQL connector uses SSL by default
- If you get an encryption error, your server may not have SSL configured — uncheck "Encrypt connection" if allowed by your security policy

**If your server is behind a firewall / VPN:**
- Make sure you're connected to the appropriate network (VPN, corporate network, etc.) before connecting
- Power BI Desktop connects directly from your machine — the server must be reachable from your workstation

### Step D: Adjust the Date Filter (If Needed)

Line 8 of the M script filters to alerts after a specific date:

```m
#"Filtered Rows" = Table.SelectRows(#"Inserted Time", each [Date] > #date(2026, 5, 1)),
```

Change `#date(2026, 5, 1)` to match your desired cutoff date:

```m
// Example: only alerts after January 1, 2025
#"Filtered Rows" = Table.SelectRows(#"Inserted Time", each [Date] > #date(2025, 1, 1)),

// Example: remove the filter entirely (all historical data)
// Simply rename the previous step's variable to skip this step:
#"Filtered Rows" = #"Inserted Time",
```

> ⚠️ **Performance note:** Removing or widening the date filter may pull significantly more data. If your `alert_log` table has millions of rows, keep a reasonable date filter or consider adding a SQL query with a WHERE clause instead of pulling the full table.

### Step E: Verify and Continue

1. Check that the preview shows your data with paired incidents
2. Click **Close & Apply**
3. Continue from **Step 8** (Create DAX Measures) in the main guide above

### Connection Scenarios

| Scenario | What to Change |
|----------|---------------|
| **Same table, different server** | Change line 2 only (server hostname + database name) |
| **Different table name** | Change line 3 (`Item="your_table"`) |
| **Different schema** | Change line 3 (`Schema="your_schema"`) |
| **Different column names** | Update column references throughout the M script |
| **Different alert message format** | Update the `Classified` step (lines 14–19) with your text patterns |
| **No Unix epoch timestamps** | Replace the `#"Added Custom"` step (lines 4–5) with your timestamp conversion logic, or remove it if your column is already a datetime |

### Gateway Setup for Refresh

When you publish to Fabric / Power BI Service, the Service needs a path back to your PostgreSQL server:

| Server Location | Gateway Type | Notes |
|-----------------|-------------|-------|
| **On-premises / private network** | On-premises data gateway (standard) | Install on a machine that can reach the PostgreSQL server. See Step 12 above. |
| **Your laptop (lab/demo)** | On-premises data gateway (personal mode) | Single-user, simpler setup |
| **Azure Database for PostgreSQL** | No gateway needed | Power BI Service connects directly via cloud connection |
| **Other cloud-hosted PostgreSQL** (AWS RDS, GCP Cloud SQL, etc.) | No gateway needed if publicly accessible | Use a cloud connection in Power BI Service; ensure firewall allows Azure IP ranges |

---

## File Reference

| File | Description |
|------|-------------|
| [`sql/01_schema.sql`](sql/01_schema.sql) | Creates the `vconsole` database and `alert_log` table |
| [`sql/02_seed.sql`](sql/02_seed.sql) | Inserts 59 synthetic alert rows |
| [`sql/03_validate.sql`](sql/03_validate.sql) | SQL cross-check of the pairing logic (compare with Power BI output) |
| [`powerquery/alert_incidents.pq`](powerquery/alert_incidents.pq) | The Power Query (M) transformation script |

---

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `psql` not found | Add PostgreSQL to PATH: `$env:Path += ';C:\Program Files\PostgreSQL\17\bin'` |
| "Database vconsole does not exist" | Run `01_schema.sql` first — it creates the database |
| Power BI shows 0 rows | Check the date filter in the M script matches your seed data dates |
| Encryption warning on connect | Click OK to use unencrypted — fine for local lab |
| "Npgsql provider not found" | Older Power BI Desktop versions may need the [Npgsql installer](https://github.com/npgsql/npgsql/releases). Current versions bundle it. |
| Gateway refresh fails | Re-enter credentials in the gateway connection settings |
| Table named `Query1` not `Result` | Right-click in Model view → Rename, or update DAX measures to reference `'Query1'` |
