"""Static checks for the example manifests in policies/ and tests/.

Runs without a cluster. The kind job in CI does the real admission test.
Checks:
  - every file parses as YAML and every document has apiVersion, kind, metadata.name
  - every ValidatingAdmissionPolicy has a binding with the same policyName, and the reverse
  - bindings use Deny (with or without Audit), not Warn only, so examples are enforcing
  - every policy message or messageExpression names a K8S-* control id
  - default-deny-all selects every pod and lists both policy types with no rules
  - the namespace baseline enforces restricted Pod Security
  - images use the registry.example.com placeholder, never a real registry account
  - every test fixture has an "# expect:" line
"""
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
CONTROL_RE = re.compile(r"K8S-[A-Z]+-\d{2}")
REAL_REGISTRY_RE = re.compile(r"\d{12}\.dkr\.ecr\.|\.azurecr\.io/|-docker\.pkg\.dev/|gcr\.io/")


def docs_in(path, errors):
    try:
        return [d for d in yaml.safe_load_all(path.read_text(encoding="utf-8")) if d]
    except yaml.YAMLError as exc:
        errors.append(f"{path.relative_to(ROOT)}: invalid YAML: {exc}")
        return []


def walk_images(obj):
    if isinstance(obj, dict):
        for key, value in obj.items():
            if key == "image" and isinstance(value, str):
                yield value
            else:
                yield from walk_images(value)
    elif isinstance(obj, list):
        for item in obj:
            yield from walk_images(item)


def main():
    errors = []
    policies, bindings = {}, {}
    files = sorted((ROOT / "policies").rglob("*.yaml")) + sorted((ROOT / "tests").rglob("*.yaml"))
    for path in files:
        rel = path.relative_to(ROOT)
        text = path.read_text(encoding="utf-8")
        if rel.parts[0] == "tests" and path.name != "namespace.yaml" and not re.search(r"^# expect: \S", text, re.M):
            errors.append(f"{rel}: test fixture has no '# expect:' line")
        for doc in docs_in(path, errors):
            kind = doc.get("kind")
            name = (doc.get("metadata") or {}).get("name")
            if not doc.get("apiVersion") or not kind:
                errors.append(f"{rel}: document without apiVersion or kind")
                continue
            if kind != "Policy" and not name:
                errors.append(f"{rel}: {kind} without metadata.name")
            for image in walk_images(doc):
                if REAL_REGISTRY_RE.search(image):
                    errors.append(f"{rel}: image {image} looks like a real registry, use registry.example.com")
            spec = doc.get("spec") or {}
            if kind == "ValidatingAdmissionPolicy":
                policies[name] = rel
                for v in spec.get("validations", []):
                    msg = v.get("message", "") + v.get("messageExpression", "")
                    if not CONTROL_RE.search(msg):
                        errors.append(f"{rel}: validation in {name} does not name a control id")
                if spec.get("failurePolicy") != "Fail":
                    errors.append(f"{rel}: {name} should use failurePolicy Fail")
            elif kind == "ValidatingAdmissionPolicyBinding":
                bindings[spec.get("policyName")] = rel
                if "Deny" not in spec.get("validationActions", []):
                    errors.append(f"{rel}: binding {name} does not Deny")
            elif kind == "NetworkPolicy" and name == "default-deny-all":
                if spec.get("podSelector") != {} or sorted(spec.get("policyTypes", [])) != ["Egress", "Ingress"]:
                    errors.append(f"{rel}: default-deny-all must select all pods with both policy types")
                if spec.get("ingress") or spec.get("egress"):
                    errors.append(f"{rel}: default-deny-all must not have rules")
            elif kind == "Namespace" and rel.parts[0] == "policies":
                labels = (doc.get("metadata") or {}).get("labels") or {}
                if labels.get("pod-security.kubernetes.io/enforce") != "restricted":
                    errors.append(f"{rel}: namespace baseline must enforce restricted")
            elif kind == "Policy" and doc.get("apiVersion") == "audit.k8s.io/v1":
                if not doc.get("rules") or doc["rules"][-1].get("level") != "Metadata":
                    errors.append(f"{rel}: audit policy should end with a Metadata catch all rule")

    for name, rel in policies.items():
        if name not in bindings:
            errors.append(f"{rel}: policy {name} has no binding")
    for name, rel in bindings.items():
        if name not in policies:
            errors.append(f"{rel}: binding references unknown policy {name}")

    if errors:
        print("\n".join(errors))
        print(f"\n{len(errors)} problem(s) found.")
        sys.exit(1)
    print(f"Manifests OK: {len(files)} files, {len(policies)} admission policies.")


if __name__ == "__main__":
    main()
