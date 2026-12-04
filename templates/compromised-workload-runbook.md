# Runbook: compromised workload, leaked credential, or malicious image

Copy into your on call wiki and fill in the blanks for your clusters (K8S-LOG-05). Practice it at least once a year.

| Field | Value |
| --- | --- |
| Cluster names and providers | |
| SIEM search for audit logs | |
| Runtime detection console | |
| Break glass procedure | link |
| Cloud incident runbook | link |

## Case 1: compromised pod

Trigger: runtime alert (shell, drift, unexpected egress), or app level evidence of RCE.

1. **Record** the pod name, namespace, node, image digest, service account, and labels.

   ```bash
   kubectl -n <ns> get pod <pod> -o yaml > pod.yaml
   kubectl -n <ns> logs <pod> --all-containers --timestamps > pod.log
   ```

2. **Isolate the pod, do not delete it.** Apply a NetworkPolicy that selects a quarantine label, then add the label. Remove the pod from its Service by changing its app label so the ReplicaSet starts a replacement.

   ```yaml
   apiVersion: networking.k8s.io/v1
   kind: NetworkPolicy
   metadata:
     name: quarantine
     namespace: <ns>
   spec:
     podSelector:
       matchLabels:
         security.protector47.com/quarantine: "true"
     policyTypes: ["Ingress", "Egress"]
   ```

   ```bash
   kubectl -n <ns> label pod <pod> security.protector47.com/quarantine=true app.kubernetes.io/name=quarantined --overwrite
   ```

   NetworkPolicies are additive. Changing the app label drops the pod out of most allow policies, but any policy with an empty podSelector (such as `allow-dns-egress`) still applies. If your CNI has explicit deny rules (Cilium, Calico), use one for the quarantine label.

3. **Cordon the node** so nothing new lands on it: `kubectl cordon <node>`.
4. **Capture** a node disk snapshot through the cloud provider, and memory if your tooling supports it.
5. **Scope credential exposure.** Everything the pod could read is exposed:
   - Its service account token. Delete and recreate the service account to invalidate bound tokens.
   - Mounted Secrets and env values. Rotate at the source.
   - Its workload identity role. Review cloud audit logs for that role since the earliest suspicious time.
   - The node role, if the metadata endpoint was reachable (K8S-NET-03).
6. **Hunt** in the audit log for API calls by the service account since the earliest suspicious time.
7. **Rebuild.** Drain and delete the node. Redeploy from a known good image digest.

## Case 2: leaked kubeconfig or token

1. Identify the identity in the credential (user, group, service account, or certificate CN).
2. Revoke:
   - IdP user: disable the account and revoke sessions in the IdP.
   - Service account token: delete and recreate the service account, or delete the legacy token Secret.
   - Client certificate: cannot be revoked. Remove every RBAC binding for its user and groups. If the group is `system:masters`, rotate the cluster CA (plan for downtime).
3. Search the audit log for requests by that identity from unexpected source IPs.
4. Check for persistence: new bindings, new service accounts, new tokens (`serviceaccounts/token`), approved CSRs, new webhooks, new DaemonSets or CronJobs.

## Case 3: malicious or backdoored image

1. Find every running pod with the digest:

   ```bash
   kubectl get pods -A -o json | jq -r --arg d "sha256:<digest>" '.items[] | select(any(.status.containerStatuses[]?; .imageID | endswith($d))) | .metadata.namespace + "/" + .metadata.name'
   ```

2. Block it at admission. Remove the tag from the registry and add a deny for the digest to your admission policy.
3. Treat each running pod as Case 1.
4. Trace how it got in: registry push logs, CI run, base image update, chart change.

## Close out

- [ ] Timeline written
- [ ] Credentials rotated and confirmed
- [ ] Control gaps filed against the catalog ids that would have stopped or detected it
