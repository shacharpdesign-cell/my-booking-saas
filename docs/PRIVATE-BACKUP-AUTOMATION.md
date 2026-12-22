# Private Backup Automation Activation

## GitHub Actions Token

Create a fine-grained personal access token or GitHub App installation credential for a single repository.

Minimum repository permission:

- Repository: `shacharpdesign-cell/my-booking-saas-backup`
- Contents: Read and Write
- Metadata: Read
- Actions: none
- Administration: none
- Secrets: none
- Workflows: none
- Deployments: none
- Codespaces: none

Do not use a classic PAT and do not grant `repo`, organization administration or all-repository access.

## Configure Secret

1. Open the private backup repository settings.
2. Open Secrets and variables, then Actions.
3. Add repository secret:

```text
Name: PRIVATE_BACKUP_TOKEN
```

4. Paste the fine-grained credential only into the GitHub secret field.
5. Do not place the credential in chat, source, environment example files or workflow YAML.
6. Restrict the token to the private backup repository only.

## Verify Workflow

1. Open Actions and run `Private source backup` manually.
2. Confirm the workflow verifies `private=true` before configuring Git.
3. Confirm it creates `checkpoint/<UTC timestamp>-<source SHA>`.
4. Confirm it pushes only to `my-booking-saas-backup`.
5. Confirm the workflow never calls Vercel or pushes to `main`.
6. Confirm the remote SHA matches the workflow SHA.

Local fail-closed verification:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify-private-backup.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup-monitor.ps1
```

## Independent Cost-Effective Backup Destination

Recommended: provider object storage in a separate account/provider with server-side encryption and bucket object lock. Avoid connecting this destination directly to application runtime credentials.

Suggested setup:

- Separate bucket for PostgreSQL dumps
- Separate prefix for Auth/export metadata and Storage object inventory
- Separate prefix for Storage objects
- Customer content excluded from Git
- SSE-S3 or customer-managed KMS encryption
- Bucket/private access only
- Versioning enabled
- 35 daily object generations, 12 weekly, 12 monthly
- Cross-region or separate-provider copy
- Lifecycle deletion only after retention review
- Immutable retention or object lock for critical recovery points

Estimated planning range:

- PostgreSQL: 10 GB compressed database, 2 GB daily churn
- Storage: 50 GB objects, 5 GB daily churn
- Daily 35-point database and object retention: approximately $8-$35/month depending on provider, region and egress
- Weekly 12-point independent copies: approximately $3-$12/month
- Monthly 12-point archive: approximately $3-$15/month
- Restore egress and initial transfer: approximately $5-$30 per exercise depending on volume

These are estimates, not quotes. Exact cost requires provider pricing and live sizes.
