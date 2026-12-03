# Moving the gold bots to the Zorin desktop

The bots don't change. Only the way they start changes. On Zorin, MetaTrader 5 and a
Windows copy of Python run inside Wine, and `run_goldbots.sh` takes the place of
`start_goldbots.ps1` and the Task Scheduler job.

The full move of all bots (gold + crypto) is in `linux/MOVE.md` of the private
crypto-trading-bot repo. Start there.

## 1. Set up (bots stay running on the laptop)
1. **Run get_all_bots.sh first.** It fetches this repo (branch drawdown-logging) to
   `~/bots/gold-bot`, links it as `~/gbot`, and copies in the bots' state and data. The data
   lives in the private crypto repo, because this repo is public. After `gh auth login`:
   ```
   git clone -b phase-3-engine https://github.com/1Urmomwarneduabout/crypto-trading-bot ~/bots/crypto-trading-bot && bash ~/bots/crypto-trading-bot/linux/get_all_bots.sh
   ```
   (Without GitHub: copy `gbot-bundle.tar.gz` over and `tar -xzf gbot-bundle.tar.gz -C ~` → `~/gbot`.)
2. `bash ~/gbot/zorin/setup_zorin.sh`
3. Open MT5, log in to the **same** account (FTMO trial / demo), and switch on **Algo Trading**.
   In Market Watch, check that the gold symbol has the same name as on the laptop (`XAUUSD`).
4. Put the Telegram token and chat ID into `~/gbot/.env`.

## 2. Test without trading
```
cd ~/gbot && export WINEPREFIX=~/.mt5 MT5_PATH='C:\Program Files\MetaTrader 5\terminal64.exe'
wine ~/.mt5/drive_c/Python311/python.exe -m goldbot live check --config live.toml
wine ~/.mt5/drive_c/Python311/python.exe -m goldbot live check --config live_h1.toml
```
Both should print the account, the symbol, the lot sizing and the signals.

## 3. Go live (the switch-over, about 10 minutes)
Never let both computers run the bots at the same time. Each bot compares its records with
the broker's open positions, and two copies would send double orders or stop each other.
1. **Laptop:** in Task Scheduler, disable the *goldbots* task. Then end the supervisor
   PowerShell window and the two `goldbot` processes. MT5 can stay open.
2. Send the laptop's **current** state to the desktop. These hold each bot's open trade, its
   drawdown record and its journal. Laptop:
   `powershell -ExecutionPolicy Bypass -File C:\gbot\zorin\push_gold_state.ps1`
   then desktop: `bash ~/bots/crypto-trading-bot/linux/get_all_bots.sh --data-only`.
3. **Desktop:** turn on start-at-login and start the bots:
   ```
   sed -i '/^Hidden=/d; s/X-GNOME-Autostart-enabled=false/X-GNOME-Autostart-enabled=true/' ~/.config/autostart/goldbots.desktop
   ~/gbot/zorin/run_goldbots.sh &
   ```
4. Watch `~/gbot/supervisor.log` and Telegram for the first check-in.

## Daily agents job (advice only)
The weekday 4 PM TradingAgents run is set up separately and runs on native Linux Python.
1. **Desktop:** `bash ~/gbot/zorin/setup_agents.sh`, then put a working Anthropic key in
   `~/gbot/.env.agents` (Telegram settings are read from `~/gbot/.env`).
2. **At cutover, laptop:** `schtasks /Change /TN goldbot-agents /Disable` (admin PowerShell).
3. **At cutover, desktop:** `systemctl --user enable --now goldbot-agents.timer`
4. Check: `systemctl --user list-timers goldbot-agents.timer` and
   `tail ~/gbot/results/agents/agents.log`.

## Coming back after a power cut
* Zorin Settings → Users → turn on **Automatic Login**. MT5 needs a desktop session to run.
* BIOS → set **Restore on AC power loss** to *Power On*.
