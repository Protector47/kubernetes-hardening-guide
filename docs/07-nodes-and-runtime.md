# 07. Nodes and runtime

A node holds the credentials of every pod scheduled on it, plus its own. Treat nodes as cattle: minimal, replaced often, and watched.

## Node OS and replacement (K8S-NODE-01)

Use a container focused OS maintained by the provider or a project with a security response process:

| Option | Notes |
| --- | --- |
| Bottlerocket | EKS. Read only root, no package manager, atomic updates. |
| Azure Linux | AKS. Small package set, Microsoft maintained. |
| Container Optimized OS | GKE default. Read only root, auto updates. |
| Talos | Self managed. API only, no SSH. |

Patch by replacing nodes, not by running package updates on live hosts. Managed node groups and node auto provisioning (Karpenter, AKS node auto provisioning, GKE auto upgrade) can roll nodes on a schedule. A 30 day maximum node age keeps kernel and runtime patches current and clears anything an attacker left behind.

## No SSH (K8S-NODE-02)

SSH keys on nodes are long lived credentials that bypass Kubernetes audit. Use:

- EKS: SSM Session Manager on the node role (scoped), or `kubectl debug node/<name>`.
- AKS: `kubectl debug node/<name>` or Azure Bastion for break glass.
- GKE: OS Login with IAP, or `kubectl debug`.

`kubectl debug node` creates a pod with host access, which is privileged by definition. It goes through the API server, so it is audited and needs RBAC to create pods in the target namespace. Restrict who can run it.

## Kubelet configuration (K8S-NODE-03)

The kubelet API on 10250 can exec into any pod on the node. Its config must have:

```yaml
authentication:
  anonymous:
    enabled: false
  webhook:
    enabled: true
authorization:
  mode: Webhook
readOnlyPort: 0
```

Check a live node through the API server (needs `get` on `nodes/proxy`, which is itself a privileged right, see guide 02):

```bash
kubectl get --raw "/api/v1/nodes/<node>/proxy/configz" | jq '.kubeletconfig | {anon: .authentication.anonymous.enabled, authz: .authorization.mode, ro: .readOnlyPort}'
```

Managed node images ship with these settings. Custom AMIs and bootstrap scripts are where they drift.

## Certificate rotation (K8S-NODE-04)

Set `rotateCertificates: true` for the client certificate and `serverTLSBootstrap: true` for the serving certificate. Serving certificates then need approval. Use the provider's approver or a controller like kubelet-csr-approver that checks the requesting node matches the SANs. Do not auto approve every CSR.

## Runtime detection (K8S-NODE-05)

Admission stops bad specs. It does not see a shell spawned inside a legitimate container. Runtime sensors watch syscalls and process trees on the node.

| Option | Where |
| --- | --- |
| GuardDuty EKS Runtime Monitoring | EKS, managed agent |
| Defender for Containers | AKS, EKS, GKE |
| GKE Threat Detection (Security Command Center) | GKE |
| Falco | Any. Open source rules, eBPF driver. |
| Tetragon | Any. eBPF, can also enforce. |

Signals worth paging on: shell in a container that never runs one, write to a binary directory, outbound connection to a new destination from a database pod, reading service account tokens from another process, and container drift (a new executable that was not in the image).

Generate a test event after install and confirm it reaches the SIEM. A sensor nobody has seen fire is untested.

## Control plane and system pools (K8S-NODE-06)

On self managed clusters, control plane nodes carry the `node-role.kubernetes.io/control-plane:NoSchedule` taint. Keep it. Workloads on control plane nodes sit next to etcd and the API server certificates.

On managed clusters, a system node pool for add ons (CoreDNS, CNI, CSI, security agents) with a taint keeps app pods off the nodes that run cluster critical components with powerful service accounts.
