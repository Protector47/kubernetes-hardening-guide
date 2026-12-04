# 08. Audit, detection, and response

The API server audit log records every request: who, what, from where, and whether it was allowed. It is the main source for detecting cluster abuse and the first thing an incident responder asks for.

## Audit logging on and shipped (K8S-LOG-01)

| Provider | What to turn on |
| --- | --- |
| EKS | Control plane logging: `audit` and `authenticator` at minimum, `api` optional. Goes to CloudWatch Logs. |
| AKS | Diagnostic settings: `kube-audit-admin` (writes only, cheaper) or `kube-audit` (everything), plus `guard` for Entra auth. |
| GKE | Admin Activity logs are always on. Enable Data Access logs for read visibility. |
| Self managed | `--audit-policy-file` and `--audit-log-path` or a webhook backend. |

Then forward to the SIEM. Logs that only live in the provider console get checked after the incident, if at all.

## Audit policy (K8S-LOG-02)

`policies/audit/audit-policy.yaml` is a starting point for self managed clusters:

- `Metadata` for Secrets, ConfigMaps, and token requests, so you see who read what without logging the values.
- `RequestResponse` for RBAC, admission configuration, and CSR changes, so you see exactly what access was granted.
- `Request` for exec, attach, port forward, ephemeral containers, and `nodes/proxy`.
- `None` for high volume noise (leases, events, health checks).

Managed providers use their own policy. Check what you get by searching for a known exec and a known RoleBinding change and confirming the request body is present.

## Alerts (K8S-LOG-03)

Start with these. Each one is rare in a healthy cluster and common in an intrusion.

| Alert | Audit log signal |
| --- | --- |
| New cluster-admin binding | `create` or `update` on `clusterrolebindings` with `roleRef.name` = `cluster-admin` |
| Exec into production | `create` on `pods/exec` or `pods/attach` in prod namespaces by a human identity |
| Privileged pod created | `create` on `pods` with `privileged`, `hostPID`, `hostNetwork`, or `hostPath` outside system namespaces |
| Anonymous request allowed | `user.username` = `system:anonymous` with a 2xx response on anything other than health endpoints |
| Admission tampering | any write to `validatingadmissionpolicies`, `validatingadmissionpolicybindings`, `validatingwebhookconfigurations`, `mutatingwebhookconfigurations` outside the GitOps identity |
| Secret enumeration | `list` on `secrets` across namespaces, or many `get` calls on Secrets by one identity in a short window |
| Token minting | `create` on `serviceaccounts/token` by a human identity |
| CSR approval | `update` on `certificatesigningrequests/approval` outside the expected approver |
| PSA label change | `patch` or `update` on a Namespace that changes `pod-security.kubernetes.io/enforce` |

Example in Kusto for AKS (`AKSAuditAdmin` table, resource specific mode):

```kusto
AKSAuditAdmin
| where Verb in ("create", "update", "patch")
| where ObjectRef.resource == "clusterrolebindings"
| where tostring(RequestObject.roleRef.name) == "cluster-admin"
| project TimeGenerated, User.username, ObjectRef.name, SourceIps
```

Example in CloudWatch Logs Insights for EKS:

```text
fields @timestamp, user.username, objectRef.namespace, objectRef.name
| filter @logStream like /kube-apiserver-audit/
| filter objectRef.subresource = "exec" and verb = "create"
| filter objectRef.namespace like /^prod-/
| sort @timestamp desc
```

Check field names against real events before you page anyone on them.

## Container logs (K8S-LOG-04)

The audit log covers the API. Application and container logs cover what happened inside. Run a node level collector (Fluent Bit, the provider agent, or the OpenTelemetry Collector) and keep logs for at least 90 days. Pods are deleted, nodes are replaced, and local logs go with them.

## Incident runbook (K8S-LOG-05)

`templates/compromised-workload-runbook.md` covers three cases: a compromised pod, a leaked kubeconfig or token, and a malicious image. The key points:

- Isolate before you delete. Apply a deny all NetworkPolicy to the pod's labels and cordon the node. Deleting the pod destroys evidence.
- Capture the pod spec, logs, and a node snapshot before cleanup.
- Revoke the identity. For service accounts, delete and recreate the service account (bound tokens are tied to its UID). For humans, disable in the IdP and check for tokens and certs they minted.
- Assume cloud credentials reachable from the pod are exposed until you show otherwise (node role, workload identity role, mounted secrets).

## Quarterly verification (K8S-LOG-06)

Every quarter, per cluster:

1. Run `scripts/k8s-readonly-check.sh` and file tickets for every FAIL.
2. Run a CIS Kubernetes Benchmark scan: kube-bench for self managed, or the provider version (CIS EKS, CIS AKS, CIS GKE benchmarks, often built into the provider security tools).
3. Review cluster-admin holders, privileged RBAC grants (guide 02), and admission exceptions.
4. Fill in `templates/quarterly-verification.md`.
