"""Drawdown tracker for the GBOT gold bots (logging only - never trades).

One tracker per bot (identified by MT5 magic number) plus one combined
tracker for the whole account (magic=None). State is kept in a JSON file
so the worst values survive restarts, power cuts and MT5 auto-updates.

Per-bot drawdown is measured on that bot's cumulative P&L curve (realised
profit of its deals by magic number + floating profit of its open
positions), because both bots share one account. The combined tracker uses
true account equity, so its drawdown is the real peak-to-trough figure.

Based on the user's draft patch, with these fixes:
- deal history is queried up to now + 2 days (MT5 history uses server time,
  which is usually ahead of local time, so recent deals could be missed);
- every closing deal type counts (OUT, INOUT, OUT_BY), and the commission and
  fees of this magic's entry deals are included;
- open positions are filtered by magic only, not by a hard-coded "XAUUSD"
  (on FTMO/OANDA the symbol is XAUUSD.sim);
- the combined file is written by two processes, so update() re-reads the
  file and merges (max peak, max worst drawdown, min worst floating) before
  saving, instead of letting the last writer erase the other bot's worst.
"""
import json
import os
import tempfile
import time
from datetime import datetime, timedelta, timezone

EPOCH = datetime(2020, 1, 1)  # history queries start here
RETRIES = 5        # attempts to replace the JSON file if Windows reports it busy
RETRY_WAIT = 0.2   # seconds, growing with each attempt (0.2, 0.4, 0.6, 0.8)


def _mt5():
    import MetaTrader5 as mt5  # imported lazily so tests run without MT5
    return mt5


class DrawdownTracker:
    def __init__(self, state_path, magic=None, mt5_module=None):
        self.state_path = state_path
        self.magic = magic  # None means the whole account (combined)
        self._mt5_module = mt5_module
        self.state = self._load() or {}

    @property
    def mt5(self):
        return self._mt5_module or _mt5()

    # ---------- persistence ----------
    def _load(self):
        """The saved state, {} if there is none yet, or None if the file stayed busy.

        None lets callers keep their in-memory values instead of resetting them.
        The next successful read merges the file's worst values back in.
        """
        for attempt in range(RETRIES):
            try:
                with open(self.state_path, "r", encoding="utf-8") as fh:
                    return json.load(fh)
            except (FileNotFoundError, json.JSONDecodeError):
                return {}
            except PermissionError:
                if attempt == RETRIES - 1:
                    return None
                time.sleep(RETRY_WAIT * (attempt + 1))
        return None

    def _save(self):
        folder = os.path.dirname(os.path.abspath(self.state_path))
        os.makedirs(folder, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=folder, suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                json.dump(self.state, fh, indent=2)
            # atomic on Windows; retry briefly because both bots write the combined
            # file and Windows refuses a replace while the other process holds it
            for attempt in range(RETRIES):
                try:
                    os.replace(tmp, self.state_path)
                    break
                except PermissionError:
                    if attempt == RETRIES - 1:
                        raise
                    time.sleep(RETRY_WAIT * (attempt + 1))
        except BaseException:
            if os.path.exists(tmp):
                os.remove(tmp)
            raise

    def _merge_from_file(self):
        """Fold in worst values another process may have written since we last saved."""
        disk = self._load()
        if not disk:
            return  # nothing saved yet, or the file is busy: keep the in-memory values
        s = self.state
        if "peak" in disk:
            s["peak"] = max(s.get("peak", disk["peak"]), disk["peak"])
        if disk.get("worst_drawdown", 0.0) > s.get("worst_drawdown", 0.0):
            for k in ("worst_drawdown", "worst_drawdown_at", "worst_drawdown_pct"):
                if k in disk:
                    s[k] = disk[k]
        if "worst_floating" in disk:
            s["worst_floating"] = min(s.get("worst_floating", 0.0), disk["worst_floating"])

    # ---------- P&L views ----------
    def _bot_pl(self):
        """(cumulative P&L, floating P&L) for this bot's magic number."""
        mt5 = self.mt5
        closing = {mt5.DEAL_ENTRY_OUT, mt5.DEAL_ENTRY_INOUT, mt5.DEAL_ENTRY_OUT_BY}
        realised = 0.0
        deals = mt5.history_deals_get(EPOCH, datetime.now() + timedelta(days=2))
        for d in deals or []:
            if d.magic != self.magic:
                continue
            fee = getattr(d, "fee", 0.0)
            if d.entry in closing:
                realised += d.profit + d.swap + d.commission + fee
            elif d.entry == mt5.DEAL_ENTRY_IN:
                realised += d.swap + d.commission + fee
        floating = 0.0
        for p in mt5.positions_get() or []:
            if p.magic == self.magic:
                floating += p.profit + p.swap
        return realised + floating, floating

    # ---------- main entry point ----------
    def update(self):
        """Call once per check cycle. Returns the state dict, or None
        if MT5 has no account info yet (still reconnecting)."""
        info = self.mt5.account_info()
        if info is None:
            return None
        if self.magic is None:
            curve = info.equity                    # true account equity
            floating = info.equity - info.balance  # unrealised P&L
        else:
            curve, floating = self._bot_pl()

        self._merge_from_file()
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        s = self.state
        s["peak"] = max(s.get("peak", curve), curve)
        dd = s["peak"] - curve
        if dd > s.get("worst_drawdown", 0.0):
            s["worst_drawdown"] = dd
            s["worst_drawdown_at"] = now
            if self.magic is None and s["peak"]:
                # % is only meaningful on the combined (equity) view.
                s["worst_drawdown_pct"] = round(dd / s["peak"] * 100, 2)
        s["worst_floating"] = min(s.get("worst_floating", 0.0), floating)
        s.update({
            "updated_at": now,
            "current_value": round(curve, 2),
            "current_drawdown": round(dd, 2),
            "current_floating": round(floating, 2),
        })
        self._save()
        return dict(s)


def trackers_for(cfg):
    """The per-bot tracker and the shared combined tracker for one bot's config.

    File names follow the patch: state\\drawdown_daily.json, state_h1\\drawdown_h1.json,
    and state\\drawdown_combined.json for the whole account.
    """
    name = "daily" if cfg.timeframe == "D1" else cfg.timeframe.lower()
    per_bot = DrawdownTracker(os.path.join(cfg.state_dir, f"drawdown_{name}.json"), magic=cfg.magic)
    combined = DrawdownTracker(os.path.join("state", "drawdown_combined.json"), magic=None)
    return per_bot, combined
