# Runbook: Cluster Maintenance and Updates

**Cluster:** picluster (k3s HA, FluxCD GitOps)
**Owner:** Marco
**Where to run commands:** `kubectl` and the `flux` CLI on **node2** (the CLI is installed with `make admin-cli`, pinned to the cluster's Flux version), host commands on **node1**, `gh` on the workstation.

This document is the single reference for keeping the cluster up to date and healthy: how Renovate works in this repo, what runs automatically, and what you do daily, weekly, monthly and after specific events.

---

## 0. The schedule at a glance

| When | Time | What | Section |
|---|---|---|---|
| **Daily** | 1 min | look at ntfy; act only if there is an alert | [3](#3-daily-1-minute) |
| **Monday** | 5–15 min | weekly maintenance issue: check the weekly bundle merged by itself, health check | [4](#4-weekly-monday-1530-minutes) |
| **During the week** | 30–60 min each | merge **one** manual critical update when you can watch (k3s last); the others merge by themselves | [5](#5-critical-updates-one-at-a-time) |
| **First Monday of the month** | 30–60 min | majors, OS packages, backups check, stale PRs, upstream digest issue (opens on the 1st) | [6](#6-monthly-first-monday) |
| **After events** | varies | k3s upgrade, node reboot, power outage, volume resize | [7](#7-event-driven-procedures) |

Times are UTC. Renovate creates the bundle **before 06:00 UTC on Monday**, and the weekly issue opens at **07:00 UTC**.

---

## 1. How updates reach the cluster

```
 new version released
        │  (wait 3 days: minimumReleaseAge)
        ▼
 Renovate opens / updates a PR  ──────────────►  automerge?  ──yes──►  merged by Renovate
        │ no                                    (tools, CI, dashboards)
        ▼
 you review and merge into master
        │
        ▼
 Flux sees the new commit on master (minutes) and applies it to the cluster
        │
        ▼
 if it fails or hangs for 30 min ──► Prometheus alert ──► Alertmanager ──► ntfy on your phone
```

Nothing reaches the cluster until it is merged into `master`. **Your merge is the "go" button.**

Only Grafana dashboard updates reach the cluster without you (via automerge). They are harmless.

---

## 2. How Renovate works in this repo

### 2.1 Where it runs

- Renovate runs as the **Mend Renovate GitHub App** on `marmila/picluster` (hosted, nothing to run yourself). Job logs: <https://developer.mend.io/github/marmila/picluster>.
- It reads its configuration **from `master` only**. Config changes on a branch have no effect until merged.
- It runs several times per hour, but creates PRs only within its schedule.

### 2.2 Configuration files

| File | What it does |
|---|---|
| `.github/renovate.json5` | entry point: presets to load, file patterns per manager (flux, helm-values, kubernetes, kustomize, ansible, …), PR limit 20, dashboard title |
| `.github/renovate/clusters.json5` | updates under `kubernetes/clusters/prod` or `dev` get a `prod-` / `dev-` branch prefix and a `[prod]` / `[dev]` suffix |
| `.github/renovate/customManagers.json5` | finds versions that are not in a standard format: `# renovate: datasource=… depName=…` comments, CloudNativePG `imageName`, Ansible Helm/OCI charts |
| `.github/renovate/grafanaDashboards.json5` | tracks Grafana.com dashboard revisions |
| `.github/renovate/automerge.json5` | weekly bundle, automerge rules, **block list**, mongo and ansible-core version caps |
| `.github/renovate/groups.json5` | named groups: one PR per tool or critical component |
| `.github/renovate/labels.json5` | labels: `type/major` / `minor` / `patch`, and `renovate/<source>` |

Rules are applied in the order the presets are listed. A later rule overrides an earlier one, so the named groups in `groups.json5` win over the weekly bundle.

### 2.3 What kind of PR you get

| PR | Contains | Created | Merged by |
|---|---|---|---|
| **all non-major dependencies** | all minor/patch/digest updates not covered below: Helm charts, images, Ansible collections, Terraform providers, Python deps | Monday before 06:00 Rome | **Renovate** (automerge Monday 10:00–18:00 Rome when every check passes) |
| **Critical, automerged:** `Vault`, `CloudNativePG`, `Istio` | one PR per component | Monday | **Renovate**, one per weekday (Tue / Wed / Thu), releases at least 7 days old |
| **Critical, manual:** `k3s`, `Longhorn`, `Cilium`, `Flux` (operator), `Flux distribution` (the cluster's Flux version), `system-upgrade-controller` | one PR per component | Monday | **you, one at a time** |
| **Tool groups:** `Helm CLI`, `kubectl`, `Velero CLI` | the same tool pinned in several files (mise, Dockerfile, Ansible) bumped together | Monday | **Renovate** (automerge) |
| **Prometheus Operator** | kube-prometheus-stack chart + prometheus-operator-crds chart (Flux and the k3s install role), majors included, always in one PR so the operator never skews against its CRDs | Monday | minor/patch: **Renovate** (Monday); major: **you** |
| **Disabled majors** | Elasticsearch 9, cp-schema-registry 8, MongoDB 9: on-disk/wire format changes need a migration plan, so Renovate never proposes them | never | — |
| **tooling** | `.mise.toml` workstation tools and GitHub Actions (minor/patch) | Monday | **Renovate** (automerge after CI passes) |
| **Grafana dashboards** | dashboard revision bumps | any time | **Renovate** (automerge) |
| **Majors** (`type/major`) | one PR per package | any time | **you, after reading release notes** |
| **Blocked** (`blocked` label) | packages on the block list | any time | **never** |

Automerge uses **branch automerge**: Renovate pushes straight to `master` once CI passes, so no PR appears.

### 2.4 Blocked packages and caps

| Package | Rule | Why | Lift it when |
|---|---|---|---|
| `ubuntu` | blocked, capped `<26` | nodes run Ubuntu 24.04 LTS; tag is the base of `metal/x86/build/Dockerfile` | nodes move to a new LTS |
| `elastic/elasticsearch` | capped `<9` (not blocked: 8.x patches go in the weekly bundle, as upstream) | fluent-plugin-elasticsearch breaks on ES 9 ([#1061](https://github.com/uken/fluent-plugin-elasticsearch/issues/1061)); would break Fluentd → threatmap ingestion | the plugin works with ES 9 |
| `python` | blocked **only in `ansible-runner/Dockerfile`**, capped `<3.16` | the runner image is `python:3.15-slim` and `ansible/pyproject.toml` requires `<3.16` (moved to 3.15 with ansible-core 2.22 in Dec 2026, upstream `7ba3bb5f`). Other python images (Longhorn snapshot-cleanup CronJob) get normal PRs, merged by hand | the Dockerfile base image, `.python-version`, `requires-python` and `uv.lock` move to 3.16 together |
| `mongo` | capped `<8.1` | the seed job's `mongosh` must match the MongoDB **8.0.x** server (`mongodb-community.yaml`, not tracked by Renovate) | you upgrade the MongoDB server |
| `ansible-core` | capped `<2.23` | runs 2.22.1 with `prometheus.prometheus` 0.31.0 (Dec 2026). The collection declares the ansible-core versions it supports; a newer minor can break the runner image build (`ansible-galaxy collection install`) | a `prometheus.prometheus` release supports 2.23: bump the collection and raise this cap together, then rebuild the runner image |
| `velero/velero-plugin-for-aws` | capped `<1.15` | plugin v1.15 is for Velero 1.19; the server is 1.18.2 (chart 12.2.5). Renovate had merged v1.15.0, reverted to v1.14.4 on 2026-12-08 (upstream blocks the same, #1964) | a velero chart ships appVersion 1.19: raise with the chart bump, after a test restore |
| Velero CLI (`velero`, `vmware-tanzu/velero`) | capped `<1.19` | the CLI stays on the server's line (1.18) | same as the plugin |
| Istio charts (`base`, `cni`, `istiod`, `ztunnel`) | capped `<1.31`; istioctl (`istio/istio`) `<1.32` | the cluster runs 1.30 and Istio upgrades one minor version at a time; without the cap Renovate jumped 1.30 → 1.32 | you do the next minor: raise both caps by one ([7.6](#76-istio-minor-upgrade-130--131--132)) |
| `grafana/tempo` (image tag in `tempo/app/base/values.yaml` and the mixin pin in `build/src/pin.env`) and the `tempo-distributed` chart | capped `<3` | Tempo 3 needs a Kafka-backed write path (chart 3.x and 4.x install it; 4.5.1 does not render without `ingest.kafka.address`), and chart 1.x and 2.x run Tempo 2.x. The image is set apart from the chart's appVersion (2.10.10 on chart 1.64.0, #1033) and the pin must equal the image tag; both move in the Tempo group | you move to the 3.x chart line (upstream ADR 0014): raise the cap in the same PR |

Blocked packages never join a group and are never automerged. Their PRs get the `blocked` label automatically. **Blocking covers the whole package**, every version. That is why Elasticsearch is only capped, not blocked: a block would also stop its harmless 8.x patches (upstream merges those normally; only ES 9 is dangerous).

Each blocked package also has a version cap. Without one, the PR for the blocked version stays open forever and takes one of Renovate's 20 slots (`prConcurrentLimit`, which also counts branches); in November 2026 old blocked and forgotten PRs held 19 of 20 and new updates stopped. With the cap, Renovate closes that PR itself and only offers versions below the cap.

**To block a package:** in `.github/renovate/automerge.json5` add the name to both lists (the negated `!name` list in the weekly bundle rule, and the "Blocked packages" rule), and add an `allowedVersions` cap rule below them. Merge to `master`.

**To unblock:** remove it from both lists and delete its cap rule.

### 2.5 The Renovate Dashboard (issue #238)

| Section | Meaning | What you can do |
|---|---|---|
| Awaiting Schedule | waiting for Monday | tick to create the PR now |
| Rate-Limited | PR limit (20) or hourly limit reached | tick to force it, or close stale PRs |
| Pending Status Checks | waiting the 3-day release age, or CI | nothing; it appears on its own |
| Open | PRs that exist | tick to rebase or retry |
| Detected Dependencies | everything Renovate tracks | reference |
| "Check this box to trigger a request for Renovate to run again" (bottom) | makes Renovate run within about a minute | the Renovate nudge workflow ticks it at 10:30, 13:30 and 16:00 Rome on weekdays ([update-automation.md](update-automation.md#making-renovate-run-inside-the-window)); tick it yourself any time |
| Repository Problems | config or lookup warnings | fix if new |

### 2.6 Closing a Renovate PR

Closing a PR (without merging) tells Renovate to **ignore that version**. It won't offer it again until a newer version appears. Use it for updates you will never take. For "not now", leave the PR open.

---

## 3. Daily (1 minute)

1. **ntfy:** any alert since yesterday? If none → done.
2. If there is one → look it up in [section 8](#8-alerts-and-what-to-do).
3. **healthchecks.io** emails or alerts you only if the Watchdog stops. That means alerting is down and you are blind: fix it first.

Nothing else daily. Renovate, Flux, backups (Velero, 02:00 UTC) and alerting run on their own.

---

## 4. Weekly: Monday (15–30 minutes)

The **"Weekly maintenance YYYY-Www"** issue (label `maintenance`) opens at 07:00 UTC. It contains this checklist and the open Renovate PRs sorted into: weekly bundle / critical / major / other / blocked. If it didn't open, run it by hand: GitHub → **Actions** → **Weekly maintenance** → **Run workflow**.

### 4.1 Before you start

- No unresolved alerts on ntfy.
- healthchecks.io check `picluster` is green.
- Quick health check (4.3) is clean.

**If something is already broken, fix it first.** Otherwise you can't tell old problems from new ones.

### 4.2 The weekly bundle (merges by itself)

Renovate merges the **all non-major dependencies** PR on **Monday between 10:00 and 18:00 Rome time**, only when every check passes (see [update-automation.md](update-automation.md)).

1. Before 10:00 you can still look at it: Renovate lists every package with links to release notes. Look for **breaking**, **removed**, **deprecated**, **migration**, **requires**. To hold one package back, untick it in the Dependency Dashboard.
2. **Still open after 18:00?** Two cases:
   - **A check failed:** open the PR → Checks → the failed one, and use the table in [update-automation.md](update-automation.md#reading-a-failure).
   - **All checks green:** Renovate had no usable run inside the window. It runs when Mend schedules it, not on our clock, and missed the window in W48, W49 and W50 (2026). Since W51 the Renovate nudge workflow makes it run at 10:30, 13:30 and 16:00 Rome, so this should be rare: check Actions → Renovate nudge for a failed run. Merge the PR by hand when you can watch ntfy for an hour, then run the health check (4.3). Runbook [GITOPS-011](../runbooks/cluster/gitops-release.md#runbook-gitops-011).
3. After it merged: watch ntfy for an hour, or run the health check (4.3).

### 4.3 Health check (15 minutes after any merge)

Run on node2:

```bash
echo "===== NODES";            kubectl get nodes -o wide
echo "===== UNHEALTHY PODS";   kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
echo "===== NOT READY PODS";   kubectl get pods -A --no-headers | awk '{split($3,a,"/"); if (a[1]!=a[2] && $4=="Running") print}'
echo "===== HELMRELEASES";     kubectl get helmreleases -A | grep -v "True"
echo "===== KUSTOMIZATIONS";   kubectl get kustomizations -A | grep -v "True"
echo "===== LONGHORN VOLUMES"; kubectl -n longhorn-system get volumes.longhorn.io | grep -v healthy
echo "===== POSTGRES";         kubectl -n databases get clusters.postgresql.cnpg.io
```

**Clean** means each section shows only its header lines, and every Postgres cluster says `Cluster in healthy state`.

`Unknown` / "reconciliation in progress" for a few minutes right after a merge is normal.

If a Kustomization says `DependencyNotReady`, it's only waiting. Follow the `dependency '…' is not ready` chain to the **one** that has a different reason: that's the one to fix.

A HelmRelease `Failed` with `timeout waiting for: [DaemonSet/... status: 'InProgress']` while the new pods are healthy means the rollout is slower than the Helm timeout (5m by default), not broken: Helm rolls back and Flux retries. Raise `spec.timeout` in the HelmRelease's `base/helm.yaml`. fluent-bit was raised to 15m on 2026-12-08 for this reason (7 nodes, ~40 s each).

### 4.4 Close the issue

Tick the checklist, add a comment if anything was unusual, close the issue. The closed issues are your maintenance log.

---

## 5. Critical updates (one at a time)

**Automatic** (minor and patch only, releases at least 7 days old, weekdays 10:00–18:00 Rome, only when every check passes):

| Day | Component |
|---|---|
| Tuesday | Vault |
| Wednesday | CloudNativePG |
| Thursday | Istio (patch only: a minor version like 1.31 is manual, one minor at a time, raise the cap in `automerge.json5`) |

Nothing to do unless ntfy alerts. A failed Helm upgrade is rolled back by Flux on its own.

**Manual** (cannot be rolled back, a failure stops Flux itself, or no release date to wait on): **Longhorn, Cilium, Flux (operator, instance, distribution), system-upgrade-controller, k3s**, and every major version.

Rules for the manual ones:
- **One critical PR per session.** Merge, run the health check (4.3), and only continue when it's clean.
- Do them when you have **30–60 minutes** to watch.
- Order: **Cilium → Longhorn → Flux → system-upgrade-controller → k3s (always last)**.

| Component | Watch out for | Can roll back? |
|---|---|---|
| Vault | Vault on node1 (`hashicorp/vault`) is Ansible: merging only changes the repo; apply with `make external-services`. The in-cluster chart is the agent injector | yes |
| CloudNativePG | operator restart; Postgres pods may restart → short Keycloak blip. Check `kubectl -n databases get clusters.postgresql.cnpg.io` | operator yes, DB major versions no |
| Cilium | CNI: brief network blips while agents roll node by node | yes, carefully |
| Istio | control plane first, then ztunnel/CNI roll. Check gateway and ingress answer | yes |
| Longhorn | all volumes `healthy` **before and after**. Engine upgrades run in the background | **no** (no downgrades) |
| Flux (operator, instance, distribution) | Flux controllers restart; reconciliation pauses briefly. The "Flux distribution" PR (`fluxcd/flux2`) upgrades the Flux **running in the cluster**, not only the CLI | yes, but only by hand: a broken Flux cannot roll itself back |
| system-upgrade-controller | runs k3s upgrades; check the controller pod restarts cleanly | yes |
| **k3s** | upgrades every node (see 7.1) | **no** |

### 5.1 Doing a manual update, step by step

One evening, about 30–60 minutes. The same steps for every manual component.

1. **The PR is ready:** every check is green, including **Validate prod manifests** (required). If that check
   is missing ("Expected — Waiting for status to be reported"), the PR is older than the check: tick
   **"If you want to rebase/retry this PR"** at the bottom of the PR description and wait for Renovate (up to
   about an hour; the box unticks itself). Faster: **Close pull request**, then **Reopen pull request**:
   reopening starts the checks within a minute.
2. **Before merging:** ntfy is quiet, the health check (4.3) is clean, and you skimmed the release notes in
   the PR. If something is already broken, fix that first.
3. **Merge.**
4. **Apply it now** instead of waiting up to 10 minutes for Flux (on node2):

   ```bash
   flux reconcile kustomization <name> -n flux-system --with-source
   ```

   | Component | `<name>` |
   |---|---|
   | Longhorn | `longhorn-app` |
   | Flux operator, instance, distribution | `flux-operator-instance` |
   | system-upgrade-controller | `system-upgrade-app` (never `system-upgrade-config`: it holds the k3s plans) |
   | Cilium | `cilium-app` |

5. **Watch** until it's done (the table below says what "done" means), then run the health check (4.3).
6. **Close:** no ntfy alert for 30 minutes, then tick the critical-update boxes in the weekly issue.

| Component | Done when | Watch out for |
|---|---|---|
| Longhorn | HelmRelease `True` on the new chart, `longhorn-manager` image on the new version, no attached volume outside `healthy` | first: CPU room on every node ([update-automation.md](update-automation.md#longhorn-upgrades-check-cpu-room-first)). Volumes may show `degraded` while they rebuild. **Do not restart instance-manager pods**: they hold the disks of every volume on that node |
| Flux distribution | FluxInstance `Ready=True`, controllers on the new images, nothing not-ready | the `flux-instance` HelmRelease can stay `Failed` (timeout) because Flux replaced its own controllers mid-upgrade. Once the FluxInstance is Ready: `flux reconcile hr flux-instance -n flux-system --reset`; the `tofu-controller` chain then follows |
| system-upgrade-controller | deployment image on the new version, pod `Running`, **no jobs** in `system-upgrade` | jobs appearing means it started upgrading k3s on the nodes: stop and check `kubectl -n system-upgrade get plans,jobs`. One pod restart right after the upgrade is normal |

---

## 6. Monthly: first Monday

1. **Major updates** (`type/major` label):
   - Read the release notes (or paste the PR link to Claude for a review).
   - Merge one at a time like critical updates, or leave it open for later.
   - Close the ones you will never take ([2.6](#26-closing-a-renovate-pr)).
2. **OS packages:** on node1 run `make os-upgrade-check` (dry run), then `make os-upgrade`. It upgrades one node at a time and, when a node needs a reboot, drains it, reboots it, uncordons it and waits for Longhorn before the next ([node-os-maintenance.md](node-os-maintenance.md)). For nodes upgraded **without** a reboot, do [7.2](#72-after-a-node-reboot-or-k3s-agent-restart).
3. **Backups:** check that the last Velero backups completed:
   ```bash
   kubectl -n velero get backups --sort-by=.metadata.creationTimestamp | tail -4
   ```
   All should be `Completed`. Daily full backup at 02:00 UTC, kept 72h.
4. **Disk space:**
   ```bash
   kubectl -n longhorn-system get nodes.longhorn.io
   kubectl get pvc -A
   ```
   Also run `df -h` on node1 (Vault and the RustFS S3 backup store).
5. **Stale PRs and the Dependency Dashboard:** clear anything stuck in "Rate-Limited" or "Repository Problems".
6. **Blocked list:** is any reason in [2.4](#24-blocked-packages-and-caps) gone? Unblock it.
7. **Upstream digest** (runs by itself on the **1st of the month**, 07:30 UTC): the
   [Upstream digest](../.github/workflows/upstream-digest.yml) workflow lists the
   [ricsanfre/pi-cluster](https://github.com/ricsanfre/pi-cluster) commits made since the last review, and
   keeps **one open issue** labelled `upstream`. Nothing new upstream → no issue, nothing to do.
   Upstream dependency bumps (Renovate, `(deps)`) are only counted, since your own Renovate covers them.
   When the issue is open:
   1. Read the listed commits (or paste the issue link to Claude) and pick the ones worth taking.
   2. On a branch, `git cherry-pick -x <sha>` each one, push, and test it in the cluster through Flux
      (CLAUDE.md, "FluxCD PR branch workflow").
   3. Open a PR, merge it, and point Flux back to `master`.
   4. **Move the bookmark:** put the upstream tip SHA shown in the issue into
      [.github/upstream-last-reviewed](../.github/upstream-last-reviewed), commit to `master`.
   5. Close the issue. The next run lists only commits after the bookmark.

   To run it by hand: GitHub → **Actions** → **Upstream digest** → **Run workflow**.

---

## 7. Event-driven procedures

### 7.1 k3s upgrade

Merging the `k3s` PR changes the version in the system-upgrade-controller plans (`kubernetes/platform/system-upgrade/config/base/k3s-*.yaml`) and in `ansible/vars/picluster.yml`. The controller then upgrades **control plane first (node2–4), then workers**, one node at a time (cordon → upgrade → uncordon).

1. Make sure the health check (4.3) is clean and all Longhorn volumes are `healthy`.
2. Merge, then watch:
   ```bash
   kubectl -n system-upgrade get plans,jobs
   kubectl get nodes -w        # VERSION changes node by node
   ```
3. Done when all nodes show the new version. Then do [7.2](#72-after-a-node-reboot-or-k3s-agent-restart) for **each** node.

**If it gets stuck:** a failed upgrade job is **never retried** (this left node6 behind from 2026-09-27 to 2026-11-07). You get `KubeJobFailed` (namespace `system-upgrade`) and then `KubeVersionMismatch`. Fix the node problem (power, disk, network), then:

```bash
kubectl -n system-upgrade get jobs
kubectl -n system-upgrade delete job <failed-job>
kubectl -n system-upgrade rollout restart deploy/system-upgrade-controller
```

k3s cannot be downgraded: fix forward.

### 7.2 After a node reboot or k3s-agent restart

Longhorn's instance-manager on a node keeps a host process ID from when it started. If `k3s-agent` or `iscsid` restarts **without a reboot** (k3s upgrade, manual restart), that PID goes stale. **Volume expansion then fails silently** on that node: the data grows but the filesystem doesn't, and the error is only in the instance-manager log. This blocked the Keycloak DB recovery in October 2026 (see `postmortems/incident-2026-10-06-keycloak-db-outage.md`).

Check the age of the instance-managers:

```bash
kubectl -n longhorn-system get pods -l longhorn.io/component=instance-manager -o wide
```

If one is older than the node's last k3s restart, restart it **when you need a volume expansion on that node** (or right after a k3s upgrade, if you prefer). Restarting it interrupts every volume on that node, so drain the node first:

```bash
NODE=<node>
kubectl drain $NODE --ignore-daemonsets --delete-emptydir-data
kubectl -n longhorn-system delete pod -l longhorn.io/component=instance-manager --field-selector spec.nodeName=$NODE
kubectl -n longhorn-system get pods -l longhorn.io/component=instance-manager -o wide -w   # wait for Running
kubectl uncordon $NODE
```

A full reboot ([node-os-maintenance.md](node-os-maintenance.md)) also clears it.

### 7.3 Growing a volume (PVC)

1. Check [7.2](#72-after-a-node-reboot-or-k3s-agent-restart) for the node the volume is on (`kubectl -n longhorn-system get volumes.longhorn.io -o wide`).
2. Patch the PVC:
   ```bash
   kubectl -n <ns> patch pvc <pvc> -p '{"spec":{"resources":{"requests":{"storage":"<size>"}}}}'
   kubectl -n <ns> get pvc <pvc> -w      # CAPACITY must change to the new size
   ```
   If CAPACITY doesn't change within ~5 minutes, check the instance-manager log on that node for `nsenter` / `no such process`.
3. Update Git to the same size so a rebuild doesn't recreate the old one.
4. **StatefulSets** (Helm charts like Loki): `volumeClaimTemplates` can't be changed in place, so the Helm upgrade fails with `spec.volumeClaimTemplates: Invalid value`. Delete only the StatefulSet object (pods and data stay), then reset the HelmRelease (7.4):
   ```bash
   kubectl -n <ns> delete sts <name> --cascade=orphan
   ```
5. **CloudNativePG:** the operator may not resize the PVCs itself (October 2026). Patch each instance's PVC by hand after changing `storage.size` in Git.

### 7.4 A HelmRelease is stuck (`Stalled` / `RetriesExceeded`)

After its retries run out, Flux stops trying. Once the cause is fixed, reset it:

```bash
NS=<ns>; HR=<name>
flux reconcile hr $HR -n $NS --reset
flux get hr $HR -n $NS
```

The same with kubectl only, if the `flux` CLI is not available:

```bash
NS=<ns>; HR=<name>; TS=$(date +%s)
kubectl -n $NS annotate hr $HR --overwrite reconcile.fluxcd.io/requestedAt=$TS reconcile.fluxcd.io/resetAt=$TS
kubectl -n $NS get hr $HR -w
```

### 7.5 After a power outage or ungraceful shutdown

1. Wait 15 minutes, then run the health check (4.3).
2. Check the k3s upgrade jobs (7.1, "If it gets stuck"), the tofu-controller Terraform CRs, and the Longhorn volumes. These are the things that got stuck in September 2026 (see the incident notes).
3. Check that the Velero backup that night completed (section 6, step 3).


### 7.6 Istio minor upgrade (1.30 → 1.31 → 1.32)

Istio patches merge by themselves on Thursday. **Minor versions are manual and go one at a time**: Istio
supports upgrading only one minor version per step. Renovate is held back by a cap in
`.github/renovate/automerge.json5` (rule "Istio charts: cap below the next minor version").

1. **Raise the cap by one minor:** `allowedVersions: "<1.31"` → `"<1.32"` (and the istioctl rule below it,
   `"<1.32"` → `"<1.33"`). Push to `master`.
2. Renovate opens an Istio PR to **1.31.x** without automerge (within a few hours; to hurry it, tick the box
   at the bottom of the Dependency Dashboard, issue #238).
3. Read the [Istio upgrade notes](https://istio.io/latest/news/releases/) for that minor version.
4. Do it like any manual update ([5.1](#51-doing-a-manual-update-step-by-step)) with
   `flux reconcile kustomization istio-app -n flux-system --with-source`.
   Done when: the HelmReleases in `istio-system` are `True` on the new version, `istiod` and `ztunnel` pods
   are `Running` on the new image, and every web UI answers (`probe_success{target=~"web-.*"}` = 1, no
   `WebEndpointDown`).
5. Repeat for the next minor another evening.

**Chart source:** the charts come from `https://blob.istio.io/istio-release/charts`
(`kubernetes/platform/istio/app/base/helm.yaml`). The old `istio-release.storage.googleapis.com` bucket
answered 403 during Istio's "scream tests" and closes for good on 2026-12-16
([Istio blog](https://istio.io/latest/blog/2026/retirement-of-gcp/)). A HelmRepository that fails with
`403 Forbidden` on a Google bucket means the project moved its charts: look for the new address.

---

## 8. Alerts and what to do

Alerts arrive on **ntfy** (warning and critical). `info` alerts are dropped. The **Watchdog** heartbeat goes to **healthchecks.io**, which alerts you if it stops.

| Alert | Severity | Meaning | Do this |
|---|---|---|---|
| `FluxHelmReleaseNotReady` | critical | a chart install/upgrade failed or hung for 30 min | `kubectl -n <ns> describe hr <name>`; bad values or a breaking chart change → revert the PR (section 9), or fix then reset (7.4) |
| `FluxKustomizationNotReady` | critical | Flux can't apply a folder from Git for 30 min. Resources only waiting on another one are not alerted | `kubectl -n flux-system describe kustomization <name>` |
| `FluxSourceNotReady` | warning | Flux can't fetch Git, a chart or an OCI artifact for 15 min | the version doesn't exist, the registry is down, or credentials |
| `FluxResourceSuspended` | warning | something has been suspended for more than 24h | resume it once the fix is done |
| `FluxHelmReleaseRolledBack` | warning | a chart upgrade failed and Flux restored the previous version by itself; often an automerged update | runbook `GITOPS-009`: revert the update (`GITOPS-010`) or reset and retry |
| `FluxInstanceNotReady` | critical | the Flux operator cannot install the Flux version in Git (e.g. operator too old for it); Flux keeps running the old version | runbook `GITOPS-008` |
| `WebEndpointDown` / `WebEndpointsAllDown` | critical | Grafana, Keycloak, Prometheus or Threatmap do not answer through the gateway; all of them means gateway, Istio or Cilium | runbook `NET-010`; suspect the last merged update |
| "Renovate: N automerge PR(s) stuck" (GitHub Action, not Alertmanager) | | an automerge PR failed a check or has been open more than 7 days | runbook `GITOPS-011` |
| `KubeJobFailed` (system-upgrade) | warning | a k3s node upgrade failed | 7.1 "If it gets stuck" |
| `KubeVersionMismatch` | warning | nodes on different k3s versions | same |
| `KubePersistentVolumeFillingUp` | warning/critical | a volume is almost full | grow it (7.3) or find what fills it |
| `KubePodCrashLooping` / `KubeDeploymentReplicasMismatch` | warning | a workload is unhealthy | `kubectl -n <ns> describe pod`, logs; did a recent merge touch it? |
| `TargetDown` | warning | Prometheus can't scrape something | the pod or node is down, or a NetworkPolicy blocks it |
| healthchecks.io alert | | Watchdog stopped: Prometheus or Alertmanager is down | `kubectl -n kube-prom-stack get pods`; **you are blind until this is fixed** |

**Was it a recent merge?** Check the last commits: `git log --oneline -10 origin/master`, or the closed weekly issue.

---

## 9. Rolling back an update

1. Open the merged PR on GitHub → **Revert** → merge the revert PR.
2. Flux applies the previous version within minutes. Run the health check (4.3).
3. If the HelmRelease is `Stalled`, reset it (7.4).

**Rollback doesn't work for:** Longhorn, k3s, and database major versions (Postgres, MongoDB, Elasticsearch). They don't support downgrades: fix forward. That's why they go one at a time, and why you check health **before** merging.

---

## 10. What is automated

| Piece | Where | What it does |
|---|---|---|
| Renovate | `.github/renovate.json5`, `.github/renovate/*.json5` | finds updates, groups, schedules, automerges safe ones, blocks the listed ones |
| CI | `.github/workflows/ci.yml` | yamllint on PRs, `master` and `renovate/**` branches |
| Kubernetes validation | `.github/workflows/validate-kubernetes.yml`, `.github/scripts/validate_flux.py` | builds every Flux Kustomization, renders every HelmRelease at its new chart version, validates schemas; see [update-automation.md](update-automation.md) |
| Weekly issue | `.github/workflows/weekly-maintenance.yml`, `.github/maintenance-checklist.md` | Monday 07:00 UTC checklist issue with that week's PRs |
| Flux failure alerts | `kubernetes/platform/kube-prometheus-stack/app/components/flux-monitoring/flux-alert-rules.yaml` | alerts when what's in Git can't be applied |
| Cluster alerts | `kubernetes/platform/kube-prometheus-stack/k3s-mixins/` | standard Kubernetes, node, etcd, Prometheus alerts |
| Alert routing | `kubernetes/platform/kube-prometheus-stack/app/components/alertmanager-notifications/` | ntfy for warning/critical, Watchdog → healthchecks.io |
| Backups | `kubernetes/platform/velero/config/base/backup-schedule.yaml` | daily full Velero backup 02:00 UTC, kept 72h |
| k3s upgrades | `kubernetes/platform/system-upgrade/` | node-by-node upgrade when the version changes in Git |

**Automerged** (only when every check passes, weekdays 10:00–18:00 Rome): the weekly bundle (Monday), tools, Grafana dashboards, and Vault / CloudNativePG / Istio on their own weekday. See [update-automation.md](update-automation.md).

**Still manual, on purpose:** Longhorn, Cilium, Flux, system-upgrade-controller, k3s, majors, blocked packages, OS upgrades.

**Update alerts** (see section 8 and [update-automation.md](update-automation.md#step-3-alerts-and-runbooks)): Flux rolled an upgrade back, FluxInstance not Ready, web UIs down through the gateway, and the `Renovate watch` workflow for stuck automerge PRs.

---

## 11. Related documents

- [update-automation.md](update-automation.md): CI validation of Renovate PRs, automerge plan, update alerts
- [node-os-maintenance.md](node-os-maintenance.md): OS upgrades (`make os-upgrade`) and safe node reboots (etcd quorum, Longhorn)
- `postmortems/incident-2026-10-06-keycloak-db-outage.md`: Longhorn stale PID, CNPG PVC resize
- `postmortems/incident-2026-09-27-cowrie-pipeline-outage.md`
- [alerting.md](alerting.md): "Alert notifications" (ntfy and healthchecks.io setup)
