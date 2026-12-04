# Control index

Generated from [controls/controls.yaml](../controls/controls.yaml) by `scripts/build_index.py`. Do not edit by hand.

56 controls: 13 critical, 28 high, 15 medium.

Scope `Cluster` means it is set once per cluster. `Every namespace` means each application namespace or workload must pass on its own.

## API server and control plane

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-CP-01](01-control-plane.md) | Keep the API server endpoint private, or restrict the public endpoint to known CIDRs | critical | Cluster | EKS: `aws eks describe-cluster` shows endpointPublicAccess false or publicAccessCidrs without 0.0.0.0/0. AKS: authorized IP ranges or private cluster. GKE: master authorized networks enabled. |
| [K8S-CP-02](01-control-plane.md) | Disable anonymous authentication to the API server, except for the health endpoints your provider needs | critical | Cluster | `curl -sk https://<api>/api` from inside the network returns 401, not 403 or 200. Self managed: kube-apiserver runs with `--anonymous-auth=false` or an AuthenticationConfiguration anonymous block limited to /livez, /readyz, /healthz. |
| [K8S-CP-03](01-control-plane.md) | Remove every RoleBinding or ClusterRoleBinding that grants rights to system:anonymous or system:unauthenticated | critical | Cluster | `scripts/k8s-readonly-check.sh` reports no bindings to system:anonymous or system:unauthenticated (only the default system:public-info-viewer binding is allowed). |
| [K8S-CP-04](01-control-plane.md) | Run a Kubernetes minor version that is inside upstream or provider support and patch within 30 days of release | high | Cluster | `kubectl version` server minor is in the provider's standard support list. Upgrade ticket history shows patch releases applied within 30 days. |
| [K8S-CP-05](01-control-plane.md) | Encrypt Secrets at rest in etcd with a KMS provider, not only disk encryption | high | Cluster | EKS: `encryptionConfig` lists secrets with a KMS key. AKS: KMS etcd encryption enabled. GKE: application layer secrets encryption enabled. Self managed: EncryptionConfiguration has kms v2 first. |
| [K8S-CP-06](01-control-plane.md) | Restrict etcd to the control plane with mutual TLS and no client port reachable from nodes or pods | high | Cluster | Self managed only. etcd runs with `--client-cert-auth=true` and `--peer-client-cert-auth=true`. A connection test to port 2379 from a worker node fails. |
| [K8S-CP-07](01-control-plane.md) | Enable the NodeRestriction admission plugin and the Node authorizer | high | Cluster | Managed clusters enable both by default. Self managed: kube-apiserver flags include `--authorization-mode=Node,RBAC` and NodeRestriction in `--enable-admission-plugins`. |
| [K8S-CP-08](01-control-plane.md) | Do not expose the kubelet, scheduler, or controller manager ports outside the node or control plane network | high | Cluster | From a pod in a test namespace, connections to node IPs on 10250 and 10255 are refused by NetworkPolicy or host firewall. The kubelet read only port 10255 is disabled. |

## Authentication and RBAC

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-IAM-01](02-identity-and-rbac.md) | Authenticate humans through your IdP with short lived tokens, never with static client certificates or shared kubeconfigs | critical | Cluster | Kubeconfigs in use call an exec plugin (aws eks get-token, kubelogin, gke-gcloud-auth-plugin). No CSRs approved for human users in the last 90 days: `kubectl get csr`. |
| [K8S-IAM-02](02-identity-and-rbac.md) | Keep cluster-admin bindings to a named break glass group and the provider bootstrap identity | critical | Cluster | `kubectl get clusterrolebindings -o wide` lists cluster-admin only for the break glass group and system bindings. EKS access entries show AmazonEKSClusterAdminPolicy only for the same principals. |
| [K8S-IAM-03](02-identity-and-rbac.md) | Grant teams namespaced Roles through groups, not ClusterRoles bound cluster wide | high | Every namespace | Team bindings are RoleBindings in the team namespace with a Group subject. No ClusterRoleBinding has a User subject outside system accounts. |
| [K8S-IAM-04](02-identity-and-rbac.md) | Remove wildcard verbs and resources from custom Roles and ClusterRoles | high | Cluster | `scripts/k8s-readonly-check.sh` lists no non system roles with `*` in verbs or resources. |
| [K8S-IAM-05](02-identity-and-rbac.md) | Treat secrets read, pods/exec, pods/attach, escalate, bind, impersonate, and nodes/proxy as privileged and review every grant | high | Cluster | `kubectl auth can-i --list --as=<user> -n <ns>` for each team group shows none of these unless approved. The quarterly review template lists each grant with an owner. |
| [K8S-IAM-06](02-identity-and-rbac.md) | Do not let workloads create pods, workloads, or RoleBindings unless that is their job | high | Every namespace | `kubectl auth can-i create pods --as=system:serviceaccount:<ns>:<sa> -n <ns>` returns no for every application service account. Exceptions are CI runners and operators, listed by name. |
| [K8S-IAM-07](02-identity-and-rbac.md) | Turn off service account token automount by default and mount only where the workload calls the API | high | Every namespace | The default ServiceAccount in each app namespace has `automountServiceAccountToken: false`. Pods that need a token use a dedicated service account. |
| [K8S-IAM-08](02-identity-and-rbac.md) | Use projected, bound service account tokens and delete legacy long lived token Secrets | high | Cluster | `kubectl get secrets -A --field-selector type=kubernetes.io/service-account-token` returns nothing, or only entries with a documented exception. |
| [K8S-IAM-09](02-identity-and-rbac.md) | Give workloads cloud access through workload identity (IRSA, EKS Pod Identity, Azure Workload Identity, GKE Workload Identity), never node roles or static keys | critical | Every namespace | Node IAM roles carry only the provider node policies. Service accounts that need cloud access carry the workload identity annotation or association. No cloud keys in Secrets. |

## Workload security

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-POD-01](03-workload-security.md) | Enforce Pod Security Admission restricted on application namespaces and baseline at minimum everywhere else | critical | Every namespace | `kubectl get ns -L pod-security.kubernetes.io/enforce` shows restricted for app namespaces and baseline or restricted for all others. System namespaces with privileged have an exception record. |
| [K8S-POD-02](03-workload-security.md) | Block privileged containers and added capabilities beyond NET_BIND_SERVICE | critical | Every namespace | `scripts/k8s-readonly-check.sh` lists no privileged containers outside allowed system namespaces. The deny-privileged admission policy is bound in Deny mode. |
| [K8S-POD-03](03-workload-security.md) | Block hostPath, hostNetwork, hostPID, and hostIPC for application workloads | critical | Every namespace | `scripts/k8s-readonly-check.sh` reports no pods using host namespaces or hostPath outside allowed system namespaces. |
| [K8S-POD-04](03-workload-security.md) | Run containers as non root with allowPrivilegeEscalation false and all capabilities dropped | high | Every namespace | Restricted PSA enforcement on the namespace rejects a test pod without runAsNonRoot. `kubectl get pods -n <ns> -o yaml` shows the securityContext on every container. |
| [K8S-POD-05](03-workload-security.md) | Use a read only root filesystem and mount writable emptyDir only where the app writes | medium | Every namespace | Workload manifests set `readOnlyRootFilesystem: true`. Exceptions are listed in the namespace onboarding record. |
| [K8S-POD-06](03-workload-security.md) | Set the RuntimeDefault seccomp profile on every pod | high | Every namespace | Restricted PSA enforces it. Or the kubelet runs with `seccompDefault: true`. A pod spec without seccomp is rejected in the namespace. |
| [K8S-POD-07](03-workload-security.md) | Set CPU and memory requests and memory limits, and give each namespace a ResourceQuota and LimitRange | medium | Every namespace | `kubectl get resourcequota,limitrange -n <ns>` returns objects for every app namespace. |
| [K8S-POD-08](03-workload-security.md) | Keep application workloads out of kube-system and the default namespace | medium | Cluster | `kubectl get pods -n default` is empty. Pods in kube-system belong to the provider or platform team add ons. |
| [K8S-POD-09](03-workload-security.md) | Isolate untrusted or multi tenant workloads on dedicated node pools with taints, or a sandboxed runtime | medium | Cluster | Tenant namespaces use a nodeSelector or toleration for a tainted pool, or a RuntimeClass such as gVisor or Kata. `kubectl get runtimeclass` lists it. |

## Network

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-NET-01](04-network.md) | Run a CNI that enforces NetworkPolicy and confirm enforcement with a test | high | Cluster | Apply the default deny example in a test namespace. A curl between two pods in it times out. |
| [K8S-NET-02](04-network.md) | Apply a default deny ingress and egress NetworkPolicy in every application namespace, then allow flows explicitly | high | Every namespace | `kubectl get networkpolicy -n <ns>` includes default-deny-all with an empty podSelector and both policy types. |
| [K8S-NET-03](04-network.md) | Block pod access to the cloud metadata endpoint except for pods that need it | critical | Cluster | From an app pod, `curl -m 3 http://169.254.169.254/` fails. EKS nodes set IMDSv2 with hop limit 1. GKE uses the metadata server, not the raw endpoint. |
| [K8S-NET-04](04-network.md) | Expose services through an ingress controller or gateway with TLS, and do not create NodePort or public LoadBalancer services by default | high | Cluster | `kubectl get svc -A` shows no NodePort services and no LoadBalancer services without the internal annotation, except the ingress controller. |
| [K8S-NET-05](04-network.md) | Restrict egress from application namespaces to named destinations | medium | Every namespace | NetworkPolicy egress rules list DNS, in cluster dependencies, and specific CIDRs or FQDN policies. No egress rule allows 0.0.0.0/0 on all ports. |
| [K8S-NET-06](04-network.md) | Encrypt service to service traffic that carries credentials or personal data | medium | Cluster | The mesh reports strict mTLS for those namespaces (for example a PeerAuthentication in STRICT mode), or the apps terminate TLS themselves. |

## Supply chain and admission

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-SUP-01](05-supply-chain-and-admission.md) | Pull images only from approved registries and enforce it at admission | high | Cluster | The allowed-registries admission policy is bound in Deny mode. A pod using docker.io/library/busybox in an app namespace is rejected. |
| [K8S-SUP-02](05-supply-chain-and-admission.md) | Deploy images by digest or immutable tag, and reject latest | high | Every namespace | The deny-latest-tag admission policy is bound. Running pods show image references with a digest or a versioned tag. |
| [K8S-SUP-03](05-supply-chain-and-admission.md) | Scan images in CI and in the registry, and block critical vulnerabilities with a known fix | high | Cluster | Pipeline logs show the scan step and the fail threshold. Registry scanning is on (ECR enhanced scanning, Defender for Containers, Artifact Analysis, or Harbor with Trivy). |
| [K8S-SUP-04](05-supply-chain-and-admission.md) | Sign images in CI and verify signatures at admission for production namespaces | medium | Cluster | An unsigned image from the approved registry is rejected in a production namespace. The policy controller (Kyverno, Sigstore policy controller, Ratify) logs the verification. |
| [K8S-SUP-05](05-supply-chain-and-admission.md) | Protect admission webhooks and policies from changes by anyone except the platform team | high | Cluster | `kubectl auth can-i update validatingwebhookconfigurations --as=<team-user>` returns no for every team group. Audit alerts fire on changes. |
| [K8S-SUP-06](05-supply-chain-and-admission.md) | Deploy to production through GitOps or a pipeline identity, and remove direct human write access to production namespaces | high | Cluster | Production namespace write bindings list only the GitOps controller or pipeline service account. Humans have view plus break glass. |
| [K8S-SUP-07](05-supply-chain-and-admission.md) | Pin Helm charts and operators to versions you have reviewed, from sources you trust | medium | Cluster | GitOps repo lists chart versions explicitly. No HelmRelease or Application uses a floating version range. |

## Secrets and data

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-SEC-01](06-secrets.md) | Keep secrets out of manifests, Helm values, ConfigMaps, and environment variables in Git | critical | Every namespace | Secret scanning runs on the GitOps and app repos. `kubectl get configmaps -A -o yaml` reviewed with a scanner shows no credentials. |
| [K8S-SEC-02](06-secrets.md) | Source secrets from an external manager (External Secrets Operator, Secrets Store CSI driver, or sealed secrets) with rotation | high | Cluster | Application Secrets are owned by an ExternalSecret, SecretProviderClass, or SealedSecret. Rotation dates appear in the secret manager. |
| [K8S-SEC-03](06-secrets.md) | Mount secrets as files rather than environment variables where the app supports it | medium | Every namespace | Pod specs use secret volumes or CSI mounts. `env[].valueFrom.secretKeyRef` is limited to documented exceptions. |
| [K8S-SEC-04](06-secrets.md) | Scope Secret read access to the namespace and the workload that needs it | high | Every namespace | No team group can list secrets across namespaces. `kubectl auth can-i list secrets -A --as=<team-user>` returns no. |
| [K8S-SEC-05](06-secrets.md) | Encrypt persistent volumes and back up cluster state and volumes to a separate account or project | medium | Cluster | StorageClasses set encryption (for example `encrypted: "true"` on EBS CSI). Velero or provider backups land in a separate account with a restore test in the last 6 months. |

## Nodes and runtime

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-NODE-01](07-nodes-and-runtime.md) | Use a minimal, provider maintained node OS and replace nodes on a schedule instead of patching in place | high | Cluster | Node pools run Bottlerocket, Azure Linux, Container Optimized OS, Talos, or the provider's current image. Oldest node age is under 30 days: `kubectl get nodes` AGE column. |
| [K8S-NODE-02](07-nodes-and-runtime.md) | Disable SSH to nodes, or limit it to a break glass path that is logged | high | Cluster | Node security groups or firewall rules allow no inbound 22. Access goes through SSM Session Manager or provider node debug with audit. |
| [K8S-NODE-03](07-nodes-and-runtime.md) | Configure the kubelet with anonymous auth off, webhook authorization, and the read only port disabled | critical | Cluster | `kubectl get --raw /api/v1/nodes/<node>/proxy/configz` shows authentication.anonymous.enabled false, authorization.mode Webhook, readOnlyPort 0. |
| [K8S-NODE-04](07-nodes-and-runtime.md) | Rotate kubelet client and serving certificates automatically | medium | Cluster | kubelet configz shows rotateCertificates true and serverTLSBootstrap true, or the provider manages node certificates. |
| [K8S-NODE-05](07-nodes-and-runtime.md) | Run runtime threat detection on nodes (GuardDuty EKS Runtime, Defender for Containers, GKE Threat Detection, Falco, or Tetragon) | high | Cluster | The agent DaemonSet is running on every node: desired equals ready in `kubectl get ds -A`. A test event (for example a shell in a test pod) produces a finding. |
| [K8S-NODE-06](07-nodes-and-runtime.md) | Block pods from scheduling on control plane nodes and protect system node pools with taints | medium | Cluster | `kubectl describe nodes` shows the control plane or system taint. Only platform DaemonSets tolerate it. |

## Audit, detection, and response

| ID | Control | Severity | Scope | Verify |
| --- | --- | --- | --- | --- |
| [K8S-LOG-01](08-audit-and-detection.md) | Turn on API server audit logging and ship it off the cluster to the SIEM | critical | Cluster | EKS control plane logging includes audit and authenticator. AKS diagnostic settings include kube-audit-admin. GKE Admin Activity and Data Access logs are enabled. Events appear in the SIEM within 15 minutes. |
| [K8S-LOG-02](08-audit-and-detection.md) | Use an audit policy that records metadata for Secrets and full requests for RBAC, exec, and admission changes | high | Cluster | Self managed: the policy in policies/audit/audit-policy.yaml or equivalent is loaded. Managed: a SIEM search finds pods/exec and clusterrolebindings events with requestObject. |
| [K8S-LOG-03](08-audit-and-detection.md) | Alert on new cluster-admin bindings, exec into production pods, privileged pod creation, and anonymous requests | high | Cluster | Each alert in guide 08 exists in the SIEM with an owner. A test exec in a staging namespace raises the expected alert. |
| [K8S-LOG-04](08-audit-and-detection.md) | Collect container stdout and stderr centrally with at least 90 days of retention | medium | Cluster | A logging DaemonSet (Fluent Bit, the provider agent, or OpenTelemetry Collector) runs on every node. The SIEM retention setting is 90 days or more. |
| [K8S-LOG-05](08-audit-and-detection.md) | Keep an incident runbook for a compromised pod, a leaked kubeconfig, and a malicious image | medium | Cluster | The runbook from templates/compromised-workload-runbook.md is filled in, linked from the on call wiki, and exercised in the last 12 months. |
| [K8S-LOG-06](08-audit-and-detection.md) | Run the read only check and a CIS benchmark scan every quarter and track findings to closure | medium | Cluster | Quarterly verification template is filled in with check script output, kube-bench or provider benchmark results, and ticket links. |
