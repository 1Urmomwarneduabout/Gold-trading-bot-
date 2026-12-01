#!/usr/bin/env bash
# Health check for the gold bots on the Zorin desktop: services, running copies,
# heartbeats, kill switches, drawdown, and the latest log lines.
#
#   bash zorin/doctor.sh              # status + last 15 log lines per bot
#   bash zorin/doctor.sh -n 50        # more log lines
#   bash zorin/doctor.sh --check      # also `goldbot live check` per bot (read-only, never trades)
#
# Exits 1 if it found a problem.
set -uo pipefail

bot_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
lines=15
check=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--lines) lines="${2:?-n needs a number}"; shift 2 ;;
        --check) check=1; shift ;;
        -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

problems=0
ok() { printf '  OK    %s\n' "$*"; }
bad() { printf '  FAIL  %s\n' "$*"; problems=$((problems + 1)); }
note() { printf '  ..    %s\n' "$*"; }

# config file -> state dir (as in the config, default "state")
state_dir_of() {
    local dir
    dir=$(sed -n 's/^[[:space:]]*state_dir[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$1" | head -n 1)
    dir="${dir:-state}"
    [[ "$dir" == /* ]] || dir="$bot_dir/$dir"
    printf '%s' "$dir"
}

configs=(live.toml)
[[ -f "$bot_dir/live_h1.toml" ]] && configs+=(live_h1.toml)

echo "Services"
if systemctl --user cat goldbot-mt5.service >/dev/null 2>&1; then
    for name in mt5 "${configs[@]%.toml}"; do
        if [[ $name == mt5 ]]; then unit=goldbot-mt5.service; else unit="goldbot@$name.service"; fi
        state=$(systemctl --user show "$unit" -p ActiveState --value)
        sub=$(systemctl --user show "$unit" -p SubState --value)
        enabled=$(systemctl --user is-enabled "$unit" 2>/dev/null)
        restarts=$(systemctl --user show "$unit" -p NRestarts --value)
        exit_code=$(systemctl --user show "$unit" -p ExecMainStatus --value)
        summary="$unit: $state ($sub), ${enabled:-disabled}, ${restarts:-0} restarts"
        if [[ $state == active ]]; then
            ok "$summary"
        elif [[ $exit_code == 3 ]]; then
            bad "$summary: SAFETY STOP (exit 3). Read its log below, fix it, then: systemctl --user restart $unit"
        else
            bad "$summary (last exit code ${exit_code:-?})"
        fi
    done
    if ! systemctl --user show-environment 2>/dev/null | grep -q '^DISPLAY='; then
        bad "systemd has no DISPLAY, so MT5 can't start; log in to the desktop (Automatic Login on)"
    fi
else
    note "services not installed (bash zorin/install_services.sh); checking the supervisor instead"
    if pgrep -f 'run_goldbots\.sh' >/dev/null; then ok "run_goldbots.sh supervisor running"; else bad "neither the services nor run_goldbots.sh are running"; fi
fi
if pgrep -f 'run_goldbots\.sh' >/dev/null && systemctl --user is-active --quiet 'goldbot@live.service'; then
    bad "the run_goldbots.sh supervisor AND the services are both running: stop the supervisor (pkill -f run_goldbots.sh)"
fi

echo
echo "Running copies"
if pgrep -f 'MetaTrader 5.terminal64\.exe' >/dev/null; then ok "MetaTrader 5 is running"; else bad "MetaTrader 5 is not running"; fi
for cfg in "${configs[@]}"; do
    count=$(pgrep -fc -- "live run --config ${cfg//./\\.}" || true)
    case "${count:-0}" in
        0) bad "$cfg: no bot running" ;;
        1) ok "$cfg: one bot running" ;;
        2) note "$cfg: 2 matching processes (Wine can show one bot twice; check pgrep -fa 'live run')" ;;
        *) bad "$cfg: $count matching processes, likely duplicate bots sending double orders: pgrep -fa 'live run'" ;;
    esac
done

echo
echo "Bots"
for cfg in "${configs[@]}"; do
    if [[ ! -f "$bot_dir/$cfg" ]]; then bad "$cfg missing"; continue; fi
    dir=$(state_dir_of "$bot_dir/$cfg")
    hb="$dir/heartbeat.txt"
    if [[ -f "$hb" ]]; then
        age=$(( $(date +%s) - $(stat -c %Y "$hb") ))
        if (( age <= 300 )); then ok "$cfg heartbeat ${age}s ago: $(cat "$hb")"
        elif (( age <= 1200 )); then note "$cfg heartbeat ${age}s ago (backing off after errors?): $(cat "$hb")"
        else bad "$cfg heartbeat is stale, ${age}s old: $(cat "$hb")"; fi
    else
        note "$cfg: no heartbeat yet ($hb)"
    fi
    if [[ -f "$dir/state.json" ]] && grep -q '"halted": *true' "$dir/state.json"; then
        bad "$cfg KILL SWITCH is on: $(sed -n 's/.*"halt_reason": *"\([^"]*\)".*/\1/p' "$dir/state.json")"
    fi
done
if [[ -f "$bot_dir/state/drawdown_combined.json" ]]; then
    note "account drawdown record: $(tr -d '\n' <"$bot_dir/state/drawdown_combined.json" | tr -s ' ' | cut -c1-200)"
fi

if [[ $check -eq 1 ]]; then
    echo
    echo "goldbot live check (read-only)"
    export WINEPREFIX="$HOME/.mt5" WINEDEBUG=-all
    export MT5_PATH='C:\Program Files\MetaTrader 5\terminal64.exe'
    for cfg in "${configs[@]}"; do
        if (cd "$bot_dir" && wine "$WINEPREFIX/drive_c/Python311/python.exe" -m goldbot live check --config "$cfg"); then
            ok "$cfg live check passed"
        else
            bad "$cfg live check failed"
        fi
    done
fi

for cfg in "${configs[@]}"; do
    [[ -f "$bot_dir/$cfg" ]] || continue
    log="$(state_dir_of "$bot_dir/$cfg")/goldbot.log"
    echo
    if [[ -f "$log" ]]; then
        echo "Last $lines lines of $log"
        tail -n "$lines" "$log"
    else
        echo "No log yet at $log"
    fi
done

echo
if [[ $problems -eq 0 ]]; then echo "No problems found."; else echo "$problems problem(s) found."; fi
[[ $problems -eq 0 ]]
