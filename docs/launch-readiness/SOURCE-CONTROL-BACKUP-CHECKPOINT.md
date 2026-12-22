# Source Control and Backup Checkpoint

## Repository

- Primary repository: https://github.com/shacharpdesign-cell/my-booking-saas
- Owner: `shacharpdesign-cell`
- Primary repository visibility: public
- Authorized backup repository: https://github.com/shacharpdesign-cell/my-booking-saas-backup
- Backup repository visibility: private, verified by authenticated GitHub API
- Existing remote main tip: `2a9ea01c79e31fc5f0318b4f3b0881324d61fa1
- Existing backup remote branch: `backup-old-github` at `4055d19d91a8c687d56dc0e25db23bb0cfdf1ffa`
- Local main at backup checkpoint: `b2c5d99` (14 commits ahead of remote main)

## Checkpoint

- Branch: `checkpoint/morning-billing-20261222`
- Commit: `4ad944c1ab98e98674cc14d43bdbe888570f9b7c`
- Subject: `checkpoint: complete Web Push, billing and mobile demo release`

The commit covers the current product source, Morning billing domain and adapter, additive billing migration, standalone `sales-demo`, automated tests, documentation and required source assets.

## Preserved Local Uncommitted Work

The disposable Phase 2 harness and worktree snapshots remain uncommitted and are excluded from the checkpoint:

- `.phase2-test/` tracked modifications and untracked harness files
- `.checkpoints/`
- `.redesign-snapshot-20261220-183809/`
- `.vscode/settings.json`
- Generated evidence, screenshots, `.next/`, `node_modules/`, test results and environment files

## Excluded from Git

- Environment files except reviewed templates
- Supabase CLI `.temp/`
- Dependencies and build output
- Playwright evidence, screenshots and test results
- Vercel deployment state
- Disposable Phase 2 harness output
- Private keys and credential-like files

## Secret Review

Candidate and reachable-history scans found placeholder values and controlled test secrets only. No live Morning, GitHub, Supabase service-role or private-key value was detected or printed. Environment templates retain placeholders and must not be populated in Git.

## Clean Verification

Verified from the clean checkpoint source tree at the branch tip:

- `npm ci`: exit 0
- `npm run lint`: exit 0
- `npx tsc --noEmit --incremental false`: exit 0
- `npm run test:billing`: 13 passed, 0 failed
- `npm run build`: exit 0, 33 routes/pages
- Standalone `sales-demo` build: exit 0
- Canonical duplicate-route scan: no stale callers to removed duplicate endpoints

The clean install reported dependency audit findings: 13 root issues and 1 standalone critical finding. These require independent dependency review and are not auto-fixed.

## Safe Push Procedure

Do not push now. After explicit approval:

```powershell
git fetch origin --prune
git show-ref --verify refs/remotes/origin/main
git merge-base --is-ancestor origin/main checkpoint/morning-billing-20261222
git push origin checkpoint/morning-billing-20261222
```

The first approved push creates only a backup branch. It does not update `main`, deploy, migrate or change hosted databases.

If the repository owner later approves promotion to remote `main`, require a separate review and use the normal non-force fast-forward path:

```powershell
git switch main
git pull --ff-only origin main
git merge --ff-only checkpoint/morning-billing-20261222
git push origin main
```

Do not use `--force`, `--force-with-lease` for destructive history replacement, or `git push --delete`.

## Recovery and Rollback

- Resolve the exact checkpoint: `$checkpointCommit = git rev-parse checkpoint/morning-billing-20261222`
- Restore the exact checkpoint: `git switch --detach $checkpointCommit`
- Worktree recovery: `git worktree add C:\Users\shach\mybooking-recovery $checkpointCommit`
- Switch back to the existing local branch: `git switch main`
- Delete an approved remote backup branch only separately: `git push origin --delete checkpoint/morning-billing-20261222`
- If a wrong push to `main` is discovered, revert or fast-forward through separate approval; do not rewrite shared history.

## Remaining Risks

- GitHub repository is public; future pushes will expose source publicly.
- The migration remains additive and unexecuted.
- Morning Sandbox credentials and account access are unavailable.
- Live payment processing and document generation remain pending verification.
- Local dependency audit findings are unresolved and require review.
- The separately preserved `.phase2-test/` state is not included in the source checkpoint.
