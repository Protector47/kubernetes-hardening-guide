#!/usr/bin/env bash
# Applies the admission policies and namespace baseline to a disposable cluster
# (kind in CI) and checks each fixture in tests/admission with a server side
# dry run. Allow fixtures must be accepted. Deny fixtures must be rejected with
# the message named on their "# expect:" line.
#
# Never point this at a shared cluster. It installs cluster wide policies.

set -euo pipefail
cd "$(dirname "$0")/.."

ctx=$(kubectl config current-context)
case "$ctx" in
  kind-*) ;;
  *) echo "refusing to run against context '$ctx' (expected kind-*)" >&2; exit 2 ;;
esac

kubectl apply -f policies/admission/
# The default ServiceAccount is created by a controller as soon as the namespace
# exists, so the first apply can race it. A second apply patches it.
kubectl apply -f policies/namespaces/app-namespace.yaml || { sleep 2; kubectl apply -f policies/namespaces/app-namespace.yaml; }
kubectl apply -f tests/admission/namespace.yaml
kubectl apply --dry-run=server -f policies/network/

# Bindings take a few seconds to load. Wait until a known bad pod is rejected.
for _ in $(seq 1 30); do
  if ! kubectl apply --dry-run=server -f tests/admission/deny/privileged.yaml >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

failures=0
for f in tests/admission/allow/*.yaml; do
  if out=$(kubectl apply --dry-run=server -f "$f" 2>&1); then
    echo "ok    allow  $f"
  else
    echo "FAIL  allow  $f was rejected: $out"
    failures=$((failures + 1))
  fi
done

for f in tests/admission/deny/*.yaml; do
  expect=$(sed -n 's/^# expect: //p' "$f" | head -n1)
  if out=$(kubectl apply --dry-run=server -f "$f" 2>&1); then
    echo "FAIL  deny   $f was accepted"
    failures=$((failures + 1))
  elif grep -qF "$expect" <<<"$out"; then
    echo "ok    deny   $f ($expect)"
  else
    echo "FAIL  deny   $f rejected without '$expect': $out"
    failures=$((failures + 1))
  fi
done

# The reference Deployment must pass restricted PSA in the baseline namespace.
kubectl apply --dry-run=server -f policies/namespaces/compliant-deployment.yaml

echo "$failures failure(s)."
exit "$failures"
