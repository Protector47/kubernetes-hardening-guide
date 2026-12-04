# 03. Workload security

A container escape usually needs help from the pod spec: privileged mode, a hostPath mount, the host PID namespace, or root with extra capabilities. Take those away and a compromised app stays a compromised app, not a compromised node.

## Pod Security Admission (K8S-POD-01)

PSA is built in since 1.25. It applies one of three profiles per namespace through labels.

| Profile | Use for |
| --- | --- |
| `restricted` | Application namespaces. Non root, no privilege escalation, capabilities dropped, seccomp on. |
| `baseline` | Namespaces you cannot move to restricted yet. Blocks privileged, host namespaces, hostPath. |
| `privileged` | System namespaces only (CNI, CSI, node agents). Record each one. |

Rollout without breaking deploys:

1. Label every namespace with `warn` and `audit` at `restricted`. Deploys print warnings and the audit log records violations.
2. Fix manifests team by team. Most fixes are the securityContext block in `policies/namespaces/compliant-deployment.yaml`.
3. Switch `enforce` to `restricted`. Set `enforce` to `baseline` on the rest.

Dry run the change before you apply it:

```bash
kubectl label --dry-run=server --overwrite ns team-x pod-security.kubernetes.io/enforce=restricted
```

The server returns a warning per existing pod that would be rejected.

PSA only checks pods. A Deployment with a bad template is accepted and its ReplicaSet fails to create pods, so watch for `FailedCreate` events after enforcement. `warn` mode shows the problem at `kubectl apply` time.

## Privileged and capabilities (K8S-POD-02)

`privileged: true` gives the container every capability and access to host devices. It is a host root shell with extra steps. `SYS_ADMIN`, `NET_ADMIN`, `SYS_PTRACE`, and `SYS_MODULE` are close behind.

Restricted PSA blocks these in app namespaces. `policies/admission/deny-privileged.yaml` repeats the check as a ValidatingAdmissionPolicy so it also covers namespaces still on baseline, and it covers ephemeral containers from `kubectl debug`.

## Host namespaces and hostPath (K8S-POD-03)

| Field | What the pod gets |
| --- | --- |
| `hostNetwork: true` | Node network stack, node ports, often the metadata endpoint with no NetworkPolicy in the way |
| `hostPID: true` | Sees and can signal every process on the node |
| `hostIPC: true` | Shared memory of host processes |
| `hostPath` volume | Node filesystem. `/` or `/var/run/containerd` is a full node takeover. |

Log shippers, CNI, and CSI drivers need some of these. Keep them in system namespaces you list in `EXTRA_SYSTEM_NAMESPACES` for the check script, and scope `hostPath` to the exact read only paths they need.

## Non root and privilege escalation (K8S-POD-04)

Set these on every container:

```yaml
securityContext:
  runAsNonRoot: true
  runAsUser: 10001
  allowPrivilegeEscalation: false
  capabilities:
    drop: ["ALL"]
```

Build images with a numeric non root `USER`. `runAsNonRoot` with a named user fails because the kubelet cannot verify the name maps to non zero. If the app binds to port 80, add `NET_BIND_SERVICE` back or move it to 8080.

## Read only root filesystem (K8S-POD-05)

With `readOnlyRootFilesystem: true`, an attacker cannot drop tools or modify binaries in the container. Mount an `emptyDir` with a `sizeLimit` for `/tmp` and any cache path the app writes. Restricted PSA does not require this, so it is a manifest review item, or an admission rule if you want to enforce it.

## Seccomp (K8S-POD-06)

`RuntimeDefault` applies the container runtime's default profile, which blocks dozens of syscalls that containers do not need, including ones used in several past escapes (`keyctl`, `add_key`, `bpf`, and `unshare` without `CAP_SYS_ADMIN`). Restricted PSA requires it. You can also set `seccompDefault: true` in the kubelet config so pods that omit it still get the default.

## Resource controls (K8S-POD-07)

No limits means one compromised or buggy pod can starve the node, including the kubelet. Each app namespace gets:

- A `LimitRange` that sets default requests and a memory limit.
- A `ResourceQuota` that caps CPU, memory, pod count, and sets `services.loadbalancers` and `services.nodeports` to 0.

The quota on Secrets and ConfigMaps also limits how much an attacker can write to etcd.

## Namespace placement (K8S-POD-08)

`kube-system` is privileged by design and full of powerful service accounts. App pods there inherit that neighborhood. `default` has no labels, no quota, and no NetworkPolicy, so it becomes the place where things get deployed by accident. Keep both empty of application workloads.

## Isolation for untrusted code (K8S-POD-09)

Namespaces are a policy boundary, not a security boundary. All pods on a node share a kernel. If you run code from customers, CI jobs from forks, or anything you would not trust with the node:

- Put it on a dedicated node pool with a taint, and add a matching toleration and nodeSelector only to those workloads.
- Or use a sandboxed RuntimeClass (gVisor through GKE Sandbox, Kata Containers, or Firecracker based runtimes).
- Give that pool its own node identity with no cloud permissions.
