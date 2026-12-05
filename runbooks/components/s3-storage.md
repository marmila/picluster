# S3 Storage (RustFS) Runbooks

> Runbook IDs retain the historical `MINIO-*` prefix for continuity.
> The object store actually deployed in this cluster is RustFS (S3-compatible).

## MINIO-001 MinIO Service Degradation Triage

<a id="runbook-minio-001"></a>
Runbook ID: `MINIO-001`
Owner: Platform Storage
Severity: `SEV-1` or `SEV-2`

Objective: Restore RustFS availability and S3 operations.

Background: RustFS runs outside the cluster, as the systemd service `rustfs` on node1 (data in
`/storage/rustfs` on the root disk, API `https://object-store.homelab.marmilan.com:9091`). It is installed by
`make deploy-rustfs` (role `ricsanfre.rustfs`, version `rustfs_server_version` in `ansible/vars/picluster.yml`).
Its logs go to `/var/log/rustfs/` at level `error` (`/etc/rustfs/rustfs.conf`), **not** to the journal.

Procedure (on node1):

1. Service, version and disk:

```bash
systemctl status rustfs --no-pager | head -5
systemctl show rustfs -p ActiveEnterTimestamp,NRestarts
/usr/local/bin/rustfs --version | head -1   # must match rustfs_server_version in git
df -h /
```

2. Logs around the time of the client error:

```bash
sudo ls -la /var/log/rustfs/
sudo sh -c 'cat /var/log/rustfs/*' | grep "<YYYY-MM-DDTHH:MM>" | head -20
```

3. Client view: `rc ls picluster/` lists the buckets (`k3s-barman`, `k3s-loki`, `k3s-longhorn`, `k3s-tempo`,
   `k3s-velero`, `restic`).
4. TLS: an expired certificate fails every client, see `NET-009`.
5. A client reports `NoSuchBucket` but step 3 lists the bucket: RustFS timed out on node1's disk and answered a wrong
   error (seen 2026-11-21/22 during the nightly backup, `Io error: timeout` in the logs; node1 still on
   `1.0.0-beta.7` while git said `1.0.4`).
   Do not recreate the bucket. Bring RustFS to the git version (`make deploy-rustfs` on pimaster, by day)
   and retry the client (Longhorn/Velero: `BACKUP-004` step 3a).
6. Only if the bucket is really missing: recreate it with `terraform/minio` (needs an explicit `tofu apply`).
7. Longhorn backup target `available=false` with `timeout executing ... longhorn system-backup list`, while
   `rc ls` and plain S3 requests answer in under a second: a RustFS version problem. Seen 2026-11-24 on
   `1.0.4`: the call took 127-300 s, Longhorn gives up after about 2 minutes, and every Longhorn volume backup
   failed (`backup target default is not available`). Fixed by going back to `1.0.0-beta.7` (now pinned in
   git). Alert: `LonghornBackupTargetUnavailable` (warning, 30 minutes, since 2026-12-05). Time the call
   Longhorn makes (node2):

   ```bash
   NS=longhorn-system; BIN=/var/lib/longhorn/engine-binaries/docker.io-longhornio-longhorn-engine-v1.13.0/longhorn
   s() { kubectl -n $NS get secret longhorn-s3-secret -o jsonpath="{.data.$1}" | base64 -d; }
   AK=$(s AWS_ACCESS_KEY_ID); SK=$(s AWS_SECRET_ACCESS_KEY); EP=$(s AWS_ENDPOINTS)
   P=$(kubectl -n $NS get pod -l app=longhorn-manager -o name | head -1)
   kubectl -n $NS exec $P -c longhorn-manager -- env AWS_ACCESS_KEY_ID="$AK" AWS_SECRET_ACCESS_KEY="$SK" AWS_ENDPOINTS="$EP" \
     sh -c "s=\$(date +%s); timeout 200 $BIN system-backup list s3://k3s-longhorn@eu-west-1/ 2>&1 | tail -1; echo secs=\$((\$(date +%s)-s))"
   unset AK SK
   ```

   A few seconds is healthy. Run it after every RustFS upgrade, by day, and roll back if it takes more than
   about 60 s. Measured: `1.0.0-beta.7` 0-1 s, `1.0.4` 127-300 s, `1.0.7` 0 s (2026-11-29, now in git). The engine path changes with the Longhorn version (`ls /var/lib/longhorn/engine-binaries/`).
   After every upgrade also check the scanner status (step 8).
8. Scanner stuck on the usage floor. Signs:
   - the log pair `Scanner usage floor is unreadable after recovery; attempting rebuild` /
     `Scanner usage floor could not be loaded or rebuilt; stopping leader iteration for supervisor retry`
     (`buckets/.usage.v2.json`) about every 10 minutes;
   - RustFS idle CPU around 50% of one core instead of about 6%.

   Only RustFS's own usage statistics and background checks are affected; reads, writes and every backup
   keep working. Seen 2026-11-29 after the upgrade to `1.0.7`: the usage files written by beta.7/1.0.4
   were not trusted (`has no authoritative baseline ... recover with POST
   /rustfs/admin/v3/scanner/usage-state/reset using mode full-rebuild`). The same error already showed on beta.7
   after the 1.0.4 rollback (postmortem 2026-11-24, action 6).
   Status (node1; the root key from `/etc/rustfs/rustfs.conf` stays in shell variables, never printed):

   ```bash
   CONF=/etc/rustfs/rustfs.conf; R=us-east-1
   AK=$(sudo sed -n 's/^RUSTFS_ACCESS_KEY=//p' $CONF | tr -d "\"'"); SK=$(sudo sed -n 's/^RUSTFS_SECRET_KEY=//p' $CONF | tr -d "\"'")
   curl -sk --aws-sigv4 "aws:amz:$R:s3" --user "$AK:$SK" -o /tmp/scan.json -w 'http=%{http_code}\n' https://localhost:9091/rustfs/admin/v3/scanner/status
   python3 -c 'import json;d=json.load(open("/tmp/scan.json"));[print(k,"=",json.dumps(d.get(k))[:400]) for k in ("freshness","cycle_recovery","leader_lock_last_error")]'
   ```

   Stuck: `cycle_recovery` shows `"state": "backoff"`, `"classification": "usage_floor_load_failed"` and a
   `retry_count` above `max_retries`; `freshness` says `no completed cycle recorded`. Fix, in the same terminal
   (save the usage files first, then the documented reset):

   ```bash
   sudo sh -c 'cd /storage/rustfs/.rustfs.sys && tar czf /home/marmila/rustfs-usage-$(date +%F).tgz buckets/.usage*'
   curl -sk --aws-sigv4 "aws:amz:$R:s3" --user "$AK:$SK" -X POST -H 'Content-Type: application/json' \
     -d '{"mode":"full-rebuild"}' -w '\nhttp=%{http_code}\n' https://localhost:9091/rustfs/admin/v3/scanner/usage-state/reset
   unset AK SK
   ```

   Good: `http=200`, `"status":"reset"`, `"usage_state":"bootstrap-pending"`. It resets only
   `buckets/.usage.v2.json`, `.usage.json` and `.usage.json.bkp`, never object data. A 500 about the leader lock:
   wait 5 minutes and send it once more. A 500 `no trusted cycle or usage floor`: stop (upstream issue
   rustfs/rustfs#8670). Afterwards `cycle_recovery` is `healthy` with `retry_count 0` and the usage-floor errors
   stop (node1: none after the 2026-11-29 reset). Run the reset once; if the errors come back, collect the log
   lines instead.

   **On node1 the scanner is now off** (`rustfs_server_env_extra: "RUSTFS_SCANNER_ENABLED=false"` in
   `ansible/vars/picluster.yml`, 2026-11-30). On our data no pass ever finished: each stopped at the 30-min
   `cycle_max_duration` (`last_cycle_partial_stage` `runtime_budget`), and it ran nonstop at ~60% CPU.
   `RUSTFS_SCANNER_SPEED=slow` changed nothing measurable (the sleep is capped at `max_wait`, 15 s with `slow`).
   Trade-off: the scanner is the only check that finds damaged objects (it found the 78 Loki chunks below),
   though a single disk cannot repair them. No ILM rules exist in `terraform/minio`, and bucket sizes come from
   the `rustfs-bucket-metrics` timer. Check: the status call above prints `"enabled": false`, `disabled by
   RUSTFS_SCANNER_ENABLED`. To turn it back on, remove the line and run `make deploy-rustfs`.

   **Idle CPU ~55-67% of one core on node1 (accepted 2026-12-02).** Turning the scanner off did not lower it.
   It comes in 15-30 s bursts at one full core and is a silent background sweep: no client request triggers it,
   nothing is logged even at debug level, and it walks the buckets in order (`k3s-barman`, `k3s-loki`,
   `k3s-longhorn`, ...) from the top after each restart. No client is affected. If it ever matters: per the
   RustFS 1.0.7 docs (`docs/operations/scanner-runtime-controls.md`, "Single-node, single-drive startup"),
   `RUSTFS_SCANNER_ENABLED=false` alone keeps the heal manager and MRF consumer running; "maintenance off"
   needs `RUSTFS_HEAL_ENABLED=false` as well (a second line in `rustfs_server_env_extra`, untested here).

   Reading RustFS logs: `/var/log/rustfs` is root-only, so use `sudo sh -c 'cat /var/log/rustfs/*' | grep ...`.
   `sudo wc -l < file` fails, because the `<` is opened by your own shell.

   With the scanner on, `Scanner detected corrupt object metadata` + `Heal storage request failed` once per object
   and pass means a damaged `xl.meta` that a single disk cannot repair. On 2026-11-29 that was 78 Loki chunks in
   `k3s-loki/fake/` from 2026-09-26 (power cut), not in Loki's index. They were moved aside, not deleted.
   `/storage/rustfs` is readable only by root, so every test and move runs as root (a loop run as marmila sees
   nothing and moves nothing):

   ```bash
   sudo grep -h "corrupt object metadata" /var/log/rustfs/rustfs.log | grep -oE '"metadata_path":"[^"]*"' | cut -d'"' -f4 | xargs -n1 dirname | sort -u > ~/corrupt.txt
   Q=/storage/rustfs-quarantine-$(date +%F); L=~/corrupt.txt
   sudo bash -c 'c=0; while read -r o; do [ -d "$o" ] && c=$((c+1)); done; echo "found: $c"' < $L
   sudo bash -c 'Q='"$Q"'; while read -r o; do r=${o#/storage/rustfs/}; [ -d "$o" ] && mkdir -p "$Q/$(dirname "$r")" && mv -- "$o" "$Q/$r"; done' < $L
   # undo: swap source and target
   sudo bash -c 'Q='"$Q"'; while read -r o; do r=${o#/storage/rustfs/}; [ -d "$Q/$r" ] && mkdir -p "$(dirname "$o")" && mv -- "$Q/$r" "$o"; done' < $L
   ```

   Check first that the objects are not in use (for Loki: older than the retention).

Verify:

- `rc ls picluster/` works and the blackbox `object-store` probe is up (no `ExternalEndpointDown`).
- Backup systems and S3 clients recover (Velero `BackupStorageLocation` Available, Longhorn backup target
  `available=true`, CNPG `ContinuousArchiving=True`).

Rollback:

1. Set `rustfs_server_version` back to the previous release in git and run `make deploy-rustfs` again.
