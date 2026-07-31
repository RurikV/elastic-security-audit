#!/bin/sh
# Create the `audit_reader` role (read-only on audit-*) + the `auditor` user.
# The auditor can read the security-audit indices and nothing else.
#
# Usage: ELASTIC_PASSWORD=... AUDITOR_PASSWORD=... sh auditor/setup-auditor.sh
set -e
ES="${ES_URL:-https://localhost:9201}"
A="elastic:${ELASTIC_PASSWORD:?set ELASTIC_PASSWORD (HW1 cluster admin)}"
P="${AUDITOR_PASSWORD:?set AUDITOR_PASSWORD (new auditor user password)}"

echo "creating role audit_reader (read-only on audit-*)..."
curl -fsk -u "$A" -X PUT "$ES/_security/role/audit_reader" -H 'Content-Type: application/json' \
  -d '{"description":"Read-only access to security audit indices (audit-*)","indices":[{"names":["audit-*"],"privileges":["read","view_index_metadata"]}]}' >/dev/null

echo "creating user auditor..."
curl -fsk -u "$A" -X POST "$ES/_security/user/auditor" -H 'Content-Type: application/json' \
  -d "{\"password\":\"$P\",\"roles\":[\"audit_reader\"],\"full_name\":\"Security auditor\",\"email\":\"auditor@example.com\"}" >/dev/null

echo "done. auditor can read audit-* only."
echo "export: curl -sk -u elastic:\$ELASTIC_PASSWORD $ES/_security/user/auditor"
