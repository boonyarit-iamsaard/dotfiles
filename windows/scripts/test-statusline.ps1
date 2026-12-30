[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$statusLinePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'config\claude\statusline.ps1'
$agyStatusLinePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'config\agy\statusline.ps1'

function Assert-True {
    param(
        [Parameter(Mandatory)] [bool] $Condition,
        [Parameter(Mandatory)] [string] $Message
    )

    if (-not $Condition) {
        throw "Assertion failed: $Message"
    }
}

# Run the status line in a child pwsh under the given culture and return its
# output with ANSI colours stripped unless -KeepColors is given.
function Invoke-StatusLine {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Payload,
        [string] $Culture = 'en-US',
        [switch] $KeepColors,
        [string] $ScriptPath = $statusLinePath
    )

    $command = "[Globalization.CultureInfo]::CurrentCulture = '$Culture'; & '$ScriptPath'"
    $output = $Payload | pwsh -NoProfile -NonInteractive -Command $command
    Assert-True ($LASTEXITCODE -eq 0) "the status line exited with $LASTEXITCODE"
    $text = @($output) -join "`n"
    if ($KeepColors) { $text } else { $text -replace "$([char] 27)\[[0-9;]*m", '' }
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("dotfiles-statusline-test-" + [Guid]::NewGuid().ToString('N'))
$userProfile = Join-Path $testRoot 'home'
$projectDir = Join-Path $testRoot 'project'
$originalEnvironment = @{}

try {
    foreach ($name in 'USERPROFILE', 'CLAUDE_PROJECT_DIR') {
        $originalEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }

    New-Item -ItemType Directory -Force -Path (Join-Path $userProfile '.claude'), $projectDir | Out-Null
    $env:USERPROFILE = $userProfile
    # Outside a git repository the first segment falls back to the output style.
    $env:CLAUDE_PROJECT_DIR = $projectDir

    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $payload = @{
        model = @{ display_name = 'Opus 5.5' }
        effort = @{ level = 'medium' }
        context_window = @{
            used_percentage = 34.4
            total_input_tokens = 27000
            total_output_tokens = 1800
            context_window_size = 1000000
        }
        cost = @{ total_cost_usd = 4.1 }
        rate_limits = @{
            five_hour = @{ used_percentage = 38.2; resets_at = $now + 3730 }
            seven_day = @{ used_percentage = 81; resets_at = $now + 61230 }
        }
        fast_mode = $true
        thinking = @{ enabled = $true }
        output_style = @{ name = 'explanatory' }
    } | ConvertTo-Json -Depth 5

    $lines = @((Invoke-StatusLine -Payload $payload) -split "`n")
    Assert-True ($lines.Count -eq 4) "a full payload rendered $($lines.Count) lines instead of 4"
    Assert-True ($lines[0] -eq 'explanatory │ Opus 5.5 medium │ 🔥 ██████████ 34% │ 28.8k/1.0M │ $4.10') "unexpected first line: $($lines[0])"
    Assert-True ($lines[1] -eq '├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h') "unexpected 5-hour row: $($lines[1])"
    Assert-True ($lines[2] -eq '└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7') "unexpected 7-day row: $($lines[2])"
    Assert-True ($lines[3] -eq '⚡fast 🎨explanatory') "unexpected flags row: $($lines[3])"

    # Empty bar cells share the filled glyph, so check fill against the raw colours.
    $esc = [char] 27
    $colored = @((Invoke-StatusLine -Payload $payload -KeepColors) -split "`n")
    $emptyContextCells = ([regex]::Matches($colored[0], [regex]::Escape("$esc[38;5;236m█"))).Count
    Assert-True ($emptyContextCells -eq 7) "34% context left $emptyContextCells of 10 cells empty instead of 7"
    $fiveHourBar = "$esc[38;5;77m█$esc[38;5;113m█$esc[38;5;149m█$esc[38;5;185m█" + ("$esc[38;5;236m█" * 6)
    $sevenDayBar = "$esc[38;5;77m█$esc[38;5;113m█$esc[38;5;149m█$esc[38;5;185m█$esc[38;5;221m█$esc[38;5;220m█$esc[38;5;214m█$esc[38;5;208m█" + ("$esc[38;5;236m█" * 2)
    # Both Claude and agy rate/quota rows carry the elapsed-time marker.
    $empty = "$esc[38;5;236m█"
    $emptyMarker = "$esc[48;5;236;38;5;231m┃$esc[49m"
    $fiveHourMarked = $fiveHourBar.Replace($empty * 6, ($empty * 3) + $emptyMarker + ($empty * 2))
    $sevenDayMarked = $sevenDayBar.Replace($empty * 2, $emptyMarker + $empty)
    Assert-True ($colored[1].Contains($fiveHourMarked)) '38% five-hour usage did not render a 4-cell gradient bar with a marker at 79% elapsed'
    Assert-True ($colored[2].Contains($sevenDayMarked)) '81% seven-day usage did not render an 8-cell gradient bar with a marker at 89% elapsed'

    $usagePath = Join-Path $userProfile '.claude\usage-input.json'
    Assert-True ((Get-Content -Raw -LiteralPath $usagePath).Trim() -eq $payload) 'the payload was not published for the usage monitor'
    Assert-True (-not (Test-Path -LiteralPath "$usagePath.tmp")) 'the temporary usage file was left behind'

    # Usage ahead of the clock keeps its fill colour behind the marker; a reset
    # further away than the window clamps to the first cell.
    $ahead = @{
        rate_limits = @{
            five_hour = @{ used_percentage = 80; resets_at = $now + 13000 }
            seven_day = @{ used_percentage = 0; resets_at = $now + 9999999 }
        }
    } | ConvertTo-Json -Depth 5
    $aheadLines = @((Invoke-StatusLine -Payload $ahead -KeepColors) -split "`n")
    Assert-True ($aheadLines[1].Contains("$esc[38;5;113m█$esc[48;5;149;38;5;231m┃$esc[49m$esc[38;5;185m█")) "the marker lost the fill colour: $($aheadLines[1])"
    Assert-True ($aheadLines[2].Contains($emptyMarker + ($empty * 9))) "a distant reset did not clamp the marker: $($aheadLines[2])"
    Assert-True ($aheadLines[2].Contains('day 1 of 7')) "a distant reset did not clamp the elapsed day: $($aheadLines[2])"

    # Halfway through both windows, only usage beyond the 5-point margin is amber.
    $pace = @{
        rate_limits = @{
            five_hour = @{ used_percentage = 54; resets_at = $now + 9000 }
            seven_day = @{ used_percentage = 56; resets_at = $now + 302400 }
        }
    } | ConvertTo-Json -Depth 5
    $paceLines = @((Invoke-StatusLine -Payload $pace -KeepColors) -split "`n")
    Assert-True ($paceLines[1].Contains(" · $esc[38;5;240m2h30m of 5h")) "usage within the pace margin was not dim: $($paceLines[1])"
    Assert-True ($paceLines[2].Contains(" · $esc[38;5;214mday 4 of 7")) "usage over pace was not amber: $($paceLines[2])"

    $localized = @((Invoke-StatusLine -Payload $payload -Culture 'de-DE') -split "`n")
    Assert-True ($localized[0] -match '28\.8k/1\.0M │ \$4\.10$') "a comma-decimal culture changed number formatting: $($localized[0])"

    $apiPayload = @{
        model = @{ display_name = 'Sonnet 5' }
        rate_limits = @{ five_hour = @{ used_percentage = 100 } }
        thinking = @{ enabled = $true }
    } | ConvertTo-Json -Depth 5
    $apiLines = @((Invoke-StatusLine -Payload $apiPayload) -split "`n")
    Assert-True ($apiLines.Count -eq 2) "a single rate limit rendered $($apiLines.Count) lines instead of 2"
    Assert-True ($apiLines[1] -eq '├ 5h ██████████ 100%') "a rate limit without a reset time rendered: $($apiLines[1])"

    $expired = @{
        model = @{ display_name = 'Opus 5.5' }
        rate_limits = @{ seven_day = @{ used_percentage = 5; resets_at = $now - 60 } }
    } | ConvertTo-Json -Depth 5
    Assert-True ((Invoke-StatusLine -Payload $expired) -match '└ 7d ██████████   5%  ↺ now(\n|$)') 'an elapsed reset did not render as now'

    # printf rounds exact midpoints to even; 1250 tokens and $0.125 are exact in binary.
    $midpoint = @{
        context_window = @{ total_input_tokens = 1250; context_window_size = 200000 }
        cost = @{ total_cost_usd = 0.125 }
        thinking = @{ enabled = $true }
    } | ConvertTo-Json -Depth 5
    Assert-True ((Invoke-StatusLine -Payload $midpoint) -match '1\.2k/200\.0k │ \$0\.12$') 'midpoints did not round to even like printf'

    # Malformed values must degrade to defaults, never abort the render.
    $malformed = @{
        model = @{ display_name = 'Opus 5.5' }
        effort = @{ level = $false }
        context_window = @{ used_percentage = -5; total_input_tokens = 'lots' }
        cost = @{ total_cost_usd = 'abc' }
        rate_limits = @{
            five_hour = @{ used_percentage = 'high'; resets_at = '2026-09-23T12:00:00Z' }
            seven_day = @{ used_percentage = $false }
        }
        fast_mode = 'false'
        thinking = @{ enabled = 1 }
    } | ConvertTo-Json -Depth 5
    $malformedLines = @((Invoke-StatusLine -Payload $malformed) -split "`n")
    Assert-True ($malformedLines[0] -eq 'default │ Opus 5.5 │ 🔥 ██████████ -5% │ 0/200.0k │ $0.00') "malformed values rendered: $($malformedLines[0])"
    Assert-True ($malformedLines.Count -eq 2) "non-numeric or false rate limits were not hidden: $($malformedLines -join ' / ')"
    Assert-True ($malformedLines[1] -eq '💤thinking off') "only a literal true should toggle flags: $($malformedLines[1])"

    $fallback = (Invoke-StatusLine -Payload 'not json') -split "`n"
    Assert-True ($fallback[0] -eq 'default │ ? │ 🔥 ██████████ 0% │ 0/200.0k │ $0.00') "invalid JSON did not render the fallback line: $($fallback[0])"
    Assert-True ($fallback[1] -eq '💤thinking off') "invalid JSON did not report thinking as off: $($fallback[1])"

    # --- Antigravity CLI (agy) status line ---
    Remove-Item -LiteralPath $usagePath -Force -ErrorAction SilentlyContinue
    $agyNow = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

    $agyFullPayload = @{
        workspace = @{ current_dir = $projectDir }
        model = @{ display_name = 'Gemini Neon (Medium)'; effort = 'medium' }
        context_window = @{
            used_percentage = 34.4
            total_input_tokens = 27000
            total_output_tokens = 1800
            context_window_size = 1000000
        }
        cost = @{ total_cost_usd = 4.1 }
        rate_limits = @{
            five_hour = @{ used_percentage = 38.2; resets_at = $agyNow + 3750 }
            seven_day = @{ used_percentage = 81; resets_at = $agyNow + 61250 }
        }
    } | ConvertTo-Json -Depth 5

    $agyFullLines = @((Invoke-StatusLine -Payload $agyFullPayload -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyFullLines.Count -eq 3) "agy full payload rendered $($agyFullLines.Count) lines instead of 3"
    Assert-True ($agyFullLines[0] -eq 'project │ Gemini Neon (Medium) │ 🔥 ██████████ 34% │ 28.8k/1.0M │ $4.10') "unexpected agy first line: $($agyFullLines[0])"
    Assert-True ($agyFullLines[1] -eq '├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h') "unexpected agy 5h row: $($agyFullLines[1])"
    Assert-True ($agyFullLines[2] -eq '└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7') "unexpected agy 7d row: $($agyFullLines[2])"
    $agyColored = @((Invoke-StatusLine -Payload $agyFullPayload -KeepColors -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyColored[1].Contains($fiveHourMarked)) 'agy 38% five-hour usage did not render a 4-cell gradient bar with a marker'
    Assert-True ($agyColored[2].Contains($sevenDayMarked)) 'agy 81% seven-day usage did not render an 8-cell gradient bar with a marker'
    Assert-True (-not (Test-Path -LiteralPath $usagePath)) 'agy status line should not write ~/.claude/usage-input.json'

    $agyEffortPayload = @{
        workspace = @{ project_dir = $projectDir }
        model = @{ display_name = 'Gemini Neon'; effort = 'high' }
        context_window = @{
            used_percentage = 12
            total_input_tokens = 12000
            total_output_tokens = 0
            context_window_size = 1000000
        }
    } | ConvertTo-Json -Depth 5
    $agyEffortLines = @((Invoke-StatusLine -Payload $agyEffortPayload -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyEffortLines.Count -eq 1) "agy payload without quota rendered $($agyEffortLines.Count) lines instead of 1"
    Assert-True ($agyEffortLines[0] -eq 'project │ Gemini Neon high │ 🔥 ██████████ 12% │ 12.0k/1.0M') "unexpected agy effort line: $($agyEffortLines[0])"

    $agyQuotaGemini = @{
        workspace = @{ current_dir = $projectDir }
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon (Medium)' }
        context_window = @{
            used_percentage = 20
            total_input_tokens = 5000
            total_output_tokens = 500
            context_window_size = 1000000
        }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.62; reset_in_seconds = 3750 }
            'gemini-weekly' = @{ remaining_fraction = 0.19; reset_time = ([DateTimeOffset]::UtcNow.AddSeconds(61250).ToString('o')) }
            '3p-5h' = @{ remaining_fraction = 0.90; reset_in_seconds = 1800 }
        }
    } | ConvertTo-Json -Depth 5
    $agyQuotaGeminiLines = @((Invoke-StatusLine -Payload $agyQuotaGemini -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyQuotaGeminiLines.Count -eq 3) "agy gemini quota rendered $($agyQuotaGeminiLines.Count) lines instead of 3"
    Assert-True ($agyQuotaGeminiLines[1] -eq '├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h') "unexpected agy gemini-5h row: $($agyQuotaGeminiLines[1])"
    Assert-True ($agyQuotaGeminiLines[2] -eq '└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7') "unexpected agy gemini-weekly row: $($agyQuotaGeminiLines[2])"

    $agyQuotaClaude = @{
        workspace = @{ current_dir = $projectDir }
        model = @{ id = 'claude-opus-4-6'; display_name = 'Claude Opus 4.6' }
        context_window = @{
            used_percentage = 10
            total_input_tokens = 1000
            total_output_tokens = 0
            context_window_size = 200000
        }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.90; reset_in_seconds = 1800 }
            '3p-5h' = @{ remaining_fraction = 0.45; reset_in_seconds = 600 }
            '3p-weekly' = @{ remaining_fraction = 0.25; reset_in_seconds = 86400 }
        }
    } | ConvertTo-Json -Depth 5
    $agyQuotaClaudeLines = @((Invoke-StatusLine -Payload $agyQuotaClaude -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyQuotaClaudeLines.Count -eq 3) "agy 3p quota rendered $($agyQuotaClaudeLines.Count) lines instead of 3"
    Assert-True ($agyQuotaClaudeLines[1] -eq '├ 5h █████████┃  55%  ↺ 10m · 4h50m of 5h') "unexpected agy 3p-5h row: $($agyQuotaClaudeLines[1])"
    Assert-True ($agyQuotaClaudeLines[2] -eq '└ 7d ████████┃█  75%  ↺ 1d0h · day 7 of 7') "unexpected agy 3p-weekly row: $($agyQuotaClaudeLines[2])"

    $agyAhead = @{
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon' }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.20; reset_in_seconds = 13000 }
            'gemini-weekly' = @{ remaining_fraction = 1.0; reset_in_seconds = 9999999 }
        }
    } | ConvertTo-Json -Depth 5
    $agyAheadLines = @((Invoke-StatusLine -Payload $agyAhead -KeepColors -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyAheadLines[1].Contains("$esc[38;5;113m█$esc[48;5;149;38;5;231m┃$esc[49m$esc[38;5;185m█")) "agy marker lost the fill colour: $($agyAheadLines[1])"
    Assert-True ($agyAheadLines[2].Contains($emptyMarker + ($empty * 9))) "agy distant reset did not clamp the marker: $($agyAheadLines[2])"
    Assert-True ($agyAheadLines[2].Contains('day 1 of 7')) "agy distant reset did not clamp the elapsed day: $($agyAheadLines[2])"

    $agyPace = @{
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon' }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.46; reset_in_seconds = 9000 }
            'gemini-weekly' = @{ remaining_fraction = 0.44; reset_in_seconds = 302400 }
        }
    } | ConvertTo-Json -Depth 5
    $agyPaceLines = @((Invoke-StatusLine -Payload $agyPace -KeepColors -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyPaceLines[1].Contains(" · $esc[38;5;240m2h30m of 5h")) "agy usage within pace margin was not dim: $($agyPaceLines[1])"
    Assert-True ($agyPaceLines[2].Contains(" · $esc[38;5;214mday 4 of 7")) "agy usage over pace was not amber: $($agyPaceLines[2])"

    $agyExpired = @{
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon' }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.95; reset_in_seconds = -60 }
        }
    } | ConvertTo-Json -Depth 5
    Assert-True ((Invoke-StatusLine -Payload $agyExpired -ScriptPath $agyStatusLinePath) -match '├ 5h ██████████   5%  ↺ now(\n|$)') 'agy elapsed reset did not render as now'

    $agyMissingReset = @{
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon' }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.0 }
        }
    } | ConvertTo-Json -Depth 5
    Assert-True ((Invoke-StatusLine -Payload $agyMissingReset -ScriptPath $agyStatusLinePath) -match '├ 5h ██████████ 100%(\n|$)') 'agy missing reset should omit reset countdown and elapsed text'

    $agyZeroRemaining = @{
        model = @{ id = 'gemini-neon'; display_name = 'Gemini Neon' }
        quota = @{
            'gemini-5h' = @{ remaining_fraction = 0.95; reset_in_seconds = 0 }
        }
    } | ConvertTo-Json -Depth 5
    Assert-True ((Invoke-StatusLine -Payload $agyZeroRemaining -ScriptPath $agyStatusLinePath) -match '├ 5h ██████████   5%  ↺ 0m(\n|$)') 'agy zero remaining reset should omit marker and elapsed text'

    $agyMinimal = @{
        workspace = @{ current_dir = $projectDir }
        model = @{ display_name = 'Gemini Helium' }
        context_window = @{ used_percentage = 0; total_input_tokens = 0; total_output_tokens = 0; context_window_size = 0 }
    } | ConvertTo-Json -Depth 5
    $agyMinimalLines = @((Invoke-StatusLine -Payload $agyMinimal -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyMinimalLines.Count -eq 1) "agy minimal payload rendered $($agyMinimalLines.Count) lines instead of 1"
    Assert-True ($agyMinimalLines[0] -eq 'project │ Gemini Helium │ 🔥 ██████████ 0%') "unexpected agy minimal line: $($agyMinimalLines[0])"

    $agyLocalized = @((Invoke-StatusLine -Payload $agyFullPayload -Culture 'de-DE' -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyLocalized[0] -match '28\.8k/1\.0M │ \$4\.10$') "agy de-DE culture changed number formatting: $($agyLocalized[0])"

    $agyMalformed = @{
        workspace = @{ current_dir = $projectDir }
        model = @{ display_name = 'Gemini Neon'; effort = $false }
        context_window = @{ used_percentage = -5; total_input_tokens = 'lots' }
        cost = @{ total_cost_usd = 'abc' }
        quota = @{ 'gemini-5h' = @{ remaining_fraction = 'high' } }
    } | ConvertTo-Json -Depth 5
    $agyMalformedLines = @((Invoke-StatusLine -Payload $agyMalformed -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyMalformedLines.Count -eq 1) "agy malformed payload rendered $($agyMalformedLines.Count) lines instead of 1"
    Assert-True ($agyMalformedLines[0] -eq 'project │ Gemini Neon │ 🔥 ██████████ -5%') "unexpected agy malformed line: $($agyMalformedLines[0])"

    $agyFallback = @((Invoke-StatusLine -Payload 'not json' -ScriptPath $agyStatusLinePath) -split "`n")
    Assert-True ($agyFallback.Count -eq 1) "agy invalid JSON rendered $($agyFallback.Count) lines instead of 1"
    Assert-True ($agyFallback[0] -match '^\S+ │ \? │ 🔥 ██████████ 0%$') "unexpected agy invalid JSON fallback: $($agyFallback[0])"

    Write-Host 'Status line tests passed.'
}
finally {
    foreach ($name in $originalEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $originalEnvironment[$name], 'Process')
    }

    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
