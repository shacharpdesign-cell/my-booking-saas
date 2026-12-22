# Supabase CLI v3.1.0 schema export: preparation and stop gate

## Status

The official Windows amd64 CLI v3.1.0 was installed locally outside the
repository at
`C:\Users\shach\.copilot\tools\supabase-cli-3.1.0-windows-amd64\supabase.exe`.
No hosted database was contacted or exported during setup.

The release archive and the official checksum manifest were downloaded from
the [official v3.1.0 release](https://github.com/supabase/cli/releases/tag/v3.1.0)
and compared to the release metadata and each other:

| Artifact | SHA-256 |
|---|---|
| `checksums.txt` | `ee6f4f68aa28a8d3822f424010adef4e78d0ab2639091665e61e45e5845d5548` |
| `supabase_3.1.0_windows_amd64.zip` | `4881f8ee3019d159c7c5f276f90a14918dd8846b796f8c71e0dd8ff7efbe2267` |
| Extracted `supabase.exe` | `f6adec9cab13b017eea61f75e1c54769eb520e0760453fd8a722877a8c0b30ff` |

`supabase --version` returned `3.1.0`. `supabase db dump --help`
was inspected. A local-only dry run in an isolated workdir confirmed a
schema-only script, the two selected schema patterns, and the forced
`postgres` role. It did not contact any hosted system. Its output was not
retained or displayed.

## Hard stop: do not run the CLI against Production

The pinned CLI **does not currently meet the approved dedicated-read-only,
no-role-change export boundary**:

1. The actual
   [v3.1.0 schema dump script](https://github.com/supabase/cli/blob/v3.1.0/apps/cli/src/command-internal/pg-dump.scripts.ts)
   runs `pg_dump --schema-only --role "postgres"`. A dedicated read-only login
   without membership permitting `SET ROLE postgres` cannot run it. Granting
   that membership would confer a privileged role and is not authorized.
2. The CLI's
   [documented dump side effects](https://github.com/supabase/cli/blob/v3.1.0/apps/cli/src/commands/db/dump/SIDE_EFFECTS.md)
   include creating a temporary PostgreSQL login role when no accepted database
   password is supplied, with possible network-ban changes on fallback. Do not
   depend on that path; it is not read-only. Ad-hoc project targets can ignore
   `SUPABASE_DB_PASSWORD`, so setting it does not establish a safe path.
3. A remote `--dry-run` prints its expanded script, **including the database
   password in cleartext**, and can resolve a remote target before printing.
   Never run a remote dry run with real credentials or save/share its output.
4. `Target:` is printed during command execution, not a pre-execution approval
   gate. A `--file` destination is created or truncated by the CLI. Verify
   identity and file safety **before** invoking the command.

Do not pass a database password or URL containing one on the command line.
Do not use `--password`, `--yes`, a bare `--remote`, a repository-linked
project, or an automatically minted temporary role. Do not switch to a
privileged login to work around the role requirement.

## Explicit-target command shape (blocked; not authorization)

The following is the CLI's schema-only **argument shape**, not a safe,
executable Production procedure:

```text
supabase db dump --workdir <isolated-workdir> --remote=<verified-production-ref> --schema public,phase2_private --file <protected-new-output-path>
```

`--remote=<ref>` avoids selecting the repository's linked project; never use
bare `--remote`. The absence of `--data-only` and `--role-only` selects the
schema mode in this version. The requested schemas do not include
`supabase_migrations`, `auth`, or `storage`; schema-only mode excludes table
data. However, the CLI forces `--role postgres` and may call a write-capable
management endpoint before dumping, so **do not execute this template under
the current authorization**.

The filtered dump is not a complete role/extension backup and may omit
application customizations on managed schemas. Functions/defaults/comments and
other DDL can contain secrets. `--file` output must be placed in a new,
operator-restricted encrypted directory outside Git; do not print the dump.
Reconcile schemas, owner/grant semantics, dependencies, and sanitized SQL with
independent review before any later restore. Never assume schema-only means
that function bodies contain no DML or secrets.

## Exact next operator action

The owner should confirm the Production project ref against the trusted
Supabase control plane and verify that it differs from Staging
`xcydfltaqgqlfwmhdssd`. Then arrange an approved standalone PostgreSQL
`pg_dump` client and dedicated read-only login, following
[PRODUCTION-SCHEMA-ONLY-EXPORT.md](./PRODUCTION-SCHEMA-ONLY-EXPORT.md).
`pg_dump` may require table `SELECT` to acquire `ACCESS SHARE` locks; that
capability and its operational impact require explicit approval even though
`--schema-only` does not export rows. Do not connect or export until identity,
permissions, TLS, local file ACLs, and the export authorization are verified.

Alternatively, a separately approved and independently verified CLI version or
workflow that does not force the privileged role or mutate hosted state may be
evaluated. This preparation does not approve any role, credential, policy, or
Production change.
