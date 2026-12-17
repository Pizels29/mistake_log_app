# Mistake Log

A minimal, local-first app for capturing and revisiting schoolwork mistakes.
Entries, questions, and attempts are stored on the device with Hive. Optional
AI question generation communicates only with a separately deployed backend
proxy; provider credentials are never stored in the Flutter app.

## Phase A

Phase A includes adding an entry with an optional photo, class and written
description; a reverse-chronological log with class and tag filters and text
search. Marking a mistake reviewed hides it from the main log for seven days;
reviewed entries are available through a Reviewed filter beside the class
filters on the main log and automatically return as unreviewed when due. Due
reviews are refreshed at app startup, when the app resumes, and while it
remains open. Mistakes can be permanently deleted with confirmation. The
interface adapts to narrow screens.

iOS and Android home-screen widgets are available in small, medium, and large
sizes. They show one unreviewed mistake each day, cycling through a shuffled
order without repeating until all current unreviewed mistakes have appeared.
All widget sizes share the same daily selection. iOS widget installation
requires the `group.com.example.mistakeLogApp` App Group to be enabled for both
the app and widget extension in the Apple Developer account.

Classes can be added, renamed, and removed from the class manager. Removing a
class moves its mistakes to Unassigned. Mistakes can be edited and assigned
custom or suggested tags, which are also searchable and filterable. Class
lists, tags, descriptions, review dates, and photos are stored locally.
Previously reviewed entries without a review date start their seven-day
interval on the first app launch with this scheduling behavior.

AI diagnosis, spaced-repetition scheduling, statistics, and data
export/import are not part of this phase yet.

## AI question generation

The Practice screen can generate multiple-choice, select-all-that-apply, and
open-ended questions. Open-ended questions use the existing `shortAnswer`
model type. Generated questions are parsed and validated locally; the app
does not save them until the student reviews and chooses to save them.

The app expects `AI_PROXY_URL` to be the full HTTPS URL of a backend endpoint
that implements this JSON contract. Configure the endpoint at build/run time;
do not place provider API keys in Flutter source or build arguments:

```sh
flutter run --dart-define=AI_PROXY_URL=https://your-proxy.example/generate-questions
```

For offline development and UI testing, use the built-in deterministic fake
generator. It creates sample questions locally and does not make network calls:

```sh
flutter run --dart-define=AI_GENERATION_MODE=mock
```

`AI_GENERATION_MODE` defaults to `proxy`. The proxy URL is supplied by
`AI_PROXY_URL`; no deployment-specific URL or provider secret is bundled with
the app. Until a compatible proxy is configured, generation shows a
configuration error. The backend should keep provider credentials server-side
and return only validated generation content.

### Proxy contract

Send a `POST` to the configured URL with `Content-Type: application/json`.
`questionType` is one of `mcq`, `multipleSelect`, or `shortAnswer`.

```json
{
  "subject": "Physics",
  "classId": "physics",
  "topic": "Kinematics",
  "difficulty": "Medium",
  "questionCount": 2,
  "questionType": "mcq"
}
```

Return HTTP 2xx and a JSON object with exactly `questionCount` entries in
`questions`. Each entry must include `type`, `prompt`, `correctAnswer`,
`explanation`, and `difficulty`; `options` is required for choice questions
and must be omitted for open-ended questions. The returned `type` and
`difficulty` must match the request. The app associates each question with
the requested class and topic and assigns a local ID.

Multiple-choice example:

```json
{
  "questions": [
    {
      "type": "mcq",
      "prompt": "What is the acceleration?",
      "options": ["2 m/s²", "4 m/s²", "6 m/s²"],
      "correctAnswer": 1,
      "explanation": "Apply the acceleration formula.",
      "difficulty": "Medium"
    }
  ]
}
```

For `multipleSelect`, `correctAnswer` is a non-empty array of unique integer
option indexes. For `shortAnswer`, it is a non-empty array of acceptable text
answers, such as `["simile", "a simile"]`; no `options` field should be
returned. Questions with missing fields, invalid answer shapes, mismatched
type/difficulty, malformed JSON, or an unexpected number of results are
rejected and cannot be saved.

## Run

Install Flutter, then run:

```sh
flutter pub get
flutter run -d chrome
```

Run the local-storage test with:

```sh
flutter test
```

Native builds:

```sh
flutter build ios --no-codesign
flutter build apk --debug
flutter build macos --debug
```
