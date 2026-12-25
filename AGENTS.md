<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

## Repository Guidance

- Keep changes in the existing app structure: `app/page.tsx` is owner sign-in/onboarding, `app/[slug]` is public booking, `app/panel` is owner management, and `app/api` contains server routes. `lib/supabase.js` is the browser Supabase client; `lib/bookingDatabase.js` is the restricted server-side PostgreSQL client.
- Preserve the current trust boundaries. Browser code may use only the public Supabase URL and anon key; never put service-role keys or `BOOKING_DATABASE_URL` in client code. Client-side owner filters are not authorization: database RLS and trusted mutation functions must enforce access.
- Before database work, read the relevant design/deployment docs. In particular, [customer information and migration history](docs/customer-information.md) notes the existing production migration state and that migration history has not been baselined; do not replay an applied migration or run `supabase db push` before resolving that baseline.
- Treat [Phase 2A](docs/phase-2a/README.md) and [Phase 2B](docs/phase-2b/README.md) SQL as review artifacts, not production migrations. Phase 2A contains production-specific evidence bindings. Do not execute either proposal against a hosted database or modify its evidence scope without an explicit, task-specific authorization.
- The Phase 2 harness is synthetic and disposable. Read [.phase2-test/README.md](.phase2-test/README.md) before considering it; it requires independent review and separate execution approval, and its runner removes the uniquely named test project's container and volume. Never point it at a remote database.
- Available app checks: `npm run lint`, `npx tsc --noEmit --incremental false`, and `npm run build`. There is no `npm test` script. The PostgreSQL harness is separate from these checks and requires Docker plus PowerShell.
- Keep mixed JavaScript/TypeScript files in their existing language and style. Link to the phase design docs and [customer-information contract](docs/customer-information.md) instead of duplicating their detailed rules here.

<!-- BEGIN:nextjs-agent-upgrade -->

## Next.js upgrade reminders

Upgrade reminders emitted by this project's installed Next.js CLI during `next dev` or `next build` are part of the `experimental.agentUpgrade` workflow. Follow these reminders' instructions while respecting user instructions declining upgrades.

<!-- END:nextjs-agent-upgrade -->
