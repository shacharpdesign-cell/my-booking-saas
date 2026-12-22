# Private Repository / Vercel Impact Assessment

## Verified Private Backup State

- Private backup repository: https://github.com/shacharpdesign-cell/my-booking-saas-backup
- Remote name: `private-backup`
- Dedicated remote branch: `backup/checkpoint-morning-billing-20261222`
- Initial pushed commit: `bfba42b5d2d3459d79828fa64ce3e8f6abbae3fd`
- Original `origin` remains public and unchanged.
- The private backup remote has no Vercel project integration in this workspace.

## Ongoing Backup Commands

```powershell
cd C:\Users\shach\my-booking-saas
git fetch private-backup --prune
git push private-backup checkpoint/morning-billing-20261222:refs/heads/backup/checkpoint-morning-billing-20261222
```

## Ongoing Restore Commands

```powershell
git fetch private-backup --prune
git switch --detach private-backup/backup/checkpoint-morning-billing-20261222
# Or create an isolated recovery worktree:
git worktree add C:\Users\shach\mybooking-private-recovery private-backup/backup/checkpoint-morning-billing-20261222
```

## Current State

- Repository: https://github.com/shacharpdesign-cell/my-booking-saas
- Current visibility: public
- Existing remote `main`: `2a9ea01c79e31fc5f0318b4f3b0881324d61fa1b`
- Existing backup branch: `backup-old-github` at `4055d19d91a8c687d56dc0e25db23bb0cfdf1ffa`
- Preserved checkpoint: `307f4409396814e64257b566614ac481a554ba7b`
- Checkpoint ancestry: contained by `checkpoint/morning-billing-20261222`
- No push, visibility change, deployment or `main` modification occurred.

## Vercel Projects

Local Vercel project metadata identifies:

- `my-booking`
- `mybooking-sales-demo`
- Team/organization: `team_7n1bAF7cvIZeFN8AiTmioRax`

Changing repository visibility can interrupt GitHub-to-Vercel source authorization. Existing deployments may remain available, but future preview or production builds can stop until private repository access is reauthorized.

Live Vercel project settings and GitHub App installation scope were not accessible because `gh` and `vercel` CLI tools are unavailable locally.

## Private-First Backup Procedure

No push is authorized now. Never push source to the public repository.

### Option A: Existing repository becomes private

Only after explicit approval:

1. Ensure the GitHub account owner is ready to change the repository to private.
2. Ensure Vercel project owners are ready to reauthorize private repository access.
3. Change `my-booking-saas` from public to private in GitHub Settings.
4. Verify both values from an authenticated GitHub UI or API:
   - `private == true`
   - `visibility == "private"`
5. Stop and do not push if verification fails or cannot be performed.
6. Reauthorize the Vercel GitHub App for both `my-booking` and `mybooking-sales-demo`.
7. Verify both projects remain linked to `shacharpdesign-cell/my-booking-saas` and that their production branch remains `main`.
8. Verify automatic deployments are paused, disabled or restricted so a backup branch cannot create a production or preview deployment.
9. Push only a dedicated backup ref after private visibility and Vercel access are verified:

```powershell
cd C:\Users\shach\my-booking-saas
git fetch origin --prune
git merge-base --is-ancestor 307f4409396814e64257b566614ac481a554ba7b checkpoint/morning-billing-20261222
git push origin checkpoint/morning-billing-20261222:refs/heads/backup/checkpoint-morning-billing-20261222
```

10. Verify the private remote branch exists and resolves to the checkpoint SHA.
11. Do not push to `main`, force-push or delete branches.

### Option B: Separate private backup repository

Use this if changing the existing repository private is blocked or unsafe.

1. Create a private GitHub repository with no Vercel integration and no required deployment workflow.
2. Verify the private repository with authenticated GitHub UI/API.
3. Add it only as `private-backup`; do not replace `origin`.
4. Push only the dedicated backup ref:

```powershell
cd C:\Users\shach\my-booking-saas
git fetch private-backup --prune
git merge-base --is-ancestor 307f4409396814e64257b566614ac481a554ba7b checkpoint/morning-billing-20261222
git push private-backup checkpoint/morning-billing-20261222:refs/heads/backup/checkpoint-morning-billing-20261222
```

Do not connect that repository to Vercel, change `main`, alter existing deployment configuration or change hosted databases.

## Vercel Verification Checklist

- GitHub App is authorized to access the private repository.
- `my-booking` is linked to `shacharpdesign-cell/my-booking-saas` and expected branch/settings.
- `mybooking-sales-demo` is linked to the repository and expected branch/settings.
- Production and preview branch filters are reviewed.
- Dedicated backup branch is not allowed to trigger deployment.
- Existing environment variables are unchanged.
- Existing domains and aliases are unchanged.
- Existing deployments are not deleted or redeployed.

## GitHub Actions

No `.github/workflows/` directory was found in repository source. Authenticated Actions permissions could not be queried without GitHub authentication. No workflow file should be added solely for backup unless separately approved.

## Rollback

- If private conversion is unsafe, revert visibility only with explicit owner approval.
- If Vercel private access fails, disconnect/reconnect it through Vercel project settings; do not deploy.
- If a backup branch is wrong, keep the remote branch and create a separate correction only after review.
- Restore locally with `git switch --detach checkpoint/morning-billing-20261222`.
- Do not rewrite shared history or delete existing branches.

## Blockers

- Repository is currently public.
- GitHub `gh` CLI is unavailable.
- Vercel `vercel` CLI is unavailable.
- Live Vercel project settings and private-repository authorization are not verified.
- Authenticated GitHub Actions/workflow and webhook settings are not readable.
- Remote push requires explicit approval.
