#!/usr/bin/env bash
# systemd user services for the gold bots on the Zorin desktop: a sturdier
# replacement for the run_goldbots.sh supervisor loop and its autostart entry.
#
#   bash zorin/install_services.sh             # install the services, start nothing
#   bash zorin/install_services.sh --go-live   # cutover: enable at login and start now
#   bash zorin/install_services.sh --stop      # stop the bots and don't start at login
#   bash zorin/install_services.sh --uninstall # remove the services
#
# Run setup_zorin.sh first. Services: goldbot-mt5 (MetaTrader 5 under Wine),
# goldbot@live (daily bot, live.toml) and goldbot@live_h1 (H1 bot, live_h1.toml,
# only if that file exists). Bots restart a minute after a crash, but not after
# a safety stop (exit code 3). Check on them with: bash zorin/doctor.sh
set -euo pipefail

bot_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mode=install
case "${1:-}" in
    "") ;;
    --go-live) mode=go-live ;;
    --stop) mode=stop ;;
    --uninstall) mode=uninstall ;;
    -h|--help) sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
unit_dir="$config_home/systemd/user"
autostart="$config_home/autostart/goldbots.desktop"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }

[[ $EUID -ne 0 ]] || die "run this as your own user, not root: the bots run in your desktop session"
systemctl --user show-environment >/dev/null 2>&1 \
    || die "can't talk to the systemd user manager; run this from a terminal in your desktop session"

bots=(goldbot@live.service)
[[ -f "$bot_dir/live_h1.toml" ]] && bots+=(goldbot@live_h1.service)

if [[ $mode == stop || $mode == uninstall ]]; then
    systemctl --user disable --now goldbot-mt5.service "${bots[@]}" goldbot@live_h1.service 2>/dev/null || true
    if [[ $mode == uninstall ]]; then
        rm -f "$unit_dir/goldbot-mt5.service" "$unit_dir/goldbot@.service"
        systemctl --user daemon-reload
        info "Removed the gold bot services."
    else
        info "Stopped the gold bots and MT5; they won't start at login."
    fi
    exit 0
fi

# Never two copies: the old supervisor loop and these services would both start bots.
if pgrep -f 'run_goldbots\.sh' >/dev/null; then
    die "the run_goldbots.sh supervisor is running. Stop it and its bots first:
    pkill -f run_goldbots.sh; pkill -f 'live run --config'"
fi

[[ -f "$bot_dir/live.toml" ]] || die "$bot_dir/live.toml not found (copy it from the laptop)"
[[ -f "$HOME/.mt5/drive_c/Python311/python.exe" ]] || die "Windows Python not found in ~/.mt5; run zorin/setup_zorin.sh first"
[[ -f "$HOME/.mt5/drive_c/Program Files/MetaTrader 5/terminal64.exe" ]] || die "MetaTrader 5 not found in ~/.mt5; run zorin/setup_zorin.sh first"

sed_escape() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }
mkdir -p "$unit_dir"
for unit in goldbot-mt5.service goldbot@.service; do
    sed -e "s|@BOT_DIR@|$(sed_escape "$bot_dir")|g" "$bot_dir/zorin/systemd/$unit" >"$unit_dir/$unit"
done
chmod +x "$bot_dir"/zorin/*.sh
systemctl --user daemon-reload

# The services replace the supervisor's start-at-login entry: keep it switched off.
if [[ -f "$autostart" ]] && ! grep -q '^Hidden=true' "$autostart"; then
    sed -i 's/X-GNOME-Autostart-enabled=true/X-GNOME-Autostart-enabled=false/' "$autostart"
    echo 'Hidden=true' >>"$autostart"
    info "Switched off the old run_goldbots.sh autostart entry (the services replace it)."
fi

if [[ $mode == go-live ]]; then
    if pgrep -f 'live run --config' >/dev/null; then
        die "a gold bot is already running on this machine (pgrep -fa 'live run'); stop it first"
    fi
    systemctl --user enable goldbot-mt5.service "${bots[@]}"
    systemctl --user start goldbot-mt5.service "${bots[@]}" --no-block
    info "Started MT5 and ${bots[*]}. The bots connect about 90 seconds after MT5 starts."
    info "They start by themselves at every login from now on."
else
    info "Installed goldbot-mt5.service and goldbot@.service (${bots[*]}). Nothing is running or enabled yet."
    info "At cutover, after the laptop's bots are stopped: bash zorin/install_services.sh --go-live"
fi
info "Check on them any time: bash zorin/doctor.sh"
