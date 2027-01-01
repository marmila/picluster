# Incident: Ansible Galaxy compromise, ansible-runner built from Galaxy during the exposure window
**Date:** 2026-12-29 (found), exposure window 2026-12-07 to 2026-12-26  
**Status:** RESOLVED for us (2027-01-01): runner rebuilt from the restored Galaxy, same pinned versions, IOC check clean. Hardening items open.  
**Impact:** No service impact. The ansible-runner image cannot be rebuilt while Galaxy is offline, so the
W53 runner updates (OpenTofu 1.13.14, Helm 4.3.3, rustfs cli v0.1.40) are on hold. Supply-chain exposure of
the runner is assessed as **low**: none of our pinned collection versions or roles is named as affected.

---

## Summary

galaxy.ansible.com, the public registry the ansible-runner image downloads its roles and collections from,
was breached. Attack activity began on 2026-12-07. The registry was taken offline on 2026-12-26 at about
16:25 UTC, and the Ansible community confirmed the incident on 2026-12-28.

The attacker uploaded near-empty collections whose doc fragment ran code inside Galaxy's import worker
(the worker runs `ansible-doc` on every upload). That code stole Galaxy's own secrets: API tokens, GitHub
OAuth tokens, database, Redis and AWS credentials, the Django secret key and admin password hashes. The
results were read back through the import error log, so there is no external C2 domain or network IOC.

As of 2026-12-29, no collection that users install has been confirmed as modified. StepSecurity checked
1,026 collection versions published in the window against git tags or the previous version and found no
malicious change. Nine archive replacements could not be recovered, and role metadata (Galaxy's pointer
from a role to its GitHub repo) from the window cannot be verified.

Our runner was rebuilt from Galaxy three times inside the window (around 9, 20 and 21 December 2026, the
last one installing community.crypto 3.7.0). The rebuild on 2026-12-29 failed with HTTP 503 from Galaxy,
which is how this came up.

---

## Timeline

Times are UTC unless noted.

| Time | Event |
|------|-------|
| 2026-12-07 | Attack activity on Galaxy begins (per Lava and StepSecurity) |
| ~2026-12-09 | ansible-runner rebuilt on pimaster (runner updates, upstream takes). Galaxy downloads inside the window |
| ~2026-12-20 | ansible-runner rebuilt on pimaster. Galaxy downloads inside the window |
| 2026-12-21 | ansible-runner rebuilt after the W52 bundle (#1054): community.crypto 3.7.0. Galaxy downloads inside the window |
| 2026-12-26 ~16:25 | Galaxy taken offline |
| 2026-12-27 | galaxy_ng fix: `run_ansible_doc = False` (commit 8dc9a6bb) |
| 2026-12-28 | Ansible community confirms the incident: credentials rotated, all Galaxy sessions invalidated |
| 2026-12-29 | W53 bundle (#1060) merged. `make ansible-runner-setup` on pimaster fails: `ricsanfre.security was NOT installed successfully ... HTTP Code: 503` on all 3 retries. Old runner container still in use |
| 2026-12-29 | Breach identified as the cause. Exposure reviewed, rebuild put on hold |
| 2026-12-29 | IOC check on the current runner: collection versions as pinned, all 14 roles installed 2026-12-21 17:58 at the pinned versions, no `pwnfrag`/`exfil*` strings or namespaces. Clean |
| 2026-12-30 | Galaxy downloads reported restored, with limited functionality (TechNet Experts; not yet confirmed by a community notice at the time) |
| 2027-01-01 | Galaxy API answers 200. Runner rebuilt on pimaster: OpenTofu 1.13.14, Helm 4.3.3, all 7 collections and 14 roles on the pinned versions, IOC grep clean, `external_services.yml` syntax check clean |

---

## What the runner pulls from Galaxy

From `ansible/requirements.yml`, installed by `ansible-runner/Dockerfile` (line 62 onwards):

**Collections** (tarballs served by Galaxy, the higher-risk path):

| Collection | Version | Named as affected? |
|---|---|---|
| community.general | 14.1.0 | no |
| kubernetes.core | 7.0.0 | no |
| community.hashi_vault | 7.1.0 | no |
| ansible.posix | 2.2.2 | no |
| community.crypto | 3.7.0 | no |
| prometheus.prometheus | 0.31.0 | no |
| community.library_inventory_filtering_v1 (dependency of community.general) | 1.1.5 | no |

**Roles:** 14 `ricsanfre.*` roles (security, ntp, firewall, dnsmasq, bind9, storage, iscsi_target,
iscsi_initiator, k8s_cli, fluentbit, minio, rustfs, backup, vault). The code is downloaded from GitHub; only
Galaxy's pointer to the repo could have been changed. None is named in any report.

**What the runner holds:** SSH keys for every node, the cluster kubeconfig, Vault credentials, and the
Terraform state backends. This is why a compromised collection or role would matter, even though nothing
points to one today.

---

## Root Causes

### Primary: upstream registry compromise

Outside our control. Galaxy executed uploaded content (`ansible-doc` on doc fragments) inside an import
worker that had access to production secrets.

### Contributing: how we consume Galaxy

1. **`--ignore-certs`** on every Galaxy install (`ARG ANSIBLE_GALAXY_CLI_COLLECTION_OPTS` and
   `ARG ANSIBLE_GALAXY_CLI_ROLE_OPTS`, Dockerfile lines 12–13). TLS is not verified, so the download path has
   no protection against interception. It did not cause anything here, but it removes a layer we should have.
2. **Pinned versions only, no hashes.** Pinning a version does not protect against a registry that serves
   a different archive under the same version. Community content on Galaxy is unsigned, and
   `ansible-galaxy collection verify --offline` only checks the archive against its own `FILES.json`.
3. **No record of what was installed.** We don't keep the SHA-256 of the collection tarballs from each
   build, so we cannot compare later.

---

## Detection

Not detected by us: found because the runner rebuild failed with HTTP 503 and the user knew about the news.
No alert or check of ours would have caught a modified collection.

---

## Actions

### Done
- [x] Runner rebuild put on hold. The current runner image (built 2026-12-21) stays in use
- [x] Exposure reviewed against StepSecurity, Lava and HOL reports: none of our versions or roles named
- [x] IOC check on the current runner (pimaster, 2026-12-29): collection versions match the table above, roles
  at the pinned versions, no `pwnfrag` / `exfilpoc` / `exfilprobe*` strings or namespaces under `~/.ansible`. Clean.
  This rules out the known attacker uploads, not a silent change to a legitimate archive (see Root Causes 2)
- [x] GitHub Authorized OAuth Apps checked (2026-12-29): no "Ansible Galaxy" app, never signed in to Galaxy with GitHub. Nothing to revoke

### Open, now
- [ ] **Only if the IOC check finds anything, or a collection we use is later named:** rotate what the
  runner holds: node SSH keys, kubeconfig, Vault tokens, RustFS/MinIO and Terraform backend credentials

### Done when Galaxy came back
- [x] Runner rebuilt (2027-01-01): OpenTofu 1.13.14, Helm 4.3.3, versions as pinned, IOC grep clean
- [x] Held runner PRs merged (2027-01-01): kubectl 1.38.0 #1045, Velero CLI 1.18.5 #1047, Tempo 2.10.11 #1053. Runner rebuilt again, Tempo rolled out, laptop tools updated with `mise install`

### Open

### Hardening (backlog)
- [ ] Drop `--ignore-certs` from both Galaxy ARGs in `ansible-runner/Dockerfile`
- [ ] Install the `ricsanfre.*` roles straight from their GitHub repos at a tag (`src: https://github.com/...`,
  `version: <tag>`), so Galaxy is not in the path for roles
- [ ] Record the SHA-256 of each collection tarball at build time (or install collections from git tags /
  a local cache), so a future registry incident can be checked against our own record

---

## Lessons Learned

1. **A pinned version is not a pinned artifact.** Without a hash or signature, we trust the registry to
   serve the same bytes forever.
2. **The runner is the most privileged thing we build.** It holds keys to every node, the cluster and Vault,
   so its supply chain deserves the same care as the cluster images.
3. **A failed build can be the first signal.** The 503 was the only reason this came up; check upstream status
   before retrying a dependency failure in a loop.

---

## References

- Ansible forum, galaxy.ansible.com currently down: https://forum.ansible.com/t/galaxy-ansible-com-currently-down/47041
- StepSecurity, what we verified across 1,026 collection versions: https://www.stepsecurity.io/blog/ansible-galaxy-compromise-what-we-verified-how-to-check-exposure
- Lava, breach of Ansible's official registry: https://lava.security/blog/ansible-galaxy-compromise
- HOL, collections to check: https://hol.org/blog/ansible-galaxy-compromise
- galaxy_ng fix: https://github.com/ansible/galaxy_ng/commit/8dc9a6bbf5febf8fc697b0b33d579ae2dc91f655
- W53 maintenance issue: #1062
