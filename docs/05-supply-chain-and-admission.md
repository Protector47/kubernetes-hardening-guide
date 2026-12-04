# 05. Supply chain and admission

Admission control is where cluster policy stops being a document and starts rejecting requests. The supply chain controls decide what code is allowed to run at all.

## Approved registries (K8S-SUP-01)

Every image pulled from a public registry at deploy time is code you did not review, from an account you do not control, fetched on a schedule you do not decide. Mirror what you need into your own registry (ECR pull through cache, ACR cache rules, Artifact Registry remote repositories, Harbor proxy cache) and allow only that.

`policies/admission/allowed-registries.yaml` rejects pods whose images do not start with an approved prefix. Two details matter:

- Keep the trailing slash in the prefix. `registry.example.com` without it also matches `registry.example.com.attacker.example`. The test fixture `lookalike-registry.yaml` checks this.
- The policy checks pods, so it also catches images set by operators and Jobs, not only what your charts declare.

## Digests and tags (K8S-SUP-02)

`latest` and untagged images change under you. Two nodes can run different code from the same spec, and rollback does not roll back. Deploy by digest (`image@sha256:...`), or by an immutable tag with tag immutability turned on in the registry.

`policies/admission/deny-latest-tag.yaml` rejects `:latest` and images without a tag. Renovate or Dependabot can keep digests current in Git.

## Image scanning (K8S-SUP-03)

Scan in two places:

1. In CI, before push. Fail on critical vulnerabilities with a fix available, and on secrets in layers. Trivy and Grype both work.
2. In the registry, continuously. New CVEs land against images that were clean last week.

Running image inventory is the part people skip. Your scanner should answer "which running pods use an image with this CVE" in minutes. Provider tools (Inspector, Defender for Containers, GKE security posture) map findings to workloads.

## Signing and verification (K8S-SUP-04)

Signing proves the image came from your pipeline and was not pushed by someone with registry credentials.

- Sign in CI with Sigstore cosign (keyless with OIDC, or a KMS key) or Notation.
- Attach SBOM and provenance attestations at the same time.
- Verify at admission in production namespaces with Kyverno `verifyImages`, the Sigstore policy controller, or Ratify with Gatekeeper.

Start in audit mode. Base images and third party operators you mirror will not carry your signature, so you need an allow list or a second trusted identity for them.

## Protecting admission itself (K8S-SUP-05)

Anyone who can edit a `ValidatingAdmissionPolicyBinding`, a webhook configuration, or a namespace label can turn your controls off.

- Only the platform team (through GitOps) can write `admissionregistration.k8s.io` objects.
- Namespace label changes are a control change. `pod-security.kubernetes.io/*` and `security.protector47.com/tier` labels should only change through the GitOps repo.
- Webhooks use `failurePolicy: Fail` for security checks, with enough replicas and a PodDisruptionBudget so an outage does not push someone to delete the webhook.
- Alert on changes (guide 08).

ValidatingAdmissionPolicy runs in the API server with no webhook to take down, which removes the availability argument for failing open.

## Deploy path (K8S-SUP-06)

If humans can `kubectl apply` in production, every control on the pipeline is optional. Production namespaces get:

- Write access for the GitOps controller (Argo CD, Flux) or a pipeline identity only.
- `view` for the owning team.
- Break glass for incidents, logged and reviewed.

The GitOps repo then becomes the security boundary. Protect it with branch protection, required reviews, and CODEOWNERS on namespace and RBAC paths.

## Charts and operators (K8S-SUP-07)

A Helm chart can create ClusterRoles, webhooks, and privileged DaemonSets. An operator often runs with near cluster-admin rights and watches every namespace.

- Pin chart versions. Review the rendered manifests (`helm template`) for RBAC, host access, and webhooks before first install and on each upgrade.
- Prefer charts from the project's own repository, mirrored into your OCI registry.
- Scope operators to the namespaces they manage when the operator supports it.
