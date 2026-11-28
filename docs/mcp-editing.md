# Edit Trimr from Codex or Claude through MCP

Trimr now exposes the **currently open editor** through a private local bridge.
The desktop Node adapter is the MCP server. Codex or Claude Code launches that
adapter as a stdio process; it forwards structured commands to Trimr on the phone.
No OpenAI/Anthropic API key is embedded in the app. Use your existing AI client
account; its normal usage/billing rules still apply.

## Android setup

1. Rebuild/start Trimr with `flutter run`. Import media or open a saved project.
2. In the editor's overflow menu, choose **Connect AI (MCP)** and **Enable local
   connection**. Keep the editor open and the phone awake. Copy the pairing token.
3. Connect the phone through USB or wireless ADB. On the computer run:

   ```powershell
   adb devices
   adb -s YOUR_DEVICE_ID forward --no-rebind tcp:48765 tcp:48765
   ```

   If that host port is occupied, choose another host port, for example
   `tcp:48766 tcp:48765`, and set `TRIMR_PORT=48766` in the MCP configuration.
   Use `adb -s YOUR_DEVICE_ID forward --list` to inspect existing forwards.
   This is **forward**, not reverse: the computer connects to the phone.

4. Install Node.js 18 or later on the computer. Choose a client configuration
   below, inserting the token locally. Restart/reconnect the MCP client after
   changing its configuration. The adapter path must be absolute.
5. Ask the AI to call `trimr_get_project`. It should return the open project,
   current revision and imported clips. Tool discovery alone does not establish
   that the phone connection works.

## Codex

Add this entry to your **local** Codex `config.toml`:

```toml
[mcp_servers.trimr]
command = "node"
args = ["C:/Users/Admin/Desktop/Trimr/tool/mcp/server.cjs"]

[mcp_servers.trimr.env]
TRIMR_TOKEN = "PASTE_CURRENT_PAIRING_TOKEN"
TRIMR_PORT = "48765"
```

Or use the CLI (PowerShell):

```powershell
codex mcp add trimr --env "TRIMR_TOKEN=PASTE_CURRENT_PAIRING_TOKEN" --env "TRIMR_PORT=48765" -- node "C:/Users/Admin/Desktop/Trimr/tool/mcp/server.cjs"
```

Codex documents stdio servers and configuration in its
[MCP guide](https://learn.chatgpt.com/docs/extend/mcp?surface=cli).

## Claude Code

```powershell
claude mcp add --env "TRIMR_TOKEN=PASTE_CURRENT_PAIRING_TOKEN" --transport stdio trimr -- node "C:/Users/Admin/Desktop/Trimr/tool/mcp/server.cjs"
```

For a different host port, also pass `--env "TRIMR_PORT=48766"` before
`--transport stdio`. Use `/mcp` in Claude Code to check the server. See the
[official Claude Code MCP guide](https://code.claude.com/docs/en/mcp).

Clients that accept a Claude Desktop-style `mcpServers` configuration can use:

```json
{
  "mcpServers": {
    "trimr": {
      "command": "node",
      "args": ["C:/Users/Admin/Desktop/Trimr/tool/mcp/server.cjs"],
      "env": {
        "TRIMR_TOKEN": "PASTE_CURRENT_PAIRING_TOKEN",
        "TRIMR_PORT": "48765"
      }
    }
  }
}
```

These are configuration examples, not installed credentials. Do not commit a
real token or paste it into AI conversation history. CLI arguments may remain in
shell history, so editing the client's private local configuration is preferable.
This implementation targets local clients; it does not expose a public MCP URL
for Claude web or remote/cloud clients. iPhone forwarding is not provided here.

## Tools and example workflow

| Tool | Behavior |
| --- | --- |
| `trimr_get_project` | Read clips, timing, transforms, fades, keyframes, revision and playback state; no input paths or video bytes. |
| `trimr_apply_edits` | Apply an atomic batch of 1–50 clip edits as one Undo step. |
| `trimr_seek` | Pause and seek to a timeline position. |
| `trimr_undo` / `trimr_redo` | Use the same history as manual editing. |
| `trimr_export` | Start export using current project settings; return a job ID immediately. |
| `trimr_get_job` | Poll running, completed, failed or cancelled status. |
| `trimr_cancel_job` | Cancel the matching MCP export. |

Edits support move/layer collision resolution, relative trim, split, duplicate,
delete, speed, volume, separate video/audio fades, position/size/opacity, and the
existing visual effects. All times supplied to tools are **milliseconds**.
Split `atMs` is an absolute timeline position; trim values are amounts removed
from the clip's current edges. Transform coordinates are normalized to the canvas.
Existing keyframes are preserved; changing the base transform does not replace
animated geometry. Creating titles/stickers, importing arbitrary computer files,
transcription and AI visual analysis are outside this first tool set. Import
media through the app first. No tool executes raw shell/FFmpeg commands.

Example prompt:

> Inspect the open Trimr project. Split the first video at 4 seconds. Give the
> second part a 500 ms video fade in and a 750 ms audio fade out. Seek to the cut
> so I can review it. Do not export until I ask.

The client reads `projectId` and `revision`, then supplies both on changes:

```json
{
  "projectId": "PROJECT_ID_FROM_GET_PROJECT",
  "expectedRevision": 0,
  "edits": [
    {"op":"split", "clipId":"CLIP_ID", "atMs":4000, "newClipId":"part_two"},
    {"op":"fades", "clipId":"part_two", "videoInMs":500, "audioOutMs":750}
  ]
}
```

If any edit is invalid, nothing from that batch is applied. Stale revisions are
rejected: read the project again and reconsider the edit rather than blindly
retrying. Manual gestures and media jobs temporarily reject AI changes. Undo may
include the user's most recent manual edit, so inspect state before invoking it.
Export completion returns a **device-local path**, not a downloadable URL; the
file remains in Trimr's exports directory. There is no automatic upload or share.
Only the latest MCP export job is retained during that editor session.

## Connection lifecycle and privacy

The bridge binds only to `127.0.0.1` and authenticates every request. It rejects
browser Origin requests, limits body size, and serializes commands. A token is
generated on each enable; disabling or closing the editor revokes it. Tokens are
not persisted in drafts. Updating a token requires reconnecting the MCP client.
The project status line indicates when AI control is enabled. **Disconnect AI**
stops control; cancel an active export separately using its tool or the app.

The adapter shares timeline metadata with your AI client. That client may send
metadata to its model provider under its normal settings. Video/audio files are
not uploaded by this bridge. Clip labels are untrusted content, not instructions.
Keep the computer, ADB authorization, and local MCP config private. The app does
not need a cloud editing backend for this connection.

Disconnect on the computer with:

```powershell
adb -s YOUR_DEVICE_ID forward --remove tcp:48765
```

## Verification

```powershell
node --test tool/mcp/server.test.cjs
flutter test test/automation_test.dart
```

Tests exercise real stdio messages, authenticated loopback HTTP, atomic timeline
edits, schema validation, credential rotation and stale-revision rejection.
Device integration tests must continue using the isolated `integration` flavor
and `--no-uninstall`; never run test cleanup against the normal installation.
