# Namespace onboarding record

Fill in one per application namespace. Keep it next to the namespace manifests in the GitOps repo.

| Field | Value |
| --- | --- |
| Namespace | |
| Owning team | |
| Team groups (view / dev) | |
| Environment | dev / staging / prod |
| Data classification | public / internal / confidential / restricted |
| Created | YYYY-MM-DD |

## Baseline applied

- [ ] Namespace labels from `policies/namespaces/app-namespace.yaml`: PSA `restricted` and tier `app` (K8S-POD-01)
- [ ] `default` ServiceAccount with automount off (K8S-IAM-07)
- [ ] ResourceQuota and LimitRange (K8S-POD-07)
- [ ] `default-deny-all` and `allow-dns-egress` NetworkPolicies (K8S-NET-02)
- [ ] Team RoleBindings to groups only: `view` in prod, `edit` in non prod (K8S-IAM-03)
- [ ] Production writes only through the GitOps or pipeline identity (K8S-SUP-06)

## Allowed flows

| From | To | Port | Policy name |
| --- | --- | --- | --- |
| ingress controller | | | allow-ingress-from-gateway |
| | | | |

## Service accounts that call the API

| Service account | Role | Why it needs it |
| --- | --- | --- |
| | | |

## Cloud access (workload identity)

| Service account | Cloud role or identity | Permissions summary |
| --- | --- | --- |
| | | |

## Exceptions

| Control | Workload | Reason | Approved by | Expires |
| --- | --- | --- | --- | --- |
| K8S-POD-05 | | app writes to its install directory | | |
