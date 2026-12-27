# Usage-focused status line for Antigravity CLI (agy).
#
#   main │ Gemini Neon (Medium) │ 🔥 ██████░░░░ 34% │ 28.8k/1.0M │ $4.10
#   ├ 5h ████░░░░░░  38%  ↺ 1h02m
#   └ 7d ████████░░  81%  ↺ 17h00m
#
# Matches the Claude Code status line visual style. Absent or malformed fields
# fall back to defaults instead of failing.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# An unexpected error would blank the status line; show the reason instead.
trap {
    [Console]::Out.Write("statusline.ps1: $_")
    exit 0
}

$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$invariant = [System.Globalization.CultureInfo]::InvariantCulture

$inputJson = [Console]::In.ReadToEnd()

try {
    $payload = $inputJson | ConvertFrom-Json
}
catch {
    $payload = $null
}

# Walk a dotted property path, returning $Default when any segment is absent.
# Like jq's `//`, null and false both count as absent.
function Get-Field {
    param(
        [string] $Path,
        $Default = $null
    )

    $node = $payload
    foreach ($name in $Path.Split('.')) {
        if ($null -eq $node -or -not $node.PSObject.Properties[$name]) {
            return $Default
        }
        $node = $node.$name
    }

    if ($null -eq $node -or $node -is [bool] -and -not $node) { $Default } else { $node }
}

# Read a numeric field; absent or non-numeric values yield $Default.
function Get-Number {
    param(
        [string] $Path,
        $Default = $null
    )

    $value = Get-Field $Path
    if ($value -is [ValueType] -and $value -isnot [bool] -and $value -isnot [datetime]) {
        return [double] $value
    }

    $number = 0.0
    if ($value -is [string] -and [double]::TryParse($value, 'Float', $invariant, [ref] $number)) {
        return $number
    }
    $Default
}

$esc = [char] 27
$reset = "$esc[0m"
$muted = "$esc[38;5;244m" # secondary text
$dim = "$esc[38;5;240m"   # tertiary text — tree glyphs, separators
$cyan = "$esc[38;5;51m"
$sep = "$dim│$reset"
$barWidth = 10

# Round a percentage half away from zero.
function ConvertTo-Rounded([double] $Value) {
    [int] [Math]::Round($Value, [MidpointRounding]::AwayFromZero)
}

# Pick a color from a used-percentage: green < 50, yellow < 80, red otherwise.
function Get-SeverityColor([double] $Used) {
    if ($Used -ge 80) { "$esc[01;38;5;196m" }
    elseif ($Used -ge 50) { "$esc[01;38;5;220m" }
    else { "$esc[01;38;5;77m" }
}

# Fixed-point text that rounds exact midpoints to even, as printf does.
function Format-Fixed([double] $Value, [int] $Digits) {
    [Math]::Round($Value, $Digits, [MidpointRounding]::ToEven).ToString("F$Digits", $invariant)
}

# Human-readable token count (e.g. 16.7k, 1.2M).
function Format-TokenCount([double] $Count) {
    if ($Count -ge 1000000) { (Format-Fixed ($Count / 1000000) 1) + 'M' }
    elseif ($Count -ge 1000) { (Format-Fixed ($Count / 1000) 1) + 'k' }
    else { ([long] [Math]::Truncate($Count)).ToString($invariant) }
}

# Format remaining seconds as a compact countdown (e.g. 3d4h, 1h02m, 5m, now).
function Format-Duration([long] $Seconds) {
    if ($Seconds -lt 0) { return 'now' }

    $span = [TimeSpan]::FromSeconds($Seconds)
    if ($span.Days -gt 0) { '{0}d{1}h' -f $span.Days, $span.Hours }
    elseif ($span.Hours -gt 0) { '{0}h{1:00}m' -f $span.Hours, $span.Minutes }
    else { '{0}m' -f $span.Minutes }
}

# Time-until from a unix epoch.
function Format-Countdown([long] $Epoch) {
    Format-Duration ($Epoch - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
}

function Get-FilledCount([double] $Used, [int] $Width) {
    [Math]::Clamp((ConvertTo-Rounded ($Width * $Used / 100)), 0, $Width)
}

# Filled bar whose colour ramps green → red across the filled span.
function Format-GradientBar([double] $Used, [int] $Width) {
    $palette = 77, 113, 149, 185, 221, 220, 214, 208, 202, 196
    $filled = Get-FilledCount $Used $Width
    $bar = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Width; $i++) {
        if ($i -lt $filled) {
            $index = if ($Width -gt 1) { [int] [Math]::Floor($i * 9 / ($Width - 1)) } else { 9 }
            [void] $bar.Append("$esc[38;5;$($palette[$index])m█")
        }
        else {
            [void] $bar.Append("$esc[38;5;236m█")
        }
    }
    $bar.ToString() + $reset
}

# Flat bar in a single severity colour.
function Format-SolidBar([double] $Used, [int] $Width) {
    $filled = Get-FilledCount $Used $Width
    (Get-SeverityColor $Used) + ('█' * $filled) + "$esc[38;5;236m" + ('█' * ($Width - $filled)) + $reset
}

$model = [string] (Get-Field 'model.display_name' (Get-Field 'model.id' '?'))
$modelId = [string] (Get-Field 'model.id' '')
$effort = [string] (Get-Field 'model.effort' (Get-Field 'effort.level' ''))
$contextUsed = Get-Number 'context_window.used_percentage' 0
$tokens = (Get-Number 'context_window.total_input_tokens' 0) + (Get-Number 'context_window.total_output_tokens' 0)
$contextSize = Get-Number 'context_window.context_window_size' 0
$cost = Get-Number 'cost.total_cost_usd'

# --- Line 1: branch/dir, model, context, tokens, cost ---
$projectDir = [string] (Get-Field 'workspace.current_dir' (Get-Field 'workspace.project_dir' (Get-Field 'cwd' '.')))
if ([string]::IsNullOrWhiteSpace($projectDir)) { $projectDir = '.' }
$branch = try { git -C $projectDir rev-parse --abbrev-ref HEAD 2>$null } catch { $null }
if ([string]::IsNullOrWhiteSpace($branch)) {
    $leaf = Split-Path -Leaf $projectDir
    $branch = if ([string]::IsNullOrWhiteSpace($leaf)) { '.' } else { $leaf }
}

$contextRounded = ConvertTo-Rounded $contextUsed
$line = "$cyan$branch$reset $sep $model"
if ($effort -and $model -notmatch [regex]::Escape("($effort)")) {
    $line += " $muted$effort$reset"
}
$line += " $sep 🔥 $(Format-GradientBar $contextRounded $barWidth) $(Get-SeverityColor $contextRounded)$contextRounded%$reset"
if ($contextSize -gt 0) {
    $line += " $sep $muted$(Format-TokenCount $tokens)/$(Format-TokenCount $contextSize)$reset"
}
elseif ($tokens -gt 0) {
    $line += " $sep $muted$(Format-TokenCount $tokens)$reset"
}
if ($null -ne $cost) {
    $line += " $sep `$$(Format-Fixed $cost 2)"
}

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add($line)

# --- Quota / rate-limit rows ---
function Format-UsageRow([string] $Glyph, [string] $Label, [double] $Used, [string] $ResetText) {
    $rounded = ConvertTo-Rounded $Used
    $row = "$dim$Glyph$reset $muted$Label$reset $(Format-SolidBar $rounded $barWidth) " +
        "$(Get-SeverityColor $used)$('{0,3}' -f $rounded)%$reset"
    if ($ResetText) { $row += "  $dim↺ $ResetText$reset" }
    $row
}

function Format-RateLimitRow([string] $Glyph, [string] $Label, [string] $Window) {
    $used = Get-Number "rate_limits.$Window.used_percentage"
    if ($null -eq $used) { return $null }

    $resetsAt = Get-Number "rate_limits.$Window.resets_at"
    $resetText = if ($null -ne $resetsAt) { Format-Countdown ([long] [Math]::Floor($resetsAt)) } else { $null }
    Format-UsageRow $Glyph $Label $used $resetText
}

function Format-QuotaBucketRow([string] $Glyph, [string] $Label, [string] $Bucket) {
    $remaining = Get-Number "quota.$Bucket.remaining_fraction"
    if ($null -eq $remaining) { return $null }

    $used = (1.0 - $remaining) * 100.0
    $resetInSeconds = Get-Number "quota.$Bucket.reset_in_seconds"
    $resetText = $null
    if ($null -ne $resetInSeconds) {
        $resetText = Format-Duration ([long] [Math]::Floor($resetInSeconds))
    }
    else {
        $resetTime = Get-Field "quota.$Bucket.reset_time"
        if ($resetTime -is [datetime]) {
            $resetText = Format-Countdown ([DateTimeOffset]::new($resetTime.ToUniversalTime(), [TimeSpan]::Zero)).ToUnixTimeSeconds()
        }
        elseif ($resetTime -is [DateTimeOffset]) {
            $resetText = Format-Countdown $resetTime.ToUnixTimeSeconds()
        }
        elseif ($resetTime -is [string]) {
            $dto = [DateTimeOffset]::MinValue
            if ([DateTimeOffset]::TryParse($resetTime, $invariant, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $dto)) {
                $resetText = Format-Countdown $dto.ToUnixTimeSeconds()
            }
        }
    }
    Format-UsageRow $Glyph $Label $used $resetText
}

$rateLimitRows = @(
    @(
        (Format-RateLimitRow '├' '5h' 'five_hour')
        (Format-RateLimitRow '└' '7d' 'seven_day')
    ) | Where-Object { $_ }
)

if ($rateLimitRows.Count -gt 0) {
    foreach ($row in $rateLimitRows) { $lines.Add($row) }
}
elseif ($null -ne (Get-Field 'quota')) {
    $primaryPrefix = if ($model -match 'claude' -or $modelId -match 'claude') { '3p' } else { 'gemini' }
    $fallbackPrefix = if ($primaryPrefix -eq '3p') { 'gemini' } else { '3p' }

    $prefix = $primaryPrefix
    if ($null -eq (Get-Number "quota.$primaryPrefix-5h.remaining_fraction") -and
        $null -eq (Get-Number "quota.$primaryPrefix-weekly.remaining_fraction")) {
        $prefix = $fallbackPrefix
    }

    foreach ($row in (Format-QuotaBucketRow '├' '5h' "$prefix-5h"), (Format-QuotaBucketRow '└' '7d' "$prefix-weekly")) {
        if ($row) { $lines.Add($row) }
    }
}

[Console]::Out.Write($lines -join "`n")
