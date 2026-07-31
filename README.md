# Elastic Stack for security audit (homework)

Collects **access-audit** logs from the WooCommerce store into the HW1
Elasticsearch cluster, and provisions a dedicated **`auditor`** user whose
access is limited to the audit data.

## Architecture

```
woocommerce-observability (the store, :8080)          this repo  →  HW1 Elasticsearch (9.4.4)
  nginx access (wp-login / wp-admin)   ─┐
  MariaDB server_audit (CONNECT)       ─┼─► audit-filebeat ──► audit-webui-* / audit-mysql-*
  host systemd journal (auth/login)    ─┘                       audit-system-*        (elastic-homework cluster)

  auditor user  ── role audit_reader ── read-only on audit-*  (verified: 200 on audit-*, 403 elsewhere)
```

## Audit sources (3) → one `audit-*` index each

| Source | Audit content | Shipper input | Index |
|---|---|---|---|
| WooCommerce web UI | nginx access log, filtered to `/wp-login.php` + `/wp-admin/` (logins + admin panel) | filestream + `drop_event` | `audit-webui-*` |
| MySQL | MariaDB **server_audit** plugin — `CONNECT` events (who connected, as whom) | filestream | `audit-mysql-*` |
| Linux / Docker / K8s pod | systemd journal (PAM / sshd / sudo / login) | journald | `audit-system-*` |

The audit shipper is **Filebeat 9.4.4** ([`filebeat/audit-filebeat.yml`](filebeat/audit-filebeat.yml) +
[`docker-compose.yml`](docker-compose.yml)), running on the HW1 cluster's `elastic`
network.

## MySQL access audit — enable once (runtime, no rebuild)

The store's MariaDB ships the `server_audit` plugin. Enable it on the running db
(writes to the already-mounted `logs/mysql/server_audit.log`):

```sh
WPW=$(grep '^MYSQL_ROOT_PASSWORD=' ../woocommerce-observability/.env | cut -d= -f2-)
docker exec woocommerce-db mariadb -u root -p"$WPW" -e "
  INSTALL SONAME 'server_audit';
  SET GLOBAL server_audit_events='CONNECT';
  SET GLOBAL server_audit_output_type='FILE';
  SET GLOBAL server_audit_file_path='/var/log/mysql/server_audit.log';
  SET GLOBAL server_audit_logging=ON;"
```

## The `auditor` user

Read-only on `audit-*`, nothing else. Created via the Elasticsearch security API:

```sh
ELASTIC_PASSWORD=... AUDITOR_PASSWORD=... sh auditor/setup-auditor.sh
```

- **Export (выгрузка):** [`auditor/user-auditor.json`](auditor/user-auditor.json) +
  [`auditor/role-audit-reader.json`](auditor/role-audit-reader.json).
- **Verified least-privilege:** `auditor` reads `audit-webui/mysql/system-*` (200),
  denied on non-audit indices and the security API (403).

## Deliverables (per the assignment)

- **Log shipper config files:** [`filebeat/audit-filebeat.yml`](filebeat/audit-filebeat.yml) +
  [`docker-compose.yml`](docker-compose.yml) (audit collection for WooCommerce web UI,
  MySQL, Linux/Docker/K8s).
- **`auditor` user config export (JSON):** [`auditor/user-auditor.json`](auditor/user-auditor.json).

## Run

Requires the HW1 Elasticsearch cluster running + the WooCommerce store on `:8080`.

```bash
cp .env.example .env          # ELASTIC_PASSWORD + WC_LOGS_DIR
# 1) enable MySQL audit (above)
# 2) start the audit shipper
docker compose up -d audit-filebeat
# 3) create the auditor user
ELASTIC_PASSWORD=... AUDITOR_PASSWORD=... sh auditor/setup-auditor.sh
# 4) generate audit events (wp-login hits, MySQL connects) -> audit-* indices fill
for i in $(seq 1 5); do curl -s -o /dev/null http://localhost:8080/wp-login.php; done
```

## Notes

- `admin`/`elastic` is used only for one-time setup (cluster, shipper, auditor) —
  acceptable for a local demo, **not for production**. The auditor itself is
  least-privilege (read-only on `audit-*`).
- The journald input reads with `--boot all` so `audit-system-*` ingests the full
  host journal on first run (large); in production you'd scope it to auth units.
- The `elastic` superuser can still see `audit-*` (inherent to superuser); the
  `auditor` user is the dedicated, scoped audit accessor.
