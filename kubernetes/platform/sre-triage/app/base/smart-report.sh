#!/bin/bash
# Monthly SMART report, sent to the alerts ntfy topic on the 1st of every month
# (CronJob smart-report, homelab-docs/alerting.md "Monthly SMART report").
#
# One line per disk, most worn first, problems first ("To look at"). The data comes from the
# smartmon textfile metrics every node writes every 15 minutes (basic_setup/tasks/smart_metrics.yml);
# the real-time alerts stay in node-smart-rules.yaml (runbook CLUSTER-018). This message is for the
# slow trend: wear, years left, counters that crept up.
#
# Years left = rated life still left at the disk's own lifetime average rate
# (used % / power-on hours). "Last 13 days" deltas: Prometheus keeps 14 days.
#
# Read-only: Prometheus instant queries only, one ntfy message (at most ~3.8 KB). Any failed
# query or send exits non-zero, so KubeJobFailed fires.
#
# Env:
#   NTFY_URL        alerts topic URL from Vault (alertmanager/notifications ntfy_url); its query
#                   string (Alertmanager template parameters) is dropped, never printed.
#   PROM_URL        Prometheus base URL.
#   EXPECTED_DISKS  disks that should report (default 8: one per node).
set -euo pipefail

PROM="${PROM_URL:-http://kube-prometheus-stack-prometheus.kube-prom-stack.svc:9090}"
NTFY="${NTFY_URL%%\?*}"
EXPECTED_DISKS="${EXPECTED_DISKS:-8}"

# Thresholds for naming a disk under "To look at".
WEAR_WARN=70        # % of rated life used (DiskWornOut alert fires at 80)
YEARS_WARN=1        # less than this many years left at the lifetime rate
WIN=13d             # delta window, inside Prometheus' 14-day retention
MEDIA='5|187|196|197|198'   # reallocated, uncorrectable, pending, offline uncorrectable

# q <promql> [jq label] [jq value]: one "label<TAB>value" line per series.
q() {
  local label="${2:-.metric.instance}" value="${3:-.value[1]}"
  curl -fsS --max-time 30 -G "$PROM/api/v1/query" --data-urlencode "query=$1" \
    | jq -r "(.data.result // [])[] | \"\\(${label})\\t\\(${value})\""
}
K='"\(.metric.instance)|\(.metric.device)"'   # one key per disk

q 'node_uname_info' '.metric.instance' '.metric.nodename' > /tmp/names
q 'smartmon_device_info' "$K" '.metric.model' > /tmp/model
q 'smartmon_read_ok' "$K" > /tmp/read
q 'smartmon_device_smart_healthy' "$K" > /tmp/healthy
q 'smartmon_lifetime_used_percent' "$K" > /tmp/used
q 'smartmon_power_on_hours' "$K" > /tmp/hours
q 'smartmon_temperature_celsius' "$K" > /tmp/temp
q "sum by (instance, device) (smartmon_attr_raw_value{id=~\"$MEDIA\"})" "$K" > /tmp/media
q 'max by (instance, device) (smartmon_attr_raw_value{id="199"})' "$K" > /tmp/crc
# Deltas per serial, so a swapped disk is never compared with the old one.
q "sum by (instance, device, serial) (smartmon_attr_raw_value{id=~\"$MEDIA\"})
   - sum by (instance, device, serial) (smartmon_attr_raw_value{id=~\"$MEDIA\"} offset $WIN)" "$K" > /tmp/mediad
q "max by (instance, device, serial) (smartmon_attr_raw_value{id=\"199\"})
   - max by (instance, device, serial) (smartmon_attr_raw_value{id=\"199\"} offset $WIN)" "$K" > /tmp/crcd
# Nodes whose smartmon.prom is older than 1 hour (the script runs every 15 minutes).
q 'time() - node_textfile_mtime_seconds{file=~".*smartmon.prom"} > 3600' > /tmp/stale

# Join everything by disk key. Output: /tmp/lines ("used<TAB>line") and /tmp/todo (one per line).
: > /tmp/todo; : > /tmp/lines
awk -F'\t' -v ww="$WEAR_WARN" -v yw="$YEARS_WARN" '
  FILENAME ~ /names$/ { nm[$1] = $2; next }
  FILENAME ~ /stale$/ { stale[$1] = $2; next }
  NF == 2 { n = split(FILENAME, p, "/"); f = p[n]; v[f, $1] = $2; keys[$1] = 1 }
  END {
    for (k in keys) { split(k, a, "|"); host[k] = (a[1] in nm ? nm[a[1]] : a[1]); disks[host[k]]++ }
    for (k in keys) {
      split(k, a, "|"); h = host[k]; if (disks[h] > 1) h = h " " a[2]
      if (v["read", k] != 1) { print h ": no SMART data from smartctl" > "/tmp/todo"; continue }
      ok++
      used = v["used", k] + 0; hrs = v["hours", k] + 0
      media = v["media", k] + 0; crc = v["crc", k] + 0
      m = v["model", k]; sub(/^Samsung SSD /, "", m); sub(/SSD1$/, "", m)
      if (used > 0 && hrs > 0) {
        rate = used / hrs * 8760; left = (100 - used) / rate
        ys = (left > 20 ? ">20 y left" : (left < 1 ? sprintf("~%.0f months left", left * 12) : sprintf("~%.0f y left", left)))
      } else { left = 99; ys = "new" }
      hs = (hrs < 1000 ? sprintf("%d h", hrs) : sprintf("%.1fk h", hrs / 1000))
      line = sprintf("%s %d%% · %s · %s · CRC %d · err %d", h, used, hs, ys, crc, media)
      if (("temp", k) in v) line = line sprintf(" · %d°C", v["temp", k])
      if (m != "") line = line " · " m
      printf "%d\t%s\n", used, line > "/tmp/lines"

      if (("healthy", k) in v && v["healthy", k] != 1) print h ": SMART self-assessment FAILED" > "/tmp/todo"
      if (used >= ww) printf "%s: wear %d%% (alert at 80%%)\n", h, used > "/tmp/todo"
      if (left < yw) printf "%s: %s at its lifetime rate\n", h, ys > "/tmp/todo"
      if (v["mediad", k] + 0 > 0) printf "%s: +%d media errors in 13 days (total %d)\n", h, v["mediad", k], media > "/tmp/todo"
      if (v["crcd", k] + 0 > 0) printf "%s: +%d CRC (cable/adapter) errors in 13 days (total %d)\n", h, v["crcd", k], crc > "/tmp/todo"
    }
    for (i in stale) printf "%s: SMART data %.0f h old (smartmon timer?)\n", (i in nm ? nm[i] : i), stale[i] / 3600 > "/tmp/todo"
    print ok + 0, length(keys) > "/tmp/ok"
  }' /tmp/names /tmp/stale /tmp/model /tmp/read /tmp/healthy /tmp/used /tmp/hours /tmp/temp \
     /tmp/media /tmp/crc /tmp/mediad /tmp/crcd

read -r ok seen < /tmp/ok
[ "$seen" -ge "$EXPECTED_DISKS" ] || echo "Only $seen of $EXPECTED_DISKS disks found (a node not scraped?)" >> /tmp/todo
sort -o /tmp/todo /tmp/todo
todo=$(grep -c . /tmp/todo || true)

# --- Message ------------------------------------------------------------------------------------
{
  if [ "$todo" -eq 0 ]; then
    echo "✅ All $ok disks healthy"
  else
    echo "⚠️ To look at"
    sed 's/^/• /' /tmp/todo
  fi
  echo
  echo "💽 Disks, most worn first (wear · power-on · years left · CRC · media errors · temp · model)"
  sort -t "$(printf '\t')" -k1,1nr /tmp/lines | cut -f2- | sed 's/^/• /'
  echo
  echo "ℹ️ Years left at each disk's lifetime average write rate. Real-time alerts: CLUSTER-018."
} > /tmp/msg
msg=$(head -c 3800 /tmp/msg | iconv -c -f UTF-8 -t UTF-8)

month=$(date +%Y-%m)
if [ "$todo" -eq 0 ]; then prio=3; title="SMART report $month: all disks healthy"
else prio=4; title="SMART report $month: $todo to look at"; fi

printf '%s\n\n%s\n' "$title" "$msg"
curl -fsS --max-time 30 -o /dev/null -H "Title: $title" -H "Tags: floppy_disk" -H "Priority: $prio" \
  --data-binary "$msg" "$NTFY"
echo "sent ($(printf '%s' "$msg" | wc -c) bytes)"
