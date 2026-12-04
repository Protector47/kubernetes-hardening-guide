# RBAC access review

Run quarterly per cluster (K8S-LOG-06). Export current bindings first:

```bash
kubectl get clusterrolebindings -o json > crb.json
kubectl get rolebindings -A -o json > rb.json
```

| Field | Value |
| --- | --- |
| Cluster | |
| Reviewer | |
| Date | YYYY-MM-DD |

## cluster-admin holders (K8S-IAM-02)

| Subject | Kind | Binding | Expected? | Action |
| --- | --- | --- | --- | --- |
| system:masters | Group | cluster-admin | yes (built in) | none |
| | | | | |

On EKS also list access entries with `AmazonEKSClusterAdminPolicy`. On AKS confirm local accounts are disabled.

## Privileged grants (K8S-IAM-05)

List every non system subject that holds one of: secrets read, pods create, pods/exec, escalate, bind, impersonate, nodes/proxy, serviceaccounts/token create, webhook update, CSR approve.

| Subject | Right | Scope (namespace or cluster) | Owner | Still needed? | Action |
| --- | --- | --- | --- | --- | --- |
| | | | | | |

## Cluster wide bindings to users (K8S-IAM-03)

| Binding | User | Replace with group? | Action |
| --- | --- | --- | --- |
| | | | |

## Custom roles with wildcards (K8S-IAM-04)

| Role | Source (chart, team) | Scoped alternative | Action |
| --- | --- | --- | --- |
| | | | |

## Workloads that can create pods or bindings (K8S-IAM-06)

| Service account | Namespace | Why | Action |
| --- | --- | --- | --- |
| | | | |

## Sign off

- [ ] Tickets filed for every action
- [ ] Removed access confirmed with `kubectl auth can-i`
