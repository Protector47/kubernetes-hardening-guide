# 01. API server and control plane

The API server is the front door to everything in the cluster. If an attacker can talk to it with any identity that has rights, the rest of this guide is cleanup. Lock the endpoint down first, then remove the paths that skip authentication.

## Endpoint exposure (K8S-CP-01)

A public API endpoint is not a vulnerability by itself, but it turns every leaked kubeconfig or token into a remote foothold. Prefer a private endpoint reached through VPN, a bastion with SSO, or the provider's private access option.

If you need the public endpoint (CI runners outside your network, for example), restrict it to known egress CIDRs.

```bash
# EKS
aws eks describe-cluster --name prod --query 'cluster.resourcesVpcConfig.{public:endpointPublicAccess,private:endpointPrivateAccess,cidrs:publicAccessCidrs}'
# AKS
az aks show -g rg-prod -n prod --query '{private:apiServerAccessProfile.enablePrivateCluster,ranges:apiServerAccessProfile.authorizedIpRanges}'
# GKE
gcloud container clusters describe prod --region europe-west1 --format='value(masterAuthorizedNetworksConfig)'
```

`0.0.0.0/0` in `publicAccessCidrs` is the default on EKS. Change it.

## Anonymous access (K8S-CP-02, K8S-CP-03)

Kubernetes allows anonymous requests by default and maps them to `system:anonymous` in the group `system:unauthenticated`. Out of the box that group can only read discovery and version info. The risk is a binding someone adds later, usually while debugging a dashboard or a health check.

Test from inside the network:

```bash
curl -sk https://<api-endpoint>/api            # want 401
curl -sk https://<api-endpoint>/api/v1/pods    # want 401, never 200
```

A 403 means anonymous auth is on and RBAC is the only thing stopping the request. On 1.32 and later, self managed clusters can use an AuthenticationConfiguration file to allow anonymous only for `/livez`, `/readyz`, and `/healthz`.

List bindings that grant anything to anonymous users:

```bash
kubectl get clusterrolebindings,rolebindings -A -o json \
  | jq -r '.items[] | select(any(.subjects[]?; .name=="system:anonymous" or .name=="system:unauthenticated")) | .metadata.name'
```

Only `system:public-info-viewer` should come back. `scripts/k8s-readonly-check.sh` runs this check.

kubeadm clusters (including kind) also have `kubeadm:bootstrap-signer-clusterinfo` in kube-public. It lets anonymous users read the `cluster-info` ConfigMap so new nodes can join with a bootstrap token. The check script flags it on purpose. Remove it if you do not join nodes that way, or record it as a known exception.

## Version and patching (K8S-CP-04)

Upstream supports the three newest minor versions, roughly 14 months each. Providers add extended support for a fee. Running out of support means CVE fixes stop, and the upgrade you eventually do skips several minors at once.

Practical cadence:

- Track the provider release calendar. Plan the minor upgrade within 3 months of availability.
- Apply patch releases within 30 days. Most managed providers do the control plane for you, but node pools still need a rollout.
- Run `kubectl deprecations` tooling (Pluto, kubent) in CI before each minor upgrade so removed APIs do not block you on the day.

## Secrets encryption at rest (K8S-CP-05)

Secrets in etcd are base64, not encrypted. Disk encryption on the etcd volume protects stolen disks, not a stolen etcd backup or snapshot. Envelope encryption with a KMS key means the backup is useless without the key.

- EKS: envelope encryption is on by default for clusters on 1.28 and later, with an AWS owned key. Use a customer managed KMS key if you need to control key access, audit decrypt calls, or revoke.
- AKS: KMS etcd encryption with Key Vault.
- GKE: application layer secrets encryption with Cloud KMS.
- Self managed: `EncryptionConfiguration` with a `kms` v2 provider listed first. After enabling, rewrite existing Secrets: `kubectl get secrets -A -o json | kubectl replace -f -`.

## etcd (K8S-CP-06)

Managed clusters do not expose etcd. Self managed clusters must:

- Require client certificates (`--client-cert-auth=true`) and peer certificates (`--peer-client-cert-auth=true`).
- Use a separate CA for etcd from the cluster CA, so a cluster client cert cannot talk to etcd.
- Firewall 2379 and 2380 to control plane nodes only.

Anyone who can read etcd directly bypasses RBAC, admission, and audit.

## Node authorizer and NodeRestriction (K8S-CP-07)

The Node authorizer limits each kubelet to objects for pods scheduled on that node. NodeRestriction stops a kubelet from labeling other nodes or itself with labels that steer workloads (anything under `node-restriction.kubernetes.io/`). Without them, a compromised node can read every Secret in the cluster.

Managed providers enable both. For self managed clusters, check the kube-apiserver manifest:

```bash
grep -E 'authorization-mode|enable-admission-plugins' /etc/kubernetes/manifests/kube-apiserver.yaml
```

## Component ports (K8S-CP-08)

| Port | Component | Should be reachable from |
| --- | --- | --- |
| 6443 or 443 | API server | Admins, CI, nodes |
| 10250 | Kubelet API | Control plane only |
| 10255 | Kubelet read only | Nobody. Disable it. |
| 10257 | Controller manager | Localhost |
| 10259 | Scheduler | Localhost |
| 2379, 2380 | etcd | Control plane only |

Pods do not need to reach node ports. The default deny NetworkPolicy in guide 04 helps, but host network traffic and some CNIs skip it, so also restrict 10250 in node security groups or the host firewall.
