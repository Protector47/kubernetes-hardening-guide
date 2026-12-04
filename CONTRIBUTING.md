# Contributing

Pull requests are welcome, especially from people who run Kubernetes in production.

## Good contributions

- A setting, flag, or provider feature that changed, with a link to the upstream or provider doc
- Verify commands that are faster or more reliable than the current ones
- Admission policies you run in a real cluster, with test fixtures for allow and deny
- Checks for `scripts/k8s-readonly-check.sh` that use only get, list, or `auth can-i`
- Corrections where a control is wrong, weak, or causes outages you have seen

## Adding a control

1. Add it to `controls/controls.yaml` with the next number in its domain. Fill every field.
2. Explain it in the doc page named in `doc`, and mention the control id on that page.
3. Run the checks below and commit the regenerated `docs/control-index.md`.

## Adding an admission policy

1. Put the policy and its binding in one file under `policies/admission/`. Name the control id in every validation message.
2. Add at least one fixture to `tests/admission/allow/` and one to `tests/admission/deny/`. Start each fixture with `# expect: allowed` or `# expect: <text the rejection must contain>`.
3. CI applies the policies to a kind cluster and runs every fixture as a server side dry run.

## Out of scope

This repo is for people hardening clusters they own. Tools or steps for enumerating, accessing, or testing clusters you do not control will not be merged. The check script must stay read only.

Use placeholders: `registry.example.com`, namespace `example-app`, users at `example.com`. Never commit real cluster endpoints, account ids, kubeconfigs, or exported audit logs.

## Checks

```bash
pip install -r requirements.txt
python scripts/validate_controls.py
python scripts/validate_manifests.py
python scripts/build_index.py && git diff --exit-code docs/control-index.md
shellcheck scripts/*.sh
npx markdownlint-cli2 "**/*.md"
bash scripts/check-style.sh
# needs Docker and kind
kind create cluster --name p47-test && scripts/test-admission.sh
```

## Style

- Short, direct sentences. Write like notes for your own team.
- No em dashes or en dashes as punctuation. Use commas, periods, or parentheses.
- Every control has a verify step someone can actually run.
