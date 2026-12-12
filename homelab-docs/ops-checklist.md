# Ops checklist (November 2026)

A working list of what was done, which checks remain over the next days, and the open follow-ups.
Tick a box (`- [x]`) in a commit when an item is done; move finished sections to "Done" with the date.

Where commands run: `kubectl` and `flux` on **node2**, `make` / Ansible on **pimaster** (`~/picluster`),
RustFS disk and `rc` on **node1**.

---

## Done

### 14 Nov 2026
- [x] **Longhorn snapshot bloat fixed:**
  - Longhorn deletes the Velero backup snapshot right after the upload; the cleanup job fails on errors (`d4eaa57f`).
  - Cleanup purges one volume at a time (`5efad74e`).
  - Runbook LONGHORN-003 (`26dcf6ec`). Before this, Prometheus carried 110 GB of snapshots on a 50 GB volume.
- [x] **Triage agent phases 0–3:** workstation tests (`4d378a4a`), image (`ffab15cf`), credentials in
  `secret-files` and Vault (`32a7c1ad`), read-only deployment (`343ff6b2`, `62d98695`, `0f72f49c`).
- [x] **First full `make os-upgrade` run:** all nodes upgraded, masters and node1 included. The pre-flight
  stopped once (node6 overloaded by drained pods); the rerun went through (`d5b17a5d`).
- [x] **Prometheus prefers amd64 nodes** (`3b4a219c`).
- [x] **Rancher-move playbook written:** `move_rancher_to_storage.yml`, CLUSTER-012 step 6 (`04251c0f`).

### 15 Nov 2026
- [x] **Velero:** the failed backup was a passing API connection reset; a manual backup Completed.
- [x] **Prometheus excluded from Velero backups**, triage agent can read Leases (`a939279d`).
- [x] **node1:** 70 GB of orphaned Loki copies removed in RustFS, 86% → 54%; postmortem, OBS-004 step 6,
  CLUSTER-012 step 7 (`27f522c8`).
- [x] **Eviction threshold** confirmed at 95% (k3s), docs corrected (`b937274e`).
- [x] **PXE layout:** node-esp root LV is 80G for future reinstalls (`ac19f095`).
- [x] **Rancher move done on node-esp-1 and node-esp-2**, reboot-tested, root at about 30% (`2a19a78d`).
- [x] **Triage agent finished (phases 4–5):** Triage button added automatically by Stage 5 (`594f2167`),
  acceptance tests passed, runbook OBS-006, skill sees node1 disks and Velero (`d4bb25f7`).
- [x] **Journald cap** in effect on all nodes.
- [x] **Orphaned keycloak volume** deleted; runbook LONGHORN-004 (`1a3ba3ac`).
- [x] **OS-upgrade playbook:** capacity pre-flight on the other nodes, progress-based Longhorn wait,
  durations (`1d4caf87`); disk check uses available bytes (`2a78b2ae`, `4e8a6ee1`). Validated with
  `make os-upgrade-check`: all OK, 0 packages pending.
- [x] **Docs consistency check** (`acbd2330`).

### 19 Nov 2026
- [x] **ntfy messages lost or cut on the phone** ([alerting.md](alerting.md#message-size) "Message size"):
  - Alerts: ntfy's built-in `template=alertmanager` went over 4096 bytes with 4+ alerts in a group, so
    ntfy answered HTTP 400 and Alertmanager dropped the notification; 2–3 alerts arrived cut by the
    Android push limit. Now a compact inline template set by Stage 5 and `max_alerts: 5` (about 2 KB
    for 5 alerts, "+N more") (`e036859d`, `afdfba3e`). Vault updated with `make load-external-services-keys`.
  - Triage reports: were cut at 3,800 bytes; now sent as parts of at most 2,500 bytes ("1/2", "2/2"),
    image `sha-e036859` (`3563b947`). Pod running the new image.
- [x] **Flux blocked for about 20 min:** at 07:30 UTC the External Secrets validating webhook timed out
  once, so `external-secrets-config` failed and almost every Kustomization waited on it. A manual
  `flux reconcile kustomization external-secrets-config` went through; webhook healthy, Cilium health
  1/1 on all nodes. `FluxKustomizationNotReady` did not fire because the block lasted under its 30 min.
  No change needed; if it repeats, add a short `retryInterval` to `external-secrets-config`.
- [x] **Phone check:** next alert arrives in the compact format; a long triage report arrives in parts.
  Both confirmed on the phone 2026-11-19.

### 20 Nov 2026
- [x] **Upstream cherry-picks applied** (PR #992, merged into master): external-dns annotation prefix (`7195fbf4`),
  node1 fluent-bit agent fixes: RFC5424 syslog parser, Vault lookup on the controller, `Self_Hostname` indentation
  (`1e3e36e2`, `e9de567f`), role `ricsanfre.fluentbit` v1.0.6 (`4234219a`), `make k3s-config` (`2ad60d9a`),
  k3s v1.37.2+k3s1 with the `gateway-api-crd` add-on disabled (`99b0bfa9`), mixin pins and fixes
  (`e9d1a0f9`, `9d7be770`, `de9ae120`, `0da0c056`).
- [x] **Applied on pimaster:** `make k3s-config`, `make deploy-monitoring-agent` (role v1.0.6 installed by hand in
  the running container). Verified: node1 logs reach Fluentd (2e), the gateway-api-crd retry loop stopped.
- [x] **Rebuild the runner image** (done 2026-11-20, image built in 233 s, `ricsanfre.fluentbit, v1.0.6`) so v1.0.6 is baked in (`make ansible-runner-setup` does not rebuild):
  `cd ~/picluster/ansible-runner && docker compose build && docker compose up --detach`, then
  `./ansible-runner/ansible-runner.sh ansible-galaxy role list 2>/dev/null | grep fluentbit` → v1.0.6.
- [x] **Quick start doc** for all make targets and playbooks, with the fork additions:
  [quick-start.md](quick-start.md) (`9f130947`, `c737c7fd`).
- [x] **Node temperature alerts and weekly ntfy digest** pushed ([alerting.md](alerting.md#weekly-digest),
  runbook CLUSTER-017). Baseline: Pis at most 51 °C in a week, HP CPUs at most 72 °C. Checks in section 1.
  (`a45fef8f`). First test digest arrived on the phone; layout rewritten to "problems first", RustFS sizes and
  Flux false positives fixed (`cb1ceac6`, `f9a48cf3`).
- [x] **Found by the first digest:**
  - **Tempo ingester OOMKilled every ~30 min** (256 restarts in 7 days): one ingester since replicas 3 → 1
    (`2306a8f0f`) but still the 768Mi limit sized for 3; it sat at 767Mi and died at each block flush, losing
    the traces in memory. Limit 1536Mi, request 1Gi (`4b7bdbfe`). Check in section 1.
  - **Flux 48 not ready:** a cascade while `cilium-app` was mid-reconcile; recovered by itself within minutes,
    no root left. No action.
  - **Velero "1 failed/partial":** the 15 Nov API-reset failure, still in the 7-day window. The 18, 19 and 20 Nov
    nightly backups are all Completed.

---

## 1. Checks over the next days

### 16 Nov morning (node2)
- [x] Nightly Velero backup Completed, empty ERR
- [x] Newest Prometheus backup (`pvc-e1c0c8e4`) still 2026-11-15T03:27
- [x] 0 degraded Longhorn volumes, all nodes Ready, all Kustomizations True
- [x] node1 about 54%, no disk alerts

Outcome 2026-11-16: `full-20261116020024` Completed with no errors (the first nightly run since Prometheus was
excluded). No new Prometheus backup after 15 Nov. 0 degraded volumes, 7/7 nodes Ready, no Kustomization
not Ready. node1 `/` at 43%, below the expected 54%: the old backups are already expiring. Highest disk:
node5 `/storage` 67% (section 3).

```bash
echo "== velero =="; kubectl -n velero get backups.velero.io -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERR:.status.errors | tail -3
echo "== prometheus not backed up =="; kubectl -n longhorn-system get backups.longhorn.io -o custom-columns=VOL:.status.volumeName,CREATED:.status.backupCreatedAt | grep pvc-e1c0c8e4
echo "== longhorn =="; ~/bin/lh-snaps.sh | tail -3
echo "== nodes =="; kubectl get nodes
echo "== flux =="; flux get kustomizations -A | grep -v True || echo "all True"
echo "== disks =="; P="/api/v1/namespaces/kube-prom-stack/services/kube-prometheus-stack-prometheus:http-web/proxy/api/v1/query?query="
kubectl get --raw "${P}sort_desc%28100%20%2A%20%281%20-%20node_filesystem_avail_bytes%7Bjob%3D%22node-exporter%22%2Cfstype%21%3D%22%22%2Cmountpoint%3D~%22%2F%7C%2Fstorage%22%7D%20%2F%20node_filesystem_size_bytes%7Bjob%3D%22node-exporter%22%2Cfstype%21%3D%22%22%2Cmountpoint%3D~%22%2F%7C%2Fstorage%22%7D%29%20%2A%20on%20%28instance%29%20group_left%20%28nodename%29%20node_uname_info%7Bjob%3D%22node-exporter%22%7D%29" | jq -r '.data.result[] | "\(.metric.nodename) \(.metric.mountpoint) \(.value[1] | tonumber | floor)%"' | head -6
```
Or tap **Triage** on an alert notification.

### 17 Nov (node1): Loki retention deletes current data
- [x] Count close to 0. Checked 2026-11-19: 99, all from 2026-09-26 (412 KB, chunks never indexed after the
  ungraceful shutdown, out of retention's reach); 0 objects from 11-09 to 11-12, so retention works.

```bash
sudo sh -c 'cd /storage/rustfs/k3s-loki && find fake -name xl.meta ! -newermt 2026-11-09 | wc -l'
```

### 18 Nov (node1): old Prometheus backups expired
- [x] `/` below 54% (40% on 2026-11-19)
- [x] `k3s-longhorn` well below 97 GB (67 GB on 2026-11-19)

```bash
df -h /
sudo sh -c 'du -sh /storage/rustfs/k3s-longhorn'
```

- [x] **When all three days are OK:** close actions 1 and 4 in
  [the node1 postmortem](../postmortems/incident-2026-11-15-node1-disk-rustfs-loki-orphans.md).

### 20 Nov (node2): temperature alerts and weekly digest live
- [x] Rules loaded, nothing firing. 2026-11-22: `node-temperature` and `weekly-digest` PrometheusRules in
  `kube-prom-stack` (37h), no `NodeTemperature*`, `RaspberryPiSoftTempLimit` or `WeeklyDigestMissing` alert.
- [x] CronJob, Secret and ConfigMap exist; a test run sends the digest to the phone (2026-11-20, 18:49).
- [x] 20 Nov nightly Velero backup Completed (first since the 19 Nov orphan cleanup), 18 and 19 Nov too.

```bash
echo "== flux =="; flux get kustomizations -A | grep -E "sre-triage|kube-prometheus-stack|NAME"
echo "== rules =="; kubectl get prometheusrules -A | grep -E "node-temperature|weekly-digest"
echo "== firing =="; kubectl get --raw "/api/v1/namespaces/kube-prom-stack/services/kube-prometheus-stack-prometheus:http-web/proxy/api/v1/query?query=ALERTS%7Balertname%3D~%22NodeTemperature.*%7CRaspberryPiSoftTempLimit%7CWeeklyDigestMissing%22%7D" | jq -r '.data.result[] | .metric.alertname' | sort | uniq -c; echo "(empty = none)"
echo "== digest objects =="; kubectl -n sre-triage get cronjob,externalsecret,secret,configmap | grep -i digest
echo "== test run =="; kubectl -n sre-triage create job --from=cronjob/weekly-digest weekly-digest-test && kubectl -n sre-triage wait --for=condition=complete job/weekly-digest-test --timeout=120s; kubectl -n sre-triage logs job/weekly-digest-test; kubectl -n sre-triage delete job weekly-digest-test
echo "== velero =="; kubectl -n velero get backups.velero.io -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERR:.status.errors | tail -3
```

### 21 Nov (node2): Tempo ingester stable
- [x] Restart count unchanged since the new limit, memory well below 1536Mi, pod requests 1Gi. 2026-11-22:
  0 restarts, limit 1536Mi, 187Mi used.

```bash
kubectl -n tempo get pod tempo-ingester-0 -o custom-columns=NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount,NODE:.spec.nodeName,REQ:.spec.containers[0].resources.requests.memory,LIM:.spec.containers[0].resources.limits.memory
kubectl -n tempo top pod tempo-ingester-0
kubectl -n tempo describe pod tempo-ingester-0 | grep -A3 "Last State"
```

### 22 Nov: triage agent gives shallow reports (assessed 2026-11-21)
Causes found in the config, most important first:
1. **No alert context:** the Triage button always sends `body=triage` (fixed in the ntfy URL), so the prompt is
   "Triage all firing alerts" and the skill sweeps the whole cluster (10 steps). The tapped alert is not passed.
2. **Budget forces breadth:** Sonnet, 600 s, under 3,500 characters, one check per tool call. The reply is now
   split into parts (up to 4 × 2,500 bytes), so the 3,500 cap is no longer needed.
3. **Tool friction:** allow list has kubectl/flux read verbs plus jq, grep, sort, uniq, head, tail, wc, date; no
   awk, sed, cut, xargs; no Python in the image. Refusals are logged per run (`denied=[...]`).
4. **Read gaps:** no log history (Loki not reachable: no `services/proxy` Role in `loki`); CRD groups missing
   from `sre-triage-read`: kafka.strimzi.io, networking.istio.io, security.istio.io, gateway.envoyproxy.io,
   k8s.keycloak.org, mongodbcommunity.mongodb.com, grafana.integreatly.org, opentelemetry.io. No host access
   (by design; node metrics cover part of it).

- [x] **Measure first** (node2): turns, cost, timeouts and refused commands of the last runs.
  2026-11-22, 13 runs since 19 Nov: every run ends by itself in **12-32 s** (limit 600 s), 6-25 turns,
  $0.09-0.26, `denied=[]` every time, no timeouts. So budget (cause 2) and tool refusals (cause 3) are not
  what makes reports shallow: the agent stops early by choice. Free-text requests do reach it ("focusing on
  this request from the operator: ..."); only the Triage button carries no alert. What limited the 22 Nov
  backup report was cause 4: it could not read the Velero error details or RustFS on node1, so it guessed
  ("bucket missing", medium confidence). Fix order: prompt (go deep, verify before concluding, say what it
  could not check), then read gaps, then the alert context on the button.
  ```bash
  kubectl -n sre-triage logs deploy/sre-triage --since=168h | grep -E "triage (start|end)|Triage failed" | tail -30
  ```
- [x] Decided and implemented 2026-11-22 (timeout, model and allow list unchanged: not the bottleneck):
  - prompt (`docker/sre-triage/agents.json`, needs the image rebuild): focus on the operator's request or
    the newest alert, follow the evidence, test each cause before writing it, report with Checked and
    Not checked, up to ~6000 characters (parts already supported);
  - skill: Velero/Longhorn error details without `kubectl exec`, Loki recipes, node1 disk busy %, the
    NoSuchBucket failure mode;
  - RBAC: Loki `services/proxy` GET in `loki`; CRD groups strimzi, istio, envoy gateway, keycloak,
    mongodb, grafana operator, opentelemetry.
  - The Triage button still sends only `triage`: ntfy does not template action bodies, so a plain tap
    now means "the newest alert".
- [x] Deployed 2026-11-22 (`sha-6bc59c2`, Flux on master): the pod runs the new image (`kubectl -n sre-triage get deploy sre-triage -o jsonpath='{.spec.template.spec.containers[0].image}'`)
  and Loki answers through the proxy as the agent:
  ```bash
  kubectl get --raw "/api/v1/namespaces/loki/services/loki-gateway:80/proxy/loki/api/v1/labels" --as=system:serviceaccount:sre-triage:sre-triage | jq -r '.data[]' | head
  ```
- [x] After the change: ask the agent "Why did the 21 and 22 Nov backups fail?" and compare with the 22 Nov
  report (it said "bucket missing"). 2026-11-22: 3 min 26 s (was 32 s), 22 turns, $0.31 API-equivalent
  (Pro plan usage, not billed); found node1 sda 81-88% busy 02:10-03:00 both nights in Prometheus, tested
  the cause, listed Not checked. Report reached ntfy in parts. One `awk` refused (skill now says `jq`).
  It also found the failed `longhorn-snapshot-cleanup` of 21 Nov (ES purge HTTP 500 during the backup
  window): CronJob moved 03:30 → 06:30 UTC.

### 22 Nov: Velero backups PartiallyFailed (Elasticsearch volume)
`full-20261121` and `full-20261122` PartiallyFailed, `VeleroNoRecentBackup` critical. Only the Elasticsearch
Longhorn backup failed, both nights (02:44 and 03:14 UTC) with `NoSuchBucket`, although `k3s-longhorn` exists
and has no orphaned objects. **Cause: node1's single disk saturates during the backups.** `/var/log/rustfs/`
(RustFS does not log to the journal) shows `Io error: timeout` every night 02:00-04:00 UTC since at least
12 Nov; requests took 52-65 s and returned 500 or `NoSuchBucket`. The hourly bucket-metrics walk made it worse
(22 Nov: walk started 03:14:23, error 03:14:44; `IOSchedulingClass=idle` does nothing with `mq-deadline`).
Also: node1 runs RustFS **`1.0.0-beta.7`** while git says `1.0.4` (bumped 1 Nov, never deployed).
Runbooks: BACKUP-004 step 3a, MINIO-001; postmortem 11-15 actions 11-13.

- [x] **Manual backup `full-manual-6gsmq`** Completed, ES `LASTBACKUPAT` 2026-11-22T06:47 (clears
  `VeleroNoRecentBackup`).
- [x] **RustFS logs at the failure times:** I/O timeouts on `.rustfs.sys/config/iam/`, 500s after 52-65 s.
- [x] **Timer out of the backup window** (committed 22 Nov): hourly at :15, paused 02:00-04:59 UTC;
  `RustFSBucketMetricsMissing` 3 h → 5 h.
- [x] **Timer applied** on node1 (22 Nov, `update_node_config.yml --limit node1`; NEXT at `:15`).
- [x] **Night of 23 Nov:** `full-20261123020036` Completed, 0 errors; ES `LASTBACKUPAT` 2026-11-23T02:01;
  snapshot cleanup Complete at 06:30. RustFS timeouts 260 (02h 252, 03h 8) against ~1,000 the night before.
  Also 160 timeouts on 22 Nov 17:00-19:00 UTC, outside the window (the timer/metrics work on node1 that afternoon, a manual bucket walk; never run it 02:00-04:59 UTC).
- [x] **RustFS upgraded to 1.0.4** (23 Nov, by day): `.rustfs.sys` saved to `~/rustfs-sys-2026-11-23.tgz` on
  node1, `make deploy-rustfs`, service active, 6 buckets listed.
- [x] ~~**24 Nov backup**~~ superseded: PartiallyFailed, 1.0.4 broke the Longhorn backup target (24 Nov section below); count the timeouts (node1):
  ```bash
  sudo sh -c 'cat /var/log/rustfs/*' | grep -i timeout | grep -oE '"timestamp":"[0-9-]+T[0-9]{2}' | cut -c14- | sort | uniq -c | tail -6
  ```
  If ES fails again, or the 02h count stays in the hundreds: a separate disk for `/storage` on node1
  (postmortem action 11) and the upstream report (action 10). If clean, close action 11 as not needed.

### 23 Nov 08:00: first scheduled digest
- [x] Monday's digest arrives on the phone by itself (`kubectl -n sre-triage get jobs` shows a Complete job).
- [x] It no longer lists `tempo-ingester-0` (no restarts). It will still show the 21/22 Nov Velero failures (7-day window).
- [x] Not woken by `RustFSBucketMetricsMissing` at night (threshold now 5 h for the 01:15 → 05:15 gap).

### 27 Nov: RustFS growth in the digest
- [ ] The RustFS line shows the 7-day growth per bucket (first full week of bucket metrics).

### 22 Nov: SMART disk alerts (`ea8a1db2`, [alerting.md](alerting.md#disk-health-smart-alerts), runbook CLUSTER-018)
- [x] **Install on the nodes** (pimaster): `cd ~/picluster && git pull && make node-config-update`. Done 22 Nov:
  all 8 nodes report (`smartmon_device_info`). Flux only picked the rules up after
  `flux reconcile source git flux-system` (source interval 1h); `node-smart.rules` loaded (57 groups).
- [x] **Check one Pi** (node5): `systemctl list-timers smart-metrics.timer` and
  `grep -v "^#" /var/lib/node_exporter/smartmon.prom | grep -E "lifetime|healthy|read_ok|devices|id=\"199\""`
  (expect lifetime 100, CRC 92, `read_ok` 1). Done 22 Nov: as expected. All 8 match the SMART table in
  disk-replacement.md (wear node4/5/6 100%, node-esp-2 109%; health PASSED everywhere; old error totals only).
  Write latency 0-4 ms on healthy disks, 43 ms on node6. `DiskWornOut` pending for node4, node5, node6,
  node-esp-2.
- [x] **Silence the known worn disks** until each swap (silence `e33eec49`, ends 22 Dec): `DiskWornOut` for node4, node5, node6, node-esp-2
  (and `DiskSmartFailing` if it fires on the BX500s).
- [x] **Write latency baseline** (23-24 Nov: no firing on healthy disks; after TRIM 0.2-1.1 ms everywhere): after a quiet day, check that `DiskWriteLatencyHigh` (100 ms for 15 min) does
  not fire on healthy disks (node-esp-1, node1–3); raise the threshold if it does.

### 23 Nov: TRIM on the Pi SSDs ([disk-replacement.md 2.2](disk-replacement.md#22-raspberry-pi-compatibility-checked-2026-11-22), condition 5)
The Pi USB adapters support TRIM but the kernel had it off (`DISC-MAX 0B`, `fstrim` "not supported") since
the cluster was built. node6 tested by hand on 23 Nov: 184 GiB trimmed in 37 s, no errors.
- [x] **Install the udev rule** (pimaster): `cd ~/picluster && git pull && make node-config-update`. Done 23 Nov:
  all six `unmap`, `2G` (node6 `4G` from the manual test). Check:
  ```bash
  ./ansible-runner/ansible-runner.sh ansible raspberrypi -b -m shell -a 'cat /sys/block/sda/device/scsi_disk/*/provisioning_mode; lsblk -D -d -n -o NAME,DISC-MAX /dev/sda'
  ```
  Expect `unmap` and `2G` everywhere (node6 shows `4G` from the manual test until its next reboot; harmless).
- [x] **First trim by hand, one node at a time, at a quiet moment**, in this order: node5, node1, then the
  masters node3, node4, node2 (etcd is on their root disk: wait until the node is `Ready` and quiet before the
  next one). Not `fstrim -a`: it would also trim the Longhorn volumes mounted on the node.
  ```bash
  ./ansible-runner/ansible-runner.sh ansible node5 -b -m shell -a 's=$(date +%s); fstrim -v /storage; fstrim -v /; echo "took $(( $(date +%s)-s ))s"; dmesg -T | grep -iE "sda|uas|reset|i/o error" | tail -5'
  ```
  Expect "... trimmed" and no `reset`/`I/O error`. Do all of them **before the next Monday**: that night the
  weekly `fstrim.timer` would otherwise run the first (large) trim on every Pi at the same time.
  Done 23 Nov, no errors, all nodes `Ready` after each:

  | Node | `/storage` | `/` | Time |
  |---|---|---|---|
  | node6 (manual test) | 158.3 GiB | 25.8 GiB | 37 s |
  | node5 | 266.9 GiB | 27.8 GiB | 52 s |
  | node1 | 135.9 GiB | 0.4 GiB (root nearly full: RustFS) | 123 s |
  | node3 | 169.8 GiB | 34.4 GiB | 42 s |
  | node4 | 169.8 GiB | 34.1 GiB | 34 s |
  | node2 | 169.8 GiB | 38.0 GiB | 25 s |
- [x] **24 Nov evening:** write latency per disk (ms per write, last 6 h; node2) against the 22 Nov baseline
  (0–4 ms healthy, node6 43 ms), and whether `DiskWriteLatencyHigh` still fires on node5/node6:
  ```bash
  P="/api/v1/namespaces/kube-prom-stack/services/kube-prometheus-stack-prometheus:http-web/proxy/api/v1/query?query="
  Q='1000 * rate(node_disk_write_time_seconds_total{device="sda"}[6h]) / rate(node_disk_writes_completed_total{device="sda"}[6h]) * on(instance) group_left(nodename) node_uname_info{job="node-exporter"}'
  kubectl get --raw "${P}$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$Q")" | jq -r '.data.result[] | "\(.metric.nodename)\t\(.value[1] | tonumber | . * 10 | round / 10) ms"' | sort
  ```

### 22 Nov: write reduction (worn disks)
- [x] **Longhorn 1 replica, live patch (stays out of Git on purpose):** `postgres-keycloak-1`,
  `postgres-keycloak-2`, `loki/data-loki-write-0` → `numberOfReplicas: 1`, `dataLocality: best-effort` (saves
  ~43 GB/day of 269). Nothing to revert for disk swaps; reapply only after a rebuild, a restore or a recreated PVC
  ([disk-replacement.md 2.4](disk-replacement.md#24-make-every-disk-last-longer-fewer-disk-writes)).
- [x] **Patch applied and checked** (22 Nov): 1 replica each, on the pod's node: `postgres-keycloak-1` node6,
  `postgres-keycloak-2` node5 (both worn disks), `data-loki-write-0` node-esp-1. Keycloak backups verified:
  WAL archiving working, daily backups completed (last 22 Nov 02:30), recoverable from 7 Nov.
- [x] **Measure the saving** (23 Nov evening): **177 GB/day** (was 269, target ~200), see
  disk-replacement.md 2.4.
- [x] **Threatmap disabled** (MongoDB ~27 GB/day): `threatmap-app` and `mongodb-community-operator-app` have
  `suspend: true` in Git (namespace and MongoDB volume kept). Live, node2:
  `kubectl -n databases scale deploy -l app.kubernetes.io/name=community-operator --replicas=0` (or the operator
  deployment by name), `kubectl -n threatmap scale deploy --all --replicas=0`,
  `kubectl -n threatmap scale statefulset mongodb --replicas=0`. Honeypots stopped on both Oracle VMs
  (`docker stop cowrie`, `systemctl disable --now fluent-bit`).
  Velero skips the `threatmap` namespace (`excludedNamespaces` in the `full` schedule).
  The `web-threatmap` blackbox probe is commented out too (27 Nov, it fired `WebEndpointDown`).
  **Re-enable:** remove both `suspend: true` and the Velero exclusion, uncomment the `web-threatmap` target in
  `kubernetes/platform/blackbox-exporter/app/overlays/prod/values.yaml`, push, scale the operator back to 1, then the operator brings MongoDB
  back; `kubectl -n threatmap scale deploy --all --replicas=1`; on the VMs `docker start cowrie` and
  `sudo systemctl enable --now fluent-bit`. Step by step: disk-swap-plan.md section 7.
- [x] **Threatmap re-enabled** (28 Nov, after the 4th disk swap, `16cd2c62`): Flux resumed, MongoDB operator and
  apps scaled up, MongoDB volumes 3 copies, Velero backs up `threatmap` again, `web-threatmap` probe back,
  `FluxResourceSuspended` silence expired. Cowrie **and OpenCanary** started on both VMs, end to end green.

### Next steps (from 22 Nov evening)

**Tonight, before the 02:00 UTC backup (node2):**
- [x] **Cluster back on `master`** (done 22 Nov evening: source on master, `velero-config` re-applied at `82a0cda0`, exclusion `["threatmap"]` back). The Grafana folders test (PR #1003, merged) switched Flux to
  `feature/grafana-folders`, which did not have the Velero threatmap exclusion (`b43bdbe4`). Point the
  GitRepository back to master and check:
  ```bash
  GR_NAME="$(kubectl -n flux-system get gitrepository -o jsonpath='{range .items[?(@.spec.url=="https://github.com/marmila/picluster")]}{.metadata.name}{"
"}{end}' | head -n1)"
  kubectl -n flux-system patch gitrepository "${GR_NAME}" --type merge -p '{"spec":{"ref":{"name":"refs/heads/master","branch":null}}}'
  flux reconcile source git "${GR_NAME}" -n flux-system && flux reconcile kustomization flux-system -n flux-system --with-source
  flux get sources git -n flux-system                                                   # refs/heads/master@sha1:...
  flux reconcile kustomization velero-config -n flux-system
  kubectl -n velero get schedule full -o jsonpath='{.spec.template.excludedNamespaces}{"
"}'   # ["threatmap"]
  flux get kustomizations -A | tail -n +2 | awk '$5!="True"' | cut -c1-160                       # only the 2 suspended threatmap ones
  ```
- [x] **`DiskWornOut` silenced** 22 Nov until 22 Dec 2026 (silence `e33eec49`; swap the disks before it ends or extend it):
  `kubectl -n kube-prom-stack exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- amtool silence add alertname=DiskWornOut 'nodename=~"node4|node5|node6|node-esp-2"' --duration=30d --author=marmila --comment="Known worn disks, replacement planned" --alertmanager.url=http://localhost:9093`

- [x] **`FluxResourceSuspended` silenced** 22 Nov until 20 Feb 2027 (silence `1d710e92`): it fires after 24 h for
  `threatmap-app`, `mongodb-community-operator-app` and HelmRelease `mongodb-community-operator`, suspended on
  purpose. Its text says to resume them: do not, that restarts threatmap.
  `kubectl -n kube-prom-stack exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- amtool silence add alertname=FluxResourceSuspended 'name=~"threatmap-app|mongodb-community-operator-app|mongodb-community-operator"' --duration=90d --author=marmila --comment="threatmap disabled on purpose 2026-11-22: do NOT resume" --alertmanager.url=http://localhost:9093`.
  When it expires: re-enable threatmap, or remove it for good (the two `suspend: true` lines, the Velero
  exclusion and, if unused, the MongoDB operator).

**23 Nov morning (node2):**
- [x] Nightly Velero backup `Completed`; namespace `threatmap` excluded. The 10 `grep` hits are objects in
  other namespaces named `threatmap-*` (Kafka user and secrets, Flux Kustomizations and their events, the
  blackbox probe); no threatmap PVC or volume.
- [x] Keycloak Postgres daily backup `completed` (22 and 23 Nov) (`kubectl -n databases get backups.postgresql.cnpg.io | tail -2`).
- [x] No `DiskWriteLatencyHigh` on healthy disks (node-esp-1, node1–node3) overnight; no `DiskMediaErrors`.
  23 Nov: fired on node5 and node6 (worn, expected). node1 showed up in a 24 h `max_over_time(ALERTS)` but
  never `firing` in the last 24 h, the backup night included: pending only, or the 22 Nov afternoon manual
  bucket walk. Threshold stays.
- [x] Threatmap still off: `kubectl -n threatmap get pods` empty, both MongoDB volumes `detached`.

**23 Nov evening (node2):**
- [x] **Measure the saving** (23 Nov evening): **177 GB/day** (was 269, target ~200), see
  disk-replacement.md 2.4.

### 24 Nov: RustFS 1.0.4 broke the Longhorn backup target
`full-20261124020037` PartiallyFailed: all 12 Longhorn volume snapshots failed with `backup target default is
not available`. The target was unavailable since 23 Nov 06:46 UTC, 3 minutes before the 1.0.4 upgrade
restarted RustFS. Longhorn's `system-backup list` took 127-300 s (Longhorn gives up at ~2 min), on node-esp-1
and node-esp-2 alike, while `rc ls` and signed V1/V2 list requests on the same prefix answered in 0.1-0.3 s.
RustFS sat at 113% CPU; a restart did not help. Runbook: MINIO-001 step 7. Postmortem:
[incident-2026-11-24-rustfs-1.0.4-longhorn-backup-target.md](../postmortems/incident-2026-11-24-rustfs-1.0.4-longhorn-backup-target.md)
(alert on an unavailable backup target, action 1: done 5 Dec, `LonghornBackupTargetUnavailable`, `a109f7d8`;
applied by longhorn-app, loaded by Prometheus, state `inactive`).

- [x] **Rolled back to `1.0.0-beta.7`** (16:29 UTC, `deploy_rustfs.yml -e rustfs_server_version=1.0.0-beta.7`):
  `system-backup list` 0 s, target `AVAILABLE=true` at 16:34, RustFS CPU 6.5%.
- [x] **Pinned in git:** `rustfs_server_version: 1.0.0-beta.7`, Renovate skips 1.0.0-1.0.4.
- [x] **Manual backup** `full-manual-bzwdh` Completed, 0 errors; all 12 Longhorn backups Completed
  2026-11-24 17:19-17:21 UTC.
- [x] **25 Nov morning:** `full-20261125*` Completed with 0 errors; RustFS timeouts on beta.7: **0** (were 260
  and ~1,000 on beta.7 the nights of 22 and 23 Nov); no `reset`/`I/O error` on
  any Pi. One clean night: keep watching before closing postmortem action 11.
- [ ] Harmless on beta.7: `Scanner stopped because the persisted usage floor could not be loaded`
  (`buckets/.usage.v2.json` written by 1.0.4). Only RustFS's own usage statistics; look at it later.
- [x] Before any newer RustFS: run the MINIO-001 step 7 check by day, right after `make deploy-rustfs`. Moved
  into the "RustFS test" item below (after the disk swaps).

### Next steps (from 23 Nov evening)

Done on 23 Nov: TRIM on all Pis (above), write saving measured (177 GB/day), purchase decided
([disk-replacement.md 2.3](disk-replacement.md#23-shopping-list)): 2 drives first, sizes as in 2.1.1.

**24 Nov morning (node2, node1):**
- [x] Velero `full-20261124020037` **PartiallyFailed** (30 errors): RustFS timeouts were 0 on 1.0.4, but
  Longhorn's backup target was unavailable since the upgrade, see "24 Nov: RustFS 1.0.4 broke the Longhorn
  backup target" below.
- [x] (Superseded: the worn disks are replaced; SMART 28 Nov shows no media errors on any disk, and the Monday
  check in disk-swap-plan 6 covers resets.) No `DiskMediaErrors`, no `DiskSmartFailing` overnight; no `reset`/`I/O error` on any Pi after the trims
  (pimaster): `./ansible-runner/ansible-runner.sh ansible raspberrypi -b -m shell -a 'dmesg -T | grep -iE "reset|i/o error" | tail -3'`.

**24 Nov evening (node2):**
- [x] Write latency after TRIM: 0.2-1.1 ms on every disk (node6 was 43 ms on 22 Nov, node1 1.1 ms).

**Drives bought 24 Nov** (Amazon, €763.53): 3× Crucial BX500 1 TB `CT1000BX500SSD1` (€159.99 each; node6,
node5, node4) and 1× Samsung 870 EVO 1 TB `MZ-77E1T0B/EU` (€283.56; node-esp-2). The KC600 and the used
enterprise drives were out: 2 weeks' delivery or too expensive. The 870 EVO (TLC, 600 TBW) is fine on the mini PC
(write amplification ~2). No OS image of the running nodes: they are rebuilt (cloud-init/PXE + Ansible), and
the old disk, kept for a week, is the fallback (disk-replacement.md 4).
- [x] **New drives checked** 25 Nov (CrystalDiskInfo, spare adapter): all 4 at 0 h, 0 written, 0 errors, health
  100%; serials and node assignment in the progress table (disk-replacement.md 10).
- [x] **New drives prepared** 26 Nov (laptop, spare USB-SATA adapter, [disk-swap-plan.md](disk-swap-plan.md) 0.1):
  the three BX500s imaged and configured (node6 `10.0.0.16`, node4 `10.0.0.14`, node5 `10.0.0.15`) and labelled.
  The SSH keys in the templates were stale (`runner@d28e295fc7c4`, on no node any more: no access after the first
  boot, password login is locked). Fixed to the live keys in 01dab973: `marmila@pimaster` + `marmila@node1` (Pi),
  `marmila@pimaster` + `marmila@node-esp-1` (PXE, checked on node-esp-1 and node-esp-2); config rewritten on all
  three drives. The 870 EVO is installed over PXE in the mini PC (task list 4.4).

**Every morning before a swap (node2, node1):** the nightly backup is Completed with 0 errors and the Longhorn
target is available; RustFS timeouts per hour of the night (the "24 Nov backup" command with that day's date):
```bash
kubectl -n velero get backups.velero.io -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERR:.status.errors,WARN:.status.warnings | tail -3
kubectl -n longhorn-system get backuptargets.longhorn.io default -o custom-columns=AVAILABLE:.status.available,LASTSYNC:.status.lastSyncedAt
```
No swap without a Completed backup.

**Swaps** (one Longhorn eviction at a time: the next starts when the previous node is back and every volume `healthy`; node5 may follow node-esp-2 the same day, task list 5; [disk-replacement.md 3.1](disk-replacement.md#31-every-swap-at-a-glance)).
Every command, in order: [disk-swap-plan.md](disk-swap-plan.md).
- [x] **Before the first swap:** `git pull` on pimaster, pre-flight, Elasticsearch/Prometheus copies only on the
  mini PCs (task list 0.2-0.4).
- [x] **node6** (task list 2): eviction, swap in the prepared drive, `fio` (must pass: it validates the BX500 on
  the adapter), full OS upgrade, join, checks, freqtrade `Running`. Done 27 Nov: `fio` 14.3k IOPS 4k random write
  (1.1 ms average), 297 MB/s sequential, `uas` 5000M, no resets; SMART `PASSED`; `unmap`, `DISC-MAX 2G`; playbooks
  `failed=0`; ES/Prometheus `replicas=2 healthy` on the mini PCs, 0 degraded. node6 holds 0 Longhorn replicas
  after the join (Longhorn does not move copies back by itself); it fills when node5 is evicted.
  Fresh images need `sudo apt-get update` before `apt-get install fio` (stale package list, 404s).
- [x] **node4** (task list 3, master, no Longhorn data): etcd snapshot, join with
  `-e '{"k3s_primary_control_node": false}'`, check no `cluster-init`. Done 28 Nov: `fio` 13.7k IOPS (1.17 ms),
  297 MB/s (firmware M6CR072 performs like node6's M6CR061); SMART `PASSED`; `unmap`, `DISC-MAX 2G`, 866.6 GiB
  trimmed; joined with `server: https://10.0.0.10:6443`, three masters `Ready`, `[+]etcd ok`, kube-vip and
  coredns `Running` on node4, freqtrade `Running`. Two lessons: the first boot ran without the network cable and
  SSH stayed refused (drive re-imaged, then fine); `-e k3s_primary_control_node=false` is a string, so the first
  `k3s_install` stopped after writing `cluster-init: true` (k3s not installed yet; config removed, rerun with
  the JSON form).
- [x] **node5** (task list 5; Keycloak check mandatory). Done 28 Nov, **before** node-esp-2 (all Pis first):
  eviction of 46 GB in about 1 h (0 replicas, 0 degraded at 11:11), Keycloak primary switched to
  `postgres-keycloak-1` (node-esp-1) before the drain, Longhorn removed its node by itself; SMART `PASSED`,
  `unmap`, 866.6 GiB trimmed, playbooks `failed=0`, ES/Prometheus `replicas=2 healthy`, 0 degraded. After the
  join the descheduler moved `istiod`, envoy-gateway and both gateways to the empty node5 while Cilium was still
  starting: `lan-gateway` 0/2 for a few minutes, recovered by itself. Fix in the plan: cordon a new node until its
  DaemonSets run.
- [x] **node-esp-2** (task list 4, done 28 Nov, last of the 4): Elasticsearch/Prometheus to 1 copy, eviction,
  PXE reinstall, full OS upgrade, join with cordon, Elasticsearch/Prometheus back to 2 copies on the mini PCs,
  0 degraded, `DiskWornOut` silence expired. Lessons: the PXE autoinstall crashed on the blank disk
  (`KeyError: '/dev/sda1'`: the partition `path:` lines in host_vars only match partitions that already exist;
  removed in `fab01e21`, node-esp-1 has the same layout). With node-esp-2 drained, node-esp-1 (94% CPU requests) had
  no room for Elasticsearch (Pending until node-esp-2 was back, Fluentd crash-looped meanwhile) and Prometheus went
  to node6 (pod deleted after the join to put it back on amd64). The old MX500 shows "good" in CrystalDiskInfo only
  because Lifetime Remaining wrapped to 247 (raw: 109% used, 1,754 uncorrectable).
- [x] **First Monday after each Pi swap:** `fstrim.timer` ran with no `reset`/`I/O error` (task list 6).
  Done 30 Nov: every Pi trimmed overnight (node1 94.7 GiB, node3 17.2, node2 7.4, node4 3.8, node6 1.7, node5
  1.1 GiB), no reset, no I/O error.
- [x] **Final replica check** (task list 6), done 30 Nov, all as planned. **Phase 1 closed 30 Nov.** Elasticsearch/Prometheus 2 on the mini PCs, Keycloak/Loki write 1,
  the rest 3, every Longhorn node schedulable. These are the same counts as before the swaps; nothing goes up with
  the new disks (reasons in disk-replacement section 9). Keycloak/Loki write at 3 = recreated PVC, reapply
  disk-replacement 2.4.
- [x] **2 weeks after each swap:** write amplification of the new drive over 7 days, expected ≤ 3 with TRIM
  (Crucial attributes; other brands differ, node2):
  `1 + increase(smartmon_attr_raw_value{id="248"}[7d]) / ignoring (id, name) increase(smartmon_attr_raw_value{id="247"}[7d])`
  (without `ignoring` the result is empty: the series differ in `id`/`name`). Full command: disk-swap-plan.md 6.
  Done 12 Dec: node4 1.4, node5 1.6, node6 1.5-1.6, the other disks 1.4-2.4.
- [ ] **Before adding write-heavy apps:** make postmortem action 2 permanent (Longhorn disk tag `fast` on the
  mini PCs for Elasticsearch/Prometheus), the condition for the sizing in disk-replacement.md 2.1.3.
- [x] After the **last** of the 4 swaps (not before), expire the `DiskWornOut` silence (disk-replacement.md §9). Done 28 Nov.

**RustFS log rotation (26 Nov):** `/var/log/rustfs/rustfs.log` was 214 MB, never rotated, on node1's nearly full
root disk. Logrotate rule added (`basic_setup/tasks/rustfs_logrotate.yml`: daily or 100 MB, 14 kept, compressed,
`copytruncate`).
- [x] **Apply** (pimaster, any time, node1 only, no restart). Done 26 Nov:
  `cd ~/picluster && git pull --ff-only && ./ansible-runner/ansible-runner.sh ansible-playbook update_node_config.yml --limit node1`
- [x] **Check** (node1, 26 Nov: `rustfs.log` 0, `rustfs.log.1` 205M): `cat /etc/logrotate.d/rustfs && sudo logrotate -f /etc/logrotate.d/rustfs && sudo ls -lh /var/log/rustfs/`
  (expect `rustfs.log` near 0 and `rustfs.log.1`; the next day `rustfs.log.2.gz`). The 1.0.4 logs are kept in
  `~/rustfs-logs-1.0.4-2026-11-26.tgz` on node1.

**After the disk swaps (all 4 done 28 Nov), by day (pimaster).** Flux never deploys these two: only the make targets change node1 and the nodes.
- [x] **RustFS 1.0.7 deployed and tested, Sun 29 Nov afternoon; PR #1007 merged (3dfc2c29), git and node1 agree.**
  Release notes 1.0.0-1.0.7 read first: no data or `.rustfs.sys` format change after 1.0.4, which had already run
  on this data with a clean return to beta.7 on 24 Nov; that, plus the step 0 tarball, is why the gates below were
  waived (phase 1 not closed yet, 1 nightly on the new disks, action 1 not live). Results: `.rustfs.sys` tarball
  in `~/rustfs-sys-2026-11-29.tgz` on node1; deploy 15:13 UTC, `NRestarts=0`; step 7 `secs=0` (beta.7 baseline the
  same day: 1 s); backup target `AVAILABLE=true`; manual backup `full-manual-56gcb` Completed 15:16-15:25
  (3,919 items, 14/14 Longhorn volume backups incl. 50 GB, 0 errors; last nightly on beta.7 took 9 min 24 s);
  CPU about 80% over the first 12 min (startup + backup). The journal showed 0 errors, but RustFS logs to
  `/var/log/rustfs/`, not the journal: that check is in the follow-up below.
- [ ] **RustFS 1.0.7 follow-up:** idle CPU on node1 (`ps -o etime=,time= -p $(pgrep -x rustfs)` twice, 10 min
  apart: CPU time must grow < 3 min; 15:26 reading 9:37) and a restic backup against 1.0.7
  (`ansible node2 -b -m shell -a 'systemctl start restic-backup; systemctl status restic-backup --no-pager | tail -6'`).
  Real log check (node1): `sudo sh -c "grep -h 2026-11-29T1[5-9] /var/log/rustfs/rustfs.log*" | grep -ciE "timeout|error"` (low, no `Io error: timeout` bursts).
  **Mon 30 Nov morning (node2):** `full-20261130*` Completed with 0 errors and the backup target `AVAILABLE=true`.
  Red: roll back with `deploy_rustfs.yml -e rustfs_server_version=1.0.0-beta.7` and revert 3dfc2c29.
  15:30-15:40 UTC (10 min, idle): 58% of one core, read 35 MB, write 22 MB, load 0.63, steady (57% before); beta.7
  was 6.5%. Kept: likely the scanner's first pass over cached metadata. Roll back only if it climbs to 100%+
  or the 30 Nov nightly fails.
  Done 29 Nov: restic on 1.0.7 OK (node2 snapshot `4ff0c78b`, 17:48 UTC). Log check 15-19 UTC, by message:
  `failed to check XL2 v1 format: xl file header not exists` 756 (a beta.7 bug: 144/h all day, 3,464 on 28 Nov,
  last at 15:10:44, **0 on 1.0.7**); `TLS handshake failed` 50 (also on beta.7 that morning: client noise);
  `GetBucketLocation` AccessDenied from restic (33 on 28 Nov: old, harmless, restic falls back to the default
  region); 22 + 22 scanner usage-floor errors. CPU 15:30-17:49 about 50% (69 min in 139 min), steady.
  Scanner looping on the usage floor (status `backoff` / `usage_floor_load_failed`, `retry_count 23`, no
  completed cycle since 15:13). **Reset at 17:59:48 UTC** (runbook
  [MINIO-001 step 8](../runbooks/components/s3-storage.md), backup `~/rustfs-usage-2026-11-29.tgz` on node1):
  `http=200`, `bootstrap-pending`; after it `cycle_recovery` `healthy`, `retry_count 0`, and **no usage-floor
  error since** (the last pair is 17:55:43; the count of 46 read at 18:35 included that pair, it was not new).
  The first pass after the reset stopped at its 30-min limit (18:29:49, `runtime_budget`); no pass ever
  completed. It then found 78 `corrupt object metadata` objects in `k3s-loki/fake/` (repair fails: single
  disk): chunks from 2026-09-26 12:42-14:47 UTC, written during the UPS power cut, never in Loki's index
  (postmortem 2026-11-15 action 4, the 99 orphans left there).
  **Mon 30 Nov:**
  - [x] Nightly `full-20261130020032` Completed 02:00:32-02:06:13 (5 min 41 s; last beta.7 nightly 9 min 24 s),
    0 errors, backup target `AVAILABLE=true`; RustFS log 00-06 UTC: 0 `Io error: timeout` (beta.7: ~260 a
    night), 0 usage-floor errors; `/` 46%.
  - [x] **B: the 78 corrupt Loki objects moved** to `/storage/rustfs-quarantine-2026-09-26/` (06:42:08 UTC,
    78 `xl.meta`, 652K; list in `~/loki-corrupt-2026-09-26.txt` on node1; undo in MINIO-001 step 8). Loki: all
    pods Running, 0 errors. The first try did nothing: the loop tested the paths as marmila, and
    `/storage/rustfs` is root-only. Every check there must run as root.
    Removed 5 Dec: the quarantine folder, `~/loki-corrupt-2026-09-26.txt` and the 29 Nov tarballs
    (`~/rustfs-sys-2026-11-29.tgz`, `~/rustfs-usage-2026-11-29.tgz`); node1 `/` 46%. MINIO-001 step 8's undo no
    longer applies to these 78 objects.
  - [x] **A: `RUSTFS_SCANNER_SPEED=slow`** (`ecd77db1`, deployed 06:40:53): no real change, 53% over the next
    hour. Per-second CPU showed a strict rhythm: ~16 s at 102% (one core), ~17 s at ~10%.
  - [x] **C: scanner off, `RUSTFS_SCANNER_ENABLED=false`** (`52bdc1aa`, deployed 17:57:01; status `enabled =
    False`, `disabled by RUSTFS_SCANNER_ENABLED`). It stays off: on 1.0.7 it ran nonstop at ~60% CPU and
    `slow` changed nothing. Trade-off: it is the only check that finds damaged objects (it found the 78 Loki
    chunks), though a single disk cannot repair them. **But the CPU did not
    drop:** the 102% bursts go on (2:15 of CPU in the first 3:49, 59%). So the scanner was not the cause.
    Longhorn after the restart: `system-backup list` `secs=0`, target `AVAILABLE=true`.
  - [x] **The ~15-30 s one-core bursts: accepted 2 Dec, not chased further.** Diagnosis 1-2 Dec: no client
    drives them (no request before a burst, `ss` + `strace` timeline), debug logs show nothing, the binary is
    stripped. It is a silent background sweep, bucket by bucket (`k3s-barman` → `k3s-loki` → `k3s-longhorn`),
    starting over after each restart. Cost ~55-67% of one core (~15% of node1); backups faster than beta.7, 0
    timeouts. If it ever matters: RustFS 1.0.7 docs (`docs/operations/scanner-runtime-controls.md`,
    "Single-node, single-drive startup") say scanner-off alone keeps the heal manager and MRF running;
    "maintenance off" needs `RUSTFS_HEAL_ENABLED=false` too (one more line in `rustfs_server_env_extra`,
    untested).
  - [ ] Next RustFS version: recheck node1's idle CPU after the MINIO-001 step 7 test.
  - [x] Tue 1 - Thu 3 Dec: three clean nightlies close the 1.0.7 test. Done 3 Dec: `full-20261201020034`,
    `full-20261202020035`, `full-20261203020011` all Completed, 0 errors, 0 warnings; Longhorn target `true`, CNPG
    archiving `True`. node1 checked clean after the CPU analysis: conf and running process match git (only
    `RUSTFS_SCANNER_ENABLED=false` extra, log level `error`), no drop-ins, no debug tools or new packages.
- [x] **Monthly SMART report** (CronJob `sre-triage/smart-report`, 1st of the month 08:00, alerting.md "Monthly
  SMART report"; replaces the manual monthly smartctl run). Test job done 29 Nov (message on the phone).
  Left: the first scheduled message on Tue 1 Dec 08:00 (and `SmartReportMissing` stays quiet). Done 1 Dec: the
  scheduled message arrived on the phone.
- [x] ~~**RustFS test (PR #1007, now 1.0.7; use the version in its title).**~~ Done 29 Nov (above). Original plan: node1 runs `1.0.0-beta.7`, git agrees (`rustfs_server_version` in
  `ansible/vars/picluster.yml`). Pinned because 1.0.4 broke the Longhorn backup target on 24 Nov
  (`system-backup list` 127-300 s, every Longhorn backup failed; postmortem
  [incident-2026-11-24-rustfs-1.0.4-longhorn-backup-target.md](../postmortems/incident-2026-11-24-rustfs-1.0.4-longhorn-backup-target.md)).
  Renovate skips 1.0.0-1.0.4; RustFS is out of the weekly bundle, each version gets its own PR, never automerged.
  1.0.5-1.0.7 are untested here. Their notes carry many scanner and directory-walk fixes (1.0.4 sat at 113% CPU
  with a failing scanner, a suspect in the postmortem), but none names the Longhorn `system-backup list` slowness,
  so only the test tells. Start in the morning, after a Completed nightly backup, so a rollback is done long
  before 02:00 UTC.
  0. On node1, save the RustFS system data first (rollback safety, as on 23 Nov):
     `sudo tar czf ~/rustfs-sys-$(date +%F).tgz -C /storage/rustfs .rustfs.sys`
  1. `cd ~/picluster && git pull --ff-only && ./ansible-runner/ansible-runner.sh ansible-playbook deploy_rustfs.yml -e rustfs_server_version=1.0.7`
  2. MINIO-001 step 7 in `runbooks/components/s3-storage.md` (Longhorn `system-backup list`): must answer in
     seconds (beta.7 0 s, 1.0.4 127-300 s). Then postmortem action 3: backup target `AVAILABLE=true` and a manual
     Velero backup Completed with 0 errors.
  3. Passes: merge #1007, then check the next nightly backup. Fails: roll back the same day with
     `-e rustfs_server_version=1.0.0-beta.7`, check the target is available again, leave the PR open.
  Better first: postmortem action 1 (alert when the backup target is unavailable >30 min); on 23 Nov nothing
  alerted for 19 hours.
  **Gates (28 Nov):** not before phase 1 is closed (disk-swap-plan 6, Monday 30 Nov), 3 Completed nightly backups
  on the new disks, and action 1 live; a weekday, by day, 2 free hours. Before step 0, read the release notes of
  every version between beta.7 and the target: a data or `.rustfs.sys` format migration means beta.7 may not come
  back (then the step 0 tarball is the only way back, and a test on a second RustFS instance on another port
  comes first); also config/env changes and an arm64 musl build.
- [x] **restic 0.20.0 on the nodes.** Done 29 Nov: `make configure-os-backup`, every node prints `restic 0.20.0`,
  test backup on node2 OK (against beta.7). Git has `restic_version: 0.20.0` (`ansible/vars/picluster.yml`, Renovate
  bump); the nodes keep the old version until it is applied:
  ```bash
  cd ~/picluster && git pull --ff-only && make configure-os-backup
  ./ansible-runner/ansible-runner.sh ansible picluster -m shell -a 'restic version'
  ```
  OK when every node prints `restic 0.20.0`.

**This week, other:**
- [x] CoreDNS (done 2 Dec: all pods on node2, node3, node4 at 0 restarts, nothing to chase): one pod restarted around the 22 Nov DNS timeout (Flux `Could not resolve host`). Check its last
  termination reason: `kubectl -n kube-system get pods -l app.kubernetes.io/name=coredns -o jsonpath='{range .items[*]}{.metadata.name} {.spec.nodeName} {.status.containerStatuses[0].restartCount} {.status.containerStatuses[0].lastState.terminated.reason} {.status.containerStatuses[0].lastState.terminated.finishedAt}{"
"}{end}'`.
- [x] (Closed 28 Nov: Elasticsearch and Prometheus have 2 copies on the mini PCs only after the swaps; Kafka stays
  at 3 by decision.) Postmortem action 7 leftovers: Kafka ×3 and Prometheus volumes, which still have a replica on node5/node6.
  Prometheus: checked 25 Nov, no copy on a Pi (2 replicas, node-esp-1 and node-esp-2, healthy; Elasticsearch
  the same), so [disk-swap-plan.md](disk-swap-plan.md) 0.4 has nothing to remove.
  Advice 23 Nov: leave Kafka at 3 replicas (app topics have 1 copy in Kafka, Longhorn is their only redundancy;
  going to 2 saves only ~11 GB/day).

**Deadlines:**
- [x] **22 Dec 2026:** `DiskWornOut` silence `e33eec49` ends: the 4 worn disks swapped, or extend it
  (disk-replacement.md §9). Done early: all 4 swapped, silence expired 28 Nov.
- [x] **20 Feb 2027:** `FluxResourceSuspended` silence `1d710e92` ends: re-enable threatmap or remove it.
  Done early: threatmap re-enabled 28 Nov (`16cd2c62`), silence expired.

### 2 Dec: upstream digest #1020 (Flux tuning, Tempo metrics)
Cherry-picked from ricsanfre/pi-cluster on `feature/upstream-flux-tuning-tempo-metrics`:
- **Flux controllers** (`df1b5e79`, `fea2f216`): kustomize-controller ran `--concurrent=20` with the default
  15s/10s leader election, the setup that made upstream's controllers restart with "leader election lost" on a
  CRD-heavy chart update. Now kustomize 4, helm 6, source 10, `--requeue-dependency=5s`, leader election 60s/40s/5s.
- **Tempo ServiceMonitors** (`49925149`): `metaMonitoring.serviceMonitor.enabled` in the prod overlay. Upstream's
  `local-blocks` override in the same hunk was left out (not used here).
- Not taken: Tempo mixin component and workflow (`14260420`..`d2d64b69`, later on its own branch), mixin regen
  `5739f737` (one "No data" panel), runbooks/ADR/backlog docs, the Python 3.15 revert (never taken here).
  Bookmark moved to `e56ddcce`.

Merged as PR #1021 (`e857d2c7`) on 2 Dec without a branch test; issue #1020 closed. Checks on node2 after the merge
(all passed 2026-12-02 19:15 CET):
- [x] Controllers carry the new args and do not restart:
  `kubectl -n flux-system get deploy kustomize-controller helm-controller source-controller -o jsonpath='{range .items[*]}{.metadata.name}: {.spec.template.spec.containers[0].args}{"\n"}{end}'`
  and `kubectl -n flux-system get pods` (RESTARTS stays put). Result: one `--concurrent` each (4/6/10),
  leader election 60s/40s/5s, pods recreated once with 0 restarts, no "leader election lost".
- [x] All Kustomizations Ready: `flux get kustomizations -A --status-selector ready=false` is empty.
  The post-merge cascade settled within a few minutes.
- [x] Tempo scraped: `kubectl -n tempo get servicemonitors` lists 7 (one per component), HelmRelease `tempo`
  upgraded to v3 and Ready. Optional: `count by (job) (up{namespace="tempo"})` in Grafana Explore.

### 2 Dec: Tempo dashboards and alerts (rest of #1020, PR #1022)
Cherry-picked `14260420`, `ae3bd580`, `a7d30948`, `d2d64b69` on `feature/upstream-tempo-dashboards-alerts`:
monitoring component (ServiceMonitors moved there), 5 dashboards in the Observability folder, 27 alerts + 6
recording rules, generated from the pinned Tempo release with a CI drift check. Local change: alerts get a
`description` (copy of `message`) so ntfy shows the text. Details: [alerting.md](alerting.md#tempo-alerts-and-dashboards).

Checks on node2 during the branch test (all passed 2026-12-02 ~21:20 CET; merged as PR #1022, `e7688de3`):
- [x] Flux on the branch and everything Ready: `flux get sources git -n flux-system` shows the branch,
  `flux get ks -A | grep -vc True` is 1, `flux get helmreleases -n tempo` Ready.
- [x] Still 7 ServiceMonitors (now from the component): `kubectl -n tempo get servicemonitors`.
- [x] Rules and dashboards created: `kubectl -n tempo get prometheusrules` (tempo-alerts, tempo-rules),
  `kubectl -n tempo get grafanadashboards` (5, all synced).
- [x] Grafana → Observability folder shows the 5 Tempo dashboards with data (Tempo / Resources: ingester memory).
- [x] No Tempo alert firing: `kubectl -n kube-prom-stack exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- amtool alert query --alertmanager.url=http://localhost:9093 | grep -i tempo` is empty.
  Found during the test: tempo-app failed with `envsubst ... strict mode: "1"` (dashboard JSON holds `${1}`);
  fixed with `kustomize.toolkit.fluxcd.io/substitute: disabled` on the dashboards ConfigMap (`89e6c83e`).
  csi-external-snapshotter-app failed twice to fetch its GitHub bases (clone ~17 s vs kustomize's 27 s
  git limit) and blocked 36 Kustomizations until retried; not related to this PR. Fixed 2026-12-03: vendored
  at v8.7.1 (#1025), see update-automation.md "Vendored manifests".
- [ ] After merge, a week of quiet: any Tempo alert on the phone that is noise → silence, then decide
  (alerting.md "Tempo alerts and dashboards").

---

## 2. node1 / RustFS follow-ups (read-only, node1)

- [x] **2a. Live Loki objects with extra copies** (postmortem action 5). 2026-11-19: 4 objects, negligible.
  Fast check (one `find`, seconds; a loop with one `find` per object takes far too long):
  ```bash
  sudo sh -c 'cd /storage/rustfs/k3s-loki && find fake -mindepth 3 -maxdepth 3 -type d -printf "%h\n"' | sort | uniq -c | awk '$1>1' | wc -l
  ```
- [x] **2b. Orphaned objects in other buckets.** 2026-11-19: longhorn, tempo, barman 0. **velero 95**: the
  `full-*.tar.gz` of every expired daily backup since 10 Aug (TTL 72h), 3.2 GB; same RustFS bug as Loki.
  94 removed on disk (list in `~/velero-orphans.txt` on node1, `xl.meta` re-checked before each `rm`);
  the 15 Nov `full-manual-qzwqh` archive left in place. node1 `/` 39% → 37%.
  Check per bucket (objects with data but no `xl.meta`); expect about one new Velero orphan per day
  until RustFS is fixed, so repeat now and then:
  ```bash
  b=k3s-velero; f=$(mktemp)
  sudo find /storage/rustfs/$b -type f -name xl.meta -printf '%h\n' | sort -u > $f.m
  sudo find /storage/rustfs/$b -type f -name 'part.1' -printf '%h\n' | sed 's|/[^/]*$||' | sort -u > $f.d
  comm -13 $f.m $f.d | wc -l; rm -f $f $f.m $f.d
  ```
- [x] **2c. node1 `/var/log` (2.7 GB):** 2 GB was `/var/log/fluentbit.log` (about 54k lines/day, no rotation),
  truncated 2026-11-19. The errors in it (syslog parse errors, mis-indented `Self_Hostname`) are fixed by
  cherry-pick Batch A (`e513a832`, `6ae134a1`, `4d30396a`), applied 2026-11-20.
- [x] **2e. node1 logs never reach Fluentd** (found 2026-11-19; **fixed 2026-11-20** with the cherry-picks, PR #992:
  `7195fbf4` = upstream `89e0ced1`. Verified: `dig @10.0.0.11` → 10.0.0.66, no new `getaddrinfo` errors.): `getaddrinfo(fluentd.homelab.marmilan.com):
  Domain name not found`. Inside the network the zone is served by bind9 on node1 (`host_vars/node1.yml`,
  via gateway 10.0.0.1), which has no `fluentd` record (`dig @10.0.0.11` empty; the public IONOS record
  `@1.1.1.1` = 10.0.0.66 is not used inside). external-dns (rfc2136 → node1 bind) should create it, but the
  Fluentd Service uses `external-dns.alpha.kubernetes.io/hostname`, which external-dns v0.22 ignores.
  Fix: upstream `89e0ced1`, so it is **required, not optional**: apply it with cherry-pick Batch A.
  Verify after: `dig +short fluentd.homelab.marmilan.com @10.0.0.11` → 10.0.0.66, and the error stops in
  `/var/log/fluentbit.log`.
- [x] **2d. Per-bucket size metric and growth alert** (postmortem action 7): live 2026-11-19 (`9faef903`). Hourly `rustfs-bucket-metrics` timer on node1 (first run 192 s), rules `rustfs-bucket-rules.yaml`, CLUSTER-012 step 7. Prometheus has all 6 buckets; no RustFS alert. First values: longhorn 70 GB, loki 1.5 GB, velero 0.36 GB (1 orphan, 51 MB: the 15 Nov manual backup).

---

## 3. Longhorn replica balance and node5

node5 has 13 replicas and 67% of `/storage`; node6 has 9 and 16%; node-esp-1 has 7, node-esp-2 has 13.
Replica auto-balance is off and scheduling stops at 90% (`storageMinimalAvailablePercentage: 10`), so not urgent.

- [x] **Which volumes are on node5** (node2): skipped, not needed after the I/O check.
  ```bash
  kubectl -n longhorn-system get replicas.longhorn.io -o custom-columns=NODE:.spec.nodeID,VOL:.spec.volumeName --no-headers | grep '^node5' | awk '{print $2}' | while read v; do kubectl -n longhorn-system get volumes.longhorn.io "$v" -o jsonpath='{.status.kubernetesStatus.pvcName}{" "}{.spec.size}{"\n"}'; done | awk '{printf "%-45s %.0f GiB\n",$1,$2/1073741824}' | sort -k2 -n
  ```
- [x] **node5 I/O** (node5): `iostat -x 5 3`. 2026-11-19: sda 2–19 % util, write wait under 1 ms; sdb, sdc idle; iowait 0.3–2.5 %.
- [x] Decide whether to move a few big replicas by hand: **no**, watch only (I/O fine, `/storage` 67 % < 90 % scheduling stop).

---

## 4. Quick items
- [x] Unsubscribe the old triage ntfy topic in the phone app (the one replaced on 15 Nov). Done 2026-11-19.
- [x] **Certificates:** `kubectl get certificate -A`. `pi-cluster-tls` renews around 7 Dec. 2026-11-19: all 6 Ready.
- [ ] **Let's Encrypt automation** before February 2027.

---

## 5. Backlog
- [ ] **Pi root disks:** images live on root there (node6 48%, node5 44%). Watch only; the 80% alert and
  the 85% os-upgrade pre-flight cover it.
- [ ] **Triage agent:** `curl -4` if the reconnects come back; smaller image; token renewal reminder
  ([sre-triage-agent.md](sre-triage-agent.md) 9.2, also update `sre-triage.ini`); optionally rename the alerts topic.
- [ ] **fluent-bit:** raise the CPU limit.
- [ ] **Fixed ntfy action buttons** for known alerts.
- [ ] **RustFS upstream issue** (optional, github.com/rustfs/rustfs): first the 1.0.4 regression (postmortem
  2026-11-24 action 5, `longhorn system-backup list` 127-300 s vs 0 s on beta.7), the only way back to a current
  RustFS; then, if still present in 1.0.x, the leftover data copies (postmortem 2026-11-15 action 10).
- [ ] **Hardware:** node1/node6 power cables; keep an eye on node3.
- [ ] **Small items:** vendor the SUC files; check the Kafka 4.3.0/4.3.1 pin;
  `RaspberryPiUnderVoltage` alert only after 2 dips.
- [ ] **RustFS bumps are not applied by Flux:** after Renovate changes `rustfs_server_version` (or
  `rustfs_cli_version`), run `make deploy-rustfs` on pimaster and check `rustfs --version` on node1.
  Missed once: 1.0.4 merged 1 Nov, node1 still on 1.0.0-beta.7 on 22 Nov. Since 24 Nov git pins beta.7
  (1.0.4 broke Longhorn's backup target); after any bump, also run MINIO-001 step 7. Since 24 Nov a RustFS bump
  is its own PR, outside the weekly bundle and never automerged: merge it only after the test passed.
  **Vault is the same:** Renovate automerges `vault_version` on Tuesdays (2.2.2 on 24 Nov), but node1 changes
  only with `make deploy-vault` (pimaster, by day; check `vault status` unsealed and the ClusterSecretStore Ready).
  2.2.2 deployed 25 Nov: `Sealed false`, `vault-backend` Valid/Ready, every ExternalSecret `SecretSynced`,
  Kubernetes auth config intact.
- [ ] **Open Renovate PRs (24 Nov):** merged: Cilium #991, Elasticsearch 8.19.26 #842, Vault 2.2.2 #1004
  (automerge). Open: system-upgrade-controller 0.21.1 #1005 (patch), Prometheus Operator group #1001
  (kube-prometheus-stack 93 + CRDs 33, major: read the upgrade notes), Istio #988, community.general 14 #955,
  Vault Docker v2 #963, Python #974, Node 26 #987. Awaiting schedule (Dashboard #238): weekly bundle, Flux 2.10.1
  and flux-operator (manual), helm CLI, tooling. Do not delete their branches: closing the PR is the way to drop
  one.
- [x] **Before any node-esp reinstall:** `make pxe-setup`. Done for node-esp-2 on 28 Nov; the rule stays in
  disk-swap-plan 4.4 (node-esp-1's layout fixed for blank disks too, `fd3c62b3`).
- [ ] **Runbook coverage review:** check that every alert has a runbook and every runbook covers its real scenarios. Start from the alert rules (`ALERTS` names, `runbook` annotations) against `runbooks/README.md` and `.opencode/skills/cluster-triage/references/runbook-map.md`; list alerts without a runbook, runbooks without a matching alert, and incidents in `postmortems/` whose scenario no runbook describes.
