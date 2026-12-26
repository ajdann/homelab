---
name: local-cluster
description: Manage this repo's local K3s VM on Vagrant and VirtualBox. Use for local status, startup, shutdown, provisioning or recreation ("pokreni lokalno", "provjeri stanje lokalne instance"). Skip conceptual Vagrant questions, remote targets and app-only deployments.
---

# Local K3s lifecycle

Resolve the requested operation before choosing a command. Planning, simulation or an explicit ban on starting VirtualBox means filesystem inspection only. Even status can contact the provider. Skip Make, Vagrant and VBoxManage in that mode and label runtime state unknown unless supplied.

## Identify the target

Read the root makefile, infra/Vagrantfile, infra/vagrant/config/vm_resources.rb and infra/vagrant/vms/k3s_master.rb. Confirm the enabled master, provider, host paths, resources, SSH port and disk plugin requirement. Use the checkout containing infra/Vagrantfile. The current Make startup targets hardcode k3s-master-1. Stop on a conflicting target, provider override or ambiguous checkout.

For live operations verify required executables and plugins, then inspect the named VM via `vagrant status k3s-master-1 --machine-readable` from infra on Windows (vagrant.exe on the Windows-mounted path in WSL). Match the exact machine and state record. Failed, missing, conflicting or transient results mean unknown. Resolve the cause before changing anything. Local metadata alone cannot establish live state.

## Choose the smallest action

- Status only: report the observed state and stop. For requested cluster health on a running VM use the guest checks below.
- Start existing: running needs no startup. For poweroff use `make vagrant-vm` from the repo root after the sync check below. For saved state use `vagrant resume k3s-master-1` from infra. If not_created, check the working directory and existing VM identity before offering creation. Clarify VM-only versus full bootstrap if unspecified.
- Explicit creation: check available memory, disk, configured host ports and required inputs by presence only. VM-only uses `make vagrant-vm`. Full fresh bootstrap uses `make vagrant-cluster` after both checks below. A VM previously created without provisioning may need explicit `make provision VM=k3s-master-1` once running. Reserve that for requested provisioning.
- Stop: use `make halt VM=k3s-master-1` for a running master. Already off or absent needs no change.
- Recreation: identify the exact machine, data at risk and recovery option. Require explicit informed confirmation before destruction. The destroy target forces deletion and defaults to all VMs without VM=. Recheck state after each step. Never destroy as error recovery.

## Check side effects before execution

1. WSL targets depending on sync use rsync --delete. Verify source and destination, preview differences for distinct trees and stop for unapproved overwrites or deletions. For an existing Windows checkout, prefer running from that checkout in Windows without WSL sync. Avoid bare make up, which targets all enabled VMs.
2. Inspect prune-tailscale-before-vagrant and Ansible prune settings before bootstrap or reprovisioning. Cold startup can delete devices across the tailnet by tag, even after a failed status check. Establish the affected scope and obtain approval for device removal before continuing. Treat unknown scope as a blocker. Never print secret values.

## Verify

Repeat targeted status after changes. For requested K3s startup or health on a running VM, use `vagrant ssh k3s-master-1 -c "sudo k3s kubectl get nodes"` from infra. Check the intended node is Ready. For GitOps readiness inspect `sudo k3s kubectl get kustomizations -A` in the same guest. Report observed VM, node and Flux states separately, marking skipped checks as unverified. After an exercise, report the date, target, deployed revision if known, sanitized result and any incorrect procedure steps. Follow [documentation review](../../../docs/delivery-security.md#documentation-review) for authorized updates. On failure preserve state and report the failed step and next diagnostic.
