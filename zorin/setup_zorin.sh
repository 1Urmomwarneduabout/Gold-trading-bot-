#!/usr/bin/env bash
# One-time setup of the gold bots on the Zorin OS 18 desktop.
# Run from the unpacked bundle:  bash ~/gbot/zorin/setup_zorin.sh
# It installs Wine + MetaTrader 5 (MetaQuotes' own Linux installer), Windows Python 3.11
# inside the same Wine, and the bots' packages. It does NOT start trading: that is a
# separate step (see README_ZORIN.md) so the laptop and desktop never trade at once.
set -euo pipefail

BOT_DIR="$HOME/gbot"
export WINEPREFIX="$HOME/.mt5"     # same place MetaQuotes' installer uses
export WINEDEBUG=-all
PY_VER=3.11.9
PY_EXE="$WINEPREFIX/drive_c/Python311/python.exe"
DL="$HOME/Downloads"
mkdir -p "$DL"

[ -f "$BOT_DIR/goldbot/live.py" ] || { echo "Unpack gbot-bundle.tar.gz into $HOME first (it creates $BOT_DIR)."; exit 1; }

echo "== 1/4  Wine + MetaTrader 5"
if [ ! -f "$WINEPREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe" ]; then
  wget -O "$DL/mt5linux.sh" https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5linux.sh
  chmod +x "$DL/mt5linux.sh"
  "$DL/mt5linux.sh"          # asks for your password (sudo) and shows the MT5 installer window
else
  echo "MetaTrader 5 already installed."
fi

echo "== 2/4  Windows Python $PY_VER inside Wine (the MetaTrader5 package only runs on Windows Python)"
if [ ! -f "$PY_EXE" ]; then
  wget -O "$DL/python-$PY_VER-amd64.exe" "https://www.python.org/ftp/python/$PY_VER/python-$PY_VER-amd64.exe"
  wine "$DL/python-$PY_VER-amd64.exe" /quiet InstallAllUsers=1 PrependPath=1 Include_test=0 'TargetDir=C:\Python311'
  wineserver -w
fi
[ -f "$PY_EXE" ] || { echo "Python did not install into Wine; stopping."; exit 1; }

echo "== 3/4  Bot packages"
wine "$PY_EXE" -m pip install --upgrade pip
wine "$PY_EXE" -m pip install "pandas>=2.1" "numpy>=1.26" "matplotlib>=3.8" "MetaTrader5>=5.0.45"

echo "== 4/4  Secrets file and start-at-login entry"
if [ ! -f "$BOT_DIR/.env" ]; then
  cat > "$BOT_DIR/.env" <<'EOF'
# Fill these in on the desktop (same values the laptop uses). Never share this file.
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
EOF
  chmod 600 "$BOT_DIR/.env"
fi
chmod +x "$BOT_DIR/zorin/run_goldbots.sh"
mkdir -p "$HOME/.config/autostart"
# Written disabled; README step "Go live" switches it on.
cat > "$HOME/.config/autostart/goldbots.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Gold bots (MT5 + supervisor)
Exec=$BOT_DIR/zorin/run_goldbots.sh
X-GNOME-Autostart-enabled=false
Hidden=true
EOF

echo
echo "Setup done. Next: open MT5 (wine \"$WINEPREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe\"),"
echo "log in to the same account, switch on Algo Trading, fill in $BOT_DIR/.env, then follow README_ZORIN.md."
