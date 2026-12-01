#!/usr/bin/env bash
# Started by goldbot@<config>.service: one gold bot, run by the Windows Python in Wine,
# exactly as run_goldbots.sh starts it. Usage: zorin/run_bot.sh live.toml
set -euo pipefail
config="${1:?usage: run_bot.sh CONFIG.toml}"
bot_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$bot_dir"

export WINEPREFIX="$HOME/.mt5"
export WINEDEBUG=-all
export MT5_PATH='C:\Program Files\MetaTrader 5\terminal64.exe'   # bots attach only to this MT5
py_exe="$WINEPREFIX/drive_c/Python311/python.exe"

# Telegram token etc. (Wine passes these through to the Windows Python)
if [[ -f .env ]]; then
    set -a
    # shellcheck source=/dev/null
    source .env
    set +a
fi

[[ -f "$config" ]] || { echo "$bot_dir/$config not found (copy it from the laptop)" >&2; exit 1; }
[[ -f "$py_exe" ]] || { echo "Windows Python not found at $py_exe; run zorin/setup_zorin.sh" >&2; exit 1; }
exec wine "$py_exe" -m goldbot live run --config "$config"
