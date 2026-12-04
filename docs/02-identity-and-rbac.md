# 02. Authentication and RBAC

Most cluster compromises I review start with a credential, not an exploit: a kubeconfig in a laptop backup, a CI token with cluster-admin, or a service account that could create pods. RBAC mistakes are quiet. Nothing breaks when a role is too broad.

## Human access (K8S-IAM-01)

People sign in through the IdP and get short lived tokens. That gives you MFA, offboarding in one place, and group based access.

| Provider | Mechanism |
| --- | --- |
| EKS | IAM Identity Center or federated IAM roles, mapped with access entries. `aws eks get-token` in kubeconfig. |
| AKS | Entra ID integration with Azure RBAC or Kubernetes RBAC. Disable local accounts (`--disable-local-accounts`). |
| GKE | Google identities or Google Groups for RBAC. `gke-gcloud-auth-plugin`. |
| Self managed | OIDC through the API server's structured authentication config, kubelogin on the client. |

Client certificates cannot be revoked in Kubernetes. A cert issued to a person stays valid until it expires, even after they leave. Do not issue them to humans. Watch for approved CSRs:

```bash
kubectl get csr -o custom-columns=NAME:.metadata.name,SIGNER:.spec.signerName,USER:.spec.username,AGE:.metadata.creationTimestamp
```

## cluster-admin (K8S-IAM-02)

`cluster-admin` is root. Keep it to:

- A break glass group, with membership empty by default and time boxed elevation through your access tool.
- The provider's bootstrap identity, if the provider requires it.
- `system:masters`, which exists on every cluster and cannot be removed by RBAC. Do not issue certificates in that group.

`policies/admission/protect-cluster-admin-bindings.yaml` rejects new bindings to `cluster-admin` for anyone except the break glass group. On EKS, also review access entries with `AmazonEKSClusterAdminPolicy`, because they grant admin without any ClusterRoleBinding.

## Team access model (K8S-IAM-03)

A model that holds up at scale:

| Group | Binding | Where |
| --- | --- | --- |
| `team-x-view` | `view` ClusterRole | RoleBinding in team-x namespaces, including prod |
| `team-x-dev` | `edit` ClusterRole | RoleBinding in team-x non prod namespaces |
| `platform-ops` | custom operator role | ClusterRoleBinding, reviewed quarterly |
| `k8s-break-glass` | `cluster-admin` | ClusterRoleBinding, empty group |

Binding a ClusterRole through a RoleBinding is fine and normal. It grants the rules only in that namespace. The problem is a ClusterRoleBinding, which grants them everywhere.

Bind to groups, not users. User bindings outlive the person's role change.

## Wildcards (K8S-IAM-04)

`verbs: ["*"]` or `resources: ["*"]` in a custom role grants every current and future resource, including CRDs installed later. Operators often ship these. Read the chart's RBAC before installing and push upstream for scoped rules where you can.

## Rights that are admin in disguise (K8S-IAM-05)

These look narrow but lead to full control. Treat any grant of them as privileged and review it.

| Right | Why it matters |
| --- | --- |
| `get`, `list`, or `watch` on secrets | Reads service account tokens and app credentials. `list` returns the values, not just names. |
| `create` on pods (or any workload kind) | Can mount any service account and Secret in the namespace, or run privileged if admission allows it. |
| `pods/exec`, `pods/attach` | Shell in a running container with its token and mounted secrets. |
| `escalate`, `bind` on roles | Grant yourself rights you do not hold. |
| `impersonate` | Act as another user, group, or service account. |
| `nodes/proxy` | Talk to the kubelet API, which includes exec on any pod on the node. |
| `create` on `serviceaccounts/token` | Mint tokens for any service account in scope. |
| `update` on validating or mutating webhooks | Turn off admission controls. |
| `approve` on CSRs | Issue client certificates, possibly in privileged groups. |

Check a group's effective rights with impersonation (you need `impersonate` yourself, so run this as an admin during review):

```bash
kubectl auth can-i --list --as=reviewer@example.com --as-group=team-x-dev -n team-x
```

## Workload permissions (K8S-IAM-06, K8S-IAM-07, K8S-IAM-08)

Most application pods never call the Kubernetes API. Give them nothing.

- Set `automountServiceAccountToken: false` on the `default` service account in every app namespace, and on pod specs. `policies/namespaces/app-namespace.yaml` does this.
- Create a dedicated service account for each workload that does call the API, with a Role scoped to the exact resources and verbs.
- CI runners, GitOps controllers, and operators legitimately create workloads. List them by name and keep them in their own namespaces.

Since 1.24, tokens are projected, bound to the pod, and expire (one hour by default, refreshed by the kubelet). Older clusters and some tools still create `kubernetes.io/service-account-token` Secrets, which never expire. Find and delete them:

```bash
kubectl get secrets -A --field-selector type=kubernetes.io/service-account-token
```

If a tool needs a token outside the cluster, issue a short lived one with `kubectl create token <sa> --duration=1h` instead.

## Cloud access from pods (K8S-IAM-09)

Pods inherit the node's cloud identity through the metadata endpoint unless you stop them. That usually means every pod can do what the node role can: pull from every registry, read SSM parameters, sometimes much more.

- EKS: EKS Pod Identity or IRSA per service account. Keep node roles to `AmazonEKSWorkerNodePolicy`, `AmazonEC2ContainerRegistryPullOnly`, and the CNI policy (or move the CNI policy to IRSA too).
- AKS: Microsoft Entra Workload ID with federated credentials per service account.
- GKE: Workload Identity Federation for GKE. Node service account with minimal roles, not the default compute account.

Then block the metadata endpoint for pods (K8S-NET-03 in guide 04). Workload identity without that block still leaves the node role reachable.
