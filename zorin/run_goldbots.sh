#!/usr/bin/env bash
# Linux version of start_goldbots.ps1: starts MetaTrader 5 and both gold bots,
# then every 60s restarts anything that died. Safe to run twice (lock file).
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/goldbots-supervisor.lock"
flock -n 9 || exit 0

BOT_DIR="$HOME/gbot"
export WINEPREFIX="$HOME/.mt5"
export WINEDEBUG=-all
MT5_EXE="$WINEPREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe"
export MT5_PATH='C:\Program Files\MetaTrader 5\terminal64.exe'   # bots attach only to this MT5
PY_EXE="$WINEPREFIX/drive_c/Python311/python.exe"
LOG="$BOT_DIR/supervisor.log"

# Telegram token etc. (Wine passes these through to the Windows Python)
# shellcheck source=/dev/null
if [ -f "$BOT_DIR/.env" ]; then set -a; . "$BOT_DIR/.env"; set +a; fi

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }
running() { pgrep -f -- "$1" >/dev/null; }

cd "$BOT_DIR" || exit 1
log 'supervisor started (Zorin)'
while true; do
  if ! running 'MetaTrader 5.terminal64\.exe'; then
    log 'starting MetaTrader 5'
    wine "$MT5_EXE" >/dev/null 2>&1 &
    sleep 90   # let it log in and sync before the bots connect
  fi
  if ! running 'live run --config live\.toml'; then
    log 'starting daily bot'
    wine "$PY_EXE" -m goldbot live run --config live.toml >> state/console.log 2>&1 &
  fi
  if ! running 'live run --config live_h1\.toml'; then
    log 'starting H1 bot'
    wine "$PY_EXE" -m goldbot live run --config live_h1.toml >> state_h1/console.log 2>&1 &
  fi
  sleep 60
done
