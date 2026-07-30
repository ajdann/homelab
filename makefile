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
# Remote SSH inventory: infra/ansible/inventory/<name>.yaml
# Override: make remote-cluster INVENTORY=contabo
# Optional default in secrets/.env: HOMELAB_INVENTORY=contabo
ifdef WSL_DISTRO_NAME
  _INVENTORY_DEFAULT := $(shell grep -E '^HOMELAB_INVENTORY=' secrets/.env 2>/dev/null | cut -d= -f2- | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$$//')
else ifneq ($(OS),Windows_NT)
  _INVENTORY_DEFAULT := $(shell grep -E '^HOMELAB_INVENTORY=' secrets/.env 2>/dev/null | cut -d= -f2- | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$$//')
endif
INVENTORY         ?= $(if $(_INVENTORY_DEFAULT),$(_INVENTORY_DEFAULT),home-lan)
INVENTORY_REMOTE  := infra/ansible/inventory/$(INVENTORY).yaml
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

# Before a cold cluster bring-up, remove stale tag:k8s-operator / tag:k8s devices so MagicDNS names are free.
# Vagrant: skipped when the target VM is already running.
# Remote: skipped when K3s is already installed (scripts/tailscale-prune-cold-remote.sh).
# Override tags: make vagrant-cluster TAILSCALE_PRUNE_TAGS="tag:foo tag:bar"
TAILSCALE_PRUNE_TAGS ?= tag:k8s-operator tag:k8s
ifeq ($(OS),Windows_NT)
  HOMELAB_WSL_ROOT ?= /mnt/d/work/homelab
  RUN_TAILSCALE_PRUNE_REMOTE = wsl -e bash -lc 'mkdir -p ~/.ssh && cp -f "$(HOMELAB_WSL_ROOT)/secrets/vm_ssh_private_key" ~/.ssh/homelab_vm_key && chmod 600 ~/.ssh/homelab_vm_key && HOMELAB_SSH_KEY=$$HOME/.ssh/homelab_vm_key HOMELAB_INVENTORY=$(INVENTORY) cd "$(HOMELAB_WSL_ROOT)" && bash scripts/tailscale-prune-cold-remote.sh $(foreach t,$(TAILSCALE_PRUNE_TAGS),--all-with-tag $(t) ) --execute --yes'
else
  RUN_TAILSCALE_PRUNE = bash "$(CURDIR)/scripts/tailscale-prune-devices.sh" $(foreach t,$(TAILSCALE_PRUNE_TAGS),--all-with-tag $(t) ) --execute --yes || true
  RUN_TAILSCALE_PRUNE_REMOTE = HOMELAB_INVENTORY=$(INVENTORY) bash "$(CURDIR)/scripts/tailscale-prune-cold-remote.sh" $(foreach t,$(TAILSCALE_PRUNE_TAGS),--all-with-tag $(t) ) --execute --yes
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
# Inventory: infra/ansible/inventory/<name>.yaml — INVENTORY=contabo|home-lan|…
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
	@test -f $(INVENTORY_REMOTE) || (echo "Inventory not found: $(INVENTORY_REMOTE) — use INVENTORY=contabo|home-lan|… (see infra/ansible/inventory/README.md)" && exit 1)
	$(ANSIBLE_SSH_PREP)
	ansible-playbook $(ANSIBLE_FLAGS) -i $(INVENTORY_REMOTE) \
	  -e ansible_ssh_private_key_file=$(ANSIBLE_SSH_KEY) $(1)
endef

.PHONY: list-inventories

list-inventories:                                          ## List remote inventory names (INVENTORY=<name>)
	@echo "Remote inventories (make remote-cluster INVENTORY=<name>):"
	@for f in infra/ansible/inventory/*.yaml; do \
	  n=$$(basename "$$f" .yaml); \
	  case "$$n" in vagrant|hosts) ;; *) echo "  $$n";; esac; \
	done
	@echo ""
	@echo "Current default: INVENTORY=$(INVENTORY) ($(INVENTORY_REMOTE))"
	@echo "Override: make remote-cluster INVENTORY=contabo"
	@echo "Persist:  HOMELAB_INVENTORY=contabo in secrets/.env"

.PHONY: fix-tailscale-stale fix-tailscale-stale-remote

fix-tailscale-stale:                                     ## Reset stale Tailscale operator/proxy state (local kubectl)
	bash scripts/fix-tailscale-stale-state.sh

fix-tailscale-stale-remote:                               ## Reset stale Tailscale state on remote node via SSH
	$(ANSIBLE_SSH_PREP)
	tr -d '\r' < scripts/fix-tailscale-stale-state.sh | ssh -o StrictHostKeyChecking=no -i $(ANSIBLE_SSH_KEY) root@$$(grep 'ansible_host:' $(INVENTORY_REMOTE) | head -1 | tr -d '\r' | awk '{print $$2}') 'bash -s'

.PHONY: remote-cluster remote-k3s-server remote-k3s-bootstrap remote-k3s-bootstrap-full healthcheck
.PHONY: proxmox-apply proxmox-cluster prune-tailscale-before-remote contabo-cluster home-lan-cluster
.PHONY: bootstrap-remote-ssh

prune-tailscale-before-remote:                             ## Remote cold start: prune stale tag:k8s* Tailscale devices
ifeq ($(OS),Windows_NT)
	@$(RUN_TAILSCALE_PRUNE_REMOTE)
else
	@$(RUN_TAILSCALE_PRUNE_REMOTE)
endif

remote-k3s-server:                                         ## Remote: install K3s + host Tailscale (k8s-server.yaml)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-server.yaml)

remote-k3s-bootstrap:                                      ## Remote: fast bootstrap (Flux waves in background; k8s-bootstrap.yaml)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-bootstrap.yaml)

remote-k3s-bootstrap-full:                                 ## Remote: wait for full homelab Ready + Helm remediation
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-bootstrap.yaml -e k8s_bootstrap_fast=false)

# One-command remote deploy: cold Tailscale prune → K3s → full GitOps wait → OIDC → healthcheck
remote-cluster: prune-tailscale-before-remote remote-k3s-server
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-bootstrap.yaml -e k8s_bootstrap_fast=false)
	$(call RUN_ANSIBLE_REMOTE,$(PLAYBOOK_DIR)/k8s-healthcheck.yaml)

contabo-cluster:                                           ## Contabo VPS: make remote-cluster INVENTORY=contabo
	@$(MAKE) remote-cluster INVENTORY=contabo

bootstrap-remote-ssh:                                      ## Copy secrets/vm_ssh_pub_key to fresh VPS (password once)
ifeq ($(OS),Windows_NT)
	wsl -e bash -lc 'tr -d "\r" < /mnt/d/work/homelab/scripts/bootstrap-remote-ssh-key.sh | bash -s --'
else
	INVENTORY=$(INVENTORY) bash scripts/bootstrap-remote-ssh-key.sh
endif

home-lan-cluster:                                          ## Home LAN VM: make remote-cluster INVENTORY=home-lan
	@$(MAKE) remote-cluster INVENTORY=home-lan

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

.PHONY: grafana-mcp-token mcp-check setup-mcp sops-setup sops-encrypt-overlays sops-sync-age

sops-setup:                                                ## Generate secrets/age.key and .sops.yaml (Age public key)
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/sops-setup-age.ps1
else
	bash scripts/sops-setup-age.sh
endif

sops-encrypt-overlays:                                     ## Encrypt all *.secret.plain.yaml under apps/infrastructure overlays
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -Command "$$env:SOPS_AGE_KEY_FILE='secrets/age.key'; Set-Location '$(CURDIR)'; bash scripts/sops-encrypt-overlays.sh"
else
	bash scripts/sops-encrypt-overlays.sh
endif

sops-sync-age:                                             ## Apply flux-system/sops-age from secrets/age.key (existing cluster)
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/sops-sync-age-secret.ps1
else
	bash scripts/sops-sync-age-secret.sh
endif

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
	@echo "    make remote-cluster        Remote SSH: one-command full deploy (prune + K3s + GitOps + OIDC)"
	@echo "    make contabo-cluster       Same as remote-cluster INVENTORY=contabo"
	@echo "    make home-lan-cluster      Same as remote-cluster INVENTORY=home-lan"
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
	@echo "  \033[36mREMOTE\033[0m  (SSH — INVENTORY=contabo|home-lan|…, requires secrets/)"
	@echo "    make list-inventories      Show inventory names and current default"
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
	@echo "    make sops-setup            Generate secrets/age.key + .sops.yaml"
	@echo "    make sops-encrypt-overlays Re-encrypt *.secret.plain.yaml in app overlays"
	@echo "    make sops-sync-age         Push age.key to flux-system/sops-age on cluster"
	@echo ""
	@echo "  \033[36mWSL\033[0m"
	@echo "    make sync                  Sync project to /mnt/d/work/homelab (auto on vagrant-cluster)"
	@echo ""
	@echo "  \033[2mVM names: k3s-master-1 | k3s-worker{1-3} | haproxy{1,2} | pfsense | nessus\033[0m"
	@echo ""
