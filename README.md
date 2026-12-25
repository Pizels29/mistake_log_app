# Mistake Log

Mistake Log is a Flutter study system for turning mistakes into mastery. Save a
question you got wrong, write the correct answer and why you missed it, then
review it with practice sessions that adapt to your history.

The app works fully offline with local storage (Hive). AI analysis, explanations,
weakness detection, and similar-question generation are optional and go through
a server-side proxy so provider API keys never live in the app.

## What is included

- **Dashboard**: counts for saved mistakes, due reviews, mastered questions, and
  the daily goal (10 answers). Shows weakest topics, subject accuracy, recent
  mistakes, and an optional AI study-insight report.
- **Library**: search, subject chips, filters (topic, tag, difficulty, mastery,
  show archived), sorting, paging, collections, archive/restore, and delete.
- **Full mistake editor**: question text, photo (gallery or camera) and text
  paste, subject and topic, six question types, answer keys, model answer,
  solution, original answer, why it went wrong, notes, tags, difficulty,
  priority, source, and collections. Incomplete answer keys are saved as
  self-check cards instead of blocking the save.
- **Mistake detail**: expected answer, your original answer, review notes,
  mastery stats, and AI analysis and explanation panels. AI output separates
  confirmed facts from possible causes.
- **Practice**: due review, weak areas, or all questions; subject filter; session
  sizes 10 / 20 / all; preview ordered by review priority. The session screen
  grades multiple choice, multiple select, short answer, and numerical items,
  shows option-level colors and explanations, saves each attempt immediately,
  allows self-assessment for open-ended or incomplete items, has a numbered
  question navigator, a summary with retry-missed, and saves session history.
- **Mastery and spaced repetition**: derived from attempt history, never stored
  separately. New → Learning → Reviewing → Mastered, with intervals
  `1, 3, 7, 14, 30, 60` days and adaptive growth after that.
- **Question bank**: generate similar questions (optionally from a saved
  mistake) and save them to practice alongside your mistakes.
- **Dark and light themes** with the choice saved on the device.
- **Supabase assets** (ready to deploy): SQL schema with row level security,
  indexes, timestamps, triggers, a private image bucket, and the `ai` Edge
  Function for Gemini.

## Getting started

Requirements: Flutter 3.47+ (Dart 3.13+), and a Firebase-free local setup. No
platform keys are needed for the core app.

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Once the Supabase project is configured and you are signed in, AI analysis,
explanations, and question generation use the deployed Edge Function. The
function URL is derived from the Supabase project URL unless overridden.

### Client configuration

The app is preconfigured with the Mistake Log project's URL and public
publishable key, so users only create an account with their email and password.
The publishable key is intended for client apps and is protected by row-level
security; never ship a service-role or secret key. Maintainers can override the
project values at build time:

| Name | Required | Purpose |
| --- | --- | --- |
| `SUPABASE_URL` | For Cloud & AI | Base URL of your Supabase project (`https://<project-ref>.supabase.co`) |
| `SUPABASE_ANON_KEY` | For Cloud & AI | Public anon/publishable key used by the client |
| `AI_PROXY_URL` | Optional | Defaults automatically to `$SUPABASE_URL/functions/v1/ai` when omitted |
| `AI_PROXY_TOKEN` | Optional | Defaults to the signed-in user's JWT |
| `AI_GENERATION_MODE` | No | `proxy` (default) or `mock` |

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<public-anon-or-publishable-key>
```

After the first successful sign-in and sync, the app remains usable offline and
syncs local changes when connectivity returns. Existing local data is merged
into the account on its first sign-in.

## AI proxy setup (Supabase Edge Function)

The proxy calls Google Gemini with a server-side key and validates every model
response before returning it to the app.

1. Link the project and apply the schema:

   ```bash
   supabase link --project-ref <project-ref>
   supabase db push --remote
   ```

   The migration in `supabase/migrations/` creates the tables, indexes, RLS
   policies, the private `mistake-images` storage bucket with per-user folder
   policies, and a trigger that creates a profile and default subjects for each
   new auth user.

2. Set server secrets (never add these to the app):

   ```bash
   supabase secrets set GEMINI_API_KEY=<your-gemini-key> GEMINI_MODEL=gemini-3.5-flash
   ```

3. Deploy the function with JWT verification on (the default):

   ```bash
   supabase functions deploy ai
   ```

4. The app derives the Edge Function URL from its built-in Supabase project
   settings and sends the signed-in user's session token.

### Request contract (`promptVersion: "v1"`)

Action requests:

```json
{
  "action": "analyze_mistake",
  "promptVersion": "v1",
  "context": { "question": "...", "subject": "...", "topic": "..." }
}
```

Supported actions: `analyze_mistake`, `explain_mistake` (adds `"style"`:
`simple`, `stepByStep`, `underlyingConcept`, `alternativeSolution`, `whyWrong`),
and `detect_weaknesses`. Responses are wrapped as `{ "analysis": {...} }`,
`{ "explanation": "..." }`, and `{ "report": {...} }`.

Generation requests keep the original shape: `subject`, `classId`, `topic`,
`difficulty`, `questionCount` (1-10), `questionType` (`mcq`, `multipleSelect`,
`shortAnswer`), plus optional `sourceQuestion`, `sourceCorrectAnswer`,
`sourceStudentAnswer`, `sourceWhyWrong`, and `sourceExplanation`. The response is
`{ "questions": [...] }`.

The function rejects unknown prompt versions, oversized bodies, and malformed
model output. Prompts live in `supabase/functions/ai/prompts.ts`; bump
`PROMPT_VERSION` whenever the wording or output contract changes.

Security notes:

- `GEMINI_API_KEY` exists only in Edge Function secrets.
- The app sends no provider keys. `AI_PROXY_TOKEN` is optional and should be the
  public anon key, not a service-role key.
- The function has input size limits and strict output validation, but no
  per-user rate limit yet. Add one before a public release.
- CORS is open (`*`) so mobile and web builds can call the function. Restrict it
  if you only ship native apps.

## Architecture

```
lib/
  app/            AppScope services, theme, shared widgets, HomeShell navigation
  core/           IDs and formatting helpers
  data/           Hive stores: mistakes, classes, collections, questions, attempts,
                  sessions, AI analyses, home-screen widget sync
  domain/         Pure logic: mastery/SRS, analytics, practice queue, grader
  features/
    dashboard/    Dashboard screen
    library/      Library, editor, detail, collections, subject manager
    practice/     Practice setup, session runner, question generation
  models/         Mistake, Attempt, PracticeItem, PracticeSession, collection, AI models
  services/       AI proxy client, response parser, generation service, validators
supabase/
  migrations/     SQL schema, RLS, indexes, storage policies, triggers
  functions/ai/   Edge Function and versioned prompts
```

### Local data

Hive boxes: `mistakes`, `classes`, `collections`, `questions`, `attempts`,
`sessions`, `ai_analyses`, `settings`. Existing legacy maps still load; missing
fields get safe defaults. Legacy subject IDs (for example `csa`, `precalculus`)
are kept as classes, and reviewed mistakes without a review date are migrated.
The placeholder questions seeded by the first version (`sample-…`) are removed
on upgrade; user-created questions and attempts stay. The old seven-day archive
flag (`reviewed`) is separate from spaced repetition: archived mistakes stay
out of the practice queue until restored, or until the preserved seven-day
review cycle restores them automatically. Clicking a topic's Practice button on
the dashboard pre-fills a topic filter in the Practice tab.

Mastery snapshots, due counts, weakest topics, and session queues are computed
from attempts at read time.

## Supabase Auth & Cloud Sync

The app is preconfigured for the Mistake Log Supabase project. Users only need
to create an account or sign in; the app requires a successful initial sync
before opening the study screens:

- **Email & Password Authentication**: Sign in or create an account via Supabase Auth (`/auth/v1`), with automatic session persistence and refresh-token rotation.
- Email confirmation links open the hosted `auth-verified` page, which confirms verification and tells users to return to the app to sign in.
- **Bi-directional Sync**: Merges local Hive entities (`subjects`, `collections`, `mistakes`, `mistake_collections`, `mistake-images` private storage bucket, `questions`, `practice_sessions`, `attempts`, and `ai_analyses`) with Supabase Postgres using `client_id` mapping and debounced background sync on local edits.
- Existing local data is merged on the first sign-in; after a successful sync,
  Hive remains the offline cache and edits sync in the background.
- Each installation is linked to its first account to prevent another account
  from receiving its local cache. Sign back into that same account on the
  device; switching accounts requires clearing that installation's app data.
- When both this device and the cloud changed the same record, the latest
  `updated_at` wins; attempts remain append-only history.
- Every device uses the same built-in project settings. The deployed AI Edge
  Function uses the signed-in user's session token; the Gemini key stays in
  Supabase Edge Function secrets.

## Testing

```bash
flutter analyze
flutter test
```

Tests cover mastery and spaced repetition, analytics, queue selection, grading
(including self-assessment fallbacks), AI response parsing and service error
handling, store persistence and migration, collections, the legacy generation
flow, the full add → library → detail → AI widget flow, library filters and
collections, dashboard topic practice, and practice sessions (grading,
self-check, early finish, summary, retry, saved attempts and sessions).

## Known limits

- The Supabase SQL migrations must be applied to the project before the first
  sign-in. Live sync and AI still depend on the project's network and Supabase
  configuration.
- Real AI responses were not tested against a live Gemini key. The client and
  parser were tested with mocks.
- Clipboard paste handles text. Pasting an image from the clipboard is not
  supported; use the gallery or camera picker for photos.
- The home-screen widget only refreshes on Android and iOS.
- Generated questions support multiple choice, multiple select, and short
  answer, not numerical.
- AI output can be wrong. The UI labels likely causes as unconfirmed, but always
  check facts against your own work.
