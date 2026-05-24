# ─────────────────────────────────────────────────────────
# Homelab Infrastructure
# ─────────────────────────────────────────────────────────
#
#   make              Show all available commands
#   make master       Start k3s-master-1 (sync + Tailscale tailnet prune if VM down + full provisioning)
#   make up           Start all enabled VMs
#   make bootstrap    Bootstrap remote K3s node (K3s + Flux)
#
#   VM targeting:     make halt VM=k3s-master-1
#   VM config:        infra/vagrant/config/vm_resources.rb
#
# ─────────────────────────────────────────────────────────

.DEFAULT_GOAL := help

# ── Configuration ──────────────────────────────────────

VAGRANT_DIR       := infra
PLAYBOOK_DIR      := infra/ansible/playbooks
INVENTORY_REMOTE  := infra/ansible/inventory/single-node.yaml
INVENTORY_VAGRANT := infra/ansible/inventory/vagrant.yaml
ANSIBLE_FLAGS     := -v

# Auto-detect WSL: sync project to Windows filesystem, use vagrant.exe
# VirtualBox shared folders require a DrvFs path (not WSL's ext4).
ifdef WSL_DISTRO_NAME
  VAGRANT     := vagrant.exe
  VAGRANT_CWD := /mnt/d/work/homelab/infra
  RSYNC_FLAGS := -rlpt --no-group --omit-dir-times --delete \
                 --exclude='.git' --exclude='.vagrant' --exclude='.trunk'
  export VAGRANT_WSL_ENABLE_WINDOWS_ACCESS := 1
else
  VAGRANT     := vagrant
  VAGRANT_CWD := infra
endif

# Before a cold `vagrant up`, remove stale tag:k8s-operator / tag:k8s devices so MagicDNS names are free.
# Skipped when the target VM is already running (avoids deleting live operator/proxy devices).
# Override tags: make master TAILSCALE_PRUNE_TAGS="tag:foo tag:bar"
TAILSCALE_PRUNE_TAGS ?= tag:k8s-operator tag:k8s
ifeq ($(OS),Windows_NT)
  HOMELAB_WSL_ROOT ?= /mnt/d/work/homelab
else
  RUN_TAILSCALE_PRUNE = bash "$(CURDIR)/scripts/tailscale-prune-devices.sh" $(foreach t,$(TAILSCALE_PRUNE_TAGS),--all-with-tag $(t) ) --execute --yes || true
endif

# ── WSL: Sync to Windows filesystem ──────────────────

.PHONY: sync

sync:                                                      ## (WSL) Sync project to /mnt/d/work/homelab
ifdef WSL_DISTRO_NAME
	@rsync $(RSYNC_FLAGS) . /mnt/d/work/homelab/
else
	@echo "Not running in WSL — nothing to sync."
endif

# ── Vagrant: Quick Start ──────────────────────────────

.PHONY: master master-vm up prune-tailscale-before-master

master: sync prune-tailscale-before-master                 ## Start k3s-master-1 (full provisioning: K3s + Flux + Wazuh)
	cd $(VAGRANT_CWD) && $(VAGRANT) up k3s-master-1

# Not listed in help — runs automatically from `make master` when the VM is not running.
ifeq ($(OS),Windows_NT)
prune-tailscale-before-master:
	@wsl -e bash -lc 'VM="$(or $(VM),k3s-master-1)"; HOMELAB="$(HOMELAB_WSL_ROOT)"; PRUNE_TAGS="$(TAILSCALE_PRUNE_TAGS)"; \
	if cd "$$HOMELAB/infra" && vagrant.exe status "$$VM" 2>/dev/null | grep "$$VM" | grep -q running; then echo "Tailscale tailnet prune skipped ($$VM already running)."; exit 0; fi; \
	echo "Tailscale tailnet prune (stale k8s operator/proxy tags) before bring-up..."; \
	set --; for t in $$PRUNE_TAGS; do set -- "$$@" --all-with-tag "$$t"; done; \
	cd "$$HOMELAB" && bash scripts/tailscale-prune-devices.sh "$$@" --execute --yes || true'
else
prune-tailscale-before-master:
	@VM='$(or $(VM),k3s-master-1)'; \
	if cd $(VAGRANT_CWD) && $(VAGRANT) status "$$VM" 2>/dev/null | grep "$$VM" | grep -q running; then \
	  echo "Tailscale tailnet prune skipped ($$VM already running)."; \
	else \
	  echo "Tailscale tailnet prune (stale k8s operator/proxy tags) before bring-up..."; \
	  $(RUN_TAILSCALE_PRUNE); \
	fi
endif

master-vm: sync                                            ## Start k3s-master-1 (VM only, no provisioning)
	cd $(VAGRANT_CWD) && $(VAGRANT) up k3s-master-1 --no-provision

up: sync                                                   ## Start all enabled VMs (see vm_resources.rb)
	cd $(VAGRANT_CWD) && $(VAGRANT) up

# ── Vagrant: VM Management ────────────────────────────

.PHONY: status ssh halt destroy provision

status:                                                    ## Show Vagrant VM status
	cd $(VAGRANT_CWD) && $(VAGRANT) status

ssh:                                                       ## SSH into a VM — make ssh [VM=k3s-master-1]
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1)

halt:                                                      ## Stop VM(s) — make halt [VM=name] or halt all
ifdef VM
	cd $(VAGRANT_CWD) && $(VAGRANT) halt $(VM)
else
	cd $(VAGRANT_CWD) && $(VAGRANT) halt
endif

destroy:                                                   ## Destroy VM(s) — make destroy [VM=name] or destroy all
ifdef VM
	cd $(VAGRANT_CWD) && $(VAGRANT) destroy -f $(VM)
else
	cd $(VAGRANT_CWD) && $(VAGRANT) destroy -f
endif

provision: sync                                            ## Re-run provisioners — make provision [VM=k3s-master-1]
	cd $(VAGRANT_CWD) && $(VAGRANT) provision $(or $(VM),k3s-master-1)

# ── Vagrant: In-VM Ansible ────────────────────────────
# These run Ansible inside the VM via vagrant ssh.
# The VM must already be running (make master-vm first).

.PHONY: tailscale-vagrant healthcheck-vagrant tailscale-diag

tailscale-vagrant: sync                                    ## Run Tailscale agent playbook against Vagrant VM
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo ansible-playbook -i infra/ansible/inventory/vagrant.yaml infra/ansible/playbooks/tailscale-agent.yaml --connection=local"

healthcheck-vagrant: sync                                  ## Run healthcheck against Vagrant VM
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo ansible-playbook -i infra/ansible/inventory/vagrant.yaml infra/ansible/playbooks/k8s-healthcheck.yaml --connection=local"

tailscale-diag: sync                                       ## Deep Tailscale diagnostic (operator, certs, API, ACLs)
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo bash scripts/tailscale-diag.sh"

# ── Remote cluster ────────────────────────────────────
# Ansible over SSH to inventory/single-node.yaml (Proxmox, VPS, bare metal, …).
# Requires secrets/ dir (vm_user, vm_ssh_private_key, .env).

.PHONY: bootstrap healthcheck

bootstrap:                                                 ## Bootstrap remote K3s node — K3s install, then Flux + Tailscale
	ansible-playbook $(ANSIBLE_FLAGS) -i $(INVENTORY_REMOTE) $(PLAYBOOK_DIR)/k8s-server.yaml
	ansible-playbook $(ANSIBLE_FLAGS) -i $(INVENTORY_REMOTE) $(PLAYBOOK_DIR)/k8s-bootstrap.yaml

healthcheck:                                               ## Run healthcheck on remote cluster
	ansible-playbook $(ANSIBLE_FLAGS) -i $(INVENTORY_REMOTE) $(PLAYBOOK_DIR)/k8s-healthcheck.yaml

# ── Developer (kubeconfig / MCP) ─────────────────────

.PHONY: kubeconfig-tailscale

kubeconfig-tailscale:                                      ## Write secrets/kubeconfig-tailscale (Tailscale API proxy)
	@mkdir -p secrets
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/kubeconfig-tailscale.ps1
else
	bash scripts/kubeconfig-tailscale.sh
endif

.PHONY: grafana-mcp-token mcp-check setup-mcp

setup-mcp:                                                 ## Bootstrap MCP: mcp.env, flux-operator-mcp, kubeconfig, grafana token
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup-mcp-prereqs.ps1
else
	bash scripts/setup-mcp-prereqs.sh
endif

mcp-check:                                                 ## Check MCP host tools + kubeconfig + grafana token
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/check-mcp-prereqs.ps1
else
	bash scripts/check-mcp-prereqs.sh
endif

grafana-mcp-token:                                         ## Create Grafana MCP token; update .cursor/mcp.env via kubectl
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/grafana-mcp-token.ps1
else
	bash scripts/grafana-mcp-token.sh
endif

.PHONY: flux-set-branch

flux-set-branch:                                           ## Point Flux GitRepository at BRANCH= (live cluster switch)
ifndef BRANCH
	$(error BRANCH is required, e.g. make flux-set-branch BRANCH=feature/my-topic)
endif
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/flux-set-branch.ps1 -Branch "$(BRANCH)"
else
	bash scripts/flux-set-branch.sh "$(BRANCH)"
endif

# ── Help ──────────────────────────────────────────────

.PHONY: help

help:
	@echo ""
	@echo "  \033[1mHomelab Infrastructure\033[0m"
	@echo ""
	@echo "  \033[36mVAGRANT \342\200\224 Quick Start\033[0m"
	@echo "    make master                Start k3s-master-1 (includes Tailscale tailnet prune when VM is down)"
	@echo "    make master-vm             Start k3s-master-1 (VM only, skip provisioning)"
	@echo "    make up                    Start all enabled VMs"
	@echo ""
	@echo "  \033[36mVAGRANT \342\200\224 VM Management\033[0m"
	@echo "    make status                Show VM status"
	@echo "    make ssh [VM=name]         SSH into VM (default: k3s-master-1)"
	@echo "    make provision [VM=name]   Re-run provisioners (default: k3s-master-1)"
	@echo "    make halt [VM=name]        Stop VM(s) \342\200\224 omit VM to stop all"
	@echo "    make destroy [VM=name]     Destroy VM(s) \342\200\224 omit VM to destroy all"
	@echo ""
	@echo "  \033[36mVAGRANT \342\200\224 In-VM Ansible\033[0m  (VM must be running)"
	@echo "    make tailscale-vagrant     Run Tailscale agent playbook (in-VM)"
	@echo "    make healthcheck-vagrant   Run healthcheck (in-VM)"
	@echo "    make tailscale-diag        Deep Tailscale diagnostic (certs, API, ACLs)"
	@echo ""
	@echo "  \033[36mREMOTE\033[0m  (SSH inventory; requires secrets/ dir)"
	@echo "    make bootstrap             Bootstrap remote K3s node (K3s + Flux)"
	@echo "    make healthcheck           Run healthcheck on remote cluster"
	@echo ""
	@echo "  \033[36mDEVELOPER\033[0m"
	@echo "    make setup-mcp             Bootstrap MCP prerequisites (run once per machine)"
	@echo "    make mcp-check             Verify MCP tools, kubeconfig, grafana token"
	@echo "    make kubeconfig-tailscale  Write secrets/kubeconfig-tailscale for kubectl / Cursor MCP"
	@echo "    make grafana-mcp-token     Create Grafana SA token for Cursor MCP (.cursor/mcp.env)"
	@echo "    make mcp-check             Verify MCP prerequisites (tools, kubeconfig, token)"
	@echo "    make flux-set-branch       Point Flux at git branch (BRANCH=feature/foo)"
	@echo ""
	@echo "  \033[36mWSL\033[0m"
	@echo "    make sync                  Sync project to /mnt/d/work/homelab (auto on up/master)"
	@echo ""
	@echo "  \033[2mVM names: k3s-master-1 | k3s-worker{1-3} | haproxy{1,2} | pfsense | nessus\033[0m"
	@echo "  \033[2mEnable/disable VMs:  infra/vagrant/config/vm_resources.rb\033[0m"
	@echo ""
