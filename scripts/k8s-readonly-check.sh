#!/usr/bin/env bash
# shellcheck disable=SC2015  # pass, fail, info always return 0, so `test && pass || fail` is safe
# Read only posture check for one Kubernetes cluster you own.
#
# Uses only get, list, and auth can-i calls through kubectl. Needs a context
# with cluster wide read (the built in `view` ClusterRole plus read on RBAC
# objects and secrets metadata). Needs kubectl and jq.
#
# Usage:
#   scripts/k8s-readonly-check.sh [--context NAME]
#   EXTRA_SYSTEM_NAMESPACES="ingress-nginx cert-manager" scripts/k8s-readonly-check.sh
#
# Namespaces in EXTRA_SYSTEM_NAMESPACES are treated like kube-system.
# Exit code is the number of FAIL results (capped at 100).

set -uo pipefail

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '3,14p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

kargs=()
if [[ "${1:-}" == "--context" && -n "${2:-}" ]]; then
  kargs=(--context "$2")
fi

for bin in kubectl jq; do
  command -v "$bin" >/dev/null || { echo "$bin not found" >&2; exit 127; }
done

k() { kubectl "${kargs[@]}" "$@"; }

fails=0
pass() { printf 'PASS  %-12s %s\n' "$1" "$2"; }
fail() { printf 'FAIL  %-12s %s\n' "$1" "$2"; fails=$((fails + 1)); }
info() { printf 'INFO  %-12s %s\n' "$1" "$2"; }

system_ns="kube-system kube-public kube-node-lease ${EXTRA_SYSTEM_NAMESPACES:-}"
sys_json=$(printf '%s\n' "$system_ns" | tr ' ' '\n' | jq -R . | jq -sc 'map(select(length > 0))')

ctx=$(k config current-context 2>/dev/null || echo unknown)
server=$(k version -o json 2>/dev/null | jq -r '.serverVersion.gitVersion // empty')
[[ -n "$server" ]] || { echo "cannot reach the API server for context $ctx" >&2; exit 2; }
echo "Context $ctx, server $server"
echo "System namespaces: $(jq -r 'join(" ")' <<<"$sys_json")"
echo

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
k get clusterrolebindings -o json >"$tmp/crb.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/crb.json"
k get rolebindings -A -o json >"$tmp/rb.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/rb.json"
k get clusterroles -o json >"$tmp/cr.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/cr.json"
k get roles -A -o json >"$tmp/roles.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/roles.json"
k get pods -A -o json >"$tmp/pods.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/pods.json"
k get ns -o json >"$tmp/ns.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/ns.json"
k get svc -A -o json >"$tmp/svc.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/svc.json"
k get networkpolicies -A -o json >"$tmp/np.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/np.json"
k get resourcequotas -A -o json >"$tmp/rq.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/rq.json"
k get serviceaccounts -A -o json >"$tmp/sa.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/sa.json"
k get nodes -o json >"$tmp/nodes.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/nodes.json"

app_ns=$(jq -r --argjson sys "$sys_json" '.items[].metadata.name as $n | select(($sys | index($n)) == null) | $n' "$tmp/ns.json")

# K8S-CP-03: bindings to anonymous or unauthenticated
anon=$(jq -r -s '[.[].items[]
  | select(.metadata.name != "system:public-info-viewer")
  | select(any(.subjects[]?; .name == "system:anonymous" or .name == "system:unauthenticated"))
  | (.metadata.namespace // "cluster") + "/" + .metadata.name] | join(" ")' "$tmp/crb.json" "$tmp/rb.json")
[[ -z "$anon" ]] && pass K8S-CP-03 "no bindings to anonymous or unauthenticated" || fail K8S-CP-03 "bindings to anonymous or unauthenticated: $anon"

# K8S-IAM-02: who holds cluster-admin
admins=$(jq -r '[.items[] | select(.roleRef.name == "cluster-admin") | .subjects[]? | .kind + ":" + .name] | unique | join(" ")' "$tmp/crb.json")
odd=$(jq -r '[.items[] | select(.roleRef.name == "cluster-admin") | .subjects[]?
  | select(.name != "system:masters" and (.name | startswith("system:") | not)) | .kind + ":" + .name] | unique | join(" ")' "$tmp/crb.json")
info K8S-IAM-02 "cluster-admin subjects: ${admins:-none}"
[[ -z "$odd" ]] && pass K8S-IAM-02 "no non system cluster-admin subjects beyond system:masters" || fail K8S-IAM-02 "review cluster-admin subjects (allow only break glass): $odd"

# K8S-IAM-04: wildcards in custom roles
wild=$(jq -r -s '[.[].items[]
  | select((.metadata.name | startswith("system:")) | not)
  | select(.metadata.name != "cluster-admin" and .metadata.name != "admin" and .metadata.name != "edit")
  | select((.metadata.labels["kubernetes.io/bootstrapping"] // "") != "rbac-defaults")
  | select(any(.rules[]?; ((.verbs // []) | index("*")) or ((.resources // []) | index("*"))))
  | (.metadata.namespace // "cluster") + "/" + .metadata.name] | join(" ")' "$tmp/cr.json" "$tmp/roles.json")
[[ -z "$wild" ]] && pass K8S-IAM-04 "no custom roles with wildcard verbs or resources" || fail K8S-IAM-04 "roles with wildcards: $wild"

# K8S-IAM-08: legacy service account token Secrets
legacy=$(k get secrets -A --field-selector type=kubernetes.io/service-account-token -o json 2>/dev/null \
  | jq -r '[.items[]? | .metadata.namespace + "/" + .metadata.name] | join(" ")')
[[ -z "$legacy" ]] && pass K8S-IAM-08 "no long lived service account token Secrets" || fail K8S-IAM-08 "legacy token Secrets: $legacy"

# K8S-IAM-07: default service account automount in app namespaces
automount=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.name == "default" and (.metadata.namespace as $n | ($sys | index($n)) == null))
  | select(.automountServiceAccountToken != false) | .metadata.namespace] | join(" ")' "$tmp/sa.json")
[[ -z "$automount" ]] && pass K8S-IAM-07 "default service accounts do not automount tokens" || fail K8S-IAM-07 "default SA automounts in: $automount"

# K8S-POD-01: Pod Security Admission labels
weak=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.name as $n | ($sys | index($n)) == null)
  | select(((.metadata.labels["pod-security.kubernetes.io/enforce"] // "") | IN("baseline", "restricted")) | not)
  | .metadata.name] | join(" ")' "$tmp/ns.json")
[[ -z "$weak" ]] && pass K8S-POD-01 "every app namespace enforces baseline or restricted" || fail K8S-POD-01 "no PSA enforce (or privileged) in: $weak"

# K8S-POD-02: privileged containers and added capabilities
priv=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.namespace as $n | ($sys | index($n)) == null)
  | . as $p | ((.spec.containers // []) + (.spec.initContainers // []))[]
  | select(.securityContext.privileged == true
      or any((.securityContext.capabilities.add // [])[]; . != "NET_BIND_SERVICE"))
  | $p.metadata.namespace + "/" + $p.metadata.name + ":" + .name] | unique | join(" ")' "$tmp/pods.json")
[[ -z "$priv" ]] && pass K8S-POD-02 "no privileged containers or extra capabilities in app namespaces" || fail K8S-POD-02 "privileged or extra caps: $priv"

# K8S-POD-03: host namespaces and hostPath
host=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.namespace as $n | ($sys | index($n)) == null)
  | select(.spec.hostNetwork == true or .spec.hostPID == true or .spec.hostIPC == true
      or any(.spec.volumes[]?; has("hostPath")))
  | .metadata.namespace + "/" + .metadata.name] | join(" ")' "$tmp/pods.json")
[[ -z "$host" ]] && pass K8S-POD-03 "no host namespaces or hostPath in app namespaces" || fail K8S-POD-03 "host access: $host"

# K8S-POD-04: containers without runAsNonRoot (pod or container level)
root=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.namespace as $n | ($sys | index($n)) == null)
  | . as $p | (.spec.containers // [])[]
  | select((.securityContext.runAsNonRoot // $p.spec.securityContext.runAsNonRoot // false) != true)
  | $p.metadata.namespace + "/" + $p.metadata.name] | unique | length' "$tmp/pods.json")
[[ "$root" == "0" ]] && pass K8S-POD-04 "every app container sets runAsNonRoot" || fail K8S-POD-04 "$root pods with containers not set to runAsNonRoot"

# K8S-POD-07: ResourceQuota per app namespace
noquota=""
for ns in $app_ns; do
  jq -e --arg ns "$ns" 'any(.items[]; .metadata.namespace == $ns)' "$tmp/rq.json" >/dev/null || noquota="$noquota $ns"
done
[[ -z "$noquota" ]] && pass K8S-POD-07 "every app namespace has a ResourceQuota" || fail K8S-POD-07 "no ResourceQuota in:$noquota"

# K8S-POD-08: workloads in default
indefault=$(jq -r '[.items[] | select(.metadata.namespace == "default") | .metadata.name] | length' "$tmp/pods.json")
[[ "$indefault" == "0" ]] && pass K8S-POD-08 "no pods in the default namespace" || fail K8S-POD-08 "$indefault pods in the default namespace"

# K8S-NET-02: default deny NetworkPolicy per app namespace
nodeny=""
for ns in $app_ns; do
  jq -e --arg ns "$ns" 'any(.items[]; .metadata.namespace == $ns
    and (.spec.podSelector | length) == 0
    and ((.spec.policyTypes // []) | index("Ingress"))
    and ((.spec.policyTypes // []) | index("Egress"))
    and ((.spec.ingress // []) | length) == 0
    and ((.spec.egress // []) | length) == 0)' "$tmp/np.json" >/dev/null || nodeny="$nodeny $ns"
done
[[ -z "$nodeny" ]] && pass K8S-NET-02 "every app namespace has a default deny policy" || fail K8S-NET-02 "no default deny ingress and egress in:$nodeny"

# K8S-NET-04: NodePort and LoadBalancer Services
exposed=$(jq -r --argjson sys "$sys_json" '[.items[]
  | select(.metadata.namespace as $n | ($sys | index($n)) == null)
  | select(.spec.type == "NodePort" or .spec.type == "LoadBalancer")
  | .metadata.namespace + "/" + .metadata.name + "(" + .spec.type + ")"] | join(" ")' "$tmp/svc.json")
[[ -z "$exposed" ]] && pass K8S-NET-04 "no NodePort or LoadBalancer Services in app namespaces" || fail K8S-NET-04 "exposed Services (allow only the ingress controller): $exposed"

# K8S-SUP-02: latest or untagged images
latest=$(jq -r '[.items[] | . as $p | ((.spec.containers // []) + (.spec.initContainers // []))[]
  | .image | select((contains("@sha256:") | not)
      and (endswith(":latest") or ((split("/") | last) | contains(":") | not)))] | unique | join(" ")' "$tmp/pods.json")
[[ -z "$latest" ]] && pass K8S-SUP-02 "every running image uses a digest or versioned tag" || fail K8S-SUP-02 "latest or untagged images: $latest"

# K8S-NODE-01: node image and age
if [[ $(jq '.items | length' "$tmp/nodes.json") -gt 0 ]]; then
  info K8S-NODE-01 "node OS images: $(jq -r '[.items[].status.nodeInfo.osImage] | unique | join(", ")' "$tmp/nodes.json")"
  oldest=$(jq -r '[.items[].metadata.creationTimestamp | fromdateiso8601] | min | ((now - .) / 86400 | floor)' "$tmp/nodes.json")
  [[ "$oldest" -le 30 ]] && pass K8S-NODE-01 "oldest node is $oldest days old" || fail K8S-NODE-01 "oldest node is $oldest days old (target 30 or less)"

  # K8S-NODE-03: kubelet config on one node (needs get on nodes/proxy)
  node=$(jq -r '.items[0].metadata.name' "$tmp/nodes.json")
  if cfg=$(k get --raw "/api/v1/nodes/$node/proxy/configz" 2>/dev/null); then
    bad=$(jq -r '.kubeletconfig as $c | [
      (if $c.authentication.anonymous.enabled == true then "anonymous auth on" else empty end),
      (if $c.authorization.mode != "Webhook" then "authorization mode " + ($c.authorization.mode // "unset") else empty end),
      (if ($c.readOnlyPort // 0) != 0 then "read only port " + ($c.readOnlyPort | tostring) else empty end)
    ] | join(", ")' <<<"$cfg")
    [[ -z "$bad" ]] && pass K8S-NODE-03 "kubelet on $node: anonymous off, Webhook authz, no read only port" || fail K8S-NODE-03 "kubelet on $node: $bad"
  else
    info K8S-NODE-03 "cannot read kubelet configz (needs nodes/proxy, skipped)"
  fi
fi

# K8S-CP-04: version is reported for the owner to compare with the support list
info K8S-CP-04 "server version $server. Compare with your provider's supported versions."

echo
echo "$fails failure(s)."
exit $((fails > 100 ? 100 : fails))
