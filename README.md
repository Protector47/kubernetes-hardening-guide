<p align="center">
  <img src="assets/banner.svg" alt="Kubernetes Hardening Guide" width="100%">
</p>

# Kubernetes Hardening Guide

[![CI](https://github.com/Protector47/kubernetes-hardening-guide/actions/workflows/ci.yml/badge.svg)](https://github.com/Protector47/kubernetes-hardening-guide/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Hardening notes for teams that run their own Kubernetes clusters, managed (EKS, AKS, GKE) or self managed. Each control has a severity, a scope, and a command to prove it is in place.

The cluster incidents I review rarely start with a Kubernetes CVE. They start with a kubeconfig in a laptop backup, a service account that could create pods, a pod that could reach the metadata endpoint, or a chart that shipped a privileged DaemonSet nobody read. This repo is the list of controls that close those paths and the evidence to collect for each.

What you get:

- **56 controls** in a machine readable catalog ([controls/controls.yaml](controls/controls.yaml)), each with severity, scope (cluster or every namespace), and a verify step.
- **Eight guides** covering the control plane, RBAC, workload security, network, supply chain, secrets, nodes, and audit.
- **Six admission policies** written as native ValidatingAdmissionPolicy (no webhook to run), in [policies/admission/](policies/admission/). CI applies them to a kind cluster and checks 15 allow and deny fixtures.
- **Namespace baseline**: Pod Security labels, quota, limits, default service account, and a reference Deployment that passes restricted, in [policies/namespaces/](policies/namespaces/).
- **NetworkPolicy set**: default deny, DNS, ingress from the gateway, and HTTPS egress that still blocks the metadata endpoint, in [policies/network/](policies/network/).
- **An audit policy** for self managed API servers, in [policies/audit/](policies/audit/).
- **A read only check script** ([scripts/k8s-readonly-check.sh](scripts/k8s-readonly-check.sh)) that reports PASS or FAIL per control.
- **Templates** for namespace onboarding, RBAC review, a compromised workload runbook, and quarterly verification.

It is for owners of the clusters. Nothing here scans or touches clusters you do not control.

## Guides

| Guide | Covers |
| --- | --- |
| [01-control-plane.md](docs/01-control-plane.md) | Endpoint exposure, anonymous auth, versions, etcd encryption, Node authorizer, component ports |
| [02-identity-and-rbac.md](docs/02-identity-and-rbac.md) | IdP sign in, cluster-admin, team access model, wildcards, rights that are admin in disguise, service account tokens, workload identity |
| [03-workload-security.md](docs/03-workload-security.md) | Pod Security Admission rollout, privileged, host namespaces, non root, read only root, seccomp, quotas, isolation |
| [04-network.md](docs/04-network.md) | CNI enforcement test, default deny, metadata endpoint, ingress and Service exposure, egress, mTLS |
| [05-supply-chain-and-admission.md](docs/05-supply-chain-and-admission.md) | Approved registries, digests, scanning, signing, protecting admission, GitOps deploy path, charts and operators |
| [06-secrets.md](docs/06-secrets.md) | Secrets in Git, external secret managers, files over env vars, read access, volume encryption and backups |
| [07-nodes-and-runtime.md](docs/07-nodes-and-runtime.md) | Node OS and replacement, SSH, kubelet config, certificate rotation, runtime detection, system pools |
| [08-audit-and-detection.md](docs/08-audit-and-detection.md) | Audit logging per provider, audit policy, nine alerts with example queries, incident runbook, quarterly checks |
| [control-index.md](docs/control-index.md) | Every control in one table, generated from the catalog |

## Where to start

If you only get through part of this, do it in this order. These close the paths I see used most.

1. **Restrict the API endpoint** and move humans to IdP sign in with short lived tokens (K8S-CP-01, K8S-IAM-01).
2. **Cut cluster-admin** down to a break glass group (K8S-IAM-02).
3. **Block the metadata endpoint from pods** and move cloud access to workload identity (K8S-NET-03, K8S-IAM-09).
4. **Enforce Pod Security restricted** on app namespaces (K8S-POD-01).
5. **Default deny NetworkPolicy** in every app namespace (K8S-NET-02).
6. **Audit logs to the SIEM** with alerts on cluster-admin bindings and exec into production (K8S-LOG-01, K8S-LOG-03).

## Run the cluster check

Use a context with cluster wide read access. The built in `view` ClusterRole plus read on RBAC objects covers almost everything. The kubelet config check also needs `nodes/proxy`, and is skipped without it.

```bash
EXTRA_SYSTEM_NAMESPACES="ingress-nginx cert-manager" scripts/k8s-readonly-check.sh --context prod-readonly
```

```text
Context prod-readonly, server v1.34.2
System namespaces: kube-system kube-public kube-node-lease ingress-nginx cert-manager

PASS  K8S-CP-03    no bindings to anonymous or unauthenticated
FAIL  K8S-IAM-02   review cluster-admin subjects (allow only break glass): User:dev@example.com
PASS  K8S-IAM-08   no long lived service account token Secrets
FAIL  K8S-IAM-07   default SA automounts in: shop
FAIL  K8S-POD-01   no PSA enforce (or privileged) in: shop
PASS  K8S-POD-02   no privileged containers or extra capabilities in app namespaces
FAIL  K8S-NET-02   no default deny ingress and egress in: shop
...
```

The exit code is the number of failures, so you can run it from a scheduled job and alert on non zero. Namespaces in `EXTRA_SYSTEM_NAMESPACES` are treated like kube-system. Keep that list short and documented.

## Using the policies

The admission policies need Kubernetes 1.30 or later. Before applying them:

1. Replace `registry.example.com/` in `allowed-registries.yaml` with your registry prefix (keep the trailing slash) and `example:k8s-break-glass` in `protect-cluster-admin-bindings.yaml` with your break glass group.
2. Label application namespaces with `security.protector47.com/tier: app`. Three of the policies only apply there.
3. Change `validationActions` to `["Audit"]` or `["Warn"]` first, watch the audit log for a week, then switch to `["Deny"]`.

To run the same tests CI runs:

```bash
kind create cluster --name p47-test
scripts/test-admission.sh
kind delete cluster --name p47-test
```

The script refuses to run against any context that is not `kind-*`, because it installs cluster wide policies.

## Validating the repo

```bash
pip install -r requirements.txt
python scripts/validate_controls.py
python scripts/validate_manifests.py
python scripts/build_index.py
```

`validate_controls.py` fails if a control is missing a field, an id is duplicated or out of sequence, a doc page does not mention its control, or a doc references a control that does not exist. `validate_manifests.py` checks that every policy has a binding that denies, every message names a control, the default deny policy really denies, the namespace baseline enforces restricted, and no real registry ids slipped in. CI also runs the kind admission tests, a smoke run of the check script against kind, kubeconform schema checks, shellcheck, Markdown and workflow lint, and rejects em and en dashes.

## Scope and assumptions

- Kubernetes 1.30 or later. Provider features are as of late 2026. Providers rename things. If something moved, the intent still applies.
- Pod Security Admission and ValidatingAdmissionPolicy are used because they ship with Kubernetes. Kyverno or Gatekeeper do the same jobs and more. Port the rules if you already run one.
- Audit queries are starting points. Check field names against real events in your SIEM before paging anyone on them.

## Related

- [aws-account-hardening-guide](https://github.com/Protector47/aws-account-hardening-guide) for the AWS account EKS runs in, including IMDSv2 and node roles.
- [identity-hardening-guide](https://github.com/Protector47/identity-hardening-guide) for the Entra ID or Okta tenant your cluster sign in uses.
- [secure-sdlc-playbook](https://github.com/Protector47/secure-sdlc-playbook) for the pipeline gates that scan and sign images.
- [appsec-detection-reference](https://github.com/Protector47/appsec-detection-reference) for application side detections that pair with the cluster alerts here.

## Contributing

Corrections, settings that have moved, and verify steps that worked in production are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE).

---

Maintained by [Protector47](https://github.com/Protector47) | <https://www.protector47.com/>
