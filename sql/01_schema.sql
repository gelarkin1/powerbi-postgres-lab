-- goFlowWorks lab: reproduce the vconsole.public.alert_log source
-- Columns are exactly those the Power Query (M) script references:
--   id, device_id, stimestamp (epoch SECONDS), alert_message, alert_id
-- Extra columns are harmless; the M script selects only what it needs.

CREATE DATABASE vconsole;

\connect vconsole

CREATE SCHEMA IF NOT EXISTS public;

DROP TABLE IF EXISTS public.alert_log;

CREATE TABLE public.alert_log (
    id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    device_id     integer     NOT NULL,
    alert_id      integer     NOT NULL,
    stimestamp    bigint      NOT NULL,   -- Unix epoch seconds (matches #datetime(1970,1,1)+#duration)
    alert_message text        NOT NULL
);

CREATE INDEX ix_alert_log_device_time ON public.alert_log (device_id, stimestamp);
