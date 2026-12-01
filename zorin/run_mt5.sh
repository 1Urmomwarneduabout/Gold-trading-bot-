#!/usr/bin/env bash
# Started by goldbot-mt5.service: MetaTrader 5 in the gold bots' Wine prefix.
set -euo pipefail
export WINEPREFIX="$HOME/.mt5"
export WINEDEBUG=-all
mt5_exe="$WINEPREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe"
[[ -f "$mt5_exe" ]] || { echo "MetaTrader 5 not found at $mt5_exe; run zorin/setup_zorin.sh" >&2; exit 1; }
# MT5 is a GUI program: the desktop session must hand its DISPLAY to systemd.
[[ -n "${DISPLAY:-}" ]] || { echo "no DISPLAY in the systemd user environment; log in to the desktop" >&2; exit 1; }
exec wine "$mt5_exe"
