#!/usr/bin/env bash
# Claude Code status line script
# Displays: model, current dir, 5-hour rate limit usage, context % with color-coded progress bar

input=$(cat)

# --- Extract fields ---
model=$(echo "$input" | jq -r '.model.display_name // "Unknown Model"')
current_dir=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
dirname=$(basename "$current_dir")

# --- Fetch 5-hour rate limit from Anthropic OAuth usage API ---
get_rate_limit_info() {
    local result
    result=$(python3 - <<'PYEOF'
import json, sys, subprocess
from datetime import datetime, timezone, timedelta

# Get token from macOS Keychain
try:
    creds_raw = subprocess.check_output(
        ["security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
        stderr=subprocess.DEVNULL
    ).decode().strip()
    token = json.loads(creds_raw)["claudeAiOauth"]["accessToken"]
except Exception as e:
    print(f"TOKEN_ERR|--", file=sys.stderr)
    sys.exit(1)

# Call Anthropic usage API
try:
    import urllib.request
    req = urllib.request.Request(
        "https://api.anthropic.com/api/oauth/usage",
        headers={
            "Authorization": f"Bearer {token}",
            "anthropic-beta": "oauth-2025-04-20",
            "Content-Type": "application/json",
        }
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        data = json.loads(resp.read().decode())
except Exception as e:
    print(f"API_ERR|--", file=sys.stderr)
    sys.exit(1)

# Parse five_hour utilization (already 0-100)
five_hour = data.get("five_hour", {})
utilization = five_hour.get("utilization", 0)
pct = round(utilization)

# Parse resets_at and convert to Asia/Shanghai (UTC+8)
resets_at = five_hour.get("resets_at", "")
reset_str = "--"
if resets_at:
    try:
        # Parse ISO 8601 timestamp
        dt = datetime.fromisoformat(resets_at)
        # Convert to UTC+8
        dt_shanghai = dt.astimezone(timezone(timedelta(hours=8)))
        hour = dt_shanghai.hour % 12 or 12
        ampm = "am" if dt_shanghai.hour < 12 else "pm"
        reset_str = f"{hour}{ampm}"
    except Exception:
        reset_str = "--"

print(f"{pct}|{reset_str}")
PYEOF
    )
    local py_exit=$?

    # Write debug log (only if STATUSLINE_DEBUG=1)
    if [ "${STATUSLINE_DEBUG:-0}" = "1" ]; then
        echo "[$(date)] py_exit=$py_exit result=$result" >> /tmp/statusline_debug.log
    fi

    if [ $py_exit -eq 0 ] && [ -n "$result" ]; then
        echo "$result"
    else
        echo "N/A|--"
    fi
}

rate_info=$(get_rate_limit_info)
rate_pct=$(echo "$rate_info" | cut -d'|' -f1)
reset_time=$(echo "$rate_info" | cut -d'|' -f2)

total_in=$(echo "$input"  | jq -r '.context_window.total_input_tokens  // 0')
total_out=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
used_pct=$(echo "$input"  | jq -r '.context_window.used_percentage     // "null"')

# --- Cost calculation (approximate Opus 4.5 / Sonnet pricing) ---
# Input: $3/MTok  Output: $15/MTok  (conservative estimate for display)
cost=$(echo "scale=4; ($total_in * 3 + $total_out * 15) / 1000000" | bc 2>/dev/null || echo "0")
cost_fmt=$(printf "%.2f" "$cost" 2>/dev/null || echo "0.00")

# --- Elapsed time: derived from total tokens as a rough proxy when no timer available ---
# Use transcript path mtime if available, otherwise skip
transcript=$(echo "$input" | jq -r '.transcript_path // ""')
elapsed_str=""
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
    start_mtime=$(stat -f "%B" "$transcript" 2>/dev/null || stat -c "%W" "$transcript" 2>/dev/null || echo "")
    if [ -n "$start_mtime" ] && [ "$start_mtime" != "0" ]; then
        now=$(date +%s)
        elapsed=$(( now - start_mtime ))
        mins=$(( elapsed / 60 ))
        secs=$(( elapsed % 60 ))
        elapsed_str=$(printf "%dm %ds" "$mins" "$secs")
    fi
fi
[ -z "$elapsed_str" ] && elapsed_str="--"

# --- Context progress bar ---
bar_width=10
if [ "$used_pct" = "null" ] || [ -z "$used_pct" ]; then
    bar_line="░░░░░░░░░░ --%"
    bar_color="\033[2m"   # dim (no data yet)
else
    pct_int=$(printf "%.0f" "$used_pct" 2>/dev/null || echo "0")
    filled=$(( pct_int * bar_width / 100 ))
    [ "$filled" -gt "$bar_width" ] && filled=$bar_width
    empty=$(( bar_width - filled ))

    bar=""
    for i in $(seq 1 "$filled"); do bar="${bar}▓"; done
    for i in $(seq 1 "$empty");  do bar="${bar}░"; done

    if   [ "$pct_int" -ge 90 ]; then bar_color="\033[31m"   # red
    elif [ "$pct_int" -ge 70 ]; then bar_color="\033[33m"   # yellow
    else                              bar_color="\033[32m"   # green
    fi

    bar_line=$(printf "%s %d%% ctx" "$bar" "$pct_int")
fi

reset="\033[0m"

# --- Rate limit progress bar (similar to /usage format) ---
rate_bar_width=20
if [ "$rate_pct" = "N/A" ]; then
    rate_color="\033[2m"   # dim
    rate_bar="░░░░░░░░░░░░░░░░░░░░"
    rate_display="--%"
else
    rate_int=$(printf "%.0f" "$rate_pct" 2>/dev/null || echo "0")
    rate_filled=$(( rate_int * rate_bar_width / 100 ))
    [ "$rate_filled" -gt "$rate_bar_width" ] && rate_filled=$rate_bar_width
    rate_empty=$(( rate_bar_width - rate_filled ))

    rate_bar=""
    for i in $(seq 1 "$rate_filled"); do rate_bar="${rate_bar}█"; done
    for i in $(seq 1 "$rate_empty");  do rate_bar="${rate_bar}░"; done

    if   [ "$rate_int" -ge 90 ]; then rate_color="\033[31m"   # red
    elif [ "$rate_int" -ge 70 ]; then rate_color="\033[33m"   # yellow
    else                              rate_color="\033[32m"   # green
    fi
    rate_display="${rate_int}%"
fi

# --- Output ---
printf "${reset}[%s] 📁 %s | ⏱️  %s\n" "$model" "$dirname" "$elapsed_str"
printf "${rate_color}%s %s used${reset}  Resets %s\n" "$rate_bar" "$rate_display" "$reset_time"
printf "${bar_color}%s${reset}\n" "$bar_line"
