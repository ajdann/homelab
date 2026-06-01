# ─────────────────────────────────────────────────────────
# Homelab Infrastructure
# ─────────────────────────────────────────────────────────
#
#   make help              Show all commands
#
#   WORKFLOWS (pick one):
#     make vagrant-cluster   Local VirtualBox: Vagrant up + in-VM Ansible (K3s, Flux, …)
#     make remote-cluster    Remote SSH node: Ansible k8s-server + k8s-bootstrap + healthcheck
#     make proxmox-cluster   Proxmox: terraform apply + remote-cluster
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
# Override tags: make vagrant-cluster TAILSCALE_PRUNE_TAGS="tag:foo tag:bar"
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

# ── Vagrant (local VirtualBox demo) ───────────────────

.PHONY: vagrant-cluster vagrant-vm up prune-tailscale-before-vagrant

vagrant-cluster: sync prune-tailscale-before-vagrant              ## Local: Vagrant up k3s-master-1 + in-VM provisioning (K3s, Flux, …)
	cd $(VAGRANT_CWD) && $(VAGRANT) up k3s-master-1

# Not listed in help — runs automatically from vagrant-cluster when the VM is not running.
ifeq ($(OS),Windows_NT)
prune-tailscale-before-vagrant:
	@wsl -e bash -lc 'VM="$(or $(VM),k3s-master-1)"; HOMELAB="$(HOMELAB_WSL_ROOT)"; PRUNE_TAGS="$(TAILSCALE_PRUNE_TAGS)"; \
	if cd "$$HOMELAB/infra" && vagrant.exe status "$$VM" 2>/dev/null | grep "$$VM" | grep -q running; then echo "Tailscale tailnet prune skipped ($$VM already running)."; exit 0; fi; \
	echo "Tailscale tailnet prune (stale k8s operator/proxy tags) before bring-up..."; \
	set --; for t in $$PRUNE_TAGS; do set -- "$$@" --all-with-tag "$$t"; done; \
	cd "$$HOMELAB" && bash scripts/tailscale-prune-devices.sh "$$@" --execute --yes || true'
else
prune-tailscale-before-vagrant:
	@VM='$(or $(VM),k3s-master-1)'; \
	if cd $(VAGRANT_CWD) && $(VAGRANT) status "$$VM" 2>/dev/null | grep "$$VM" | grep -q running; then \
	  echo "Tailscale tailnet prune skipped ($$VM already running)."; \
	else \
	  echo "Tailscale tailnet prune (stale k8s operator/proxy tags) before bring-up..."; \
	  $(RUN_TAILSCALE_PRUNE); \
	fi
endif

vagrant-vm: sync                                                 ## Local: Vagrant up k3s-master-1 only (skip provisioners)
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
# The VM must already be running (make vagrant-vm first).

.PHONY: vagrant-tailscale vagrant-healthcheck vagrant-tailscale-diag

vagrant-tailscale: sync                                    ## Vagrant in-VM: Tailscale agent playbook
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo ansible-playbook -i infra/ansible/inventory/vagrant.yaml infra/ansible/playbooks/tailscale-agent.yaml --connection=local"

vagrant-healthcheck: sync                                  ## Vagrant in-VM: cluster healthcheck
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo ansible-playbook -i infra/ansible/inventory/vagrant.yaml infra/ansible/playbooks/k8s-healthcheck.yaml --connection=local"

vagrant-tailscale-diag: sync                               ## Vagrant in-VM: deep Tailscale diagnostic
	cd $(VAGRANT_CWD) && $(VAGRANT) ssh $(or $(VM),k3s-master-1) -c \
	  "cd /vagrant && sudo bash scripts/tailscale-diag.sh"

# ── Remote cluster (SSH Ansible: Proxmox, VPS, bare metal) ──
# Inventory: infra/ansible/inventory/single-node.yaml
# Requires secrets/ (vm_user, vm_ssh_private_key, .env).
#
# WSL: copies secrets/vm_ssh_private_key to ~/.ssh/homelab_vm_key (DrvFs keys are often mode 0777).

TERRAFORM_DIR       := infra/terraform
VM_SSH_KEY_SRC      := $(CURDIR)/secrets/vm_ssh_private_key
VM_SSH_KEY_WSL      := $(HOME)/.ssh/homelab_vm_key
export ANSIBLE_HOST_KEY_CHECKING := False

ifdef WSL_DISTRO_NAME
  ANSIBLE_SSH_PREP    := @mkdir -p $(HOME)/.ssh && cp -f '$(VM_SSH_KEY_SRC)' '$(VM_SSH_KEY_WSL)' && chmod 600 '$(VM_SSH_KEY_WSL)'
  ANSIBLE_SSH_KEY     := $(VM_SSH_KEY_WSL)
else
  ANSIBLE_SSH_PREP    :=
  ANSIBLE_SSH_KEY     := $(VM_SSH_KEY_SRC)
endif

define RUN_ANSIBLE_REMOTE
	$(ANSIBLE_SSH_PREP)
	ansible-playbook $(ANSIBLE_FLAGS) -i $(INVENTORY_REMOTE) \
	  -e ansible_ssh_private_key_file=$(ANSIBLE_SSH_KEY) $(1)
endef

.PHONY: remote-cluster remote-k3s-server remote-k3s-bootstrap remote-k3s-bootstrap-full healthcheck
.PHONY: proxmox-apply proxmox-cluster

remote-k3s-server:                                         ## Remote: install K3s + host Tailscale (k8s-server.yaml)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-server.yaml)

remote-k3s-bootstrap:                                      ## Remote: fast bootstrap (Flux waves in background; k8s-bootstrap.yaml)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-bootstrap.yaml)

remote-k3s-bootstrap-full:                                 ## Remote: wait for full homelab Ready + Helm remediation
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-bootstrap.yaml -e k8s_bootstrap_fast=false)

remote-cluster: remote-k3s-server remote-k3s-bootstrap       ## Remote: full stack (K3s + Flux/GitOps + OIDC + healthcheck)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-healthcheck.yaml)

healthcheck:                                               ## Remote: cluster health report (k8s-healthcheck.yaml)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-healthcheck.yaml)

proxmox-apply:                                             ## Proxmox: terraform apply (create/update k3s-master VM)
	cd $(TERRAFORM_DIR) && terraform apply -auto-approve

proxmox-cluster: proxmox-apply remote-cluster             ## Proxmox: terraform apply + remote-cluster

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
	@echo "  \033[36mWORKFLOWS\033[0m  (pick one path to a running cluster)"
	@echo "    make vagrant-cluster       Local VirtualBox: Vagrant + in-VM Ansible (K3s, Flux, …)"
	@echo "    make remote-cluster        Remote SSH node: Ansible K3s + Flux/GitOps + OIDC + healthcheck"
	@echo "    make proxmox-cluster       Proxmox: terraform apply + remote-cluster"
	@echo ""
	@echo "  \033[36mVAGRANT\033[0m  (local VirtualBox — see infra/vagrant/config/vm_resources.rb)"
	@echo "    make vagrant-vm            Start k3s-master-1 VM only (skip provisioners)"
	@echo "    make up                    Start all enabled VMs"
	@echo "    make status                Show VM status"
	@echo "    make ssh [VM=name]         SSH into VM (default: k3s-master-1)"
	@echo "    make provision [VM=name]   Re-run Vagrant provisioners"
	@echo "    make halt [VM=name]        Stop VM(s)"
	@echo "    make destroy [VM=name]     Destroy VM(s)"
	@echo ""
	@echo "  \033[36mREMOTE\033[0m  (SSH — inventory single-node.yaml, requires secrets/)"
	@echo "    make remote-k3s-server     K3s install + host Tailscale only"
	@echo "    make remote-k3s-bootstrap  Flux + GitOps + CoreDNS + OIDC only"
	@echo "    make healthcheck           Health report (Flux, Helm, Tailscale host + tailnet API)"
	@echo "    make proxmox-apply           Terraform apply only (no Ansible)"
	@echo ""
	@echo "  \033[36mVAGRANT IN-VM\033[0m  (VM must be running — make vagrant-vm first)"
	@echo "    make vagrant-tailscale       Tailscale agent playbook (in-VM)"
	@echo "    make vagrant-healthcheck     Healthcheck (in-VM)"
	@echo "    make vagrant-tailscale-diag  Deep Tailscale diagnostic (in-VM)"
	@echo ""
	@echo "  \033[36mDEVELOPER\033[0m"
	@echo "    make setup-mcp             Bootstrap MCP prerequisites"
	@echo "    make mcp-check             Verify MCP tools, kubeconfig, grafana token"
	@echo "    make kubeconfig-tailscale  Write secrets/kubeconfig-tailscale"
	@echo "    make grafana-mcp-token     Create Grafana SA token for Cursor MCP"
	@echo "    make flux-set-branch       Point Flux at git branch (BRANCH=feature/foo)"
	@echo ""
	@echo "  \033[36mWSL\033[0m"
	@echo "    make sync                  Sync project to /mnt/d/work/homelab (auto on vagrant-cluster)"
	@echo ""
	@echo "  \033[2mVM names: k3s-master-1 | k3s-worker{1-3} | haproxy{1,2} | pfsense | nessus\033[0m"
	@echo ""
