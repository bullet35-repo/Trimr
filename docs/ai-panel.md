# In-app AI editing panel

Open **AI editor** in the bottom toolbar or editor overflow menu. The panel
supports OpenAI and Claude through a configurable Trimr AI gateway. This is
separate from the external MCP connection: no Codex/Claude desktop client needs
to remain open for the panel.

## What is implemented

- Session conversation history, provider selection, selected-clip/playhead context.
- Structured edit proposals using the same clip operations and validator as MCP.
- Before/Proposed frame preview, a preview scrubber, readable change list,
  **Apply changes** / **Cancel changes**, and **Undo last edit**.
- Split, trim, move/layers, duplicate, remove, speed, volume, video/audio fades,
  visual position/size/opacity and effects on imported clips.
- Export only after an explicit request and approval; progress, cancellation,
  failure details and the output's device-local path appear in the panel.
- Cancellation of planning requests and rejection of stale/invalid proposals.

Proposals do not mutate the timeline. Apply commits a batch as one Undo step.
Manual/MCP changes or a changed selection/playhead invalidate the proposal.
The preview uses cached frames: apply and play in the editor to review motion.
Existing keyframe geometry is preserved; editing animation curves is outside
this first panel version. Titles, stickers, transitions, transcription, semantic
video analysis and automatic silence detection are not currently AI operations.

## Run the local gateway

The gateway is ready to configure, but has **not** been deployed and no provider
credentials are included. Live AI responses need your provider API keys and a
supported model ID for each provider. Nothing in this repository assumes those
accounts or credentials already exist.

Use Node.js 20.6+ for the `--env-file` command below. From the workspace root:

```powershell
Copy-Item backend/ai-gateway/.env.example backend/ai-gateway/.env
```

Edit `backend/ai-gateway/.env` locally:

```dotenv
TRIMR_AI_TOKEN=YOUR_PRIVATE_RANDOM_ACCESS_TOKEN_AT_LEAST_32_CHARACTERS
OPENAI_API_KEY=YOUR_OPENAI_API_KEY
OPENAI_MODEL=YOUR_SUPPORTED_OPENAI_MODEL_ID
ANTHROPIC_API_KEY=YOUR_ANTHROPIC_API_KEY
CLAUDE_MODEL=YOUR_SUPPORTED_CLAUDE_MODEL_ID
HOST=127.0.0.1
PORT=8787
```

Use a cryptographically random token, not the placeholder above. Generate one
locally, for example with PowerShell, then paste it into the `.env` file:

```powershell
[Convert]::ToBase64String([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
```

On Windows PowerShell versions without `GetBytes(int)`, use:

```powershell
$tokenBytes = New-Object byte[] 32
$tokenRng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$tokenRng.GetBytes($tokenBytes)
$tokenRng.Dispose()
[Convert]::ToBase64String($tokenBytes)
```

Start the gateway:

```powershell
node --env-file=backend/ai-gateway/.env backend/ai-gateway/server.cjs
```

Node's env-file support is documented in its
[CLI reference](https://nodejs.org/api/cli.html#--env-filefile). Alternatively,
set the variables in the server process environment before starting Node 18+.
The application does not load `.env` by itself. A provider missing its key or
model returns a clear configuration error. There is no hard-coded model name or
silent provider fallback. Both selected models must support structured output.
Keep credentials and the access token private; `.env` is excluded by `.gitignore`.

## Connect an Android phone

Rebuild/start Trimr with `flutter run`. For a gateway running on the same computer:

```powershell
adb devices
adb -s YOUR_DEVICE_ID reverse tcp:8787 tcp:8787
```

In **AI editor → Connect AI backend**, enter:

- Backend URL: `http://127.0.0.1:8787`
- Backend access token: the `TRIMR_AI_TOKEN` value above
- Provider: OpenAI or Claude

Use **Save connection**, then send an editing prompt. Never enter an OpenAI or
Anthropic API key into the app. App connection details are kept only in memory
for the current editor session, not embedded in the Flutter binary or saved in
project JSON. Reopening the editor requires connecting again.

Example: “Trim the selected clip to 5 seconds and fade its audio out over the
last second.” The selected clip must contain audio and be long enough for the
requested trim. “Split at the playhead” uses the captured timeline position.

ADB **reverse** is for the in-app panel calling the computer. The external MCP
adapter uses ADB **forward**; they serve different directions and ports.

For a hosted gateway use an HTTPS root URL. Public HTTP URLs are rejected; Android
cleartext access is limited to loopback for local development. Keep the gateway
process behind TLS/authentication when hosting. The included gateway uses a
single-user bearer token, a small request/concurrency limit and no database; it
is not a multi-tenant accounts/cloud-sync backend. Account access, per-user
quotas, deployment and billing controls remain separate work. Local development
on iPhone has not been verified; use an HTTPS gateway for that platform.

## Data flow and validation

Only the prompt, a short recent conversation and allowlisted timeline metadata
are sent to the gateway/provider. Local file paths and media bytes are omitted.
The provider cannot see footage or hear audio, and the panel says so. Normal
provider API usage and data-handling terms apply. This connection does not reuse
the MCP pairing token; `TRIMR_AI_TOKEN` is a separate backend credential.

The gateway uses fixed provider endpoints and structured JSON responses:

- [OpenAI structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs)
  through the Responses API, with `store: false`.
- [Claude structured outputs](https://platform.claude.com/docs/en/build-with-claude/structured-outputs)
  through the Messages API and `output_config.format`.

Both response adapters validate the supported operations. The phone independently
validates the plan against its current timeline, including source bounds and
fade lengths. No raw shell, arbitrary files, URLs or FFmpeg commands are accepted
as editing actions. Model instructions embedded in clip labels are treated as
untrusted metadata. Exports render locally only after approval. Closing the
panel cancels planning; it does not cancel an export already approved.

The gateway keeps no project database or conversation storage and does not log
request bodies or credentials. Client cancellation aborts the upstream request;
late/cancelled responses are ignored by the app. Invalid or incomplete model
outputs never execute. Rate-limited or unavailable providers return an error
without changing the project.

## Tests and verification limits

```powershell
node --test backend/ai-gateway/server.test.cjs tool/mcp/server.test.cjs
flutter test test/ai_assistant_test.dart test/ai_assistant_panel_test.dart
flutter analyze
```

Provider adapters are tested against mocked HTTP responses, with real local HTTP
tests for auth and cancellation. Flutter tests exercise proposal preview,
approval, Cancel and Undo in the actual editor. Real provider responses, model
quality and Android/iOS network pairing still need credentials and a device.
No paid model requests or cloud deployment were performed during implementation.
