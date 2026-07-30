# Agentic dev workflow for the homelab (research & decision)

**Status:** Direction agreed, not yet built. Plan is to **self-host** an agentic pipeline
(chat → GitHub issue → agent implements → agent reviews → **human merges** → Flux deploys) on the homelab,
independent of the company-managed Cursor subscription. Start on paid LLM APIs, move to local models later.

**Date:** 2026-07-11 · **Context:** design discussion, no code yet. This note captures the reasoning so we
don't re-litigate it.

## Goal

Talk to an AI agent (from anywhere, incl. phone) to discuss/plan a feature → a **GitHub issue** is created
with a description → an agent **picks up the issue, implements it, opens a PR** → a **second agent reviews**
the PR → **a human approves and merges** → Flux deploys per the normal `dev` workflow.

## North-star vision & scope · added 2026-07-30

**Main goal:** a self-hosted AI that helps me **build and operate the homelab itself**, and then **build and
run other projects hosted inside the homelab** — working across all of them.

**Two expanding scopes:**

1. **Project zero — the homelab platform.** The AI helps build/operate the cluster, infra, and services (this
   repo). Covered by the pipeline + whole-server sections below.
2. **Projects on the platform.** Once git and app hosting live in the homelab, the AI works on *arbitrary
   projects* hosted there — each with its own repo, its own deploy target in the cluster, and the same
   issue → PR → review → deploy loop.

**Git hosting — Gitea as the primary hub:** self-hosted **Gitea** (already scaffolded as a commented app in
`apps/gitea/`) becomes the primary git host for all projects, and **eventually this homelab repo migrates from
GitHub to Gitea** too. Until that migration, GitHub remains project-zero's host.

**Implied platform pieces (roughly in order):**

- **Gitea** live and hardened as the hub (project-zero + future projects).
- **In-cluster CI runners** (Gitea Actions) driving the agent loop. **Consequence:** with git *inside* the
  homelab, the inbound-webhook problem disappears — Gitea, its runners, and Flux are all on the private
  network, so no Tailscale Funnel / pull-based-runner workaround is needed for internal repos (supersedes part
  of the "Trigger path" decision once repos live on Gitea).
- **App-hosting pattern:** a new project = new Gitea repo + new `apps/<project>/` overlay reconciled by Flux
  (same `base/overlays/dev` convention already used).
- **Per-project onboarding** convention so the AI can create a new project (repo + skeleton + deploy overlay +
  pipeline wiring) repeatably.

**Separation still applies (see Multi-domain discussion):** "projects" is a second isolation axis on top of
personal/finance/work/homelab — each hosted project gets its own repo, credentials, and deploy namespace;
capability stays scoped per project.

## Hard constraints (decided)

1. **Deploy-on-push to `dev`; PRs go to `main`.** Flux permanently tracks `dev`, so **pushing to `dev`
   deploys** — both humans **and the AI** push directly to `dev` (no PR gate into `dev`). There is **no
   pre-deploy human gate** by design (speed over gating on a solo, revert-friendly homelab); the safety net is
   **CI-as-signal + `git revert` + Flux self-heal**. **PRs go `dev → main`** to promote a reviewed, stable
   snapshot (`main` = default branch, **not deployed**). `flux-set-branch` stays a rare escape hatch; never
   wire it into automation. ⚠️ Consequence: the AI auto-deploys — **accepted risk** (revised 2026-07-30; this
   supersedes the original "human merge gate is mandatory" constraint). See Branching model +
   `.cursor/rules/git-workflow.mdc`.
2. **Do NOT use the company-managed Cursor subscription for this private project.** On a company/team plan,
   service-account keys, usage, and agent activity are visible to the org admin, may violate acceptable-use,
   and the org can rotate/revoke keys (breaking the automation). Keep personal and work credentials separate.
3. **Start paid, go local later.** Begin with paid LLM APIs (Anthropic/OpenAI); switch to local models
   (Ollama / vLLM) once GPU hardware is available.
4. **Self-hosted on the existing K3s homelab**, reachable from anywhere via Tailscale + a phone client.

## Key architectural decisions

### Put a model-abstraction layer in front of everything (LiteLLM)

Run a **LiteLLM proxy** in the cluster; point every agent at it instead of at a provider directly. Then
"start paid → go local later" is a one-line config change on the proxy, invisible to the agents.

```
agents ──▶ LiteLLM proxy (K3s) ──▶ Anthropic/OpenAI today
                                └─▶ Ollama / vLLM later
```

This is why **model-agnostic tools are preferred** — it keeps the local-model path first-class.

### Trigger path: self-hosted GitHub Actions runner (pull-based)

The homelab is private behind Tailscale, but **GitHub webhooks need a public inbound endpoint**. Avoid
opening an inbound hole by using a **self-hosted GitHub Actions runner inside K3s** — it dials out to GitHub
(pull-based), so no public endpoint. This also mirrors the repo's existing 6 CI workflows.
Alternatives considered: Tailscale Funnel (expose only a webhook receiver), or polling the GitHub API on a
CronJob. Runner is preferred.

**Note (2026-07-30):** this only matters once the *builder* runs **inside** the homelab. The **Phase 0 MVP**
(below) uses the managed **Claude Code GitHub Action on GitHub-hosted runners** — no self-hosted runner, no
inbound endpoint, nothing hosted at home. Self-hosted runners / internal triggers become relevant at Phase 2
(self-host the builder) and are largely mooted once git moves to **Gitea** (internal, see North-star vision).

## Layered architecture (target)

```
L1  Interface (talk from anywhere)   Hermes Agent / OpenClaw  (or Cursor mobile / Slack)
L2  Orchestration + governance       Hermes/OpenClaw, OR kagent (K8s-native runtime: CRDs, HITL, OTel)
L3  Coding engine (issue → PR)       Aider / OpenHands / Claude Code / Codex
L4  Model backend                    LiteLLM → Anthropic/OpenAI now → Ollama/vLLM later
L5  CI + gate                        self-hosted Actions runner · human merge · Flux deploy
```

## Tool glossary (quick refresher) · added 2026-07-28

**Model layer (L4) — what generates text**
- **OpenRouter** — *hosted* API reselling 100+ models (Anthropic/OpenAI/Llama/…) behind **one key + one
  endpoint**. Top up credit, pick a model by name. Easiest "start paid today"; it's external SaaS.
- **LiteLLM** — *self-hosted* proxy in the cluster exposing **one OpenAI-compatible endpoint** in front of many
  backends (OpenRouter, OpenAI, Anthropic, Ollama, vLLM). Agents point at it → "paid → local" is a one-line
  change on the proxy. *OpenRouter vs LiteLLM:* OpenRouter is a model store you consume; LiteLLM is your own
  router that can sit in front of OpenRouter (or anything). LiteLLM = the abstraction; OpenRouter = one plug-in.
- **Ollama / vLLM** — servers that run **local** open models on your own hardware (needs GPU for big models).
  Ollama = easy/simple; vLLM = high-performance. The "go local later" backend behind LiteLLM.

**Coding engines (L3) — the hands that edit code + open PRs**
- **Aider** — small CLI agent: edits the repo, runs lint/tests, makes clean **git commits** → easy PRs.
  Model-agnostic, cheap, tiny footprint. Recommended starting point.
- **OpenHands** — heavier, fully autonomous (explores, runs commands, iterates). More capable, more resources.
  The "graduate later" option.
- **Claude Code** — Anthropic's autonomous agent with first-class PR review (deliberately can't merge).
  Strongest quality, but Anthropic-only (works against the go-local goal).

**Interface + orchestration (L1/L2) — talk from anywhere + dispatch**
- **Hermes** (deployed) — persistent, memory-rich chat gateway on your server (Telegram/Signal/dashboard);
  front door that can *drive* the coding engines; also the personal-assistant candidate.
- **OpenClaw** — same lane as Hermes (chat gateway fronting coding agents). Pick one, not both.
- **kagent** — Kubernetes-native runtime (agents as CRDs, GitOps-managed, HITL approval, OTel/Prom tracing).
  Best for cluster-ops agents; the K8s-native alternative at L2.

**Trigger + gate (L5) — request → deployed change, safely**
- **Self-hosted GitHub Actions runner** — runs inside K3s and **dials out** to GitHub (no public inbound hole
  through Tailscale). Fires Aider on an issue/PR label, enforces CI. Human merge to `dev` stays manual → Flux deploys.

**One-line mental model**
```
you ─▶ Hermes (chat) ─▶ GitHub issue
issue label ─▶ self-hosted runner ─▶ Aider (edits code) ─▶ PR
PR ─▶ Aider/Claude review ─▶ YOU merge ─▶ Flux deploys
all model calls ─▶ LiteLLM ─▶ OpenRouter/paid now, Ollama/vLLM later
```
Personal assistant needs only the bottom row: **Hermes → LiteLLM (or OpenRouter directly) → a model** — no
Aider, no runner, no PRs.

## Personal-assistant lane (non-coding) · added 2026-07-28

Separate from the coding/ops pipeline: a **personal chat assistant** (general Q&A, drafting, reminders,
daily briefings) is a **parallel L1 lane that shares only L4 (the model backend)** — it skips
L2-governance, L3 coding engines, and L5 CI/merge entirely (no PRs, no runner, no merge gate).

```
L1-personal  personal chat (Signal/WhatsApp/Telegram-personal)  Hermes "personal" profile
                                                                 restricted tools (web, memory, cron, voice)
                     └────────────────────────────────────────▶ L4 LiteLLM → private/local model
```

**Keep it a distinct, de-privileged agent — never the same one that has repo/cluster/shell access.**
Personal chat is untrusted input (same prompt-injection risk as the guardrails section); an assistant with
**no `terminal`/`execute_code`/GitHub/kubectl** has almost no blast radius, and personal memory stays private.

| Concern | Personal assistant | Coding/ops agent |
|---|---|---|
| Tools | web, memory, cron/reminders, voice, Home Assistant — **no shell/GitHub/kubectl** | full: shell, GitHub, (later) kubectl |
| Credentials / channel | own bot token + own memory PVC | separate token, feature-branch-only |
| Model routing | prefer **local Ollama / no-retention provider** (privacy) | frontier API for hard tasks |
| Egress | DNS + model + web only (no GitHub/cluster) | GitHub + provider |
| Trust level | untrusted input, low privilege | privileged, guarded by human-merge gate |

**Isolation options:** Hermes **profiles** (separate SOUL/memory/creds/tools, one container) for convenience,
or **two separate deployments** (own namespace/PVC/NetworkPolicy) for real blast-radius separation — preferred
since the coding agent is the dangerous one. **Practical seed:** repurpose the already-deployed
`hermes.home.lab` gateway as the **personal** assistant (personal SOUL + restricted toolset), and stand up the
coding/ops agent separately later (Phase 0/2). Personal use is arguably Hermes' home turf (persistent memory,
cron, multi-channel, voice); the coding pipeline is the stretch use.

## Persistent + project-scoped memory · added 2026-07-28

Goal: each agent has **persistent knowledge**, **isolated per project**, able to **cross-reference other
projects only when necessary**. The composition supports this natively — Hermes **profiles** are the isolation
boundary; cross-reference is one deliberate add-on. Backed by **PVC storage**.

### Two kinds of memory (design differently)

| | **Conversational / user memory** | **Project knowledge / RAG** |
|---|---|---|
| Holds | decisions, preferences, "who you are", session history | facts about a codebase/domain, docs, embeddings |
| Hermes native? | **Yes** — `MEMORY.md`, `USER.md`, `sessions/` (SQLite FTS5), `SOUL.md`, skills, optional **Honcho** | No — needs a **vector store** (mem0 / supermemory provider, or self-hosted **Qdrant**) |
| Scope | per profile (`/opt/data/profiles/<name>/`) | per-project **namespace/collection** + a shared one |

### Isolation = one profile per project

Each Hermes profile is a separate tree (own memory/sessions/skills/creds), supervised in one container →
isolated by default, profiles don't see each other. `project-a` / `project-b` / `personal` = three profiles.

| | Profiles in one Hermes (one PVC) | One deployment per project (PVC each) |
|---|---|---|
| Isolation | Directory-level (`/opt/data/profiles/<proj>/`) | Hard: separate PVC / pod / netpol |
| Overhead | Tiny (shared pod) | N pods, N PVCs |
| Cross-reference | Easy (same filesystem) | Needs a shared service/API |
| Use when | Your own projects (soft isolation) | Untrusted / compliance separation |

**Recommended:** profiles-in-one-Hermes on one PVC for personal/project memory; keep the *privileged coding
agent* a separate deployment (see personal-assistant lane).

### Cross-reference "only when necessary" = namespaced store + scoped tool

```
per-project memory (default scope)      ┐
  project-a ─ reads/writes its own      ├─▶ vector store (mem0 / Qdrant)
  project-b ─ reads/writes its own      │     collections: proj-a, proj-b, shared
shared "global" namespace (opt-in read) ┘
```
Default retrieval scope = current project. Cross-project / shared lookup is an **explicit tool call** the agent
makes only when the task needs it — enforced by the tool's default scope + each profile's SOUL/instructions,
not by hoping it behaves. Keeps blast radius small (no accidental context bleed between projects).

### Storage / PVC notes

- **Conversational memory:** existing `hermes-data` PVC (5Gi, `local-path`) already persists all profiles; grow as needed.
- **Vector knowledge:** give the vector DB its **own, larger PVC** (embeddings/corpora outgrow 5Gi; don't let it compete with Hermes state).
- `local-path` is **node-local** (fine on single node; multi-node later needs RWX / proper class).
- **No backups by default** — memory becomes irreplaceable fast; back up memory PVC(s) first (ties into the backups item in `build-backlog.md`).

### Phased

1. Enable **profiles** on the current Hermes (`personal` + one per active project) — isolated conversational memory, zero new infra (needs the model credential finished first).
2. Add **vector memory** — start with the mem0/supermemory provider (per-project namespace + shared), or self-host **Qdrant** (own PVC) for full local control.
3. Wire **scoping**: default = current project; explicit "search shared / other project" tool; encode "only when necessary" in each SOUL.
4. **Back up** the memory PVC(s) on a schedule.

## Tooling comparison

### Coding engines (L3) — the "hands" that edit code and open PRs

| | **Aider** | **OpenHands** | **Claude Code** |
|---|---|---|---|
| Autonomy | Scoped edits + lint/test/repair loop | Fully autonomous (runs commands, iterates) | Fully autonomous agent loop |
| Issue → PR | DIY: `aider --message ... --exit` then `gh pr create` in the workflow | Built-in resolver (label `fix-me` → PR); resolver now tagged "V0 legacy", migrating to their Agent SDK | Built-in: `@claude` mention / automation prompt → opens PR (`anthropics/claude-code-action@v1`) |
| Review role | Run in ask/review mode on the diff | Responds to PR comments | First-class PR review (inline comments); **action deliberately cannot merge** |
| Model flexibility (our goal) | High — 100+ providers + Ollama via LiteLLM | High — LiteLLM, any backend | Low — Anthropic API / Bedrock / Vertex / Foundry only |
| Self-host footprint | Tiny (a CLI in a container) | Heavy (Docker sandbox / Agent Server; treat VM as trusted) | Light (runs in the Action on the runner) |
| Token cost | Lowest | Higher (explores a lot) | Higher |
| Quality now | Good on scoped tasks | Strong on open-ended tasks | Strongest overall |

**Decision (L3):** **Start with Aider** (model-agnostic, tiny footprint, cheapest, git-native auto-commits →
clean PRs). **Graduate to OpenHands** only if scoped edits prove insufficient and we need autonomous
exploration / running the test suite. **Claude Code** only if quality-now outweighs the local-model goal
(it's Anthropic-centric, the odd one out for going local — but its Action has the human-merge gate built in).

### Chat gateway / orchestration (L1–L2) — Hermes vs OpenClaw

Both are **self-hosted "chat gateway + orchestration" agents** (not code editors). They fill the
"talk from anywhere" front door + dispatcher, and being self-hosted they sidestep the company-Cursor problem.
They **drive** the L3 coding engines (OpenClaw shells out to Claude Code/Codex; Hermes runs coding agents as
a capability) — they don't replace them.

| | **Hermes Agent** (Nous Research, MIT) | **OpenClaw** (MIT, non-profit) |
|---|---|---|
| Framing | Persistent autonomous "engineer that lives on your server" | Gateway/control plane fronting coding agents |
| Coding | One capability; growing coding projects, git worktrees, self-verification (runs your checks) | Core use case; `coding-agent` skill drives Claude Code / Codex |
| Memory / learning | Strong: persistent memory, self-written skills, MoA ensembles | Sessions + memory + skills, routing-focused |
| Channels | Telegram, Discord, Slack, WhatsApp, Signal, CLI | ~29 channels (Discord, WhatsApp, Slack, iMessage, Telegram, …) |
| Model backend | Native Ollama / vLLM / OpenRouter / Anthropic / OpenAI | Model-agnostic; point provider config at LiteLLM |
| Extras | Built-in cron (reports/backups/audits), subagent fan-out | Multi-agent routing, cron, webhooks |

**Not decided yet (L1):** pick **one** (they occupy the same layer).
- Lightest "chat → coding agent → PR" bridge → **OpenClaw** fronting Aider/Claude Code.
- Persistent, memory-rich agent that also handles non-coding homelab chores (cron reports/backups) → **Hermes**.
- Optional: skip both initially and drive the loop from GitHub issue labels + the self-hosted runner; add the
  chat gateway once the core pipeline works.

### kagent — Kubernetes-native agent runtime (L2 runtime/governance) · evaluated 2026-07-28

[kagent](https://kagent.dev/) (CNCF Sandbox, by the Istio founders) is **not a coding engine and not a chat
gateway** — it's a **K8s-native runtime/control-plane** for agents. It's an alternative way to implement the
**L2 orchestration+governance layer**: agents as **CRDs** (GitOps-managed), **OTel + Prometheus** on every
prompt/tool call, **human-in-the-loop approval gates**, MCP + A2A, sandboxing, model-agnostic (incl. Ollama),
and optional Istio/Ambient mesh for mTLS + policy egress.

Why it's unusually well-aligned with this homelab:

| Our setup / constraint | kagent capability |
|---|---|
| Flux GitOps, `base/overlays/dev`, PR-reviewed changes | Agents as **CRDs versioned in Git**, rolled out via GitOps |
| We run Prometheus/Grafana/Loki + OTel | kagent emits **OTel + Prom natively** → existing dashboards |
| **Mandatory human approval gate** | Built-in **HITL tool-approval gates** + agent-initiated questions |
| Security-first (Kyverno, Falco, RBAC) | **RBAC, sandboxing, mesh mTLS, policy egress** |
| "Start paid → go local later" | BYO LLM incl. **Ollama** |
| Existing MCP infra | **Native MCP tool servers** |

**What it's good at for us:** the **cluster/GitOps-ops** side — its headline use cases are literally
"dev asks for a namespace/db/pipeline → agent files the GitOps PR, existing approvals do the rest" and
"incident agent opens a rollback PR with human approval". That's exactly the **safe, Flux-reconciled tier**.

**What it does NOT do:** edit arbitrary app code / open a feature PR. It can *invoke/host* coding engines
(it lists Claude Code, Cursor, OpenClaw, Hermes as integrations) but doesn't replace them.

**Overlap:** competes with Hermes/OpenClaw at L2 — don't stack all three. Roughly **kagent = platform/runtime
+ governance**, **Hermes/OpenClaw = personal chat-first agent**. Pick one L2 lane.

**Cautions (single-node homelab):** kagent + Postgres (+ optional Istio) is real RAM/CPU weight on one Contabo
VPS; you can run it without the mesh (keep CRDs/observability/HITL, lose mTLS/egress-policy). CNCF Sandbox
maturity → churn. **Does nothing for the Ansible/OS host blast-radius problem** (that's outside K8s).

**Decision:** not for Phase 0 (too many moving parts). **Reconsider at Phase 2/3** as the in-cluster
runtime/governance layer — *especially* for long-lived **cluster-ops agents** needing RBAC + tracing + HITL —
where it would replace the external chat-gateway role rather than add to it.

## Guardrails (must-haves before this runs unattended)

- **Human merge gate** on every PR (see constraint #1). No agent merge/deploy actions in any tool allowlist.
- **Agents work only on `feature/*`**, never push to `dev`/`main` directly.
- **Scope the GitHub token tightly** (contents/PR/issues only; not admin/merge). Store as K8s Secret alongside
  the `secrets/` convention.
- **Prompt-injection is a real risk:** chat/webhook content is untrusted input, and these gateways have
  shell/file/system access. Sandbox execution, use strict tool allowlists, prefer a strong model for the
  tool-running agent. (Both gateways' own docs warn about this.)
- **Credentials:** use a personal/independent LLM key (or team service-account key that is *yours*), never the
  company-managed Cursor credential.

## Reality checks

- **Local models:** solid for issue drafting and small/scoped changes; large multi-file refactors still want a
  frontier model for now. The LiteLLM layer lets us mix per task.
- **Ollama gotcha:** default context is 2k and it **silently truncates** — must set `OLLAMA_CONTEXT_LENGTH`
  (and use the `ollama_chat/` prefix in Aider).
- **OpenHands / gateways are real infra** and fast-moving betas — treat the host as trusted, expect churn.

## Extending agents beyond Flux — whole-server (Ansible/OS) work · added 2026-07-28

Ambition: let agents work on the **whole server** (Ansible/OS/provisioning), not just K8s manifests. This is
much riskier than Flux work and needs a different safety model. Experimental posture accepted (can revert /
rebuild from scratch), so the strategy is **contain the blast radius + guarantee out-of-band recovery**, not
"make the agent careful".

### Blast-radius tiers (treat differently)

| | **Flux / K8s manifests** | **Ansible / OS / provisioning** |
|---|---|---|
| Model | Declarative, continuously reconciled | Imperative, runs once over SSH |
| Recover from bad change | `git revert` → Flux self-heals | Nothing self-heals; host already in bad state |
| Blast radius | A pod/namespace | sshd, firewall, network, kernel, K3s install → **whole node + your access** |
| Can it cut your own lifeline? | No | **Yes** — Ansible runs *over* the SSH/Tailscale path it may break |

**Golden rule:** an agent must never be able to sever the path it (or you) needs to fix things. In this stack
that path is **SSH-as-root to the node + Tailscale** — and roles like `tailscale_agent`, `k3s_server`, and
anything touching the firewall/`pfsense-config.xml` can kill exactly that.

### Three principles

1. **Separate brain from target.** The agent/runner (in K3s or a bastion) must apply infra to a *different,
   disposable* VM — never to its own host over the connection it depends on.
2. **Reversibility as a feature.** Fearless experimentation is safe *only if* recovery is cheap, automated,
   and out-of-band: snapshot-before-apply (Proxmox/Vagrant/Contabo panel), reproducible rebuild from git
   (`make destroy` + `make vagrant-cluster`; `terraform apply` + `make remote-cluster`), a **verified
   out-of-band console** (Contabo VNC / Proxmox console / `VAGRANT_BOOT_GUI=1`) independent of Tailscale/SSH,
   and idempotent, version-pinned roles. Treat infra as **cattle, not pets**.
3. **Gate by "does it live-apply?" not "is it Ansible?".** Authoring + validating is safe (lint,
   `--syntax-check`, `--check --diff`, molecule, `terraform plan` in CI → diff/plan on the PR). Live-apply
   happens against a **disposable target** (ephemeral VM + `cluster_health` role), then a **human promotes**
   to the real node — same gate as Flux.

### Autonomy ladder

```
L0  Agent edits Ansible/TF → CI lint + syntax + --check/plan only → human applies      [safe today]
L1  Agent applies to an EPHEMERAL VM in CI, runs cluster_health, reports → human promotes
L2  Agent provisions a throwaway cluster, auto-snapshot + auto-rollback on healthcheck fail
L3  Agent applies to a disposable "prod-like" node it fully owns (never the only box)   [experimental]
—   NEVER: agent applies infra to the single real node unattended over the path it can break
```

### Multi-VM — the unlock (repo already supports it)

Going multi-VM turns "scary imperative change on my only box" into "disposable experiment on cattle". The
scaffolding exists: **named inventories** (`infra/ansible/inventory/*.yaml` — copy `home-lan.yaml` →
`agent-sandbox.yaml`, `make remote-cluster INVENTORY=agent-sandbox`), **Vagrant multi-VM topology**
(`vm_resources.rb`, flip `enabled: true`), **Terraform Proxmox** (`make proxmox-cluster` for programmatic
create/destroy + snapshots), and **`hosts.yaml`** multi-node scaffold. The `vagrant_run` dual-workflow means
the same playbooks the agent edits run in both sandbox and prod. Target topology: **stable** runner + real
cluster (human-promoted only) vs **disposable** sandbox VMs the agent owns.

### Stack-specific landmines (flag to the agent)

- **Ansible runs as root over SSH** → bad sshd/firewall/network change = instant lockout.
- **Tailscale is both access path and a managed thing** (`tailscale_agent`) → agent can kill kubectl/MCP/SSH at once.
- **`k3s_server` install role** → breaking it takes the cluster *and Flux* down (lose GitOps as recovery too).
- **pfSense / firewall** (`pfsense-config.xml`) → classic self-lockout.
- **Single real node = no self-heal** → until multi-VM, any agent infra apply to it stays L0 (author-only).

## Branching model — Flux on `dev` (deploy-on-push), PRs to `main` · decided 2026-07-30

**Goals:** (a) never repoint Flux between branches; (b) no PR friction on day-to-day work.

**Model:**
- **Flux permanently tracks `dev`.** `kubernetes/clusters/homelab/flux-system/gitrepository.yaml` always says
  `branch: dev`. **Pushing to `dev` deploys.**
- **Push directly to `dev`** for normal work — humans *and* the AI. No PR gate into `dev`.
- **PRs go `dev → main`.** `main` is the **default branch** + reviewed **stable archive**; **not deployed**.
  Merging to `main` deploys nothing — it just advances the stable line.
- `make flux-set-branch` = **rare escape hatch** only (live-test a branch before pushing to `dev`); always
  return to `dev`.

**Accepted tradeoff — no pre-deploy gate:** every push to `dev` goes live; CI runs on push as a **signal** but
does **not** block Flux. Chosen deliberately (solo, experimental, revertible). Safety net = CI signal +
`git revert` + Flux self-heal. ⚠️ This also means **the AI auto-deploys** (it pushes to `dev` too) — accepted.

**Why `main` is the PR target (not `dev`):** keeps the default/public branch clean and reviewed without
slowing the deploy branch. `main` stays an ancestor of `dev` as long as you only merge `dev → main` (if a
reviewer edits the `main` PR, merge `main` back into `dev`).

**AI mechanism caveat:** the managed **Claude Code Action is PR-based** (opens a PR, cannot merge). To
approximate "AI pushes to `dev`", either **click-merge** its PR to `dev` immediately or enable **branch
auto-merge** on `dev`. True agent *direct-push* is a Phase-2 self-hosted-builder concern.

**Rejected earlier idea (polarity bug), noted for the record:** "Flux on `dev`, but PRs/validation on `main`"
was considered as a *pre-deploy gate* — it fails at that (deploys unvalidated `dev`, leaves validated `main`
undeployed). We are **not** using it as a gate; we're using `dev → main` PRs purely as **post-deploy
promotion** to a stable branch, which is coherent.

**Supersedes** the original "feature → PR → dev, human merge gate" model and the two-step repoint workflow.
`.cursor/rules/git-workflow.mdc` and the `AGENTS.md` Git/Flux sections updated 2026-07-30.

## Recommended rollout (phased)

1. **Phase 0 — MVP (decided starting point): GitHub-native, nothing self-hosted.**
   Discuss in Cursor/Claude → create a **GitHub issue** (the plan) → comment **`@claude implement`** →
   **Claude Code GitHub Action** (`anthropics/claude-code-action@v1`, GitHub-hosted runners) opens a PR →
   **merge to `dev`** (click-merge or branch auto-merge — no pre-deploy gate by design) → Flux deploys on
   `dev`. Existing **6 CI workflows** run on the push/PR as a **signal** (+ optional **`@claude review`**).
   Periodically **PR `dev → main`** to advance the stable/default branch. Setup: personal `ANTHROPIC_API_KEY`
   + Claude GitHub App + `.github/workflows/claude.yml` (**must live on `main`, the default branch**, for
   issue triggers). "From anywhere / persistent context" is covered for the MVP by GitHub issues/PRs + the
   GitHub mobile app.
2. **Phase 1 — chat front door (Hermes, already deployed):** use Hermes (Telegram) as the from-anywhere brain
   that discusses and drafts the issue; keep the builder as the Claude Action. Adds true shared conversational
   context across devices (the part GitHub threads don't give).
3. **Phase 2 — self-host the builder / go internal:** move the coding "hands" in-cluster (self-hosted
   **Claude Agent SDK** or **Aider**) and/or migrate to **Gitea** (internal triggers remove the
   inbound-webhook problem). Introduce **LiteLLM** once ≥2 model consumers exist (not before — see redundancy
   note). Coding engine choice: `docs` tool comparison above.
4. **Phase 3 — local models + more autonomy:** Ollama/vLLM behind LiteLLM when GPU hardware lands (privacy /
   cost); **OpenHands** if scoped edits aren't enough; whole-server work via the disposable sandbox VM (see
   whole-server section).

> **Redundancy note (2026-07-30):** for a *single* agent, LiteLLM and OpenClaw are not needed. Hermes selects
> its own model/provider natively (OpenRouter/Anthropic/Ollama), so `Hermes → OpenRouter` is the whole model
> stack today. LiteLLM earns its place only as a *fleet* proxy (central keys, budgets, one local-swap point)
> once multiple tools consume models. OpenClaw overlaps Hermes at L1/L2 — pick one; Hermes is chosen.

## Open questions to resolve when we pick this up again

- L1/L2 choice: **Hermes vs OpenClaw vs kagent vs no-gateway-for-now** (kagent is the K8s-native L2 option,
  best for cluster-ops agents; the gateways are the personal chat-first option).
- Which paid provider(s) to start with behind LiteLLM.
- Where the self-hosted Actions runner lives (dedicated namespace, resource limits, ephemeral vs persistent).
- Review agent: same engine in review mode, or a distinct model/tool for a second opinion.
- Whole-server work: when to stand up the **disposable sandbox VM** (new named inventory) and move Ansible/OS
  agent work from L0 → L1/L2; verify the out-of-band console + snapshot/rebuild button first.
- Personal-assistant lane: **profile vs separate deployment** for isolation, which channel/bot is "personal"
  vs "work", and whether to pin its model to a **local/no-retention** backend for privacy.
