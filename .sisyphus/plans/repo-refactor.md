# Homelab Repository Refactor

## TL;DR

> **Quick Summary**: Restructure the repository for multi-cluster support by adopting the canonical Flux folder pattern (`infrastructure/` + `apps/`), eliminating hardcoded `dev` paths from components, cleaning up scattered root files, and fixing two functional bugs.
>
> **Deliverables**:
> - `kubernetes/infrastructure/` — merged from `core/` + `security/` + `monitoring/`
> - `kubernetes/apps/` — unchanged structure, aligned overlay pattern
> - `kubernetes/clusters/homelab/` — simplified entrypoint (no more redirect layers)
> - `kubernetes/clusters/production/` — scaffolded, inactive placeholder for future prod cluster
> - `infra/flatcar/`, `infra/pfsense/` — homes for currently scattered root files
> - All dead/orphaned files removed
> - Gitleaks allowlist path fixed
> - Ansible role and file extension inconsistencies fixed
> - AGENTS.md files updated to reflect new structure
>
> **Estimated Effort**: Large
> **Parallel Execution**: YES — 4 waves
> **Critical Path**: Task 5 (move components → infrastructure/) → Task 8 (unified overlay) → Task 9 (update cluster entrypoint) → Final Verification

---

## Context

### Original Request
User asked: "Do you think my codebase could be refactored in a better way? I feel like I have a lot of files scattered over the place. Also pay attention to flux folder structure, does it follow best practices or is there a better way to organize things?"

### Interview Summary
**Key Discussions**:
- Multi-cluster: dev now, production planned — current per-component `overlays/dev` hardcoding would require touching every component to add prod
- Flexible enable/disable: user wants single-line service toggles — current pattern requires navigating multiple nested kustomizations
- Folder merge: user chose canonical `infrastructure/` + `apps/` split (core/security/monitoring → infrastructure/)
- Overlay naming: environment-based (`overlays/dev/`, `overlays/prod/`) not cluster-named
- Wazuh: keep as raw manifests (47 files, migration risk too high)
- SOPS/Age: deferred to later
- 13 commented-out components: keep all, just reorganize

**Research Findings**:
- Official Flux docs + flux2-kustomize-helm-example use `apps/base`, `infrastructure/base`, `clusters/{name}/` pattern
- Well-regarded homelabs (onedr0p, bjw-s) follow same canonical split
- Per-component overlay pattern is valid but blocks environment expansion
- HelmRepository co-located with HelmRelease (current approach) is correct per Flux docs

### Gap Analysis (self-review)
- AGENTS.md files will be stale after restructure → added update task
- CI workflow `kustomize-validate.yml` has hardcoded paths → added verification task
- Running components must not break during restructure → added guardrail
- `clusters/production/` must be clearly marked inactive → will include comment headers

---

## Work Objectives

### Core Objective
Migrate from per-component environment overlays to cluster-driven entrypoints, eliminating hardcoded `dev` paths so adding a production cluster requires only adding `clusters/production/` rather than touching every component.

### Concrete Deliverables
- `kubernetes/infrastructure/` directory with all 17 non-app components (tailscale, reloader, dashboard, keda, kured, netdata, nginx-ingress, prometheus, traefik, wazuh, kyverno, falco, falcosidekick, kubescape, kubebench, policy-reporter, loki-stack)
- `kubernetes/infrastructure/overlays/dev/kustomization.yaml` — unified gate replacing three separate category gates
- `kubernetes/clusters/homelab/kustomization.yaml` — simplified (no redirect layer, direct path refs)
- `kubernetes/clusters/production/` — inactive scaffold
- `infra/flatcar/butane.yaml`, `infra/flatcar/ignition.json`
- `infra/pfsense/pfsense-config.xml`
- `infra/vagrant/powershell.ps1`
- All dead files removed (orphaned secrets/, 5 redirect kustomizations, flux.tf comments, gitea secret.yaml)
- `.gitleaks.toml` with correct allowlist path
- `infra/ansible/roles/wazuh_agent/` (renamed from wazuh-agent)
- `infra/ansible/roles/haproxy_keepalived/` with all `.yaml` extensions
- Updated `AGENTS.md` (root + `kubernetes/` + `infra/`)

### Definition of Done
- [ ] `kustomize build kubernetes/clusters/homelab` exits 0 with no errors
- [ ] `kustomize build kubernetes/infrastructure/overlays/dev` exits 0
- [ ] `kustomize build kubernetes/apps/overlays/dev` exits 0
- [ ] `yamllint -c .yamllint kubernetes/` passes
- [ ] GitHub Actions `kustomize-validate.yml` passes on the branch
- [ ] `ls kubernetes/core kubernetes/security kubernetes/monitoring` returns "No such file"
- [ ] `ls kubernetes/clusters/homelab/apps kubernetes/clusters/homelab/core` returns "No such file" (redirect dirs gone)
- [ ] `ls infra/ansible/roles/` shows `wazuh_agent` (not `wazuh-agent`)

### Must Have
- All currently active components (tailscale, reloader, homepage, wazuh, kyverno, falco, falcosidekick, kubescape, kubebench, policy-reporter, loki-stack) remain active after restructure
- All 13 commented-out components remain available and toggleable after restructure
- `clusters/production/` exists with correct structure, clearly marked as inactive
- Component-level overlays (e.g. `infrastructure/tailscale/overlays/dev/`) preserved — these contain env-specific patches/secrets

### Must NOT Have (Guardrails)
- **DO NOT** modify any Ansible playbook logic or role task files — only renames/moves
- **DO NOT** migrate Wazuh to Helm — keep all 47 raw manifest files exactly as-is, just move the directory
- **DO NOT** enable any currently-commented components
- **DO NOT** add SOPS/Age or any secret encryption infrastructure
- **DO NOT** modify `flux-system/` directory contents
- **DO NOT** change the Flux GitRepository branch (`dev`) or reconciliation intervals
- **DO NOT** update any Helm chart versions while restructuring
- **DO NOT** add `dependsOn` between Flux Kustomizations (separate enhancement, out of scope)
- **DO NOT** delete butane.yaml/ignition.json — move to `infra/flatcar/` (may be useful as reference)
- **DO NOT** touch `secrets/` directory
- **DO NOT** modify README.md

---

## Verification Strategy

> **ZERO HUMAN INTERVENTION** — ALL verification is agent-executed. No exceptions.

### Test Decision
- **Infrastructure exists**: N/A — this is GitOps/IaC, no unit test framework
- **Automated tests**: None — structural changes verified via `kustomize build` + CI
- **Framework**: kustomize CLI + yamllint + GitHub Actions

### QA Policy
Every task includes agent-executed QA scenarios:
- **Kustomize builds**: `kustomize build <path>` — exit code 0, no errors
- **File system assertions**: `ls`, `find` to confirm moves and deletions
- **YAML lint**: `yamllint -c .yamllint <path>`
- **Ansible role verification**: `ansible-lint` or manual structure inspection

---

## Execution Strategy

### Parallel Execution Waves

```
Wave 1 (Start Immediately — independent quick wins, all parallel):
├── Task 1: Fix gitleaks allowlist path bug [quick]
├── Task 2: Remove dead/orphaned files [quick]
├── Task 3: Move root scattered files to infra/ subdirs [quick]
└── Task 4: Fix Ansible naming inconsistencies [quick]

Wave 2 (After Wave 1 — Flux restructure foundation, parallel):
├── Task 5: Move core/ + security/ + monitoring/ → infrastructure/ [unspecified-high]
├── Task 6: Align apps/ overlay structure [quick]
└── Task 7: Scaffold clusters/production/ [quick]

Wave 3 (After Wave 2 — wiring, sequential dependency):
├── Task 8: Create infrastructure/overlays/dev/kustomization.yaml [unspecified-high]
└── Task 9: Update clusters/homelab/ entrypoint (simplify + new paths) [unspecified-high]

Wave 4 (After Wave 3 — docs + CI, parallel):
├── Task 10: Update AGENTS.md files (root + kubernetes/ + infra/) [writing]
└── Task 11: Verify and update CI workflow paths [quick]

Wave FINAL (After ALL tasks — independent review, parallel):
├── Task F1: Plan compliance audit [oracle]
├── Task F2: Full kustomize build + yamllint verification [unspecified-high]
└── Task F3: Scope fidelity check [deep]
```

### Dependency Matrix

| Task | Depends On | Blocks |
|------|-----------|--------|
| 1 | — | — |
| 2 | — | — |
| 3 | — | — |
| 4 | — | — |
| 5 | 1, 2, 3, 4 | 8, 9 |
| 6 | 1, 2, 3, 4 | 9 |
| 7 | 1, 2, 3, 4 | 9 |
| 8 | 5 | 9 |
| 9 | 5, 6, 7, 8 | F1, F2, F3 |
| 10 | 9 | F1 |
| 11 | 9 | F2 |
| F1 | 10 | — |
| F2 | 11 | — |
| F3 | 9 | — |

### Agent Dispatch Summary

- **Wave 1**: Tasks 1-4 → all `quick`
- **Wave 2**: Task 5 → `unspecified-high`, Tasks 6-7 → `quick`
- **Wave 3**: Tasks 8-9 → `unspecified-high`
- **Wave 4**: Task 10 → `writing`, Task 11 → `quick`
- **Wave FINAL**: F1 → `oracle`, F2 → `unspecified-high`, F3 → `deep`

---

## TODOs

- [ ] 1. Fix gitleaks allowlist path bug

  **What to do**:
  - Open `.gitleaks.toml`
  - The current allowlist path is `kubernetes/overlays/dev/` — this path **does not exist** in the repo
  - Actual secret overlay paths follow the pattern: `kubernetes/apps/*/overlays/dev/` and `kubernetes/security/wazuh/overlays/dev/`
  - Replace the broken allowlist with a glob pattern that matches all actual overlay/dev directories: use `"overlays/dev"` as a path substring match (gitleaks supports regex in path allowlist)
  - Verify the fix: check that the secret overlay directories in `kubernetes/` are now correctly covered by the allowlist

  **Must NOT do**:
  - Do not change any other gitleaks rules or thresholds
  - Do not add new scan targets

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Single file, one-line change with clear before/after
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES
  - **Parallel Group**: Wave 1 (with Tasks 2, 3, 4)
  - **Blocks**: Nothing directly; Wave 2 depends on Wave 1 completion as a group
  - **Blocked By**: None

  **References**:
  - `.gitleaks.toml` — current broken config (line with `kubernetes/overlays/dev/`)
  - `kubernetes/apps/homepage/overlays/dev/` — example of actual path that should be covered
  - `kubernetes/security/wazuh/overlays/dev/` — another actual path to cover
  - Gitleaks docs on `[allowlist]` path patterns: https://github.com/gitleaks/gitleaks/blob/master/config/gitleaks.toml

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Allowlist path is valid and matches real directories
    Tool: Bash
    Steps:
      1. cat .gitleaks.toml | grep -A5 allowlist
      2. Assert the path pattern matches something like "overlays/dev" (not a non-existent absolute path)
      3. ls kubernetes/apps/homepage/overlays/dev/ → confirm this real path would be matched
    Expected Result: gitleaks allowlist contains a pattern that references existing overlay/dev directories
    Evidence: .sisyphus/evidence/task-1-gitleaks-allowlist.txt
  ```

  **Commit**: YES (group with Task 2)
  - Message: `fix: correct gitleaks allowlist to reference existing overlay paths`
  - Files: `.gitleaks.toml`

- [ ] 2. Remove dead and orphaned files

  **What to do**:
  - Delete `kubernetes/clusters/homelab/secrets/` directory entirely (kustomization.yaml inside references `../../../secrets/dev` which doesn't exist; the directory is also not referenced by its parent kustomization)
  - Delete `kubernetes/clusters/kustomization.yaml` (never used by Flux — Flux targets `clusters/homelab/` directly)
  - Delete `kubernetes/core/kustomization.yaml` (dead redirect to `overlays/dev`, never invoked)
  - Delete `kubernetes/apps/kustomization.yaml` (same — dead redirect)
  - Delete `kubernetes/security/kustomization.yaml` (same — dead redirect)
  - Delete `kubernetes/monitoring/kustomization.yaml` (same — dead redirect)
  - Delete `kubernetes/apps/gitea/base/secret.yaml` (file is entirely commented out — 10 lines of `#`)
  - In `infra/terraform/flux.tf`: either delete the file or, if other tf files depend on its structure, leave a one-line comment explaining it was abandoned. Prefer deletion since `flux.tf` references are entirely self-contained.
  - Delete `CONTEXT.md` from repo root (exact duplicate of content already in AGENTS.md + README.md)

  **Must NOT do**:
  - Do not delete `infra/ansible/run-tailscale-agent.sh` — this is a minor convenience script but not dead (skip this one)
  - Do not touch any files inside `infra/terraform/` other than `flux.tf`
  - Do not delete the `secrets/` directory at repo root (gitignored, used at runtime)

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Pure deletion task, no logic changes
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES
  - **Parallel Group**: Wave 1 (with Tasks 1, 3, 4)
  - **Blocks**: Nothing directly
  - **Blocked By**: None

  **References**:
  - `kubernetes/clusters/homelab/kustomization.yaml` — confirm `secrets/` is NOT in its resources list before deleting
  - `kubernetes/clusters/homelab/secrets/kustomization.yaml` — the orphaned file
  - `infra/terraform/` directory listing — understand what other .tf files exist before deleting flux.tf

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Dead files are gone, repo root is cleaner
    Tool: Bash
    Steps:
      1. ls kubernetes/clusters/homelab/secrets 2>&1 → expect "No such file or directory"
      2. ls kubernetes/clusters/kustomization.yaml 2>&1 → expect "No such file or directory"
      3. ls kubernetes/{core,apps,security,monitoring}/kustomization.yaml 2>&1 → all "No such file"
      4. ls kubernetes/apps/gitea/base/secret.yaml 2>&1 → expect "No such file or directory"
      5. ls CONTEXT.md 2>&1 → expect "No such file or directory"
    Expected Result: All 9 targets deleted, exit confirms absence
    Evidence: .sisyphus/evidence/task-2-dead-files-removed.txt

  Scenario: Remaining files are intact
    Tool: Bash
    Steps:
      1. ls kubernetes/clusters/homelab/kustomization.yaml → confirm still exists
      2. ls kubernetes/core/tailscale/ → confirm component dirs still intact
      3. ls infra/terraform/main.tf → confirm other terraform files untouched
    Expected Result: No collateral deletions
    Evidence: .sisyphus/evidence/task-2-intact-check.txt
  ```

  **Commit**: YES (group with Task 1)
  - Message: `fix: correct gitleaks allowlist to reference existing overlay paths`
  - Files: `.gitleaks.toml`, `CONTEXT.md`, `kubernetes/clusters/homelab/secrets/`, `kubernetes/clusters/kustomization.yaml`, `kubernetes/{core,apps,security,monitoring}/kustomization.yaml`, `kubernetes/apps/gitea/base/secret.yaml`, `infra/terraform/flux.tf`

---

## Final Verification Wave

- [ ] 3. Move scattered root files to infra/ subdirectories

  **What to do**:
  - Create `infra/flatcar/` directory and move `butane.yaml` + `ignition.json` into it
  - Create `infra/pfsense/` directory and move `pfsense-config.xml` into it
  - Move `powershell.ps1` into `infra/vagrant/` (the vagrant helpers directory already exists)
  - After each move, verify the file is no longer at the root

  **Must NOT do**:
  - Do not delete these files — they may be useful references
  - Do not modify file contents, only move them
  - Do not touch `infra/Vagrantfile` or `infra/vagrant/config/` or `infra/vagrant/vms/`

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Pure filesystem moves, no content changes
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES
  - **Parallel Group**: Wave 1 (with Tasks 1, 2, 4)
  - **Blocks**: Nothing
  - **Blocked By**: None

  **References**:
  - `infra/vagrant/` — destination for powershell.ps1 (confirm this dir exists first)
  - `butane.yaml` — Flatcar Linux kubeadm config (alternative to K3s — useful as reference)
  - `ignition.json` — compiled from butane.yaml

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Files moved to correct infra/ subdirs
    Tool: Bash
    Steps:
      1. ls infra/flatcar/butane.yaml → confirm exists
      2. ls infra/flatcar/ignition.json → confirm exists
      3. ls infra/pfsense/pfsense-config.xml → confirm exists
      4. ls infra/vagrant/powershell.ps1 → confirm exists
      5. ls butane.yaml pfsense-config.xml powershell.ps1 2>&1 → all "No such file" at root
    Expected Result: All 4 files moved, root is clear
    Evidence: .sisyphus/evidence/task-3-files-moved.txt
  ```

  **Commit**: YES (standalone)
  - Message: `chore: move scattered root files to infra/ subdirectories`
  - Files: `butane.yaml` → `infra/flatcar/`, `ignition.json` → `infra/flatcar/`, `pfsense-config.xml` → `infra/pfsense/`, `powershell.ps1` → `infra/vagrant/`

- [ ] 4. Fix Ansible naming inconsistencies

  **What to do**:
  - **Role rename**: rename `infra/ansible/roles/wazuh-agent/` → `infra/ansible/roles/wazuh_agent/` (kebab to snake_case, matching all other 9 roles)
  - **File extension fix**: in `infra/ansible/roles/haproxy_keepalived/`, rename all `.yml` files to `.yaml`:
    - Find all `.yml` files in that role: `find infra/ansible/roles/haproxy_keepalived -name "*.yml"`
    - Rename each one to `.yaml`
  - **Also rename**: `infra/terraform/ansible_control_node_cloud_init.yml` → `.yaml`
  - **Update any references**: check if any playbook or the `Makefile` references `roles/wazuh-agent` by name — update those references too
  - Ansible auto-discovers roles by directory name, so renaming `wazuh-agent` → `wazuh_agent` will require updating any `roles:` sections in playbooks that reference it

  **Must NOT do**:
  - Do not modify task logic inside any role's `tasks/` directory
  - Do not rename `.github/workflows/*.yml` — GitHub Actions convention is `.yml`
  - Do not rename Wazuh upstream config files in `kubernetes/security/wazuh/` that use `.yml` (those are upstream artifacts)

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Renames + grep-and-replace for role references
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES
  - **Parallel Group**: Wave 1 (with Tasks 1, 2, 3)
  - **Blocks**: Nothing
  - **Blocked By**: None

  **References**:
  - `infra/ansible/roles/wazuh-agent/` — the role to rename
  - `infra/ansible/playbooks/wazuh-agent.yaml` — likely references the role by name, needs update
  - `infra/ansible/roles/haproxy_keepalived/` — all `.yml` files need renaming
  - `infra/ansible/roles/` listing — confirm snake_case convention across all other roles

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Ansible roles use consistent naming
    Tool: Bash
    Steps:
      1. ls infra/ansible/roles/ → confirm wazuh_agent present, wazuh-agent absent
      2. find infra/ansible/roles/haproxy_keepalived -name "*.yml" → expect empty output
      3. find infra/ansible/roles/haproxy_keepalived -name "*.yaml" → expect files listed
      4. grep -r "wazuh-agent" infra/ansible/playbooks/ → expect empty (all refs updated)
    Expected Result: All roles snake_case, haproxy_keepalived uses .yaml
    Evidence: .sisyphus/evidence/task-4-ansible-naming.txt
  ```

  **Commit**: YES (standalone)
  - Message: `fix: normalize ansible role naming to snake_case and yaml extension`
  - Files: `infra/ansible/roles/wazuh-agent/` → `infra/ansible/roles/wazuh_agent/`, `infra/ansible/roles/haproxy_keepalived/*.yml` → `*.yaml`, `infra/terraform/ansible_control_node_cloud_init.yml` → `.yaml`, any playbook referencing `wazuh-agent`

- [ ] 5. Move core/ + security/ + monitoring/ components into infrastructure/

  **What to do**:
  - Create `kubernetes/infrastructure/` directory
  - Move all component directories from `kubernetes/core/` into `kubernetes/infrastructure/`:
    - tailscale, reloader, dashboard, keda, kured, netdata, nginx-ingress, prometheus, traefik
  - Move all component directories from `kubernetes/security/` into `kubernetes/infrastructure/`:
    - wazuh, kyverno, falco, falcosidekick, kubescape, kubebench, policy-reporter
  - Move all component directories from `kubernetes/monitoring/` into `kubernetes/infrastructure/`:
    - loki-stack
  - After moves, delete the now-empty `kubernetes/core/`, `kubernetes/security/`, `kubernetes/monitoring/` directories (including their now-orphaned `overlays/dev/kustomization.yaml` files, which will be replaced by Task 8)
  - **CRITICAL**: For each component, verify the component's internal kustomization files use relative paths (`../base`) not absolute paths — these will still work after the parent directory changes
  - Wazuh: move the ENTIRE `wazuh/` directory including all 47 files, subdirectories, certs, scripts — do not modify any file inside it

  **Must NOT do**:
  - Do not modify any file INSIDE any component directory (only move the directory itself)
  - Do not delete component `overlays/dev/` directories — they contain env-specific patches/secrets
  - Do not move the `kubernetes/apps/` directory — it stays where it is
  - Do not create `infrastructure/overlays/dev/kustomization.yaml` yet (that's Task 8)

  **Recommended Agent Profile**:
  - **Category**: `unspecified-high`
    - Reason: 17 components to move, must verify internal kustomization relative paths remain valid after parent dir change
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES (with Tasks 6 and 7)
  - **Parallel Group**: Wave 2
  - **Blocks**: Tasks 8 and 9
  - **Blocked By**: Tasks 1, 2, 3, 4 (Wave 1 must complete first)

  **References**:
  - `kubernetes/core/tailscale/overlays/dev/kustomization.yaml` — example of component overlay to verify relative paths
  - `kubernetes/core/tailscale/base/kustomization.yaml` — example of component base
  - `kubernetes/security/wazuh/` — the 47-file component to move (entire tree, untouched)
  - `kubernetes/core/overlays/dev/kustomization.yaml` — the category gate (will be replaced in Task 8, delete after move)
  - `kubernetes/security/overlays/dev/kustomization.yaml` — same
  - `kubernetes/monitoring/overlays/dev/kustomization.yaml` — same

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: All 17 components exist under infrastructure/
    Tool: Bash
    Steps:
      1. ls kubernetes/infrastructure/ → expect: tailscale, reloader, dashboard, keda, kured, netdata, nginx-ingress, prometheus, traefik, wazuh, kyverno, falco, falcosidekick, kubescape, kubebench, policy-reporter, loki-stack
      2. ls kubernetes/core 2>&1 → expect "No such file or directory"
      3. ls kubernetes/security 2>&1 → expect "No such file or directory"
      4. ls kubernetes/monitoring 2>&1 → expect "No such file or directory"
      5. kustomize build kubernetes/infrastructure/tailscale/base → expect: exits 0
      6. kustomize build kubernetes/infrastructure/wazuh/base → expect: exits 0 (Wazuh raw manifests still valid)
    Expected Result: All components moved, old dirs gone, individual component builds still work
    Evidence: .sisyphus/evidence/task-5-infrastructure-move.txt

  Scenario: Wazuh directory fully intact after move
    Tool: Bash
    Steps:
      1. find kubernetes/infrastructure/wazuh -type f | wc -l → expect: ~47 files
      2. ls kubernetes/infrastructure/wazuh/base/certs/ → expect: cert generation scripts still present
    Expected Result: Wazuh directory structure preserved exactly
    Evidence: .sisyphus/evidence/task-5-wazuh-intact.txt
  ```

  **Commit**: Part of larger Wave 2-3 commit
  - Message: `refactor(kubernetes): migrate to infrastructure/+apps/ canonical Flux structure`

- [ ] 6. Align apps/ overlay structure

  **What to do**:
  - Inspect `kubernetes/apps/overlays/dev/kustomization.yaml` — verify it references components correctly as `../../{app-name}/overlays/dev` (relative from `apps/overlays/dev/`)
  - Inspect each app's `overlays/dev/kustomization.yaml` to ensure relative paths to `../../base` are correct
  - This is mostly a verification task — apps/ already has the right structure. Make any corrections if paths are wrong.
  - No directory moves needed for apps — the `apps/` directory stays in place

  **Must NOT do**:
  - Do not enable any commented-out apps
  - Do not restructure the apps component directories

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Verification + minor corrections only
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES (with Tasks 5 and 7)
  - **Parallel Group**: Wave 2
  - **Blocks**: Task 9
  - **Blocked By**: Tasks 1, 2, 3, 4

  **References**:
  - `kubernetes/apps/overlays/dev/kustomization.yaml` — current gate
  - `kubernetes/apps/homepage/overlays/dev/kustomization.yaml` — sample component overlay

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: apps/overlays/dev builds correctly
    Tool: Bash
    Steps:
      1. kustomize build kubernetes/apps/overlays/dev → exits 0
      2. kustomize build kubernetes/apps/overlays/dev | grep "kind: Deployment" | head -5 → shows homepage resources
    Expected Result: Build succeeds, homepage resources present
    Evidence: .sisyphus/evidence/task-6-apps-overlay.txt
  ```

  **Commit**: Part of larger Wave 2-3 commit

- [ ] 7. Scaffold clusters/production/ directory

  **What to do**:
  - Create `kubernetes/clusters/production/` directory
  - Create `kubernetes/clusters/production/kustomization.yaml` with the same structure as `clusters/homelab/kustomization.yaml` BUT:
    - Reference `../../infrastructure/overlays/prod` and `../../apps/overlays/prod` (future paths)
    - Add a prominent comment block at the top: `# INACTIVE - Production cluster scaffold. Overlays/prod paths do not yet exist. Activate by creating infrastructure/overlays/prod/ and apps/overlays/prod/ and pointing a new Flux GitRepository + Kustomization CR here.`
  - Create empty placeholder directories with `.gitkeep`:
    - `kubernetes/infrastructure/overlays/prod/.gitkeep`
    - `kubernetes/apps/overlays/prod/.gitkeep`
  - Do NOT create a `flux-system/` inside `clusters/production/` — that gets bootstrapped separately when the cluster is ready

  **Must NOT do**:
  - Do not create any Flux Kustomization CRs or GitRepository CRs for production — they don't exist yet
  - Do not reference any production paths from the homelab cluster entrypoint

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Creating empty scaffold files with clear comments
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES (with Tasks 5 and 6)
  - **Parallel Group**: Wave 2
  - **Blocks**: Task 9 (holistically, as part of Wave 2 completion)
  - **Blocked By**: Tasks 1, 2, 3, 4

  **References**:
  - `kubernetes/clusters/homelab/kustomization.yaml` — template to model production scaffold after
  - Official Flux multi-cluster docs: https://fluxcd.io/flux/guides/repository-structure/

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Production scaffold exists with inactive marker
    Tool: Bash
    Steps:
      1. ls kubernetes/clusters/production/kustomization.yaml → expect: exists
      2. grep "INACTIVE" kubernetes/clusters/production/kustomization.yaml → expect: comment found
      3. ls kubernetes/infrastructure/overlays/prod/.gitkeep → expect: exists
      4. ls kubernetes/apps/overlays/prod/.gitkeep → expect: exists
    Expected Result: Scaffold present, clearly marked inactive
    Evidence: .sisyphus/evidence/task-7-production-scaffold.txt
  ```

  **Commit**: Part of larger Wave 2-3 commit

- [ ] 8. Create unified infrastructure/overlays/dev/kustomization.yaml

  **What to do**:
  - Create `kubernetes/infrastructure/overlays/dev/` directory
  - Create `kubernetes/infrastructure/overlays/dev/kustomization.yaml` that merges the content of the three now-deleted category gates:
    - Former `kubernetes/core/overlays/dev/kustomization.yaml` (had: tailscale ACTIVE, reloader ACTIVE, rest commented)
    - Former `kubernetes/security/overlays/dev/kustomization.yaml` (had: all 7 security tools ACTIVE)
    - Former `kubernetes/monitoring/overlays/dev/kustomization.yaml` (had: loki-stack ACTIVE)
  - The merged file lists ALL infrastructure components in a logical order with sections:
    ```yaml
    # --- Core Infrastructure ---
    - ../../tailscale/overlays/dev
    - ../../reloader/overlays/dev
    # - ../../dashboard/overlays/dev     # commented
    # ... rest of core
    # --- Security ---
    - ../../wazuh/overlays/dev
    - ../../kyverno/overlays/dev
    # ... all 7 security tools
    # --- Monitoring ---
    - ../../loki-stack/overlays/dev
    ```
  - The path from `infrastructure/overlays/dev/` to a component is `../../{component}/overlays/dev` — verify this is correct relative to the new location
  - Preserve all existing active/commented state exactly — nothing gets newly enabled or disabled

  **Must NOT do**:
  - Do not enable any currently-commented components
  - Do not add or remove any components from the list
  - Do not change component-level overlay files

  **Recommended Agent Profile**:
  - **Category**: `unspecified-high`
    - Reason: Must correctly merge 3 separate component lists, verify all relative paths resolve, ensure active/commented state preserved exactly
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: NO — depends on Task 5
  - **Parallel Group**: Wave 3
  - **Blocks**: Task 9
  - **Blocked By**: Task 5

  **References**:
  - Former `kubernetes/core/overlays/dev/kustomization.yaml` — component list (now deleted, use git history or reconstruct from infrastructure/ component dirs)
  - Former `kubernetes/security/overlays/dev/kustomization.yaml` — all 7 security components
  - Former `kubernetes/monitoring/overlays/dev/kustomization.yaml` — loki-stack
  - `kubernetes/infrastructure/tailscale/overlays/dev/` — confirm this path exists after Task 5

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Unified overlay builds with exactly the same active components
    Tool: Bash
    Steps:
      1. kustomize build kubernetes/infrastructure/overlays/dev → exits 0
      2. kustomize build kubernetes/infrastructure/overlays/dev | grep "namespace:" | sort -u → expect namespaces: tailscale, reloader, wazuh, kyverno, falco, falcosidekick, kubescape, kube-bench, policy-reporter, loki-stack (the 11 active components)
      3. grep -v "^#" kubernetes/infrastructure/overlays/dev/kustomization.yaml | grep -c "overlays/dev" → expect: 11 (one per active component)
    Expected Result: 11 active components, build succeeds
    Evidence: .sisyphus/evidence/task-8-unified-overlay.txt

  Scenario: Commented components are still listed (not deleted)
    Tool: Bash
    Steps:
      1. grep -c "^#" kubernetes/infrastructure/overlays/dev/kustomization.yaml → expect: at least 8 commented lines (the inactive core components)
    Expected Result: Commented components still present for easy toggling
    Evidence: .sisyphus/evidence/task-8-commented-components.txt
  ```

  **Commit**: Part of larger Wave 2-3 commit

- [ ] 9. Update clusters/homelab/ entrypoint

  **What to do**:
  - Update `kubernetes/clusters/homelab/kustomization.yaml`:
    - Remove the now-dead resource entries for `apps/`, `core/`, `security/`, `monitoring/` subdirs (those redirect kustomizations are gone)
    - Replace with direct path references:
      ```yaml
      resources:
        - flux-system
        - ../../infrastructure/overlays/dev
        - ../../apps/overlays/dev
      ```
    - Keep `flux-system` entry as-is
  - Delete the now-unused redirect subdirectories inside `clusters/homelab/`:
    - `kubernetes/clusters/homelab/apps/` (contains only a redirect kustomization)
    - `kubernetes/clusters/homelab/core/` (contains only a redirect kustomization)
    - `kubernetes/clusters/homelab/security/` (contains only a redirect kustomization)
    - `kubernetes/clusters/homelab/monitoring/` (contains only a redirect kustomization)
  - Verify the postBuild substitution block in the Flux Kustomization CR (`flux-system/kustomization.yaml`) still works — it substitutes `DOMAIN` from a ConfigMap; this is unaffected by the restructure

  **Must NOT do**:
  - Do not modify `flux-system/gitrepository.yaml`, `flux-system/kustomization.yaml`, or `flux-system/fluxInstance.yaml`
  - Do not change sync intervals, branches, or prune settings

  **Recommended Agent Profile**:
  - **Category**: `unspecified-high`
    - Reason: Must verify the new paths correctly resolve via kustomize build — a wrong relative path would break Flux reconciliation
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: NO — depends on Tasks 5, 6, 7, 8
  - **Parallel Group**: Wave 3 (sequential after Task 8)
  - **Blocks**: Tasks 10, 11, F1, F2, F3
  - **Blocked By**: Tasks 5, 6, 7, 8

  **References**:
  - `kubernetes/clusters/homelab/kustomization.yaml` — the file to update
  - `kubernetes/clusters/homelab/flux-system/kustomization.yaml` — postBuild substitution (do not touch)
  - `kubernetes/infrastructure/overlays/dev/kustomization.yaml` — new target path (created in Task 8)
  - `kubernetes/apps/overlays/dev/kustomization.yaml` — other new target path

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: Full cluster build succeeds with new entrypoint
    Tool: Bash
    Steps:
      1. kustomize build kubernetes/clusters/homelab → exits 0
      2. kustomize build kubernetes/clusters/homelab | wc -l → should produce substantial output (hundreds of lines for all active resources)
      3. kustomize build kubernetes/clusters/homelab | grep "kind: HelmRelease" | wc -l → expect at least 9 (tailscale, reloader, kyverno, falco, falcosidekick, kubescape, policy-reporter, loki-stack + homepage Helm if any)
      4. ls kubernetes/clusters/homelab/{apps,core,security,monitoring} 2>&1 → all "No such file or directory"
    Expected Result: Build succeeds, redirect dirs gone, all active resources present
    Evidence: .sisyphus/evidence/task-9-cluster-entrypoint.txt

  Scenario: flux-system directory is unchanged
    Tool: Bash
    Steps:
      1. ls kubernetes/clusters/homelab/flux-system/ → expect: gitrepository.yaml, kustomization.yaml, fluxInstance.yaml
      2. grep "branch: dev" kubernetes/clusters/homelab/flux-system/gitrepository.yaml → confirm unchanged
    Expected Result: flux-system unchanged
    Evidence: .sisyphus/evidence/task-9-flux-system-intact.txt
  ```

  **Commit**: YES (Wave 2-3 group)
  - Message: `refactor(kubernetes): migrate to infrastructure/+apps/ canonical Flux structure`
  - Files: all kubernetes/ changes from Tasks 5-9

- [ ] 10. Update AGENTS.md files

  **What to do**:
  - Update `AGENTS.md` at repo root:
    - Update the STRUCTURE section to show the new layout (infrastructure/ instead of core/security/monitoring/, clusters/homelab/ + clusters/production/)
    - Update the WHERE TO LOOK table (paths have changed)
    - Update COMMANDS section if any paths referenced there changed
    - Remove references to `core/`, `security/`, `monitoring/` as top-level dirs
    - Add note about `clusters/production/` scaffold
    - Update the ANTI-PATTERNS section to remove the stale gitleaks note (it's fixed now)
    - Update the NOTES section (active components note should reflect new paths)
  - Update `kubernetes/AGENTS.md`:
    - Reflect new directory structure
    - Update any path references
  - Update `infra/AGENTS.md` (if it exists):
    - Reflect role renames (wazuh_agent, haproxy_keepalived extension fix)
    - Note infra/flatcar/ and infra/pfsense/ new directories

  **Must NOT do**:
  - Do not rewrite README.md
  - Do not add new sections that weren't there — only update paths and structure descriptions
  - Do not change the format/style of AGENTS.md — keep the existing table structure

  **Recommended Agent Profile**:
  - **Category**: `writing`
    - Reason: Documentation update requiring accurate reflection of new structure
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES (with Task 11)
  - **Parallel Group**: Wave 4
  - **Blocks**: F1
  - **Blocked By**: Task 9

  **References**:
  - `AGENTS.md` — the file to update (read it first to understand current content)
  - `kubernetes/AGENTS.md` — secondary file
  - `infra/AGENTS.md` — tertiary file
  - The new directory structure (outcome of Tasks 3-9) as the source of truth

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: AGENTS.md reflects new structure
    Tool: Bash
    Steps:
      1. grep -c "infrastructure/" AGENTS.md → expect: at least 3 references (new dir)
      2. grep "core/" AGENTS.md | grep -v "kubernetes.core\|community.core\|flux" → expect: 0 (no old path refs)
      3. grep "security/" AGENTS.md → expect: only non-path references (no kubernetes/security/ paths)
      4. grep "production" AGENTS.md → expect: at least 1 reference to clusters/production/
    Expected Result: AGENTS.md accurately describes new structure
    Evidence: .sisyphus/evidence/task-10-agents-updated.txt
  ```

  **Commit**: YES (standalone)
  - Message: `docs: update AGENTS.md for new repository structure`
  - Files: `AGENTS.md`, `kubernetes/AGENTS.md`, `infra/AGENTS.md`

- [ ] 11. Verify and update CI workflow paths

  **What to do**:
  - Read `.github/workflows/kustomize-validate.yml` — identify any hardcoded paths that reference `kubernetes/core/`, `kubernetes/security/`, `kubernetes/monitoring/`
  - Update those paths to reference the new locations (e.g., `kubernetes/infrastructure/`)
  - Also check `.github/workflows/kubesec.yml` and `.github/workflows/trivy.yml` for any hardcoded paths
  - Check `.github/workflows/yaml-lint.yml` for any path exclusions that might reference old paths
  - If any workflow referenced `kubernetes/overlays/dev/` (the now-correct gitleaks path was wrong, CI might have wrong paths too) — fix those

  **Must NOT do**:
  - Do not change CI trigger conditions (on: push, on: pull_request)
  - Do not add new CI workflows
  - Do not change scan thresholds or severity levels

  **Recommended Agent Profile**:
  - **Category**: `quick`
    - Reason: Read 4-6 workflow files, update path strings
  - **Skills**: none needed

  **Parallelization**:
  - **Can Run In Parallel**: YES (with Task 10)
  - **Parallel Group**: Wave 4
  - **Blocks**: F2
  - **Blocked By**: Task 9

  **References**:
  - `.github/workflows/kustomize-validate.yml` — most likely to have hardcoded k8s paths
  - `.github/workflows/kubesec.yml`
  - `.github/workflows/trivy.yml`
  - `.github/workflows/yaml-lint.yml`
  - `.github/workflows/checkov.yml`
  - `.github/workflows/gitleaks.yml`

  **Acceptance Criteria**:

  **QA Scenarios**:
  ```
  Scenario: No CI workflows reference deleted paths
    Tool: Bash
    Steps:
      1. grep -r "kubernetes/core\|kubernetes/security\|kubernetes/monitoring" .github/workflows/ → expect: empty output
      2. grep -r "kubernetes/infrastructure\|kubernetes/apps\|kubernetes/clusters" .github/workflows/ | head -10 → confirm new paths present where applicable
    Expected Result: All CI workflow paths reference the new structure
    Evidence: .sisyphus/evidence/task-11-ci-paths.txt
  ```

  **Commit**: YES (group with Task 10)
  - Message: `docs: update AGENTS.md for new repository structure`
  - Files: `.github/workflows/*.yml` (updated ones), `AGENTS.md` files

---

## Final Verification Wave

- [ ] F1. **Plan Compliance Audit** — `oracle` — `oracle`
  Read the plan end-to-end. Verify every "Must Have" is present (check directory structure with `ls`, run `kustomize build` on key paths). For every "Must NOT Have": search codebase for forbidden patterns (Wazuh Helm release, SOPS configs, enabled commented components). Confirm `clusters/production/` exists and is inactive. Verify AGENTS.md files updated.
  Output: `Must Have [N/N] | Must NOT Have [N/N] | Tasks [N/N] | VERDICT: APPROVE/REJECT`

- [ ] F2. **Full Kustomize Build + Lint Verification** — `unspecified-high`
  Run: `kustomize build kubernetes/clusters/homelab`, `kustomize build kubernetes/infrastructure/overlays/dev`, `kustomize build kubernetes/apps/overlays/dev`. Run `yamllint -c .yamllint kubernetes/`. Check that `kubernetes/core`, `kubernetes/security`, `kubernetes/monitoring` no longer exist. Check that redirect kustomizations are gone. Confirm all 11 active components are still present in the build output.
  Output: `Build [PASS/FAIL per path] | Lint [PASS/FAIL] | Old dirs [GONE/PRESENT] | Active components [N/11] | VERDICT`

- [ ] F3. **Scope Fidelity Check** — `deep`
  For each task: read "What to do", inspect actual file changes (git diff or ls). Verify no playbook logic was touched. Verify Wazuh files are untouched (only moved). Verify no components were accidentally enabled. Verify no SOPS infrastructure added. Verify flux-system/ unchanged. Check for unaccounted file changes.
  Output: `Tasks [N/N compliant] | Forbidden touches [CLEAN/N issues] | VERDICT`

---

## Commit Strategy

- **Wave 1**: `fix: correct gitleaks allowlist path and remove dead orphaned files` — `.gitleaks.toml`, `kubernetes/clusters/homelab/secrets/`
- **Wave 1 continued**: `chore: move scattered root files to infra/ subdirs` — butane/ignition, pfsense, powershell
- **Wave 1 continued**: `fix: normalize ansible role naming and file extensions` — wazuh_agent rename, haproxy_keepalived .yml→.yaml
- **Wave 2-3**: `refactor(kubernetes): migrate to infrastructure/+apps/ canonical Flux structure` — all kubernetes/ restructure
- **Wave 4**: `docs: update AGENTS.md for new repository structure` — AGENTS.md files

---

## Success Criteria

### Verification Commands
```bash
kustomize build kubernetes/clusters/homelab         # Expected: no errors, all resources listed
kustomize build kubernetes/infrastructure/overlays/dev  # Expected: no errors
kustomize build kubernetes/apps/overlays/dev        # Expected: no errors
yamllint -c .yamllint kubernetes/                   # Expected: no violations
ls kubernetes/core 2>&1                             # Expected: "No such file or directory"
ls kubernetes/security 2>&1                         # Expected: "No such file or directory"
ls kubernetes/monitoring 2>&1                       # Expected: "No such file or directory"
ls infra/ansible/roles/wazuh_agent                  # Expected: directory exists
ls infra/flatcar/butane.yaml                        # Expected: file exists
```

### Final Checklist
- [ ] All 11 active components still reconciled after restructure
- [ ] 13 commented-out components still available in infrastructure/overlays/dev and apps/overlays/dev
- [ ] `clusters/production/` scaffolded with clear "inactive" markers
- [ ] Zero dead redirect kustomization files remaining
- [ ] Gitleaks allowlist references paths that actually exist
- [ ] AGENTS.md describes new structure accurately
- [ ] CI kustomize-validate workflow passes
