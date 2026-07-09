-- Independent cross-check of the Power Query logic, done in pure SQL.
-- Run after loading the data; compare the row count + durations to the
-- Power BI "Result" table. They should match exactly.
\connect vconsole

WITH classified AS (
    SELECT id, device_id, alert_id, stimestamp, alert_message,
           to_timestamp(stimestamp) AS event_dt,
           CASE
               WHEN lower(alert_message) LIKE '% is down%' THEN 'Down'
               WHEN lower(alert_message) LIKE '% is up%'   THEN 'Up'
               ELSE 'Other'
           END AS alert_state
    FROM public.alert_log
    -- mirrors the M filter: [Date] > 2026-05-01 (date part, strictly greater)
    WHERE to_timestamp(stimestamp)::date > DATE '2026-05-01'
),
downs AS (SELECT * FROM classified WHERE alert_state = 'Down'),
ups   AS (SELECT * FROM classified WHERE alert_state = 'Up')
SELECT
    d.device_id,
    d.id,
    d.alert_id                                   AS down_alert_id,
    d.event_dt                                   AS down_dt,
    u.alert_id                                   AS up_alert_id,
    u.event_dt                                   AS up_dt,
    u.stimestamp - d.stimestamp                  AS duration_seconds
FROM downs d
CROSS JOIN LATERAL (
    -- first Up for the same device that occurs after this Down
    SELECT * FROM ups
    WHERE ups.device_id = d.device_id
      AND ups.stimestamp >= d.stimestamp
    ORDER BY ups.stimestamp, ups.id
    LIMIT 1
) u
ORDER BY d.device_id, d.event_dt;

-- Summary line: how many matched incidents should appear in Power BI
WITH classified AS (
    SELECT id, device_id, stimestamp,
           CASE
               WHEN lower(alert_message) LIKE '% is down%' THEN 'Down'
               WHEN lower(alert_message) LIKE '% is up%'   THEN 'Up'
               ELSE 'Other'
           END AS alert_state
    FROM public.alert_log
    WHERE to_timestamp(stimestamp)::date > DATE '2026-05-01'
),
downs AS (SELECT * FROM classified WHERE alert_state = 'Down'),
ups   AS (SELECT * FROM classified WHERE alert_state = 'Up')
SELECT count(*) AS matched_incident_count
FROM downs d
WHERE EXISTS (SELECT 1 FROM ups u
              WHERE u.device_id = d.device_id AND u.stimestamp >= d.stimestamp);
