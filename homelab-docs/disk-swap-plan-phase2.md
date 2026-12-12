# Disk swap plan, phase 2

Task list for the 4 remaining disks of [disk-replacement.md](disk-replacement.md): node-esp-1, node1, node3,
node2, all to **1 TB** (decided 2026-12-12). Every command in order, ready to paste. Phase 1 (node6, node4,
node5, node-esp-2) is in [disk-swap-plan.md](disk-swap-plan.md) and is the model for this list: the same
steps worked there. Background and rules: disk-replacement.md; if this list and that document disagree,
disk-replacement.md wins and this list gets fixed.

None of these disks is worn (28 Nov: node3 48%, node1 37%, node2 35%, node-esp-1 34%, 0 media errors). The
swaps happen when the drives are bought; `DiskWornOut` (80%) says when one can no longer wait.

**Where commands run:** kubectl and flux on **node2** (on **node3** during node2's own swap), Ansible on
**pimaster** (from `~/picluster`), RustFS and Vault on **node1**, drive preparation on the **laptop** (from
`c:\Users\marco\bin\picluster`), node1's clone in the **pimaster VM** (section 3).

**Stop rule:** if a "you want" line is not met, stop and ask. Do not start the next node.

**Order and rules**

| # | Node | Procedure | Drive | Downtime | When |
|---|---|---|---|---|---|
| 1 | node-esp-1 | B (x86 worker, PXE reinstall) | Samsung 870 EVO 1 TB or used enterprise 960 GB, **never a BX500** | none | a morning, eviction 1-6 h |
| 2 | node1 | D (clone) | 1 TB (Pi drive, 2.1.2 of disk-replacement) | **about 45 min** of Vault, RustFS, DNS | an evening, done well before 02:00 UTC |
| 3 | node3 | C (master) | 1 TB Pi drive | none | any day, about 1.5 h |
| 4 | node2 | C (master, first in the inventory) | 1 TB Pi drive | none | last, another day |

- **One swap per day.** The next one only when the previous node is back, every volume is `healthy` and the
  next nightly backup is `Completed`.
- **Never two masters out at the same time.** node3 and node2 on different days.
- **node2 last:** kubectl runs there for every other swap, and it is the first master in the inventory (the
  `k3s_primary_control_node` trap, 5.5).
- The order can change with the purchases (node-esp-1 does not depend on the others), but node2 stays last.

**Replicas: what changes and what comes back (node-esp-1 only)**

| Volume | Now | While node-esp-1 is out | At the end |
|---|---|---|---|
| Elasticsearch, Prometheus | 2 copies, node-esp-1 + node-esp-2 | **1 copy on node-esp-2** (1.3) | **2 copies, node-esp-1 + node-esp-2** (1.9) |
| Keycloak Postgres ×2, Loki write | 1 copy, `best-effort` | moved by the eviction, still 1 copy | 1 copy, unchanged |
| everything else (Kafka ×3, freqtrade, MongoDB, ...) | 3 copies | moved by the eviction | 3 copies over node5, node6, node-esp-1, node-esp-2 |

node1, node3 and node2 hold no Longhorn data: nothing moves.

---

## 0. Before the first swap

### 0.1 Prepare the drives (laptop, any day before)

Same as phase 1 0.1, with the spare USB-SATA adapter. **The laptop has an internal BX500 1 TB (D:, serial
`2522E9C0FDBF`): never pick it in Raspberry Pi Imager**, compare the serial in CrystalDiskInfo.

- [ ] **Each** new drive, in the spare adapter: CrystalDiskInfo. You want: health Good, reallocated sectors 0,
  power-on hours near 0. Model and serial into the progress table (section 6).
- [ ] **node3 and node2 drives** (Pi masters): write the image and the node's config as in phase 1 0.1
  (Raspberry Pi Imager, **Use custom** → the `.img.xz` named in `metal/rpi/Makefile`, OS customisation **No**),
  then unplug and plug back, and in PowerShell from `c:\Users\marco\bin\picluster` (`$BOOT` = the
  `system-boot` drive letter):

```powershell
$NODE = "node3"; $IP = "13"; $BOOT = "E:"          # node2: "node2", "12"
$ud = (Get-Content metal\rpi\cloud-init\nodes\user-data-SSD-partition -Raw).Replace("`r`n", "`n") -creplace 'nodeX', $NODE
$nc = (Get-Content metal\rpi\cloud-init\nodes\network-config -Raw).Replace("`r`n", "`n") -creplace 'X', $IP
[IO.File]::WriteAllText("$BOOT\user-data", $ud)
[IO.File]::WriteAllText("$BOOT\network-config", $nc)
Select-String -Path "$BOOT\user-data" -Pattern "hostname:", "ssh-rsa"; Select-String -Path "$BOOT\network-config" -Pattern "10.0.0."
```

  You want: `hostname: node3` (or `node2`), two `ssh-rsa` lines ending in `marmila@pimaster` and
  `marmila@node1`, and `10.0.0.13/24` (or `.12`). Password login is locked: a wrong key means no access after
  the first boot. Eject, label **"node3 NEW"** / **"node2 NEW"**.
- [ ] **node-esp-1 drive:** only CrystalDiskInfo and a **"node-esp-1 NEW"** label. It is installed over PXE in
  the mini PC (1.5).
- [ ] **node1 drive:** only CrystalDiskInfo and a **"node1 NEW"** label. It is not imaged: it gets a clone of
  node1's disk (section 3). Do 3.1 (the clone test) with it before swap day.
- [ ] If `metal/rpi/cloud-init/` changes in git after a drive was prepared: redo its config.

### 0.2 Morning gate (before every swap)

- [ ] **pimaster:** `cd ~/picluster && git pull --ff-only`
- [ ] **node2:** backup, backup target, pre-flight:

```bash
echo "== backups"; kubectl -n velero get backups.velero.io --sort-by=.metadata.creationTimestamp -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERR:.status.errors,WARN:.status.warnings | tail -2
echo "== longhorn target"; kubectl -n longhorn-system get backuptargets.longhorn.io default -o custom-columns=AVAILABLE:.status.available,LASTSYNC:.status.lastSyncedAt
echo "== nodes"; kubectl get nodes
echo "== volumes not healthy"; kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=NAME:.metadata.name,STATE:.status.state,ROBUST:.status.robustness | grep -v healthy
echo "== longhorn space"; kubectl -n longhorn-system get nodes.longhorn.io -o json | jq -r '.items[] | .metadata.name as $n | .status.diskStatus | to_entries[] | "\($n) avail=\(.value.storageAvailable/1e9|floor)G scheduled=\(.value.storageScheduled/1e9|floor)G max=\(.value.storageMaximum/1e9|floor)G"'
echo "== load"; kubectl top nodes
echo "== firing"; kubectl get --raw "/api/v1/namespaces/kube-prom-stack/services/kube-prometheus-stack-prometheus:http-web/proxy/api/v1/alerts" | jq -r '.data.alerts[] | select(.state=="firing") | .labels.alertname' | sort | uniq -c
```

You want: the newest `full-...` `Completed` with ERR `<none>`; `AVAILABLE` `true`; every node `Ready`; no
volume `degraded` (only `freqtrade-backtest-data` `detached`); no node above about 80% CPU; under "firing"
only `Watchdog`. No backup `Completed` = no swap that day.

### 0.3 Helpers (node2, paste in every new shell)

Used in section 1:

```bash
ES=$(kubectl -n elastic get pvc elasticsearch-data-efk-es-default-0 -o jsonpath='{.spec.volumeName}')
PROM=$(kubectl -n kube-prom-stack get pvc prometheus-kube-prometheus-stack-db-prometheus-kube-prometheus-stack-0 -o jsonpath='{.spec.volumeName}')
reps() {
  kubectl -n longhorn-system get replicas.longhorn.io -o json | jq -r --arg es "$ES" --arg pr "$PROM" '.items[] | select(.spec.volumeName==$es or .spec.volumeName==$pr) | "\(if .spec.volumeName==$es then "elasticsearch" else "prometheus" end)\t\(.spec.nodeID)\t\(.status.currentState)\t\(.metadata.name)"' | sort
  for v in $ES $PROM; do kubectl -n longhorn-system get volumes.longhorn.io $v -o jsonpath='{.metadata.name} replicas={.spec.numberOfReplicas} {.status.robustness}{"\n"}'; done
}
sched() { for n in "${@:2}"; do kubectl -n longhorn-system patch nodes.longhorn.io $n --type merge -p "{\"spec\":{\"allowScheduling\":$1}}"; done; }
reps
```

You want: per volume `replicas=2`, rows on node-esp-1 and node-esp-2 only, `running`, `healthy`.

---

## 1. node-esp-1 (procedure B)

The mirror of phase 1 section 4 (node-esp-2). node-esp-1 holds one of the two copies of Elasticsearch and
Prometheus; while it is out they run on the node-esp-2 copy only.

Known effect: on 28 Nov, with node-esp-2 out, node-esp-1 had no CPU room for Elasticsearch, which stayed
`Pending` (and Fluentd crash-looped) until the node was back. The same can happen the other way round now: about
2 hours, no data lost (the volume keeps its copy on node-esp-2). Prometheus may land on a Pi meanwhile; 1.7
moves it back.

### 1.1 Checks (node2)

- [ ] 0.2 green; helpers from 0.3 show the state above.
- [ ] Apps: nothing to scale down (as phase 1 2.2):

```bash
kubectl -n e-commerce get deploy,statefulset --no-headers 2>/dev/null | wc -l
kubectl -n trading get pods -o wide
kubectl -n trading get cronjob freqtrade-backtest -o jsonpath='{.spec.suspend}{"\n"}'
kubectl describe node node-esp-2 | grep -A6 "Allocated resources"
```

You want: `0`; freqtrade `Running 1/1`; `true`. The last block is for the record: the CPU requests on
node-esp-2 tell whether Elasticsearch will fit there (1.4).

### 1.2 Keycloak Postgres: primary off node-esp-1 (node2)

The Keycloak Postgres primary ran on node-esp-1 after the phase 1 swaps; its PDB blocks the drain while it is
there.

```bash
kubectl -n databases get pods -o wide | grep postgres-keycloak | awk '{print $1, $3, $(NF-2)}'
kubectl -n databases get cluster postgres-keycloak -o jsonpath='{"primary: "}{.status.currentPrimary}{"\nlast backup: "}{.status.lastSuccessfulBackup}{"\n"}{range .status.conditions[?(@.type=="ContinuousArchiving")]}{"WAL archiving: "}{.status}{"\n"}{end}'
```

You want: both pods `Running`, a backup from last night, `WAL archiving: True`. If the primary is the pod on
node-esp-1, switch it to the other one (put its name in `NEW`):

```bash
NEW=postgres-keycloak-2      # the instance that is NOT on node-esp-1
kubectl -n databases patch cluster postgres-keycloak --type merge --subresource status -p "{\"status\":{\"targetPrimary\":\"$NEW\"}}"
sleep 60
kubectl -n databases get cluster postgres-keycloak -o jsonpath='{.status.currentPrimary}{"  "}{.status.phase}{"\n"}'
```

You want: `$NEW  Cluster in healthy state` (28 Nov: under a minute, Keycloak stayed up).

### 1.3 Elasticsearch and Prometheus down to the node-esp-2 copy (node2)

```bash
reps                                                                     # one running copy on node-esp-1 and one on node-esp-2, per volume
sched false node5 node6 node-esp-1                                       # nowhere to rebuild meanwhile
kubectl -n longhorn-system get replicas.longhorn.io -o json | jq -r --arg es "$ES" --arg pr "$PROM" '.items[] | select((.spec.volumeName==$es or .spec.volumeName==$pr) and .spec.nodeID=="node-esp-1") | .metadata.name' | xargs -r kubectl -n longhorn-system delete replicas.longhorn.io
for v in $ES $PROM; do kubectl -n longhorn-system patch volumes.longhorn.io $v --type merge -p '{"spec":{"numberOfReplicas":1}}'; done
sched true node5 node6                                                   # node-esp-1 stays off: the eviction is next
sleep 30; reps
```

You want: per volume one row, node-esp-2, `running`; `replicas=1 healthy`. Delete nothing if the first `reps`
does not show a running copy on node-esp-2 for both volumes.

### 1.4 Move the rest of the Longhorn data off node-esp-1 (node2, 1-6 h)

```bash
N=node-esp-1
kubectl -n longhorn-system patch nodes.longhorn.io $N --type merge -p '{"spec":{"allowScheduling":false,"evictionRequested":true}}'
watch -n 30 "kubectl -n longhorn-system get replicas.longhorn.io -o json | jq '[.items[]|select(.spec.nodeID==\"$N\")]|length'; kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=NAME:.metadata.name,ROBUST:.status.robustness | grep -c degraded"
```

You want: both numbers `0` (replicas on node-esp-1, degraded volumes). If they stop moving for 30 minutes, stop
and paste 0.2.

### 1.5 Drain, power off, remove, reinstall

- [ ] node2:

```bash
kubectl drain node-esp-1 --ignore-daemonsets --delete-emptydir-data --grace-period=60 --timeout=600s
kubectl get pods -A -o wide | grep -E "Pending|ContainerCreating|CrashLoop"
```

  Elasticsearch `Pending` and Fluentd `CrashLoop` are the known effect above; anything else: wait and repeat
  the second line.
- [ ] node-esp-1: `sudo poweroff`
- [ ] node2:

```bash
kubectl delete node node-esp-1
kubectl -n kube-system delete secret node-esp-1.node-password.k3s --ignore-not-found
kubectl -n longhorn-system delete nodes.longhorn.io node-esp-1
```

- [ ] Swap the drive inside the mini PC: the old one labelled **"node-esp-1 old"** with the date, kept for a
  week; the **"node-esp-1 NEW"** drive in.
- [ ] pimaster: `cd ~/picluster && make pxe-setup`
- [ ] Network cable, a **monitor and a USB keyboard**. Power on, press **F9** (boot menu) or **F12** (network
  boot) at once, choose **network boot (PXE, IPv4)**. The autoinstall runs by itself (10-15 minutes) and
  reboots: you want a login prompt with `node-esp-1`. `PXE-E...`, "no boot file" or a timeout: `make pxe-setup`
  again and retry. "An error occurred": `cat /var/log/installer/subiquity-traceback.txt` and paste.
  (`ansible/host_vars/node-esp-1.yml` has no partition `path:` lines, the blank-disk bug fixed in `fab01e21`.)

### 1.6 Join the cluster (pimaster)

```bash
cd ~/picluster
ssh-keygen -R node-esp-1; ssh-keygen -R 10.0.0.20
./ansible-runner/ansible-runner.sh bash -lc 'ssh-keygen -R node-esp-1; ssh-keygen -R 10.0.0.20' || true
./ansible-runner/ansible-runner.sh ansible node-esp-1 -m ping
./ansible-runner/ansible-runner.sh ansible node-esp-1 -b -m apt -a 'update_cache=yes upgrade=dist autoremove=yes lock_timeout=600'
./ansible-runner/ansible-runner.sh ansible node-esp-1 -b -m reboot -a 'reboot_timeout=900'
./ansible-runner/ansible-runner.sh ansible node-esp-1 -b -m shell -a 'uname -r; echo pending=$(apt-get -s dist-upgrade | grep -c ^Inst); test -f /var/run/reboot-required && echo REBOOT-REQUIRED || echo no-reboot-needed'
./ansible-runner/ansible-runner.sh ansible-playbook setup_picluster.yml --tags node --limit node-esp-1
./ansible-runner/ansible-runner.sh ansible-playbook backup_configuration.yml --limit node-esp-1
./ansible-runner/ansible-runner.sh ansible-playbook k3s_install.yml --limit node-esp-1
./ansible-runner/ansible-runner.sh ansible-playbook update_node_config.yml --limit node-esp-1
```

You want: `pending=0` and `no-reboot-needed` after the upgrade; every playbook `failed=0`.

**Right after `k3s_install.yml`, cordon the new node** (node2), and uncordon it only when its DaemonSets run (28
Nov: the descheduler moved istiod and the gateways to a fresh node while Cilium was still starting):

```bash
kubectl cordon node-esp-1
kubectl get pods -A -o wide --field-selector spec.nodeName=node-esp-1 | grep -E "cilium|ztunnel|istio-cni|longhorn-manager|NAME"
kubectl uncordon node-esp-1      # only when all of the above are Running and READY
```

### 1.7 Check the node

- [ ] node-esp-1:

```bash
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT | grep -v loop
findmnt /var/lib/rancher
sudo smartctl -i -H -A /dev/sda | grep -iE "model|serial|result|Percent|Total_LBAs|Wear"
sudo fstrim -v / ; sudo fstrim -v /storage
```

You want: `/` 80G, `/storage` about 850G; `/var/lib/rancher` on `/storage/rancher`; the new model and serial,
`PASSED`; two "trimmed" lines.
- [ ] node2:

```bash
kubectl label node node-esp-1 kubernetes.io/role=worker --overwrite
kubectl get node node-esp-1 -o wide
kubectl -n longhorn-system get nodes.longhorn.io node-esp-1
kubectl get pods -A -o wide --field-selector spec.nodeName=node-esp-1 | grep -vE "Running|Completed"
kubectl -n envoy-gateway-system get deploy
kubectl -n elastic get pods; kubectl -n kube-prom-stack get pods -o wide | grep prometheus-kube-prometheus-stack-0
```

You want: `Ready`; Longhorn `READY True`, `SCHEDULABLE True`; no pod in another state; the gateways at full
`READY`; Elasticsearch `Running`. If Prometheus runs on a Pi (node5/node6), move it back once Elasticsearch is
`1/1`: `kubectl -n kube-prom-stack delete pod prometheus-kube-prometheus-stack-0`.

### 1.8 Elasticsearch and Prometheus: second copy back on node-esp-1 (node2)

Helpers from 0.3 (new shell: paste them again), then:

```bash
sched false node5 node6                                                  # the new copy can only go to node-esp-1
for v in $ES $PROM; do kubectl -n longhorn-system patch volumes.longhorn.io $v --type merge -p '{"spec":{"numberOfReplicas":2}}'; done
watch -n 30 'kubectl -n longhorn-system get volumes.longhorn.io '"$ES $PROM"' -o custom-columns=NAME:.metadata.name,REPLICAS:.spec.numberOfReplicas,ROBUST:.status.robustness'
```

Wait until both are `healthy` (minutes to an hour), then:

```bash
sched true node5 node6
reps
kubectl -n longhorn-system get nodes.longhorn.io
kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=NAME:.metadata.name,ROBUST:.status.robustness | grep -c degraded
kubectl -n trading get pods -o wide
```

You want: per volume `replicas=2`, rows on node-esp-1 and node-esp-2, `running`, `healthy`; every Longhorn
node `SCHEDULABLE True`; `0` degraded; freqtrade `Running 1/1`. Fill in the progress table (section 6).

### 1.9 Next morning (node2)

- [ ] 0.2: the nightly backup `Completed`, 0 errors. The 1-copy volumes (Keycloak Postgres ×2, Loki write)
  still at 1: `kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=PVC:.status.kubernetesStatus.pvcName,REPLICAS:.spec.numberOfReplicas | grep -E "postgres-keycloak|loki-write"`.

---

## 2. node1 (procedure D): what is different

node1 runs **Vault, RustFS, DNS (bind9, the `homelab.marmilan.com` zone), the PXE server and HAProxy** outside
k3s, with no second instance. It is not rebuilt: its disk is **cloned** to the new one with the node powered
off, then the root filesystem is grown. Data, keys, certificates and configuration stay exactly as they are.

During the downtime (about 45 minutes, most of it the copy):

- Vault is unreachable: external-secrets keeps the existing Kubernetes Secrets, refreshes fail
  (`ExternalSecretNotReady`, `ClusterSecretStoreNotReady`).
- RustFS is down: Loki keeps its WAL and catches up, CNPG queues WAL (`CNPGWALArchivingFailing` after 15
  minutes), the Longhorn backup target goes `Unavailable` (`LonghornBackupTargetUnavailable` after 30 minutes).
- Names in `homelab.marmilan.com` that only node1 serves stop resolving (`vault.`, `object-store.`, ...). The
  cluster API (`10.0.0.10`) is kube-vip in the cluster, not node1: kubectl keeps working.
- Prometheus scrapes of node1 fail (`ScrapeTargetDown` after 15 minutes, `ExternalEndpointDown`).

All of it is silenced for 2 hours in 3.2, and comes back by itself when node1 boots.

The clone runs in the **pimaster VM** on the laptop (VirtualBox), with both disks passed through over USB: it is
a Linux machine with no other real disk, so a wrong device name cannot hit a node.

## 3. node1 (procedure D)

### 3.1 Clone test (laptop + pimaster VM, days before)

Tests the USB passthrough and the copy speed with the new drive, without touching node1.

- [ ] pimaster VM powered off (`sudo poweroff` inside it). VirtualBox Manager → pimaster → **Settings → USB →
  Enable USB Controller → USB 3.0 (xHCI)** → OK. Start the VM.
- [ ] The **"node1 NEW"** drive in the spare adapter on a laptop USB 3 port. VirtualBox window of pimaster →
  **Devices → USB →** tick the adapter (Windows gives it up to the VM).
- [ ] pimaster VM:

```bash
sudo apt-get install -y -qq cloud-guest-utils gdisk
lsblk -o NAME,SIZE,TRAN,MODEL,SERIAL
D=/dev/sdX                                       # the USB disk of about 931.5G, NOT the VM's own disk (VBOX HARDDISK)
sudo dd if=$D of=/dev/null bs=16M count=200 iflag=direct status=progress
```

You want: the new drive listed with `TRAN usb`, its serial, about 931.5G; the read at 100 MB/s or more (the
240 GB clone then takes 40 minutes or less; at 300 MB/s about 15). Slower, or the drive does not show up:
stop and ask.
- [ ] Untick the adapter in **Devices → USB**, then unplug it.

### 3.2 Swap day, before (node2, then node1)

An evening with the nightly backup `Completed` (0.2), started early enough to finish well before 02:00 UTC
(Velero) and 03:30 UTC (Longhorn snapshot cleanup).

- [ ] node2, silence the alerts the downtime triggers, for 2 hours:

```bash
AM="kubectl -n kube-prom-stack exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- amtool --alertmanager.url=http://localhost:9093"
$AM silence add 'alertname=~"ScrapeTargetDown|ExternalEndpointDown|VaultSealed|ClusterSecretStoreNotReady|ExternalSecretNotReady|CNPGWALArchivingFailing|LonghornBackupTargetUnavailable|VeleroBackupFailed"' --duration=2h --author=marmila --comment="node1 disk swap"
$AM silence query
```

You want: the new silence listed with its ID; note the ID.
- [ ] node1, record the state:

```bash
hostname; df -h /; lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT | grep -v loop
sudo fdisk -l /dev/sda | grep -iE "disklabel|^/dev"
vault status 2>/dev/null | grep -E "Sealed|Version"
systemctl is-active vault rustfs named haproxy
lsusb | grep -vi hub
```

You want: `node1`; `/` on `/dev/sda2`, the last partition; the disk label type (`dos` or `gpt`, for 3.3);
`Sealed false`; four `active`. Note which blue USB 3 port the adapter is in.
- [ ] node1: `sudo poweroff`. Wait for the green LED to stop, then take the old disk out **in its adapter**.

### 3.3 Clone (laptop + pimaster VM)

- [ ] Old disk **in node1's adapter** and the **"node1 NEW"** drive in the spare adapter, both on laptop USB 3
  ports; pass **both** to the VM (**Devices → USB**). If Windows offers to "scan and fix" a drive: **cancel**.
- [ ] pimaster VM:

```bash
lsblk -o NAME,SIZE,TRAN,MODEL,SERIAL
OLD=/dev/sdX; NEW=/dev/sdY                       # OLD about 223.6G (node1's BX500 240 GB), NEW about 931.5G
[ "$(lsblk -bndo SIZE $OLD)" -lt 300000000000 ] && [ "$(lsblk -bndo SIZE $NEW)" -gt 900000000000 ] && [ "$(lsblk -ndo TRAN $OLD)$(lsblk -ndo TRAN $NEW)" = "usbusb" ] && echo SIZES-OK
```

You want: `SIZES-OK`. Nothing printed: wrong letters, stop. Then:

```bash
sudo dd if=$OLD of=$NEW bs=16M status=progress conv=fsync
sudo fdisk -l $NEW | grep -i disklabel
```

If the label is `gpt` only: `sudo sgdisk -e $NEW` (moves the backup GPT header to the end of the bigger disk).
With `dos`: nothing (never run `sgdisk` on a `dos` disk: it would convert it). Then:

```bash
sudo partprobe $NEW; sleep 2
sudo growpart $NEW 2
sudo e2fsck -f -p ${NEW}2
sudo resize2fs ${NEW}2
lsblk -o NAME,SIZE,FSTYPE,LABEL $NEW
```

You want: `CHANGED: partition=2`, `e2fsck` with no question (`-p` stops if it needs one: then stop and paste),
`resize2fs` "now ... blocks long", and partition 2 about 930G with label `writable`, partition 1
`system-boot`.
- [ ] Untick both adapters in **Devices → USB**, unplug. Label the old disk **"node1 old"** with the date: it is
  the fallback, keep it untouched for a week.

### 3.4 First boot (node1)

- [ ] The new drive in **node1's adapter**, same blue USB 3 port, network cable in, power on, wait 5 minutes:

```bash
hostname; ip -4 addr show eth0 | grep inet
df -h /; lsblk -o NAME,SIZE,TRAN,MODEL,MOUNTPOINT | grep -v loop
lsusb -t | grep -i -A1 storage
sudo dmesg -T | grep -iE "uas|reset|error" | grep -v "Power-on or device reset" | tail
vault status | grep -E "Sealed|Version"
systemctl is-active vault rustfs named haproxy; sudo systemctl --failed
/usr/local/bin/rustfs --version | head -1
```

You want: `node1`, `10.0.0.11`; `/` about 915G; `Driver=uas, 5000M`; no `reset`; `Sealed false` (the unseal
service runs at boot; `true` after 5 minutes: runbook VAULT-001); four `active`, no failed unit; the RustFS
version in git.
Does not boot, or SSH does not answer after 10 minutes: power off, put the **old** disk back, power on (node1
comes back as it was), and stop.
- [ ] node1, SMART baseline and TRIM (the first trim of an empty 900G can take a minute):

```bash
sudo smartctl -i -H -A -d sat /dev/sda | grep -iE "model|serial|result|Percent|Total_LBAs|Wear"
cat /sys/block/sda/device/scsi_disk/*/provisioning_mode
sudo fstrim -v /
```

You want: the new serial, `PASSED`; `unmap`; "trimmed".

### 3.5 Clients back (node2)

```bash
kubectl get externalsecrets -A | grep -v SecretSynced
kubectl -n longhorn-system get backuptargets.longhorn.io default -o custom-columns=AVAILABLE:.status.available,LASTSYNC:.status.lastSyncedAt
kubectl -n databases get cluster postgres-keycloak -o jsonpath='{range .status.conditions[?(@.type=="ContinuousArchiving")]}{"WAL archiving: "}{.status}{"\n"}{end}'
kubectl -n velero get backupstoragelocations.velero.io
```

You want, within about 10 minutes: only the header line in the first output (run it again if not), `AVAILABLE
true` with a `LASTSYNC` after the boot, `WAL archiving: True`, the BSL `Available`. Then expire the silence
(the ID from 3.2):

```bash
AM="kubectl -n kube-prom-stack exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- amtool --alertmanager.url=http://localhost:9093"
$AM silence expire <ID>
```

Fill in the progress table (section 6).

### 3.6 Next morning

- [ ] 0.2: the nightly backup `Completed`, 0 errors; under "firing" only `Watchdog`.
- [ ] node1, RustFS timeouts during the backup (as phase 1 section 1):

```bash
D=$(date -u +%F)
sudo sh -c 'cat /var/log/rustfs/*' | grep -i timeout | grep -oE "\"timestamp\":\"${D}T[0-9]{2}" | cut -c25- | sort | uniq -c
```

You want: nothing or a few dozen.

---

## 4. node3 (procedure C, master)

Like phase 1 section 3 (node4): an etcd member with no Longhorn data, about 1.5 hours. etcd keeps running on
node2 and node4.

### 4.1 etcd snapshot (node2)

```bash
kubectl get nodes | grep control-plane
kubectl get --raw='/readyz?verbose' | grep etcd
kubectl -n longhorn-system get replicas.longhorn.io -o json | jq '[.items[]|select(.spec.nodeID=="node3")]|length'
sudo k3s etcd-snapshot save --name pre-swap-node3
sudo k3s etcd-snapshot list | tail -3
```

You want: three masters `Ready`, `[+]etcd ok`, **0** Longhorn replicas on node3, `pre-swap-node3` in the list.

### 4.2 Drain, power off, remove

- [ ] node2: `kubectl drain node3 --ignore-daemonsets --delete-emptydir-data --grace-period=60 --timeout=600s`
- [ ] node3: `sudo poweroff`
- [ ] node2:

```bash
kubectl delete node node3
kubectl -n kube-system delete secret node3.node-password.k3s --ignore-not-found
sleep 30
kubectl get --raw='/readyz?verbose' | grep etcd
kubectl get nodes | grep control-plane
```

You want: `[+]etcd ok`; node2 and node4 `Ready`.

### 4.3 Swap the drive and first boot (node3)

- [ ] Old disk out, labelled **"node3 old"** with the date; **"node3 NEW"** in the adapter.
- [ ] Same blue USB 3 port, **network cable plugged in first** (a first boot without network leaves SSH
  refused), power on, wait 5 minutes:

```bash
hostname; ip -4 addr show eth0 | grep inet
lsblk -o NAME,SIZE,TRAN,MODEL,MOUNTPOINT | grep -v loop
lsusb -t | grep -i -A1 storage
sudo dmesg -T | grep -iE "uas|reset|error" | grep -v "Power-on or device reset" | tail
```

You want: `node3`, `10.0.0.13`; `/` about 50G and `/storage` the rest; `Driver=uas, 5000M`; no `reset`.
- [ ] Speed test (phase 1 2.7), only if the drive is a model not used on a Pi before (anything but the BX500
  `CT1000BX500SSD1`).

### 4.4 Join as a **secondary** master (pimaster)

```bash
cd ~/picluster
ssh-keygen -R node3; ssh-keygen -R 10.0.0.13
./ansible-runner/ansible-runner.sh bash -lc 'ssh-keygen -R node3; ssh-keygen -R 10.0.0.13' || true
./ansible-runner/ansible-runner.sh ansible node3 -m ping
./ansible-runner/ansible-runner.sh ansible node3 -b -m apt -a 'update_cache=yes upgrade=dist autoremove=yes lock_timeout=600'
./ansible-runner/ansible-runner.sh ansible node3 -b -m reboot -a 'reboot_timeout=900'
./ansible-runner/ansible-runner.sh ansible node3 -b -m shell -a 'uname -r; echo pending=$(apt-get -s dist-upgrade | grep -c ^Inst); test -f /var/run/reboot-required && echo REBOOT-REQUIRED || echo no-reboot-needed'
./ansible-runner/ansible-runner.sh ansible-playbook setup_picluster.yml --tags node --limit node3
./ansible-runner/ansible-runner.sh ansible-playbook backup_configuration.yml --limit node3
./ansible-runner/ansible-runner.sh ansible-playbook k3s_install.yml --limit node3 -e '{"k3s_primary_control_node": false}'
./ansible-runner/ansible-runner.sh ansible-playbook update_node_config.yml --limit node3
```

You want: `pending=0`, `no-reboot-needed`; every playbook green. **The `-e` is JSON on purpose** (`=false` is
the string "false", which is true; phase 1 3.5). Right after `k3s_install.yml`, on node3:

```bash
sudo grep -nE "cluster-init|^server:" /etc/rancher/k3s/config.yaml
```

You want: a `server: https://...:6443` line and **no** `cluster-init`. If `cluster-init` shows:
`sudo systemctl stop k3s` at once and stop.

### 4.5 Check

- [ ] node2:

```bash
kubectl get nodes | grep control-plane
kubectl get --raw='/readyz?verbose' | grep etcd
kubectl -n kube-system get pods -o wide | grep -E "kube-vip|coredns|cilium-operator"
kubectl get pods -A -o wide --field-selector spec.nodeName=node3 | grep -vE "Running|Completed"
```

You want: three masters `Ready`, `[+]etcd ok`, those pods `Running`, nothing broken on node3.
- [ ] node3, SMART baseline and TRIM:

```bash
sudo apt-get install -y -qq --no-install-recommends smartmontools
sudo smartctl -i -H -A -d sat /dev/sda | grep -iE "model|serial|result|Percent|Total_LBAs|Wear"
cat /sys/block/sda/device/scsi_disk/*/provisioning_mode
sudo fstrim -v / ; sudo fstrim -v /storage
sudo dmesg -T | grep -iE "sda|uas|reset|i/o error" | grep -v "Power-on or device reset" | tail
```

You want: `PASSED`, `unmap`, "trimmed", no errors. Fill in the progress table.

---

## 5. node2 (procedure C, master, first in the inventory)

Like section 4 with two differences: **kubectl runs on node3** during this swap, and node2 is the first master
in the inventory, so without the JSON `-e` it would start a new, empty cluster. node2 is rebuilt: everything in
its home directory is lost unless saved first (5.1).

### 5.1 Prepare (pimaster, then node3)

- [ ] pimaster, save node2's home (notes, `scaled-down-*.txt`, shell history):

```bash
ssh marmila@10.0.0.12 'tar czf - --exclude=.cache --exclude=.kube/cache .' > ~/node2-home-$(date +%F).tgz
ls -la ~/node2-home-*.tgz
```

You want: a file of some KB or MB (not 0 bytes).
- [ ] node3, kubectl and jq ready (k3s puts `kubectl` on every master):

```bash
command -v jq >/dev/null || sudo apt-get install -y -qq jq
kubectl get nodes
kubectl get --raw='/readyz?verbose' | grep etcd
kubectl -n longhorn-system get replicas.longhorn.io -o json | jq '[.items[]|select(.spec.nodeID=="node2")]|length'
sudo k3s etcd-snapshot save --name pre-swap-node2
sudo k3s etcd-snapshot list | tail -3
```

You want: every node `Ready`, `[+]etcd ok`, **0** replicas on node2, `pre-swap-node2` in the list.

### 5.2 Drain, power off, remove (node3)

- [ ] node3: `kubectl drain node2 --ignore-daemonsets --delete-emptydir-data --grace-period=60 --timeout=600s`
- [ ] node2: `sudo poweroff`
- [ ] node3:

```bash
kubectl delete node node2
kubectl -n kube-system delete secret node2.node-password.k3s --ignore-not-found
sleep 30
kubectl get --raw='/readyz?verbose' | grep etcd
kubectl get nodes | grep control-plane
```

You want: `[+]etcd ok`; node3 and node4 `Ready`.

### 5.3 Swap the drive and first boot (node2)

- [ ] As 4.3 with **"node2 old"** / **"node2 NEW"**, cable first. You want: `node2`, `10.0.0.12`, the same
  `lsblk`/`lsusb`/`dmesg` results.

### 5.4 Join as a **secondary** master (pimaster)

```bash
cd ~/picluster
ssh-keygen -R node2; ssh-keygen -R 10.0.0.12
./ansible-runner/ansible-runner.sh bash -lc 'ssh-keygen -R node2; ssh-keygen -R 10.0.0.12' || true
./ansible-runner/ansible-runner.sh ansible node2 -m ping
./ansible-runner/ansible-runner.sh ansible node2 -b -m apt -a 'update_cache=yes upgrade=dist autoremove=yes lock_timeout=600'
./ansible-runner/ansible-runner.sh ansible node2 -b -m reboot -a 'reboot_timeout=900'
./ansible-runner/ansible-runner.sh ansible node2 -b -m shell -a 'uname -r; echo pending=$(apt-get -s dist-upgrade | grep -c ^Inst); test -f /var/run/reboot-required && echo REBOOT-REQUIRED || echo no-reboot-needed'
./ansible-runner/ansible-runner.sh ansible-playbook setup_picluster.yml --tags node --limit node2
./ansible-runner/ansible-runner.sh ansible-playbook backup_configuration.yml --limit node2
./ansible-runner/ansible-runner.sh ansible-playbook k3s_install.yml --limit node2 -e '{"k3s_primary_control_node": false}'
./ansible-runner/ansible-runner.sh ansible-playbook update_node_config.yml --limit node2
```

### 5.5 The `cluster-init` check (node2), at once

```bash
sudo grep -nE "cluster-init|^server:" /etc/rancher/k3s/config.yaml
```

You want: a `server: https://...:6443` line and **no** `cluster-init`. If `cluster-init` shows:
`sudo systemctl stop k3s` at once and stop. This is the one step of phase 2 that can break the cluster.

### 5.6 Check (node3), then node2's tools back

- [ ] node3: the 4.5 node2 block with `node2` in place of `node3`. You want: three masters `Ready`, `[+]etcd
  ok`, nothing broken on node2.
- [ ] node2: the 4.5 SMART and TRIM block.
- [ ] pimaster: `cd ~/picluster && make admin-cli` (the flux CLI on node2 again).
- [ ] node2: `kubectl get nodes; flux get kustomizations | grep -v True; command -v jq` You want: every node
  `Ready`, no Kustomization not `True`, a jq path (else `sudo apt-get install -y jq`).
- [ ] Anything from `~/node2-home-*.tgz` you want back: `scp` it from pimaster to node2.
- [ ] Fill in the progress table.

---

## 6. Progress and close-out

| Node | New drive (model, serial) | Date | Result |
|---|---|---|---|
| node-esp-1 | | | |
| node1 | | | |
| node3 | | | |
| node2 | | | |

- [ ] **A week after each swap:** wipe that old disk on the laptop (diskpart `clean all`, as done 5 Dec for
  phase 1); never disk 0, never the internal BX500 (D:, `2522E9C0FDBF`).
- [ ] **Two weeks after each swap:** write amplification (phase 1 section 6, with `ignoring (id, name)`).
  Crucial drives report 247/248, expected 3 or lower. A Samsung 870 EVO reports no NAND-write counter (node-esp-2
  is missing from that query): check its wear instead, `177 Wear_Leveling_Count` raw value in
  `sudo smartctl -A /dev/sda`, near 0 after two weeks.
- [ ] **First Monday after a Pi swap:** `fstrim.timer` ran cleanly (phase 1 section 6, first item).
- [ ] After the last one: progress table in disk-replacement.md 10, ops-checklist.
