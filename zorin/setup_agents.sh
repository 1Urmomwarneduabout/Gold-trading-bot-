#!/usr/bin/env bash
# One-time setup of the daily TradingAgents job (advice only, never trades) on Zorin OS 18.
#   bash ~/gbot/zorin/setup_agents.sh
# Runs on native Linux Python (no Wine, no MetaTrader). It installs the timer but does NOT
# turn it on: do that at cutover, so the laptop and desktop don't both run (and bill) it.
set -euo pipefail

BOT_DIR="$HOME/gbot"
VENV="$BOT_DIR/.venv-agents"
# TradingAgents v0.7.0, the same commit the laptop runs
TA_REF="f802271fb3fed3b778c7cb73fee365f20533770c"
UNITS="$HOME/.config/systemd/user"

[ -f "$BOT_DIR/goldbot/agents.py" ] || { echo "$BOT_DIR not found; run get_all_bots.sh first."; exit 1; }

echo "== 1/3  System packages (asks for your password)"
sudo apt-get update
sudo apt-get install -y git python3-venv

echo "== 2/3  Python environment (several minutes)"
[ -x "$VENV/bin/python" ] || python3 -m venv "$VENV"
"$VENV/bin/python" -m pip install --upgrade pip
"$VENV/bin/python" -m pip install -e "$BOT_DIR" "git+https://github.com/TauricResearch/TradingAgents@$TA_REF"
"$VENV/bin/python" -c 'import tradingagents.graph.trading_graph'

echo "== 3/3  Key file and timer"
if [ ! -f "$BOT_DIR/.env.agents" ]; then
  cat > "$BOT_DIR/.env.agents" <<'EOF'
# Used only by the daily agents job. Paste a working key after the = sign. Never share this file.
ANTHROPIC_API_KEY=
EOF
  chmod 600 "$BOT_DIR/.env.agents"
fi
mkdir -p "$BOT_DIR/results/agents" "$UNITS"

# Telegram settings come from ~/gbot/.env (the gold bots' file)
cat > "$UNITS/goldbot-agents.service" <<'EOF'
[Unit]
Description=TradingAgents second opinion on gold (advice only)

[Service]
Type=oneshot
WorkingDirectory=%h/gbot
EnvironmentFile=-%h/gbot/.env
EnvironmentFile=%h/gbot/.env.agents
Environment=PYTHONUNBUFFERED=1
ExecStart=%h/gbot/.venv-agents/bin/goldbot agents --notify
StandardOutput=append:%h/gbot/results/agents/agents.log
StandardError=append:%h/gbot/results/agents/agents.log
TimeoutStartSec=1h
EOF

# Same schedule as the laptop's task: weekdays 16:00 New York time, caught up if the PC was off
cat > "$UNITS/goldbot-agents.timer" <<'EOF'
[Unit]
Description=Weekday run of goldbot-agents

[Timer]
OnCalendar=Mon..Fri 16:00 America/New_York
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl --user daemon-reload

echo
echo "Done (timer is OFF). Next:"
echo "  1. Put your Anthropic key in $BOT_DIR/.env.agents"
echo "  2. Optional test (costs API credit):  systemctl --user start goldbot-agents.service"
echo "     then:  tail -n 30 $BOT_DIR/results/agents/agents.log"
echo "  3. At cutover:  systemctl --user enable --now goldbot-agents.timer"
