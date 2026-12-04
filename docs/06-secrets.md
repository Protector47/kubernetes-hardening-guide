# 06. Secrets and data

A Kubernetes Secret is an access controlled, base64 encoded object. The controls below decide where its value comes from, who can read it, and how far it spreads once read.

## Not in Git (K8S-SEC-01)

Secrets end up in Git as Helm values, `.env` files baked into ConfigMaps, or `env:` blocks with literal values. Once pushed, assume the value is public to everyone with repo read, forever.

- Run secret scanning on app and GitOps repos (GitHub secret scanning with push protection, Gitleaks, TruffleHog in CI).
- Review ConfigMaps too. Teams put connection strings there because ConfigMaps are easier to edit.
- When a secret is found in history, rotate it. Rewriting history does not undo the exposure.

## External source of truth (K8S-SEC-02)

Keep the value in a secret manager (AWS Secrets Manager, Azure Key Vault, Google Secret Manager, HashiCorp Vault) and sync or mount it:

| Option | How it works | Notes |
| --- | --- | --- |
| External Secrets Operator | Syncs into a Kubernetes Secret on a refresh interval | Simple for apps. The value still lands in etcd. |
| Secrets Store CSI driver | Mounts the value as a file in the pod | Can avoid a Kubernetes Secret entirely. |
| Sealed Secrets or SOPS | Encrypted value in Git, decrypted in cluster | Works without a cloud manager. Rotation is manual. |

Rotation is the point. Pick a refresh interval that matches how fast you need a rotated value to reach pods, and make sure apps reload (file watch or rolling restart).

## Files over env vars (K8S-SEC-03)

Environment variables leak through crash dumps, debug endpoints, `/proc/<pid>/environ`, child processes, and log lines that print the environment. Files mounted from a Secret volume or CSI driver are read when needed and update on rotation without a restart. Use env vars only where the app cannot read files.

## Read access (K8S-SEC-04)

`list` on secrets returns every value in the namespace. `get` across all namespaces is a credential dump. Rules:

- Team roles do not include secrets read in production. Apps read their own Secrets through their service account, and that service account can only `get` named Secrets (`resourceNames`).
- No ClusterRole outside the platform team grants secrets read across namespaces.
- `view` excludes Secrets by design. `edit` and `admin` include them. That is one reason teams get `view` in production.

```bash
kubectl auth can-i list secrets -A --as=reviewer@example.com --as-group=team-x-dev
# want: no
```

## Volumes and backups (K8S-SEC-05)

- StorageClasses with encryption on (EBS CSI `encrypted: "true"` with a KMS key, Azure Disk with customer managed keys if required, GCE PD CMEK).
- Backups of cluster state and volumes (Velero, AWS Backup for EKS, AKS Backup, Backup for GKE) to a separate account or project, so a cluster admin compromise cannot delete them.
- A restore test at least twice a year. A backup nobody has restored is a hope, not a control.
- Backups contain Secrets. Protect the backup bucket like the cluster.
