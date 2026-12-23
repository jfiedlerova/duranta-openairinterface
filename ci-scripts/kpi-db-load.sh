#!/bin/bash
# SPDX-License-Identifier: LicenseRef-CSSL-1.0
#
# Append a kpi.jsonl (see cls_oai_json.py) to the KPI database (kpi-dashboard/):
#   KPI_DB_URL=postgresql://user:password@host:5432/kpi ./kpi-db-load.sh kpi.jsonl

set -euo pipefail
[ $# -eq 1 ] || { echo "usage: KPI_DB_URL=postgresql://... $0 <kpi.jsonl>" >&2; exit 1; }
: "${KPI_DB_URL:?is not set}"

# QUOTE/DELIMITER are bytes absent from JSON Lines, so each line is read verbatim
# as one jsonb value (text-format COPY would unescape backslashes). The URL goes
# through the environment to keep the password out of the process list.
docker run --rm -i --network host -e KPI_DB_URL postgres:16 sh -c 'exec psql "$KPI_DB_URL" "$@"' psql \
  -X -v ON_ERROR_STOP=1 \
  -c "COPY kpi (data) FROM STDIN WITH (FORMAT csv, QUOTE e'\x01', DELIMITER e'\x02')" < "$1"
