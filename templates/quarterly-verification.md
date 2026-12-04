# Quarterly verification

One per cluster per quarter (K8S-LOG-06). Attach the raw outputs.

| Field | Value |
| --- | --- |
| Cluster | |
| Provider and version | |
| Quarter | YYYY-Qn |
| Reviewer | |

## Automated checks

- [ ] `scripts/k8s-readonly-check.sh` output attached. Failures: ___
- [ ] CIS benchmark (kube-bench or provider) output attached. Failures: ___
- [ ] Admission tests pass on a staging cluster (`scripts/test-admission.sh` adapted to your policies)

## Manual checks

| Control | Check | Result | Ticket |
| --- | --- | --- | --- |
| K8S-CP-01 | API endpoint access list matches the approved CIDRs | | |
| K8S-CP-04 | Version within support, last patch applied within 30 days | | |
| K8S-IAM-02 | cluster-admin holders match the break glass list | | |
| K8S-IAM-05 | RBAC access review completed (`templates/rbac-access-review.md`) | | |
| K8S-IAM-09 | Node roles carry only node policies | | |
| K8S-NET-03 | Metadata endpoint test from an app pod fails | | |
| K8S-SUP-03 | Running images with fixable critical CVEs: count | | |
| K8S-NODE-05 | Runtime sensor test event reached the SIEM | | |
| K8S-LOG-03 | Each alert fired at least once in test this quarter | | |
| K8S-SEC-05 | Last restore test date | | |

## Exceptions reviewed

| Control | Namespace or workload | Expires | Renewed or removed |
| --- | --- | --- | --- |
| | | | |
