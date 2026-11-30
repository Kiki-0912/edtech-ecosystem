# EdTech Ecosystem

**Private repository:** https://github.com/leokiki019-cmd/edtech-ecosystem

A unified EdTech ecosystem for classroom management, student collaboration, and
process-based academic integrity monitoring. This monorepo is the implementation
foundation for the project described in [`Project_Proposal.pdf`](./Project_Proposal.pdf).
A converted Word copy is available at [`Project_Proposal.docx`](./Project_Proposal.docx).

## Current status

| Area | Status |
| --- | --- |
| API (`apps/api`) | Working Fastify 5 + TypeScript service backed by PostgreSQL (`DATABASE_URL`), with a seeded in-memory fallback; auth uses scrypt passwords, HMAC-signed tokens, and SMS verification codes |
| Browser extension (`apps/extension`) | Version 1.0.0 (Firefox and Chrome): consent-gated telemetry, signed batch upload to the API, options page with account login, retry queue |
| Flutter app (`apps/app`) | Login / signup / SMS verification, auth-gated routing, live courses, calendar, chat, integrity screens; also builds as a standalone offline Android APK with admin calendar editing, students, departments, attendance, notes and Excel import/export |
| Rust core (`crates/telemetry-core`) | Event model, effort scoring, integrity flags, and unit tests; not yet compiled in this environment |

The API has been typechecked, built, and smoke-tested end to end (auth flow
included). The extension scripts are syntax-checked and the manifest is valid.
The Flutter app passes `flutter analyze` with no errors, builds for web in
release mode, and passes an 8-case integration test suite against the live API.
Rust is not installed on this machine, so that component has not been run.

### Demo accounts

All seeded accounts share the password `password123`:

| Phone | Role | Name |
| --- | --- | --- |
| `+15550001001` | teacher | Tayyab |
| `+15550001002` | student | Aeliya |
| `+15550001003` | student | Sameer |
| `+15550001004` | student | Saifi |
| `+15550001006` | student | Shakeel |
| `+15550001005` | admin | Usman Shahid |

## Components

### 1. API (`apps/api`)

Fastify 5 + TypeScript REST API. It provides seeded classroom data and the
process-based integrity pipeline:

- Course, assignment, submission, roster, calendar, and chat endpoints.
- Signed telemetry batch ingestion.
- Effort score calculation and integrity flag generation.
- In-memory store seeded with one course, five users, 18 departments,
  four assignments, three submissions, five calendar events, two chat
  channels, two messages, attendance records, and teacher notes.

Source layout:

```
apps/api/src
├── create-app.ts           Fastify instance, CORS, error handling
├── config.ts               Environment configuration
├── index.ts                Server bootstrap (Vercel entrypoint)
├── routes/                 Auth, courses, classroom, students, departments,
│                           attendance, notes, Excel, and telemetry routes
├── services/effort.ts      Effort metrics, score, and flags
└── store/
    ├── db.ts               Data-access facade: Postgres if DATABASE_URL is set,
    │                       otherwise the in-memory store
    ├── pg-store.ts         Postgres implementation, migration runner, seeding
    ├── migrations.ts       Versioned Postgres schema migrations
    ├── memory-store.ts     Seeded in-memory store and row mappers
    └── memory.ts           Demo seed data
```

### 2. Browser extension (`apps/extension`)

Manifest V3 extension ("Integrity Lens") that captures process signals while a
student writes:

- Keystroke cadence (inter-key timing only; never key content).
- Paste count and pasted character volume.
- Cursor movement distance.
- Tab switches to supported generative AI platforms.

Version 0.2.0 adds the sync pipeline and consent flow:

- **Consent gate**: nothing is recorded or uploaded until the student enables
  monitoring on the options page. The options page opens automatically on
  install and explains exactly what is and is not recorded.
- **Account link**: the options page signs in against the API
  (`/api/v1/auth/login`) so batches carry the real student identity.
- **Signed batch upload**: queued events are flushed every 15 seconds as
  HMAC-SHA256-signed batches to `POST /api/v1/telemetry/batches`, with offline
  queueing, exponential-backoff retries, and a 401 → "sign in again" state.
- **Popup sync status**: the popup now shows consent state and queued batches.

The popup shows the live effort score, keystrokes, pastes, pasted characters, AI
tab switches, and active time. Password and hidden inputs, as well as elements
marked with `data-sensitive`, are ignored. Sessions are stored per tab in
`chrome.storage.session`.

Supported AI hosts: `chatgpt.com`, `chat.openai.com`, `claude.ai`,
`gemini.google.com`, `copilot.microsoft.com`, `perplexity.ai`.

#### Monitoring Google Docs (or any allowed site)

1. In the extension settings (section 3), `https://docs.google.com` is listed by default: click **Save sites** and allow access when the browser asks. Add other sites the same way, one per line.
2. Open the document, click the Integrity Lens icon and pick the assignment under **This document is for**. The link is remembered per document (Google Docs/Sheets/Slides by file id).
3. Write as usual. Typing in editors that use inner frames (Google Docs) is captured; only timing and counts are recorded, never content.

A page can still name its assignment itself with `?assignmentId=` or `<meta name="edtech-assignment-id">`; a link picked in the popup takes precedence.

### 3. Flutter app (`apps/app`)

Cross-platform client (phone, tablet, desktop/web) built on a shared design
system (`apps/app/lib/ui`): Inter typography, brand orange #FF6B00 on neutral
surfaces, semantic status colours, light and dark themes.

- **Role-based navigation**: students, teachers and admins each get their own
  tabs (bottom bar on phones, rail on tablets, sidebar on desktop); restricted
  routes redirect. Every screen has a real URL.
- **Auth**: sign in, sign up (student/teacher), and one-time-code sign-in. Session
  changes navigate automatically; an expired token signs you out.
- **Home**: role-specific dashboards — today's schedule and deadlines for
  students; classes, open assignments and submission progress for teachers;
  institution KPIs and a weekly attendance trend for admins.
- **Courses**: catalogue, course detail (assignments, people), assignment detail
  with link submission for students and a submission roster for staff.
- **Calendar**: month view with agenda; admins and teachers create, edit and
  delete events (title, type, start/end, department).
- **Chat**: per-course channels with a course picker, read-only announcements for
  students, optimistic sending and auto-refresh.
- **Integrity**: per-assignment effort reports for students; class overview and
  per-student drill-down for staff.
- **Attendance**: personal record and excuse requests for students; per-course
  rates and a roll-call screen (date picker, status chips, notes) for staff.
- **Students, Departments, Notes**: full CRUD for admins/teachers, CSV import of
  students, and CSV export (to clipboard) of students, attendance and notes.
- **Profile & settings**: account details, theme (system/light/dark), data source.

The API base URL defaults to `http://localhost:4000` and can be overridden at
build time with `--dart-define=API_BASE_URL=https://your-api.example.com`.

#### Standalone Android APK (offline mode)

The app can run without any hosted or local backend. In offline mode every API
route is answered in-process by `OfflineClient` and persisted on the device with
`shared_preferences` via `OfflineStore`. The default is offline mode:

```bash
cd apps/app
flutter build apk --release --dart-define=OFFLINE_MODE=true
```

The APK is written to `apps/app/build/app/outputs/flutter-apk/app-release.apk`.

`shared_preferences_android` is pinned to `2.4.28` in `pubspec.yaml`. Newer
2.5.x releases add a `package:jni` native build that requires the Android NDK
and CMake; the pinned release keeps the Android build free of native code.

In offline mode any phone/password signs in to the demo admin account, and all
data (students, department enrollments, attendance, notes, assignments,
submissions, chat and calendar events) survives app restarts. The offline build
makes no network calls, so it does not need Vercel or a local API.

Admins can add, edit and delete calendar events from the Calendar tab. The
department dropdown filters the calendar per department, and choosing a
department in the event editor scopes the event to that department.

To point a build back at the Fastify API instead, use
`--dart-define=OFFLINE_MODE=false --dart-define=API_BASE_URL=https://your-api.example.com`.

### 4. Shared types (`packages/shared`)

TypeScript domain contracts shared by the API and future clients: users, roles,
courses, assignments, submissions, calendar events, chat, telemetry, effort
scores, integrity reports, and API envelopes.

### 5. Rust telemetry core (`crates/telemetry-core`)

Native engine foundation intended for FFI (`flutter_rust_bridge`) and WebAssembly
builds. It includes:

- `EventKind` and `TelemetryEvent` models with camelCase JSON interop.
- `EffortMetrics::from_events`, `score`, and `integrity_flags`.
- Three unit tests covering organic typing, mass paste, and AI tab switching.

The crate is configured as `cdylib`, `staticlib`, and `rlib` so it can serve
desktop/mobile FFI and WASM targets.

## Repository layout

```
.
├── apps/
│   ├── api/                  Fastify + TypeScript API
│   ├── app/                  Flutter client scaffold
│   └── extension/            Manifest V3 browser extension
├── crates/
│   └── telemetry-core/       Rust telemetry and scoring engine
├── packages/
│   └── shared/               Shared TypeScript domain types
├── docs/
│   └── IMPLEMENTATION_NOTES.md
├── Project_Proposal.pdf      Original project proposal
├── Project_Proposal.docx     Converted Word copy
├── Cargo.toml                Rust workspace
├── package.json              npm workspace root
└── .gitattributes            LF normalization and binary rules
```

## Quick start

### Prerequisites

- Node.js 20+ and npm 10+ (verified with Node 24.18.0 and npm 11.16.0).
- Flutter SDK 3.4+ for the app.
- Rust stable for the core.
- Chrome or Edge for the extension.

### Install and run the API

```powershell
npm install
npm run dev:api
```

The API listens on `http://localhost:4000`. Verify it:

```powershell
Invoke-RestMethod http://localhost:4000/health
```

Production build:

```powershell
npm run build:api
npm run start --workspace @edtech/api
```

Environment variables are documented in `apps/api/.env.example`:

| Variable | Default | Purpose |
| --- | --- | --- |
| `NODE_ENV` | `development` | Log level selection; also controls whether SMS codes are echoed in responses |
| `HOST` | `0.0.0.0` | Bind address |
| `PORT` | `4000` | HTTP port |
| `CORS_ORIGIN` | `*` | Allowed CORS origin(s): `*`, one origin, or a comma-separated list (e.g. the main web app and the admin console) |
| `AUTH_SECRET` | dev-only fallback | HMAC key for bearer tokens; **set this in production** |
| `DATABASE_URL` | unset | Postgres connection string. Unset = in-memory store |
| `DATABASE_POOL_MAX` | `5` | Max pooled connections per process |
| `SEED_DEMO_DATA` | `true` | Seed the demo accounts into an empty database |
| `SEED_DEMO_PASSWORD` | unset | Password for every seeded account instead of `password123` |
| `SEED_ADMIN_EMAIL` | unset | Login email for the seeded admin |

### Database (PostgreSQL)

With `DATABASE_URL` set, the API stores everything in Postgres. On startup it
applies any pending migrations (`apps/api/src/store/migrations.ts`, tracked in
`schema_migrations`, guarded by an advisory lock) and seeds an empty database:
the college and its 18 departments always, plus the demo accounts and course
when `SEED_DEMO_DATA` is not `false`. `GET /health` reports `"storage":
"postgres"` and whether the database is reachable.

Local Postgres with Docker:

```bash
npm run db:up                       # postgres:17 on localhost:5432 (docker-compose)
export DATABASE_URL=postgresql://edtech:edtech@localhost:5432/edtech
npm run db:migrate                  # optional: the API also migrates on start
npm run dev:api
```

`docker compose up` starts both Postgres and the API, already wired together.
It requires `AUTH_SECRET` (for example `export AUTH_SECRET=$(openssl rand -hex 32)`):
the container runs with `NODE_ENV=production`, so without it the API exits with
"Refusing to start". `npm run db:up` starts only Postgres and needs no `AUTH_SECRET`.

Without `DATABASE_URL` the API falls back to the in-memory store seeded from
`apps/api/src/store/memory.ts`. Restarting the process then resets all writes.
Tests use the in-memory store, plus `test/postgres-store.test.ts`, which runs
the API against a real Postgres engine (PGlite, in-process) with no server needed.

To change the schema, append a new migration to `MIGRATIONS`; never edit one
that has already shipped.

### Deploy the API to Netlify

The API runs as one Netlify Function (`apps/api/netlify/functions/api.mts`) that
replays each request into the Fastify app, so behaviour matches the standalone
server. `apps/api/netlify.toml` configures it as a monorepo package. The build
command bundles the handler with esbuild (`npm run build:netlify`): Netlify's
Lambda runtime cannot `require()` ES modules, which Fastify's inject dependency
needs, so the function must ship that bundle rather than plain `node_modules`.

**Database:** Netlify Database (built-in Postgres). Because `@netlify/database`
is a dependency of `apps/api`, every build provisions the site's database and
Netlify applies `apps/api/netlify/database/migrations` at deploy time with the
owner role. Functions receive `NETLIFY_DB_URL` (read by `config.ts`); that role
reads and writes data, and the API's own runner just confirms the schema is
current. Those migration files are generated from `src/store/migrations.ts`:
after adding a migration run `npm run db:netlify-migrations --workspace
@edtech/api` (a test fails if you forget). Don't set `DATABASE_URL` on the site:
it overrides `NETLIFY_DB_URL`, and the connection string the Netlify API hands
to a personal token is read-only.

```bash
npm i -g netlify-cli && netlify login
netlify sites:create --name <site-name> --disable-linking
netlify link --id <site-id> --filter @edtech/api
netlify env:set AUTH_SECRET "$(openssl rand -hex 32)" --site <site-id> --context production --secret
netlify env:set SEED_DEMO_PASSWORD '<password>' --site <site-id> --context production --secret
netlify env:set SEED_ADMIN_EMAIL '<admin email>' --site <site-id>
netlify deploy --build --prod --filter @edtech/api
```

Check the deploy with `GET /health`: it should report `"storage":"postgres"`.
Never set `SMS_DEV_ECHO` on a deployment: it returns SMS sign-in codes in API
responses (local demos only; `npm run dev:api` enables it).

### Deploy the API to Vercel

The live API is the Vercel project `edtech-ecosystem-api`
(https://edutech-ecosystem-api.vercel.app). It is linked to the **repository
root** with its **Root Directory** set to `apps/api`, so the npm workspace
(`packages/shared`) is available. `apps/api/vercel.json` runs
`npm run build:netlify` (an esbuild bundle of the API) and serves every path
from the function `apps/api/api/index.mjs`. Vercel's zero-config Fastify entry
is not used: the source has extensionless ESM imports and a TypeScript-only
workspace package, which Node can't load unbundled. `.vercelignore` keeps the
upload to the API's workspace.

Environment variables (Production):

- `DATABASE_URL`: Postgres (Neon from the Vercel Marketplace). Migrations run
  and an empty database is seeded on start.
- `AUTH_SECRET`: a long random value (`openssl rand -hex 32`).
- `CORS_ORIGIN`: `*`, or the web app and admin console origins.
- `NODE_ENV`: `production`.
- `SEED_DEMO_DATA`, `SEED_DEMO_PASSWORD`, `SEED_ADMIN_EMAIL`: demo data, with a
  private password and the admin's email.
- `BLOB_READ_WRITE_TOKEN`: added by `vercel blob create-store … --access
  public`; enables teachers' file uploads.

```bash
vercel link --project edtech-ecosystem-api   # from the repository root
vercel deploy --prod
```

Release builds of the app (APK and web) call this API unless built with
`--dart-define=API_BASE_URL=...`.

Test the deployment:

```powershell
$api = "https://your-project.vercel.app"
Invoke-RestMethod "$api/health"

$body = @{ email = "tayyab@example.edu"; password = "password123" } |
  ConvertTo-Json
Invoke-RestMethod "$api/api/v1/auth/login" -Method Post `
  -ContentType "application/json" -Body $body
```

> **Set `DATABASE_URL` on Vercel.** Without it the API runs on the in-memory
> store, which is re-seeded on each cold start and not shared between function
> instances.

The repository root is not a deployable Vercel project. Always set the project's
Root Directory to `apps/api` (or run the CLI from that folder). If an existing
Vercel project is linked to the repository root, change its Root Directory under
**Settings → General** before redeploying.

### Load the extension

The extension talks to the live API (`https://edutech-ecosystem-api.vercel.app`)
by default; change **API base URL** in its settings to use a local API.

- **Chrome/Edge:** open `chrome://extensions`, enable **Developer mode**, choose
  **Load unpacked** and select `apps/extension`.
- **Firefox:** open `about:debugging#/runtime/this-firefox`, choose **Load
  Temporary Add-on…** and pick `apps/extension/manifest.json`.

### Package the extension for the stores

```bash
node apps/extension/build.mjs
```

This writes, with no dependencies:

- `apps/extension/dist/integrity-lens-<version>-firefox.xpi`, which you upload to
  [addons.mozilla.org](https://addons.mozilla.org/developers/) (choose "On your
  own" for a signed `.xpi` to hand out, or "On this site" for a public listing).
- `apps/extension/dist/integrity-lens-<version>-chrome.zip` for the Chrome Web
  Store or Edge Add-ons.

Each gets a manifest trimmed to its browser. Bump `version` in
`apps/extension/manifest.json` before every new upload. The privacy policy the
stores ask for is at `https://edutech-ecosystem.vercel.app/privacy.html`
(`apps/app/web/privacy.html`). To check a package the way Mozilla does, run
`npx web-ext lint --source-dir <unzipped .xpi>`.

The settings page opens on first install: sign in with a seeded account
(e.g. `+15550001002` / `password123`), then enable monitoring consent. Open any
page, type into a document, and click the extension icon to see the live
session score and sync status. Use `?assignmentId=a-001` in the page URL or a
`<meta name="edtech-assignment-id" content="a-001">` tag to attach a session to
an assignment (sessions without an assignment stay local and are never
uploaded).

### Run the Flutter app

```powershell
cd apps/app
flutter create . --project-name edtech_app
flutter pub get
flutter run
```

`flutter create .` generates the platform folders (`android`, `ios`, `web`,
`windows`, etc.) that are not checked in yet. It should preserve the existing
`lib/main.dart`, `pubspec.yaml`, and `analysis_options.yaml`.

To run the release web build locally:

```powershell
flutter build web --release
# serve apps/app/build/web with any static server, e.g. on port 8080
```

The app signs in against the API at `http://localhost:4000` by default.

### Test the Rust core

```powershell
cargo test
```

Run this from the repository root so Cargo uses the workspace.

## API reference

Base path: `/api/v1` (except `/health`). Every route except `/health` and
`/api/v1/auth/*` requires `Authorization: Bearer <token>`.

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/health` | Service health check |
| POST | `/api/v1/auth/register` | Create an account (student or teacher); returns user + token |
| POST | `/api/v1/auth/login` | Sign in with phone/email + password; returns user + token |
| POST | `/api/v1/auth/send-sms` | Send an SMS verification code (echoed in dev only) |
| POST | `/api/v1/auth/verify-sms` | Verify the code; marks the phone verified and returns a token |
| GET | `/api/v1/auth/me` | Resolve the bearer token to the current user |
| GET | `/courses` | List courses with teacher name, student count, and open assignment count |
| GET | `/courses/:courseId` | Course detail with teacher, roster, and assignments |
| GET | `/courses/:courseId/assignments` | Assignments for a course, sorted by due date |
| GET | `/assignments/:assignmentId` | Assignment detail with course |
| GET | `/assignments/:assignmentId/roster` | Submission status, grade, and effort score per student |
| POST | `/assignments/:assignmentId/submissions` | Create or update a student submission |
| POST | `/telemetry/batches` | Ingest a signed telemetry batch and compute an effort score |
| GET | `/integrity/:assignmentId/:studentId` | Latest integrity report and flags |
| GET | `/calendar?userId=` | Calendar events for a user's role and courses |
| GET | `/courses/:courseId/channels` | Chat channels for a course |
| GET | `/channels/:channelId/messages` | Messages in a channel |
| POST | `/channels/:channelId/messages` | Post a message (students cannot post in announcement channels) |
| GET | `/college` | College profile and departments |
| GET | `/departments` | List departments |
| POST | `/departments` | Create a department (admin only) |
| PUT | `/departments/:id` | Update a department (admin only) |
| DELETE | `/departments/:id` | Delete a department (admin only) |
| GET | `/departments/:id/students` | Students enrolled in a department |
| GET | `/students` | List students |
| POST | `/students` | Create a student |
| GET / PUT / DELETE | `/students/:id` | Read, update, or delete a student |
| GET | `/courses/:courseId/students` | Students enrolled in a course |
| GET / POST | `/students/:studentId/departments` | List or enroll department memberships |
| DELETE | `/students/:studentId/departments/:departmentId` | Remove a department membership |
| GET / POST | `/attendance` | List or mark attendance |
| POST | `/attendance/bulk` | Mark attendance for several students |
| GET | `/attendance/course/:courseId/students` | Attendance roster for a date |
| GET / POST | `/notes` | List or create teacher notes |
| GET / PUT / DELETE | `/notes/:id` | Read, update, or delete a teacher note |
| POST | `/excel/import/students` | Import students from parsed Excel rows |
| GET | `/excel/export/students` | Export students as Excel-compatible JSON |
| GET | `/excel/export/attendance` | Export attendance as Excel-compatible JSON |
| GET | `/excel/export/notes` | Export notes as Excel-compatible JSON |
| POST / PUT / DELETE | `/calendar` and `/calendar/:eventId` | Create, update, or delete calendar events (admin or teacher) |

### Submit a submission

```http
POST /api/v1/assignments/a-002/submissions
Content-Type: application/json

{
  "studentId": "u-student-2",
  "attachments": []
}
```

Submission status becomes `submitted`, or `late` when the due date has passed.
Submitting when the assignment is still `draft` returns `409`.

### Ingest telemetry

```http
POST /api/v1/telemetry/batches
Content-Type: application/json

{
  "batchId": "batch-demo-1",
  "studentId": "u-student-1",
  "assignmentId": "a-001",
  "clientSignature": "<base64url HMAC-SHA256 over the canonical batch>",
  "clientPublicKey": "{\"kty\":\"oct\",\"k\":\"<base64url key>\"}",
  "createdAt": "2026-10-19T10:00:00Z",
  "events": [
    {
      "id": "ev-1",
      "sessionId": "sess-demo",
      "assignmentId": "a-001",
      "studentId": "u-student-1",
      "type": "keystroke",
      "occurredAt": "2026-10-19T10:00:00Z",
      "payload": { "deltaMs": 120 }
    },
    {
      "id": "ev-2",
      "sessionId": "sess-demo",
      "assignmentId": "a-001",
      "studentId": "u-student-1",
      "type": "paste",
      "occurredAt": "2026-10-19T10:00:02Z",
      "payload": { "characterCount": 50 }
    }
  ]
}
```

The response includes the accepted event count and computed effort score. This
sample returns a score of `45` and the `large_paste` flag.

The API recomputes the HMAC-SHA256 over `{batchId, studentId, assignmentId,
createdAt, events}` and rejects mismatched signatures with `401`. The extension
generates a per-install key and signs each batch automatically, so a literal
placeholder signature will be rejected.

## Effort scoring

The TypeScript API and Rust core implement the same scoring model:

| Signal | Effect on score |
| --- | --- |
| Paste volume ratio | Up to `-45` points |
| AI tab switches | `-10` per switch, capped at `-30` |
| Pasted content in a session under 60 active seconds | `-10` |
| Score range | `0` to `100` |

Integrity flags:

| Flag | Condition |
| --- | --- |
| `large_paste` | Paste volume at least 35% of total input, or at least 500 pasted characters |
| `ai_tab_switch` | One or more AI platform tab switches |
| `low_typing_ratio` | Fewer than 100 keystrokes with more than 200 pasted characters |
| `telemetry_gap` | No keystroke or paste events |
| `none` | No other flag applies |

Active time is derived from inter-keystroke delays, with each delay capped at
five seconds to avoid counting long idle periods.

## Seed data

| Entity | Values |
| --- | --- |
| Users | Tayyab (teacher), Aeliya, Sameer, Saifi, Shakeel (students), Usman Shahid (admin) |
| Course | `c-001` CS 301 Human-Computer Interaction, Fall 2026 |
| Assignments | `a-001` Usability Study Report, `a-002` Prototype Critique, `a-003` Final Reflection, `a-004` Heuristic Evaluation |
| Submissions | `s-001` (submitted, effort 84), `s-002` (pending), `s-003` (late, effort 58, grade 72) |
| Channels | `ch-001` Announcements, `ch-002` Studio Discussion |

## Verification performed

| Check | Result |
| --- | --- |
| `npm run typecheck` | Passed for `@edtech/api` and `@edtech/shared` |
| `npm run build:api` | Passed; ESM bundle generated in `apps/api/dist` |
| API smoke test | All endpoints verified, including the full auth flow: seeded login (`password123`), wrong-password 401, register, signed-token `/me`, forged-token 401, SMS send/verify/reuse-rejection, telemetry ingest (score 45, `large_paste`), integrity report, ISO-8601 dates |
| Standalone API install/build | Passed from a clean copy of `apps/api` with only Fastify and CORS; no SQLite or native modules |
| Vercel route smoke test (local) | `/`, `/health`, `/api/health`, login, courses, departments, calendar CRUD, attendance, notes, student CRUD, and signed telemetry all returned the expected status codes |
| Extension syntax | `node --check` passed for background, content, popup, and options scripts |
| Manifest | Valid Manifest V3 JSON with `options_ui` |
| `flutter analyze` | No errors and no warnings from new code |
| `flutter build web --release` | Passed; production bundle in `apps/app/build/web` |
| Flutter integration tests | 8/8 passed against the live API (login, wrong password, courses, assignments, calendar, chat, integrity, register + SMS flow) — see `apps/app/test/api_integration_test.dart` |
| Flutter UI smoke | Web build serves and renders; auth gate redirects to the login screen |
| Rust | Not run; Rust toolchain not installed |

See [`docs/IMPLEMENTATION_NOTES.md`](./docs/IMPLEMENTATION_NOTES.md) for the
chronological record of setup and verification.

## Known limitations and next steps

1. Move telemetry signing from the shared HMAC JWK to asymmetric keys so the
   client cannot derive the verification key.
2. Tighten per-resource authorization: bearer tokens are enforced on every
   non-public route, but course and telemetry reads are not yet scoped to the
   caller's enrollments.
3. Build the Rust core for FFI and WASM, then integrate it with Flutter via
   `flutter_rust_bridge`.
4. Persist per-assignment telemetry streams to support time-lapse writing replay.
5. Implement Google Sheets/Excel sync, automated missing-assignment nudges, and
   the teacher AI assistant.
6. Add push notifications for deadlines and overdue assignments.
7. Add CI for typecheck, build, extension checks, Flutter analyze/test, and Rust
   tests.
8. Scope extension host permissions before distribution (optional_host_permissions
   with per-site grants instead of `<all_urls>`).

## Repository access

The repository is private and owned by `leokiki019-cmd`; the owner already has
full access. No access keys or tokens are stored in this repository. To grant a
teammate access, add them under **Settings → Collaborators and teams** on
GitHub. Collaborator invites require the teammate's GitHub username.
