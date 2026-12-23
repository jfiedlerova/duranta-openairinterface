<!-- SPDX-License-Identifier: CC-BY-4.0 -->

This document explains how to deploy the KPI database (PostgreSQL) and its
Grafana dashboards locally, and how to load the KPIs of CI runs.

[[_TOC_]]

# Overview

`main.py` writes the KPIs measured in a run (ping, iperf, real-time stats) to
`ci-scripts/kpi.jsonl`, one JSON object per line. `kpi-db-load.sh` appends such
a file to the database, which Grafana reads:

    main.py -> kpi.jsonl -> kpi-db-load.sh -> PostgreSQL -> Grafana

| File                             | Purpose                                     |
|----------------------------------|---------------------------------------------|
| `../kpi-db-load.sh`              | load a `kpi.jsonl` into the database        |
| `docker-compose.yaml`            | PostgreSQL and Grafana services             |
| `schema.sql`                     | `kpi` table, functions used by the dashboards |
| `grafana/datasources/kpi.yaml`   | connection from Grafana to the database     |
| `grafana/dashboards/*.json`      | dashboards, loaded by Grafana automatically |

# Deploy

Docker with the Compose plugin is required, and ports 3000 (Grafana) and 5432
(PostgreSQL) must be free.

    cd ~/openairinterface5g/ci-scripts/kpi-dashboard
    docker compose up -d
    docker compose ps

Both services should be listed as `Up`. On the first start, the database is
created from `schema.sql`.

> **Note:** This setup is for local use. Both ports are reachable from other
> hosts, the database password is `kpi`, and Grafana has its default `admin`
> account (password `admin`). 

# Load KPIs

Get a KPI file, either

- from Jenkins: download the build artifact `kpi-<job name>.jsonl` of a single
  pipeline, or `kpi.jsonl` of the parent GitHub pipeline, which has the KPIs of
  all its downstream pipelines; or
- from a local run: `run_locally.sh` writes `ci-scripts/kpi.jsonl`, the next
  run overwrites it.

Then load it:

    cd ~/openairinterface5g/ci-scripts
    export KPI_DB_URL=postgresql://kpi:kpi@localhost:5432/kpi
    ./kpi-db-load.sh kpi.jsonl

It prints `COPY <number of KPIs>`. If a line is invalid, nothing is loaded.

Load each file only once: records are appended, without a check for duplicates.
To remove a build that was loaded twice, delete it and load it again (from
`kpi-dashboard/`):

    docker compose exec db psql -U kpi -c "DELETE FROM kpi WHERE job = '<job name>' AND build_id = '<build ID>'"

Local runs all have job `local` and an empty build ID; select them by `commit`
or `time` instead.

# View the dashboards

Open <http://localhost:3000/dashboards>. No login is needed for viewing.

| Dashboard          | Shows                                                         |
|--------------------|---------------------------------------------------------------|
| OAI KPIs: Overview | latest run on a branch against the median of earlier baseline runs |
| OAI KPIs: Trends   | a metric over time, for selected tests and branches           |
| OAI KPIs: Compare  | two commits (A and B) against each other                      |
| OAI CI KPIs        | one metric of one pipeline and XML, and latest value per test |

# Update, stop, remove

`schema.sql` runs only when the database is first created. After changing a
function in it, apply it again; this keeps the data:

    docker compose exec -T db psql -U kpi -v ON_ERROR_STOP=1 < schema.sql

Changes to the columns of an existing `kpi` table are not applied this way.

    docker compose down      # stop, keep the data
    docker compose down -v   # stop and delete all loaded KPIs
