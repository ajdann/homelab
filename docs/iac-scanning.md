# IaC checks on pull requests

| Scope | Scanner and input | Review |
| --- | --- | --- |
| Ansible | Checkov reads infra/ansible. A synthetic playbook checks both outcomes of CKV_ANSIBLE_2. | A get_url task that disables TLS verification fails CI when detected. Other findings are advisory. |
| Terraform | Checkov and Trivy read infra/terraform using configuration-file scanners. | Check the evaluation counts. General cloud rules have limited applicability to Telmate Proxmox. In this tree neither scanner flagged pm_tls_insecure = true. Review provider TLS configuration explicitly. |
| Kubernetes | Checkov reads source manifests. Trivy scans the Kustomize render of clusters/homelab and tests its privileged-container rule with two Pods. | Review findings in context, including namespace exceptions. HelmRelease objects describe chart inputs. The render does not expand externally hosted charts. Separately reconciled components and inactive overlays receive the Checkov source scan only. |

Checkov reports passed, failed and skipped policies. Trivy reports evaluations and failures. Rule IDs and file locations appear in job logs. An empty Terraform scan indicates a coverage gap. A tool error or broken control fixture fails the job. The Trivy workflow uses bundled policies and the pinned release checksum. Update the version and checksum together and verify both fixtures.

Reproduce on Linux with the workflow tool versions, jq and kustomize. Set GITHUB_STEP_SUMMARY to a temporary file and run each script under scripts/ci with bash. The scripts only render and inspect configuration.

## PR report

On PRs from this repository, the Security checks workflow calls three independently configured workflows (checkov.yml, trivy.yml and ansible-sca.yml). It updates one comment after the three jobs finish. Each row shows the job result, a short findings preview when available and the report links to the full Actions run. The three scan jobs run with read-only permissions. A separate job can write the comment and does not check out the branch. Fork PRs retain the job summaries in Actions.
