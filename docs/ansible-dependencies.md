# Ansible provisioner Python dependencies

The K3s master keeps Ubuntu 22.04 and its system Python. The Vagrant shell provisioner named ansible-dependencies installs the Ansible controller under /opt/homelab-ansible. It verifies the checksum of the pinned CPython 3.13 Linux build and installs the Python lock with hash verification. Vagrant runs ansible-playbook and ansible-galaxy from this environment. Some managed Kubernetes tasks continue to use /opt/pyenv.

CI uses the same installer on an Ubuntu 22.04 runner. It checks dependency consistency, runs an Ansible ping against the runner's system Python and verifies the syntax of the three provisioner playbooks. This exercises the two Python environments without running the K3s roles. Ansible Galaxy packages installed separately, Ubuntu packages and /opt/pyenv are outside the Python package audit.

## Update the controller

Edit infra/ansible/requirements.in to change direct dependencies. Rebuild the lock from the repository root with uv.

```sh
uv pip compile infra/ansible/requirements.in --python-version 3.13.18 \
  --python-platform x86_64-manylinux_2_35 --generate-hashes \
  --output-file infra/ansible/requirements.txt
```

Use --upgrade-package with the package name for a targeted update or --upgrade to refresh all versions. When updating Python, change the version, build tag and release checksum in infra/ansible/install-controller.sh and regenerate the lock. The installer keeps environments by runtime and lock hash. It selects the new environment only after the dependency check passes. Superseded environments can be removed after validating the upgrade.

## Audit and rollout

The audit checks every pinned distribution against the PyPI advisory service. Known vulnerabilities, skipped packages and invalid reports fail CI. The previous exceptions for PYSEC-2026-1119 and PYSEC-2026-3458 were removed when moving to the supported Ansible release.

On an existing guest, run the full provision sequence when applying the change. Running only an ansible_local provisioner skips environment setup. Provisioning on VirtualBox remains a separate validation. Reverting the PR restores the previous provisioning configuration. The isolated environment stays on disk and the system Python remains available.
