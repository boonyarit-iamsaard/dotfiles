# Usage-focused status line for Antigravity CLI (agy).
#
#   main │ Gemini Neon (Medium) │ 🔥 ██████░░░░ 34% │ 28.8k/1.0M │ $4.10
#   ├ 5h ████░░░┃░░  38%  ↺ 1h02m · 3h57m of 5h
#   └ 7d ████████┃░  81%  ↺ 17h00m · day 7 of 7
#
# ┃ marks how much of the window has elapsed: fill past it means usage is
# outpacing the clock. The elapsed text turns amber once it is 5 points ahead.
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
$amber = "$esc[38;5;214m"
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

function Get-FilledCount([double] $Used, [int] $Width) {
    [Math]::Clamp((ConvertTo-Rounded ($Width * $Used / 100)), 0, $Width)
}

# Filled bar whose colour ramps green → red across the filled span.
# $Marker is the cell that carries the elapsed-time tick; -1 draws none.
function Format-GradientBar([double] $Used, [int] $Width, [int] $Marker = -1) {
    $palette = 77, 113, 149, 185, 221, 220, 214, 208, 202, 196
    $filled = Get-FilledCount $Used $Width
    $bar = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Width; $i++) {
        $color = 236
        if ($i -lt $filled) {
            $index = if ($Width -gt 1) { [int] [Math]::Floor($i * 9 / ($Width - 1)) } else { 9 }
            $color = $palette[$index]
        }
        $cell = if ($i -eq $Marker) { "$esc[48;5;${color};38;5;231m┃$esc[49m" } else { "$esc[38;5;${color}m█" }
        [void] $bar.Append($cell)
    }
    $bar.ToString() + $reset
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
function Format-UsageRow([string] $Glyph, [string] $Label, [double] $Used, [Nullable[double]] $RemainingSeconds, [int] $WindowSeconds) {
    $marker = -1
    $elapsedText = ''
    if ($null -ne $RemainingSeconds -and $RemainingSeconds -gt 0) {
        # A reset further away than the window counts as just started.
        $elapsed = [Math]::Max(0.0, $WindowSeconds - $RemainingSeconds)
        $marker = [int] [Math]::Floor($barWidth * $elapsed / $WindowSeconds)
        # The 5-point margin keeps the first minutes of a window from tripping it.
        $paceColor = if ($Used - 100 * $elapsed / $WindowSeconds -gt 5) { $amber } else { $dim }
        $elapsedText = if ($WindowSeconds -ge 86400) {
            " · ${paceColor}day $([Math]::Floor($elapsed / 86400) + 1) of $($WindowSeconds / 86400)"
        }
        else { " · $paceColor$(Format-Duration ([long] [Math]::Floor($elapsed))) of $($WindowSeconds / 3600)h" }
    }

    $rounded = ConvertTo-Rounded $Used
    $row = "$dim$Glyph$reset $muted$Label$reset $(Format-GradientBar $rounded $barWidth $marker) " +
        "$(Get-SeverityColor $Used)$('{0,3}' -f $rounded)%$reset"
    if ($null -ne $RemainingSeconds) { $row += "  $dim↺ $(Format-Duration ([long] [Math]::Floor($RemainingSeconds)))$elapsedText$reset" }
    $row
}

function Format-RateLimitRow([string] $Glyph, [string] $Label, [string] $Window, [int] $WindowSeconds) {
    $used = Get-Number "rate_limits.$Window.used_percentage"
    if ($null -eq $used) { return $null }

    $resetsAt = Get-Number "rate_limits.$Window.resets_at"
    [Nullable[double]] $remainingSeconds = if ($null -ne $resetsAt) {
        $resetsAt - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    }
    else { $null }
    Format-UsageRow $Glyph $Label $used $remainingSeconds $WindowSeconds
}

function Format-QuotaBucketRow([string] $Glyph, [string] $Label, [string] $Bucket, [int] $WindowSeconds) {
    $remainingFraction = Get-Number "quota.$Bucket.remaining_fraction"
    if ($null -eq $remainingFraction) { return $null }

    $used = (1.0 - $remainingFraction) * 100.0
    $resetInSeconds = Get-Number "quota.$Bucket.reset_in_seconds"
    [Nullable[double]] $remainingSeconds = $null
    if ($null -ne $resetInSeconds) {
        $remainingSeconds = $resetInSeconds
    }
    else {
        $resetTime = Get-Field "quota.$Bucket.reset_time"
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if ($resetTime -is [datetime]) {
            $remainingSeconds = ([DateTimeOffset]::new($resetTime.ToUniversalTime(), [TimeSpan]::Zero)).ToUnixTimeSeconds() - $now
        }
        elseif ($resetTime -is [DateTimeOffset]) {
            $remainingSeconds = $resetTime.ToUnixTimeSeconds() - $now
        }
        elseif ($resetTime -is [string]) {
            $dto = [DateTimeOffset]::MinValue
            if ([DateTimeOffset]::TryParse($resetTime, $invariant, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $dto)) {
                $remainingSeconds = $dto.ToUnixTimeSeconds() - $now
            }
        }
    }
    Format-UsageRow $Glyph $Label $used $remainingSeconds $WindowSeconds
}

$rateLimitRows = @(
    @(
        (Format-RateLimitRow '├' '5h' 'five_hour' 18000)
        (Format-RateLimitRow '└' '7d' 'seven_day' 604800)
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

    foreach ($row in (Format-QuotaBucketRow '├' '5h' "$prefix-5h" 18000), (Format-QuotaBucketRow '└' '7d' "$prefix-weekly" 604800)) {
        if ($row) { $lines.Add($row) }
    }
}

[Console]::Out.Write($lines -join "`n")
