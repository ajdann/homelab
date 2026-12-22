# Ansible provisioner Python dependencies

The K3s master uses the Ubuntu 22.04 guest's Python 3.10. The Vagrant shell provisioner named ansible-dependencies installs infra/ansible/requirements.txt with hash verification before running the Ansible playbooks. The lock covers Ansible and its Python dependencies. Ansible Galaxy collections, Ubuntu packages and the separate /opt/pyenv environment used by some Kubernetes tasks are outside this audit.

Edit infra/ansible/requirements.in to change direct dependencies. Regenerate the lock from the repository root with uv.

```sh
uv pip compile infra/ansible/requirements.in --python-version 3.10 \
  --python-platform x86_64-manylinux_2_35 --generate-hashes \
  --output-file infra/ansible/requirements.txt
```

Add --upgrade-package with the package name for a targeted update, or --upgrade to refresh all versions. CI installs the lock on Linux with Python 3.10, checks dependency consistency and audits the same pinned versions against the PyPI advisory service. Read the job summary for each advisory and its decision. Scanner errors and skipped packages fail CI.

## Temporary exceptions

The proposed baseline lists two findings in Ansible releases constrained by the guest's Python version. Each exception applies to a specific package, version and advisory ID. Findings remain in the CI summary. An exception expires at the start of the listed UTC date.

Review any change to the exceptions in a PR. Record why the fix cannot ship now, who will follow up and when the exception expires. Remove the entry after installing and auditing a supported release with a fix. Updating the controller runtime and validating a real provisioning run are separate tasks.

For an existing guest, run the full provision sequence when applying the lock. A run limited to an ansible_local provisioner skips the dependency installation step.
