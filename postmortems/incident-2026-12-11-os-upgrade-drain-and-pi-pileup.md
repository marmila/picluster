# Incident: OS upgrade run stopped four times, node5 overloaded by drained pods
**Date:** 2026-12-11  
**Duration:** `make os-upgrade` from the late afternoon (start not recorded) to about 20:30 UTC; first stop 18:49 UTC. node5
was `Unknown`/`NotReady` from 19:48 UTC for about 15 minutes.  
**Impact:** no data lost, no restore needed. While node5 was overloaded, the pods on it were restarting or in
CrashLoopBackOff: Keycloak (`keycloak-1`, `postgres-keycloak-1` not ready), Flux `source-controller`, `fluentd`,
`metrics-server`, `longhorn-global-manager`, Kiali, the Envoy gateways (`envoy-gateway`, `lan-gateway`,
`kafka-gateway`). Elasticsearch was evicted twice. Up to 3 Longhorn volumes were `degraded` while they rebuilt.
All 8 nodes ended upgraded and rebooted, Vault unsealed.

---

## Summary

`make os-upgrade` (drain, reboot, uncordon, Longhorn wait, one node at a time) stopped four times:

1. **node-esp-2: drain timeout.** `kubectl drain --timeout=300s` could not evict
   `longhorn-system/instance-manager-56036cf…`. Longhorn keeps a PDB on an instance manager while it runs a volume
   engine on the node. The engine was that of `pvc-a6e3a543…`, the Elasticsearch volume: `efk-es-default-0` was
   evicted late, and its shutdown plus the Longhorn detach did not finish in 300 s. The rescue uncordoned the
   node, so ES was scheduled straight back on node-esp-2. (`postgres-keycloak-2` was held by the CNPG PDB for
   about 4 minutes but went through: not a cause.)
2. **Before node3: node2 `NotReady`.** node2 had just rebooted. Two minutes after boot the kubelet reported
   `container runtime is down` once (19:23:05). The pre-flight read the node list at that moment and stopped.
   node2 was `Ready` again a minute later.
3. **Before node1: node5 `Unknown`.** About 36 workload pods were on node5, a Pi worker. Most of them came from
   the node-esp-1 and node-esp-2 drains (loki, tempo, Flux controllers, Envoy, Keycloak, metrics-server, Longhorn
   CSI sidecars, …) and stayed there after the uncordon. Restart storm, kubelet missed its heartbeats.
4. **Rebuilds.** After node5 recovered, 3 volumes were still `degraded`; the pre-flight would have refused to
   start, so the run waited by hand.

Same pattern as the first full run ([node-os-maintenance.md](../homelab-docs/node-os-maintenance.md) section 3.5,
2026-11-14: node6). The capacity pre-flight added after that run did not catch it (see Root Causes).

---

## Timeline

Times are UTC (the nodes log in UTC).

| Time | Event |
|------|-------|
| before 18:44 | `make os-upgrade` starts (time not recorded). node5, node6, node-esp-1 upgraded and rebooted |
| ~17:50-18:15 | Pods drained from node-esp-1 land on node5 (their age at 19:50 was 97-120 min) |
| 18:44:05 | Drain of node-esp-2 starts |
| 18:44-18:49 | Most pods evicted; `instance-manager-56036cf…` and `postgres-keycloak-2` blocked by PDBs; postgres goes through after ~4 min |
| 18:49:08 | Drain timeout (300 s). Rescue uncordons node-esp-2, run stops. ES comes back on node-esp-2 |
| ~19:00 | Diagnosis: ES volume engine still on node-esp-2; 3 volumes on node-esp-1 `degraded` (rebuilding) |
| ~19:15 | Re-run with `-e os_upgrade_drain_timeout=900s`: node-esp-2 drained, upgraded, rebooted; node2 too |
| 19:21:40 | node2 boots |
| 19:23:05 | node2 kubelet: `Node became not ready ... container runtime is down`. Pre-flight for node3 stops the run |
| 19:28 | node2 `Ready`, no pressure, nothing degraded. Re-run |
| ~19:30-19:48 | node3 and node4 upgraded and rebooted |
| 19:48:33 | node5 `Unknown`. Pre-flight for node1 stops the run |
| ~19:55 | node5: ~36 workload pods, several in CrashLoopBackOff. `ssh node5` from node2 warns `REMOTE HOST IDENTIFICATION HAS CHANGED` (stale key from the 2026-11-28 reinstall, not an attack) |
| ~20:00 | `kubectl cordon node5`; 25 ReplicaSet pods deleted, recreated on the amd64 nodes |
| ~20:05 | node5 `Ready,SchedulingDisabled`; 3 volumes rebuilding |
| ~20:20 | Rebuilds done, node5 uncordoned, re-run: only node1 left, upgraded and rebooted |
| ~20:30 | `vault status` on node1: unsealed. All 8 nodes `ok`, `failed=0` |
| later | Playbook hardening pushed (`9c55be65`); syntax check and `make os-upgrade-check` pass on pimaster |

---

## Root Causes

### 1. The drain timeout was too short for a node that runs Elasticsearch

300 s covers most pods, but ES is evicted late, has a 60 s grace period, takes time to stop, and only then does
Longhorn detach its volume. Until the engine is gone the instance manager's PDB allows 0 disruptions, so the drain
cannot finish. The Longhorn `node-drain-policy` (`block-if-contains-last-replica`) was not the problem: no volume
had its last healthy replica on node-esp-2.

### 2. The pre-flight read the node list once

A node that has just rebooted can report `NotReady` for a moment. One sample stopped the run on a transient state.

### 3. Drained pods stay on the Pis, and nothing moved them back

Draining an amd64 node moves its Deployments to the remaining nodes, often the Pi workers. After the uncordon the
pods do not move back, and the next amd64 drain adds more. The descheduler (`LowNodeUtilization`, every 5 min) did
not relieve node5; why is not known yet.

The capacity pre-flight (CPU, memory, disk of the other nodes, since 2026-11-15) did not catch it, most likely for
two reasons: it runs *before* each node, while the pile-up turned into a restart storm later; and `metrics-server`
was itself crash-looping on node5, so `kubectl top` probably failed and the CPU/memory check was skipped with only
a message.

### 4. The pre-flight stopped on a rebuild that was still progressing

A `degraded` volume right after a node is usually a rebuild in progress. The pre-flight failed instead of waiting,
so each re-run had to be timed by hand.

---

## What went well

- The pre-flight stopped the run every time before touching the next node: no master was rebooted with a node
  `NotReady`, no second node went down during a rebuild.
- The rescue uncordoned node-esp-2 after the failed drain: no node was left cordoned.
- Re-runs were quick: already upgraded nodes were skipped.
- node5 recovered without a reboot or a force delete: cordon plus deleting its ReplicaSet pods was enough.
- Vault came back unsealed after the node1 reboot.

## What went poorly

- Four stops in one run, each resumed by hand, late in the evening.
- The 2026-11-14 lesson (drained pods pile on the Pis) was only half fixed: Prometheus got an amd64 affinity and
  the pre-flight got capacity checks, but nothing rebalanced the pods.
- The rescue's uncordon let ES go straight back to the node being drained.
- The CPU/memory check depends on metrics-server, which can run on the very node that is overloaded.

---

## Actions to prevent recurrence

| # | Action | Status |
|---|--------|--------|
| 1 | Drain timeout 300 s → 900 s by default (`os_upgrade_drain_timeout`) | Done 2026-12-11 (`9c55be65`) |
| 2 | Pre-flight waits up to 10 min for every node to be `Ready` (`k3s_maint_ready_wait_minutes`); a cordoned node still stops the run at once | Done 2026-12-11 (`9c55be65`) |
| 3 | Pre-flight waits for running Longhorn rebuilds with `k3s_wait_longhorn.yml` (progress-following); `faulted` still stops the run; the dry run only reports | Done 2026-12-11 (`9c55be65`) |
| 4 | Rebalance after each amd64 node: cordon the Pi workers, evict their ReplicaSet pods without a PVC (PDBs honoured), let the replacements schedule, uncordon the Pis. Off with `-e os_upgrade_rebalance=false` | Done 2026-12-11 (`9c55be65`). Syntax check and dry run pass; **not yet run for real**: check its output on the next `make os-upgrade` |
| 5 | Docs: new defaults, options, troubleshooting rows, run report (node-os-maintenance.md section 3.6) | Done 2026-12-11 (`9c55be65`) |
| 6 | Find out why the descheduler's `LowNodeUtilization` did not move pods off node5 (thresholds, `evictLocalStoragePods`, nodeFit) | Open |
| 7 | Capacity pre-flight: treat "metrics not available" as a reason to wait or fail rather than skip, or keep metrics-server off the Pi workers | Open |

## Quick health check

node2:

```bash
kubectl get nodes                                                                  # all Ready, none SchedulingDisabled
kubectl -n longhorn-system get volumes.longhorn.io | grep -E "degraded|faulted"    # empty
for n in node5 node6; do echo "$n $(kubectl get pods -A --field-selector spec.nodeName=$n --no-headers | wc -l)"; done   # pods per Pi worker
```

node1:

```bash
vault status | grep Sealed          # false
```

Related: [node-os-maintenance.md](../homelab-docs/node-os-maintenance.md) sections 3.5 (2026-11-14 run, node6) and
3.6 (this run), [ansible/tasks/os_upgrade_node.yml](../ansible/tasks/os_upgrade_node.yml),
[ansible/tasks/k3s_preflight.yml](../ansible/tasks/k3s_preflight.yml).
