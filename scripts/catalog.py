"""Shared loader for controls/controls.yaml."""
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "controls" / "controls.yaml"

DOMAINS = {
    "CP": "API server and control plane",
    "IAM": "Authentication and RBAC",
    "POD": "Workload security",
    "NET": "Network",
    "SUP": "Supply chain and admission",
    "SEC": "Secrets and data",
    "NODE": "Nodes and runtime",
    "LOG": "Audit, detection, and response",
}
SEVERITIES = ("critical", "high", "medium")
SCOPES = ("cluster", "namespace")
FIELDS = ("id", "title", "severity", "scope", "doc", "verify")


def load():
    with CATALOG.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh)
    return data["controls"]


def domain_of(control_id):
    return control_id.split("-")[1]
