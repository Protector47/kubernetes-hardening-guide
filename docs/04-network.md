# 04. Network

By default every pod can reach every other pod, every Service, the node, and the cloud metadata endpoint. Network policy turns that flat network into one where a compromised frontend cannot open a connection to the database of another team.

## A CNI that enforces policy (K8S-NET-01)

A NetworkPolicy object does nothing if the CNI ignores it, and the API server accepts it either way. Confirm with a test, not with documentation.

| Provider | Enforcing option |
| --- | --- |
| EKS | VPC CNI with network policy enabled, or Cilium or Calico |
| AKS | Azure CNI powered by Cilium, or Calico |
| GKE | Dataplane V2 (Cilium based) |
| Self managed | Cilium or Calico |

Test:

```bash
kubectl create ns np-test
kubectl -n np-test run a --image=registry.example.com/tools/curl:8.11.0 --command -- sleep 3600
kubectl -n np-test run b --image=registry.example.com/tools/nginx:1.27.3
kubectl -n np-test apply -f policies/network/default-deny-all.yaml   # edit namespace to np-test first
kubectl -n np-test exec a -- curl -m 3 http://$(kubectl -n np-test get pod b -o jsonpath='{.status.podIP}')
# want: timeout
kubectl delete ns np-test
```

## Default deny (K8S-NET-02)

Apply `policies/network/default-deny-all.yaml` in every application namespace, then add allow policies:

1. `allow-dns-egress.yaml`, because everything breaks without DNS.
2. `allow-ingress-from-gateway.yaml` for pods behind the ingress controller.
3. One policy per real dependency (app to its database, app to a queue).

Policies are additive. A pod selected by any policy is denied everything that no policy allows. Order does not matter.

Ship the default deny policy as part of namespace creation, so new namespaces start closed. Retrofitting deny into a busy namespace needs flow logs first (Hubble, Calico flow logs, or VPC flow logs) to see what talks to what.

## Metadata endpoint (K8S-NET-03)

`169.254.169.254` hands out the node's cloud credentials. From a pod, it is the most direct path from an SSRF or RCE to your cloud account.

- EKS: enforce IMDSv2 with `HttpPutResponseHopLimit=1` in the node launch template. Pods on the pod network then cannot get a token. Pods with `hostNetwork` still can, which is another reason to block hostNetwork.
- GKE: Workload Identity Federation enables the GKE metadata server, which hides node credentials.
- AKS: block with NetworkPolicy, and use Workload ID so pods do not need IMDS.
- Everywhere: egress policies that use `ipBlock` with `except: [169.254.169.254/32]`, as in `allow-egress-https-except-metadata.yaml`. On EKS also except `169.254.170.2/32` (the Pod Identity agent) unless the pod uses Pod Identity.

Test from an app pod:

```bash
kubectl -n team-x exec deploy/web -- curl -s -m 3 http://169.254.169.254/latest/meta-data/ ; echo "exit $?"
# want: non zero exit, no output
```

## Exposure (K8S-NET-04)

Inbound traffic goes through one ingress controller or Gateway API implementation with TLS. That is where WAF, rate limits, auth, and logging live.

- `NodePort` opens a port on every node. Teams rarely mean that.
- A `LoadBalancer` Service creates a cloud load balancer, public by default on most providers.

`policies/admission/deny-node-port-and-load-balancer.yaml` blocks both in namespaces labeled `security.protector47.com/tier: app`. The ResourceQuota in the namespace baseline sets both counts to 0 as a second layer. Internal load balancers need the provider annotation and an exception in the platform namespace.

## Egress (K8S-NET-05)

Egress control is what turns RCE into a dead end instead of a reverse shell and data exfiltration. Start with:

- DNS to kube-dns only.
- In cluster dependencies by namespace and pod label.
- External APIs by CIDR, or by FQDN if your CNI supports it (Cilium `toFQDNs`, Calico DNS policy, GKE FQDN network policy).
- A labeled exception (`egress.protector47.com/internet: https`) for the few pods that need broad HTTPS, still without metadata and private ranges.

## Encryption in transit (K8S-NET-06)

Pod traffic on most CNIs is plain text on the node network. For flows that carry credentials or personal data, use one of:

- A mesh in strict mTLS mode (Istio ambient or sidecar, Linkerd).
- CNI transparent encryption (Cilium WireGuard or IPsec, Calico WireGuard).
- TLS in the app itself, for example to the database.

Mesh mTLS also gives you workload identity to write authorization policy on, which is stronger than IP based NetworkPolicy.
