# Fetch data-only MIT shaders at an immutable upstream revision; never execute them.
$ErrorActionPreference = 'Stop'
$revision = 'e1e4bde9b4dad3cb7bdd7ed28e4b97f469d90448'
$root = Split-Path -Parent $PSScriptRoot
$destination = Join-Path $root 'assets/gl_transitions'
New-Item -ItemType Directory -Force -Path $destination | Out-Null
$names = @('crosswarp', 'Dreamy', 'Swirl', 'GlitchMemories', 'directionalwipe', 'circleopen', 'windowslice', 'pixelize')
$header = @'
#version 460 core
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float progress;
uniform float effectStrength;
uniform sampler2D uFrom;
uniform sampler2D uTo;
out vec4 fragColor;
#define ratio (uSize.x / uSize.y)
vec4 getFromColor(vec2 uv) { return texture(uFrom, vec2(uv.x, 1.0 - uv.y)); }
vec4 getToColor(vec2 uv) { return texture(uTo, vec2(uv.x, 1.0 - uv.y)); }
'@
$footer = @'
void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sampleUv = vec2(uv.x, 1.0 - uv.y);
  fragColor = mix(mix(getFromColor(sampleUv), getToColor(sampleUv), progress),
      transition(sampleUv), effectStrength);
}
'@
$manifest = @()
$notice = @("GL Transitions — pinned revision $revision", 'https://github.com/gl-transitions/gl-transitions', '', 'MIT-licensed sources adapted for Flutter; upstream parameter defaults are fixed.', '')
foreach ($name in $names) {
    $url = "https://raw.githubusercontent.com/gl-transitions/gl-transitions/$revision/transitions/$name.glsl"
    $source = (Invoke-WebRequest -Uri $url).Content
    if ($source -is [byte[]]) { $source = [Text.Encoding]::UTF8.GetString($source) }
    if ($source -notmatch '// License: MIT') { throw "Review license for $name" }
    # Freeze upstream parameter defaults. Flutter supports only float/sampler uniforms.
    $adapted = [regex]::Replace($source, '(?m)^uniform\s+(\w+)\s+(\w+)\s*;\s*//\s*=\s*([^\r\n]+)', {
        param($match)
        $value = $match.Groups[3].Value.Trim().TrimEnd(';')
        return "const $($match.Groups[1].Value) $($match.Groups[2].Value) = $value;"
    })
    if ($adapted -match '(?m)^uniform\s') { throw "Unsupported parameter syntax in $name" }
    [IO.File]::WriteAllText((Join-Path $destination "$name.glsl"), $source)
    [IO.File]::WriteAllText((Join-Path $destination "$name.frag"), "$header`n// Upstream $revision; parameters fixed at upstream defaults.`n$adapted`n$footer`n")
    $manifest += @{name=$name; source=$url; revision=$revision}
    $notice += $name
    $notice += ($source -split "`n" | Where-Object { $_ -match '^// (Author|License):' })
    $notice += $url
    $notice += ''
}
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/gl-transitions/gl-transitions/$revision/LICENSE" -OutFile (Join-Path $destination 'LICENSE')
$manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $destination 'provenance.json') -Encoding utf8
$notice | Set-Content -LiteralPath (Join-Path $destination 'NOTICE.txt') -Encoding utf8
Write-Output "Vendored $($names.Count) GL Transitions at $revision"
