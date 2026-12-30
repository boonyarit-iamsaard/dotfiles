#!/bin/sh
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

input=$(cat)

E=$(printf '\033')
RESET="${E}[0m"
MUTED="${E}[38;5;244m"   # secondary text
DIM="${E}[38;5;240m"     # tertiary — tree glyphs, separators
CYAN="${E}[38;5;51m"
AMBER="${E}[38;5;214m"
GREEN="${E}[1;38;5;77m"
YELLOW="${E}[1;38;5;220m"
RED="${E}[1;38;5;196m"
SEP="${DIM}│${RESET}"

BLOCK='█'
# Ten colours for ten cells: the filled span ramps green → red across itself.
GRADIENT='77 113 149 185 221 220 214 208 202 196'

# One jq pass. Percentages and token counts are rounded here because POSIX shell
# has no float arithmetic, and reset times become plain seconds-remaining so
# the script never has to shell out to date.
fields=$(printf '%s' "$input" | jq -j '
  def num:
    if type == "number" then .
    elif type == "string" then (tonumber? // null)
    else null
    end;
  def str:
    if type == "string" and length > 0 then . else null end;
  def parse_iso:
    if type != "string" then null
    else
      (capture("^(?<dt>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(?:\\.[0-9]+)?(?<tz>Z|[+-][0-9]{2}:[0-9]{2})$")? // null) as $m
      | if $m == null then null
        else
          (($m.dt + "Z") | fromdateiso8601? // null) as $base
          | if $base == null then null
            elif $m.tz == "Z" then $base
            else
              ($m.tz[0:1]) as $sign
              | (($m.tz[1:3] | tonumber) * 3600 + ($m.tz[4:6] | tonumber) * 60) as $off
              | if $sign == "+" then $base - $off else $base + $off end
            end
        end
    end;
  def fmt_tok:
    if . >= 1000000 then ((. / 1000000 * 10 | round) / 10 | tostring | if contains(".") then . else . + ".0" end) + "M"
    elif . >= 1000 then ((. / 1000 * 10 | round) / 10 | tostring | if contains(".") then . else . + ".0" end) + "k"
    else (floor | tostring)
    end;
  def fmt_cost:
    if . < 0 then "-" + ((-.) | fmt_cost)
    else
      ((. * 100 | round) as $c
       | ($c / 100 | floor | tostring) + "." + (($c % 100) | tostring | if length == 1 then "0" + . else . end))
    end;
  def quota_row(q; bucket):
    (q[bucket].remaining_fraction? | num) as $rem
    | if $rem == null then ["", ""]
      else
        [ (((1.0 - $rem) * 100.0) | round | tostring)
        , ( (q[bucket].reset_in_seconds? | num) as $ris
            | if $ris != null then ($ris | floor | tostring)
              else
                (q[bucket].reset_time? | parse_iso) as $rt
                | if $rt != null then (($rt - now) | floor | tostring) else "" end
              end
          )
        ]
      end;

  if type != "object" then empty else . end
  | ((.model.display_name? | str) // (.model.id? | str) // "?") as $model
  | ((.model.id? | str) // "") as $model_id
  | ((.model.effort? | str) // (.effort.level? | str) // "") as $effort_raw
  | (if ($effort_raw | length) > 0 and (($model | ascii_downcase) | contains("(" + ($effort_raw | ascii_downcase) + ")")) then "" else $effort_raw end) as $effort
  | (((.context_window.used_percentage? | num) // 0) | round) as $ctx_pct
  | (((.context_window.total_input_tokens? | num) // 0) + ((.context_window.total_output_tokens? | num) // 0)) as $tokens
  | ((.context_window.context_window_size? | num) // 0) as $ctx_size
  | (if $ctx_size > 0 then "\($tokens | fmt_tok)/\($ctx_size | fmt_tok)"
     elif $tokens > 0 then ($tokens | fmt_tok)
     else "" end) as $tokens_part
  | (.cost.total_cost_usd? | num) as $cost
  | ((.workspace.current_dir? | str) // (.workspace.project_dir? | str) // (.cwd? | str) // ".") as $cwd
  | (.rate_limits.five_hour.used_percentage? | num) as $rl_fh
  | (.rate_limits.seven_day.used_percentage? | num) as $rl_sd
  | (if ($rl_fh != null) or ($rl_sd != null) then
      [ (if $rl_fh == null then "" else ($rl_fh | round | tostring) end)
      , (if $rl_fh == null then "" else ((.rate_limits.five_hour.resets_at? | num) as $r | if $r == null then "" else (($r - now) | floor | tostring) end) end)
      , (if $rl_sd == null then "" else ($rl_sd | round | tostring) end)
      , (if $rl_sd == null then "" else ((.rate_limits.seven_day.resets_at? | num) as $r | if $r == null then "" else (($r - now) | floor | tostring) end) end)
      ]
    elif (.quota? | type) == "object" then
      (if (($model + " " + $model_id) | ascii_downcase | contains("claude")) then "3p" else "gemini" end) as $primary
      | (if $primary == "3p" then "gemini" else "3p" end) as $fallback
      | (if ((.quota[$primary + "-5h"].remaining_fraction? | num) == null) and ((.quota[$primary + "-weekly"].remaining_fraction? | num) == null)
         then $fallback else $primary end) as $prefix
      | (quota_row(.quota; $prefix + "-5h") + quota_row(.quota; $prefix + "-weekly"))
    else
      ["", "", "", ""]
    end) as $limits
  | [ $model
    , $effort
    , ($ctx_pct | tostring)
    , $tokens_part
    , (if $cost == null then "" else ($cost | fmt_cost) end)
    , $cwd
    , $limits[0]
    , $limits[1]
    , $limits[2]
    , $limits[3]
    , "x"
    ] | join("\u001f")' 2>/dev/null)

# Split on unit separator. The trailing sentinel keeps empty limit fields intact.
if [ -n "$fields" ]; then
  IFS=$(printf '\037')
  read -r model effort ctx_pct tokens_part cost cwd fh_pct fh_left sd_pct sd_left _end <<EOF
$fields
EOF
  unset IFS
else
  model='?' effort='' ctx_pct=0 tokens_part='' cost='' cwd='.'
  fh_pct='' fh_left='' sd_pct='' sd_left=''
fi

# --- helpers ---

color_for() { # used-percent -> green < 50, yellow < 80, red otherwise
  if   [ "$1" -ge 80 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 50 ]; then printf '%s' "$YELLOW"
  else printf '%s' "$GREEN"
  fi
}

filled() { # used-percent -> how many of the ten cells are lit
  [ "$1" -le 0 ] && { printf '0'; return; }
  _n=$(( ($1 * 10 + 50) / 100 ))
  [ "$_n" -gt 10 ] && _n=10
  printf '%s' "$_n"
}

gradient_bar() { # used-percent [marker-index] — colour ramps across the filled span
  _n=$(filled "$1") _m=${2:--1} _out='' _i=0
  for _c in $GRADIENT; do
    if [ "$_i" -lt "$_n" ]; then _col=$_c; else _col=236; fi
    if [ "$_i" -eq "$_m" ]; then
      _out="${_out}${E}[48;5;${_col};38;5;231m┃${E}[49m"
    else
      _out="${_out}${E}[38;5;${_col}m${BLOCK}"
    fi
    _i=$(( _i + 1 ))
  done
  printf '%s%s' "$_out" "$RESET"
}

duration() { # non-negative seconds -> 3d4h, 1h02m, 5m
  _d=$(( $1 / 86400 )) _h=$(( $1 % 86400 / 3600 )) _m=$(( $1 % 3600 / 60 ))
  if   [ "$_d" -gt 0 ]; then printf '%dd%dh' "$_d" "$_h"
  elif [ "$_h" -gt 0 ]; then printf '%dh%02dm' "$_h" "$_m"
  else printf '%dm' "$_m"
  fi
}

countdown() { # seconds remaining -> 3d4h, 1h02m, 5m, now
  [ "$1" -lt 0 ] && { printf 'now'; return; }
  duration "$1"
}

# --- line 1: branch/dir, model, context, tokens, cost ---

branch=''
if [ -n "$cwd" ]; then
  branch=$(git -C "$cwd" symbolic-ref --quiet --short HEAD 2>/dev/null) ||
    branch=$(git -C "$cwd" rev-parse --short HEAD 2>/dev/null) || branch=''
fi
if [ -z "$branch" ]; then
  branch=$(basename "${cwd:-.}")
  [ -n "$branch" ] || branch='.'
fi

line1="${CYAN}${branch}${RESET} ${SEP} ${model}"
[ -n "$effort" ] && line1="${line1} ${MUTED}${effort}${RESET}"
line1="${line1} ${SEP} 🔥 $(gradient_bar "$ctx_pct") $(color_for "$ctx_pct")${ctx_pct}%${RESET}"
[ -n "$tokens_part" ] && line1="${line1} ${SEP} ${MUTED}${tokens_part}${RESET}"
[ -n "$cost" ] && line1="${line1} ${SEP} \$${cost}"

out=$line1

# --- quota / rate-limit rows ---

limit_row() { # glyph label used-percent seconds-left window-seconds
  _marker=-1 _elapsed_text=''
  if [ -n "$4" ] && [ "$4" -gt 0 ]; then
    _elapsed=$(( $5 - $4 ))
    [ "$_elapsed" -lt 0 ] && _elapsed=0
    _marker=$(( 10 * _elapsed / $5 ))
    # The 5-point margin keeps the first minutes of a window from tripping it.
    if [ $(( ($3 - 5) * $5 )) -gt $(( 100 * _elapsed )) ]; then
      _pace_color=$AMBER
    else
      _pace_color=$DIM
    fi
    if [ "$5" -ge 86400 ]; then
      _elapsed_text=" · ${_pace_color}day $(( _elapsed / 86400 + 1 )) of $(( $5 / 86400 ))"
    else
      _elapsed_text=" · ${_pace_color}$(duration "$_elapsed") of $(( $5 / 3600 ))h"
    fi
  fi
  _row="${DIM}$1${RESET} ${MUTED}$2${RESET} $(gradient_bar "$3" "$_marker") $(color_for "$3")$(printf '%3d' "$3")%${RESET}"
  [ -n "$4" ] && _row="${_row}  ${DIM}↺ $(countdown "$4")${_elapsed_text}${RESET}"
  printf '%s' "$_row"
}

if [ -n "$fh_pct" ]; then
  out="${out}
$(limit_row '├' '5h' "$fh_pct" "$fh_left" 18000)"
fi
if [ -n "$sd_pct" ]; then
  out="${out}
$(limit_row '└' '7d' "$sd_pct" "$sd_left" 604800)"
fi

printf '%s' "$out"
