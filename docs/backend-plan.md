# Backend proposal — review before implementation

Status: proposal only. No cloud resources, accounts, API keys, uploads or paid jobs
have been created. Local editing/export continues without a network connection.

The account/cloud-sync proposal below remains unimplemented. A separate,
configurable single-user AI planning gateway and in-app review panel are now
implemented in source; see [AI panel setup](ai-panel.md). That gateway has not
been deployed or connected to live provider credentials.

## Recommended stack

Use Supabase Auth, Postgres and private Storage for the first connected release.
Its Flutter SDK supports the account/data layer, and row-level security can scope
database rows and storage objects to each signed-in user. Keep large media out of
database rows. See the official [Flutter guide](https://supabase.com/docs/guides/getting-started/quickstarts/flutter),
[user-management tutorial](https://supabase.com/docs/guides/getting-started/tutorials/with-flutter)
and [storage access policies](https://supabase.com/docs/guides/storage/security/access-control).

Run transcription in a separate queued worker, behind an authenticated API.
Select the transcription provider/model after comparing accuracy on the user's
languages, retention policy, latency and cost. Keep provider credentials on the
server. The mobile app sends an audio-only proxy after an explicit upload action;
it does not need to send the full-resolution video for captions.

## Data and access model

- `projects`: owner ID, name, schema version, revision, timeline JSON and timestamps.
- `media_assets`: owner ID, stable asset ID, content hash, private object key,
  byte length, MIME type, duration and upload status.
- `project_assets`: project-to-asset references for retention and access checks.
- `caption_jobs`: owner/project IDs, audio object key, language, status,
  idempotency key, provider job ID, retry count, error and timestamped results.
- `templates`: versioned layout, editable text and media slots. Publish only
  assets the owner explicitly chooses to share; project files remain private.

Require ownership checks for all operations, including signed download/upload URL
issuance. Apply row-level security to every user table and private storage bucket.
Service-role credentials belong only in server components. Never place them in
the Flutter bundle. Supabase documents these controls in its
[RLS guide](https://supabase.com/docs/guides/database/postgres/row-level-security).

## Sync behavior

Retain the current local repository as the editing source of truth. An outbox
queues sync work while offline. Replace absolute device paths in uploaded JSON
with stable asset IDs; resolve them to local files on download. Upload media by
hash to avoid re-uploading unchanged imports.

Use revision-checked writes. If two devices edit the same revision, preserve both
as a conflict copy instead of overwriting either timeline. Show pending uploads,
failures and last successful sync in the project library. Deletions use tombstones
and a retention window; storage cleanup verifies all project/template references.

## Caption job API

1. Request a private audio upload URL with an authenticated user session.
2. Upload an audio proxy and submit `POST /caption-jobs` with project revision,
   language and an idempotency key.
3. Worker validates ownership, duration/size quota and decodes the audio before
   transcription. Retry transient failures with bounded backoff.
4. Poll `GET /caption-jobs/{id}` or subscribe to job state.
5. Return editable `{startMs,endMs,text}` cues. Preview the result before adding
   it to the local timeline as one undoable operation.
6. Delete transient audio/results according to the chosen retention policy.

Include cancellation, per-user quotas, rate limits and job cost reporting before
enabling paid transcription. Broader AI creation tools need separate product and
model choices; they are not implied by adding captions.

## Delivery order and decisions

1. Approve this architecture and choose account login methods, deployment region,
   storage budget and supported transcription languages.
2. Add/test account creation, login, logout, password recovery and account deletion.
3. Add private media upload/download and revision-safe draft sync.
4. Add caption worker, editable cue review and cancellation.
5. Add reusable template slots; consider publishing/community separately.

Acceptance checks: cross-user access denial, expired URLs, interrupted uploads,
offline edits, simultaneous edits, duplicate job submissions, provider failures,
sign-out during a job, account deletion and complete media restoration on another
device. A backend subscription/deployment and transcription provider approval are
needed before these online workflows can be enabled.
