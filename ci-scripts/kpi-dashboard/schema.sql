-- SPDX-License-Identifier: LicenseRef-CSSL-1.0

-- One row per line of kpi.jsonl (see cls_oai_json.py). The record is kept
-- whole in "data"; frequently filtered fields are extracted into columns.
-- A series is one (job, xml, test, metric, ue): test_idx is not used as key,
-- it shifts whenever a step is inserted into the XML.

-- text -> timestamptz depends on the TimeZone setting, so Postgres refuses it
-- in a generated column; records always carry an explicit UTC offset, which
-- makes the conversion deterministic.
CREATE OR REPLACE FUNCTION kpi_ts(text) RETURNS timestamptz
  LANGUAGE sql IMMUTABLE AS $$ SELECT $1::timestamptz $$;

CREATE TABLE IF NOT EXISTS kpi (
  data     jsonb NOT NULL,
  time     timestamptz GENERATED ALWAYS AS (kpi_ts(data->>'time')) STORED,
  job      text  GENERATED ALWAYS AS (data->>'job') STORED,
  build_id text  GENERATED ALWAYS AS (data->>'build_id') STORED,
  branch   text  GENERATED ALWAYS AS (data->>'branch') STORED,
  commit   text  GENERATED ALWAYS AS (data->>'commit') STORED,
  xml      text  GENERATED ALWAYS AS (data->>'xml') STORED,
  test     text  GENERATED ALWAYS AS (data->>'desc') STORED,
  metric   text  GENERATED ALWAYS AS (data->>'metric') STORED,
  value    double precision GENERATED ALWAYS AS ((data->>'value')::float8) STORED,
  unit     text  GENERATED ALWAYS AS (data->>'unit') STORED,
  -- '' rather than NULL for KPIs not tied to a UE, so series compare with =
  ue       text  GENERATED ALWAYS AS (coalesce(data->>'ue', '')) STORED,
  status   text  GENERATED ALWAYS AS (data->>'status') STORED
);
CREATE INDEX IF NOT EXISTS kpi_metric_time ON kpi (metric, time);
CREATE INDEX IF NOT EXISTS kpi_series_time ON kpi (job, xml, test, metric, ue, time);

-- How much worse value is than base, in %: positive is a regression. Bitrates
-- are better higher, every other KPI (latency, jitter, loss, rt.*) lower.
CREATE OR REPLACE FUNCTION kpi_regression_pct(metric text, base float8, value float8) RETURNS float8
  LANGUAGE sql IMMUTABLE AS $$
    SELECT 100 * CASE WHEN metric LIKE '%bitrate%' THEN base - value ELSE value - base END / NULLIF(base, 0)
  $$;

-- Latest value on run_branch of every series, against the median of its last
-- baseline_runs earlier values on baseline_branch.
CREATE OR REPLACE FUNCTION kpi_latest(run_branch text, baseline_branch text, baseline_runs int)
  RETURNS TABLE ("time" timestamptz, job text, xml text, test text, metric text, ue text, unit text,
                 value float8, status text, branch text, commit text, build_url text,
                 baseline float8, baseline_n bigint, regression_pct float8)
  LANGUAGE sql STABLE AS $$
    SELECT l.time, l.job, l.xml, l.test, l.metric, l.ue, l.unit, l.value, l.status, l.branch, l.commit,
           l.data->>'build_url', b.median, b.n, kpi_regression_pct(l.metric, b.median, l.value)
    FROM (SELECT DISTINCT ON (job, xml, test, metric, ue) *
          FROM kpi WHERE branch = run_branch ORDER BY job, xml, test, metric, ue, time DESC) l
    CROSS JOIN LATERAL (
      SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY h.value) AS median, count(*) AS n
      FROM (SELECT k.value FROM kpi k
            WHERE (k.job, k.xml, k.test, k.metric, k.ue) = (l.job, l.xml, l.test, l.metric, l.ue)
              AND k.branch = baseline_branch AND k.time < l.time
            ORDER BY k.time DESC LIMIT baseline_runs) h) b
  $$;
