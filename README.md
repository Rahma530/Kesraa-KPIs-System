# Kesraa KPI / Performance Evaluation System

A role-based web application for running Kesraa's quarterly employee performance
evaluation cycle: KPI scoring, multi-level approval workflow, AI-assisted analysis,
department-scoped visibility, and an audit trail of every change.

> Arabic name (as recorded in [`metadata.json`](metadata.json)): **نظام تقييم الأداء المؤسسي**
> — "Institutional Performance Evaluation System."

## Table of contents

- [What this project is](#what-this-project-is)
- [Key features](#key-features)
- [Who uses it](#who-uses-it)
- [Technology stack](#technology-stack)
- [Architecture](#architecture)
- [Repository structure](#repository-structure)
- [Getting started](#getting-started)
- [Environment variables](#environment-variables)
- [Database and Supabase setup](#database-and-supabase-setup)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security and privacy notes](#security-and-privacy-notes)
- [Known limitations](#known-limitations)
- [Contributing](#contributing)
- [License](#license)

## What this project is

Kesraa is a marketing agency with several delivery departments (media buying, SEO,
social media, account management, creative, AI & automation) plus a sales/tele-sales
function. This system replaces an ad-hoc, spreadsheet-based performance review
process with a single source of truth for:

- defining department-specific and company-wide KPIs with weights,
- running a quarterly evaluation per employee against those KPIs,
- routing each evaluation through a draft → review → approval workflow with the
  correct reviewer for that employee's role and department,
- giving each role only the visibility and actions it should have, and
- keeping an immutable audit log of account and evaluation changes.

## Key features

- **KPI-based evaluations** — each KPI is either a `RUBRIC` item (scored by a human
  evaluator against qualitative bands) or a `METRIC` item (computed automatically from
  a recorded number against a target, e.g. a Sales KPI measured in SAR, a count, a
  percentage, or seconds).
- **Level-aware scoring** — KPI weights and expectations adapt to the employee's level
  (Junior / Mid / Senior / Team Leader), and Sales/TeleSales roles use their own
  standalone weighting instead of the generic Team Leader rescale.
- **Multi-level approval workflow** — `DRAFT → UNDER_REVIEW → APPROVED`, with
  department-scoped reopening/reassignment rules so an evaluation always goes back to
  the right reviewer.
- **Department-scoped authorization** — a Team Leader only manages and evaluates their
  own department; an administrator's authority can also be scoped to specific
  departments (e.g. a Sales-only admin) instead of being system-wide.
- **AI-assisted analysis** — an optional AI insights panel (Google Gemini) summarizes
  an employee's strengths, weaknesses, and a suggested action plan from their
  evaluation data.
- **Employee management** — a single Supabase Edge Function is the only place that can
  create or change an employee record, enforcing role rules, optimistic concurrency
  (so two admins editing the same employee can't silently overwrite each other), and
  an audit-log entry for every mutation.
- **Invite-based account setup** — new employees receive a Supabase Auth invite/
  recovery link rather than being given a password directly.
- **Audit log** — every sensitive account and evaluation action is recorded with who
  did it and when, visible to roles with audit-log access.
- **CSV import/export** for bulk employee data handling by administrators.

## Who uses it

Access is role-based; a role grants a fixed set of capabilities (manage settings,
manage employees, evaluate, approve, publish, view executive dashboard, view audit
logs, view KPI weights), and some roles' administrative authority can additionally be
scoped to specific departments.

| Role | General intent |
|---|---|
| `ADMIN` | Full system access across all departments. |
| `HR` | Same capability set as `ADMIN` (employee and evaluation administration). |
| `CEO` | Whole-company oversight: executive dashboard, audit log, settings, and publishing the evaluation cycle, regardless of any department scoping applied to day-to-day evaluation authority. |
| `HEAD_TECHNICAL` | Manages and evaluates the technical/delivery departments; holds the same whole-company visibility carve-outs as CEO (settings, audit log, dashboard, KPI weights, publishing). |
| `TEAM_LEADER` | Manages and evaluates only their own department's employees. Can never view or edit their own evaluation — that is always management's to write. |
| `EMPLOYEE` | Views their own evaluation only. This also covers job titles that are *not* separate permission tiers (e.g. "AI Engineer" is a job-title label for the AI & Automation department, not a `system_role` value). |

Departments currently modeled: Account Management, Media Buying, SEO & Web
Development, Social Media & Content, Creative, AI & Automation, Managerial, and
Sales (TeleSales/Sales Agents and their Team Leaders).

## Technology stack

| Layer | Choice |
|---|---|
| Frontend | React 19, TypeScript, Vite 6, React Router 7 |
| Styling | Tailwind CSS 4 |
| Charts | Recharts |
| Backend / data | Supabase (Postgres, Auth, Row Level Security, Edge Functions) |
| AI | Google Gemini (`@google/genai`) for the optional insights/analysis feature |
| CI/CD | GitHub Actions → FTP deploy to Hostinger |

## Architecture

```mermaid
flowchart LR
    Browser["React SPA\n(Vite build)"]
    Auth["Supabase Auth\n(sessions, invite/recovery links)"]
    DB[("Postgres\n(RLS-protected tables)")]
    EdgeEM["Edge Function:\nemployee-management"]
    EdgeInv["Edge Function:\ninvite-employee"]
    Gemini["Google Gemini API\n(AI insights, optional)"]

    Browser -- "sign in / sign up" --> Auth
    Browser -- "read own profile,\nread evaluations (RLS-scoped)" --> DB
    Browser -- "create/update employee,\nenable/disable account" --> EdgeEM
    Browser -- "invite / resend setup link" --> EdgeInv
    EdgeEM -- "service-role mutation\n+ audit log entry" --> DB
    EdgeInv -- "create Auth user,\nsend invite/recovery email" --> Auth
    Browser -. "optional: generate\nperformance insights" .-> Gemini
```

Key design decisions:

- **The browser never has standing write access to the `employees` table.** Every
  create/update/account-enable/employment-change goes through the
  `employee-management` Edge Function, which runs as `service_role`, re-checks the
  caller's authority server-side, and writes an audit-log row in the same
  transaction as the mutation. The frontend's own role checks are a UX convenience,
  not the security boundary.
- **Administrator authority is identity-provider-controlled.** Whether a signed-in
  user counts as an administrator is read from Supabase Auth
  `app_metadata.additional_permissions`, never from a value the browser can send or
  from `localStorage`. An administrator's authority can also be limited to specific
  departments via `app_metadata`, rather than always being system-wide.
- **Row Level Security does the read-side enforcement.** A signed-in user's own
  employee profile is fetched by relying on an RLS policy matching
  `auth.uid() = auth_user_id` — the query itself carries no filter a client could
  tamper with.
- **The frontend build and the database are deployed separately.** GitHub Actions
  only builds and ships the static frontend; Supabase migrations and Edge Function
  deployments are applied manually (see [Deployment](#deployment)).

## Repository structure

```
.
├── src/
│   ├── auth/              # Authorization/capability logic (role → capability map)
│   ├── components/        # Views and modals (dashboards, evaluation forms, admin screens)
│   ├── config/            # Static seed data (departments, default KPI definitions)
│   ├── context/           # React context providers (auth/session state)
│   ├── lib/                # Supabase client setup
│   ├── locales/            # UI copy (Arabic labels for roles, etc.)
│   ├── services/           # Domain logic: calculation engines, AI service, audit, CSV import/export
│   ├── types/               # Shared TypeScript domain types
│   └── utils/                # Helpers (e.g. department/role display-name normalization)
├── supabase/
│   ├── functions/
│   │   ├── employee-management/   # The only path that can create/change employees
│   │   └── invite-employee/       # Sends Supabase Auth invite/recovery links
│   ├── migrations/                 # SQL migrations (see note below — not auto-applied)
│   └── verification/                # Read-only SQL scripts for manually checking production state
├── docs/                               # Supporting engineering notes
├── .github/workflows/deploy.yml          # Frontend-only CI/CD to Hostinger
├── CLAUDE.md                              # Internal operating notes for AI-assisted sessions on this repo
└── index.html, vite.config.ts, tsconfig.json
```

> Two legacy files, `firebase-blueprint.json` and `firestore.rules`, and a disabled
> stub at `src/config/firebase.ts`, remain from the project's original scaffold.
> Nothing in `src/` imports Firebase; all persistence goes through Supabase. These are
> safe to ignore (or remove in a future cleanup) — see
> [Known limitations](#known-limitations).

## Getting started

**Prerequisites:** Node.js (a version satisfying Vite 6's requirements — Node 20 LTS
is confirmed to work, as used in CI) and npm. A `bun.lock` file is also present, but
the documented/CI-verified package manager is npm.

```bash
# 1. Install dependencies
npm install

# 2. Copy the environment template and fill in real values (see below)
cp .env.example .env

# 3. Start the dev server
npm run dev
```

Other scripts (from `package.json`):

| Command | Purpose |
|---|---|
| `npm run dev` | Start the Vite dev server |
| `npm run build` | Type-check-free production build (`vite build`) |
| `npm run lint` | Type-check the project (`tsc --noEmit`) — run this before committing |
| `npm run preview` | Preview a production build locally |
| `npm run clean` | Remove the `dist/` build output |

## Environment variables

The app reads these at build/run time via `import.meta.env`. **Never commit a real
`.env` file** — only `.env.example` (with placeholders) belongs in the repository,
and `.gitignore` already excludes `.env` and `.env.*`.

| Variable | Required for | Example |
|---|---|---|
| `VITE_SUPABASE_URL` | Supabase client (auth, database reads) | `https://YOUR_PROJECT_REF.supabase.co` |
| `VITE_SUPABASE_ANON_KEY` | Supabase client (anon/public key — safe for the browser, **not** the service-role key) | `YOUR_SUPABASE_ANON_KEY` |
| `VITE_GEMINI_API_KEY` | Optional AI insights feature | `YOUR_GEMINI_API_KEY` |

> **Note:** the current `.env.example` in this repository only lists
> `VITE_GEMINI_API_KEY`. The two Supabase variables above are required by
> `src/lib/supabase.ts` and are already used as GitHub Actions secrets in
> `.github/workflows/deploy.yml` — they are simply missing from the example file.
> Consider adding them there so a new clone fails fast with a clear "missing env var"
> warning instead of a silent `console.warn`.

The production deployment supplies these as GitHub Actions repository secrets
(`VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_GEMINI_API_KEY`, plus the FTP
credentials used only by the deploy step) — never as values committed to the repo.

## Database and Supabase setup

This project uses Supabase for Postgres, Auth, and two Edge Functions.

1. Create a Supabase project and set `VITE_SUPABASE_URL` / `VITE_SUPABASE_ANON_KEY`
   from its API settings.
2. Apply the SQL migrations under `supabase/migrations/` **in filename order**, via
   the Supabase SQL Editor (or the Supabase CLI). Review each file before running it —
   several are written to be safe to re-run (idempotent guards), and at least one
   (`202611140001_seed_dept_sales.sql`) explicitly documents that it must only be run
   *after* its corresponding frontend feature is deployed.
3. Deploy the two Edge Functions:
   ```bash
   npx supabase functions deploy employee-management --project-ref YOUR_PROJECT_REF
   npx supabase functions deploy invite-employee --project-ref YOUR_PROJECT_REF
   ```
4. Configure the Supabase Auth redirect URL used by `invite-employee` to point at
   your deployment's `/auth/setup-password` route.
5. Use the scripts in `supabase/verification/` to read-only-check the live database
   state (e.g. role/constraint consistency) before and after applying a migration.

**Migrations are not applied automatically.** GitHub Actions (`deploy.yml`) only
builds and ships the frontend bundle — it has no Supabase credentials and never runs
SQL. Every migration must be reviewed and run manually against the target Supabase
project.

## Testing

There is no automated test suite (no test runner is configured in `package.json`) at
the time of writing. The project is validated instead by:

- `npm run lint` (`tsc --noEmit`) — type-checking as a correctness gate,
- `npm run build` — confirms the production bundle compiles,
- the read-only scripts in `supabase/verification/` — for checking live database
  state against expectations after a migration,
- a couple of standalone scripts at the repo root (`test-ai.js`, `test-supabase.mjs`)
  that appear to be manual/ad-hoc connectivity checks rather than an automated suite.

Adding a real unit/integration test runner is listed under
[Known limitations](#known-limitations).

## Deployment

```mermaid
flowchart LR
    Dev["Push to main"] --> GA["GitHub Actions\n(deploy.yml)"]
    GA --> Build["npm ci && npm run build"]
    Build --> FTP["FTP-Deploy-Action\nuploads dist/"]
    FTP --> Host["Hostinger\n(static hosting)"]
```

- Pushing to `main` triggers `.github/workflows/deploy.yml`, which builds the
  frontend and FTP-deploys the `dist/` folder to Hostinger.
- The workflow only ever handles the **frontend**. Database migrations and Edge
  Function deployments are a separate, manual step (see
  [Database and Supabase setup](#database-and-supabase-setup)) — a merged PR alone
  does not change the database.
- Required repository secrets for the workflow: `VITE_GEMINI_API_KEY`,
  `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `FTP_SERVER`, `FTP_USERNAME`,
  `FTP_PASSWORD`, `FTP_TARGET_DIR`.

## Security and privacy notes

- `.gitignore` correctly excludes `.env` and `.env.*` (while still allowing
  `.env.example`), so local environment files are not committed.
- The Supabase **anon key** is a public, RLS-constrained key safe to ship to the
  browser — it is not the service-role key. The service-role key is used only inside
  the Edge Functions' server environment and must never be placed in frontend code or
  committed to the repository.
- Administrator authority is read from Supabase Auth `app_metadata`, not from any
  client-settable state, and all employee mutations are re-authorized server-side in
  the `employee-management` Edge Function rather than trusted from the browser.
- Standalone scripts and internal notes at the repo root/docs should be reviewed
  periodically to confirm they stay free of real credentials or personal data before
  the repository is shared more widely.

## Known limitations

- No automated test suite is configured yet.
- `.env.example` is missing the two Supabase variables the app actually requires
  (see [Environment variables](#environment-variables)).
- `firebase-blueprint.json`, `firestore.rules`, and `src/config/firebase.ts` are dead
  code/config left over from the project's original scaffold; Firebase is not used
  anywhere in the current architecture.
- Database migrations and Edge Function deployments are manual steps; there is
  currently no CI step that verifies a migration was actually applied to the target
  Supabase project.

## Contributing

- Run `npm run lint` and `npm run build` before opening a pull request; both must
  pass.
- Keep changes scoped — this codebase favors small, auditable diffs, especially
  around authentication, authorization, and database migrations.
- Any change touching `supabase/migrations/` should include the full SQL in the pull
  request description, since merging it does not apply it (see
  [Deployment](#deployment)).
- Avoid introducing new secrets or credentials into source files; use environment
  variables and repository secrets instead.

## License

No license file is currently present in this repository. Until one is added, all
rights are reserved by default — check with the repository owner before reusing this
code.
