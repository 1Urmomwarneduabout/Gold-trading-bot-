from types import SimpleNamespace as NS

from goldbot.drawdown_log import DrawdownTracker


class FakeMT5:
    DEAL_ENTRY_IN, DEAL_ENTRY_OUT, DEAL_ENTRY_INOUT, DEAL_ENTRY_OUT_BY = 0, 1, 2, 3

    def __init__(self, equity=1000.0, balance=1000.0, deals=(), positions=()):
        self.equity, self.balance, self.deals, self.positions = equity, balance, list(deals), list(positions)

    def account_info(self):
        return NS(equity=self.equity, balance=self.balance)

    def history_deals_get(self, start, end):
        return self.deals

    def positions_get(self, **kw):
        assert "symbol" not in kw  # must not be tied to one symbol name
        return self.positions


def deal(magic, entry, profit=0.0, swap=0.0, commission=0.0):
    return NS(magic=magic, entry=entry, profit=profit, swap=swap, commission=commission, fee=0.0)


def test_bot_curve_counts_all_closing_types_and_entry_costs(tmp_path):
    m = FakeMT5(deals=[
        deal(7, FakeMT5.DEAL_ENTRY_IN, commission=-2.0),
        deal(7, FakeMT5.DEAL_ENTRY_OUT, profit=100.0, commission=-2.0),
        deal(7, FakeMT5.DEAL_ENTRY_OUT_BY, profit=-30.0),
        deal(7, FakeMT5.DEAL_ENTRY_INOUT, profit=10.0),
        deal(8, FakeMT5.DEAL_ENTRY_OUT, profit=999.0),  # other bot
    ], positions=[NS(magic=7, profit=-50.0, swap=-1.0), NS(magic=8, profit=500.0, swap=0.0)])
    t = DrawdownTracker(str(tmp_path / "bot.json"), magic=7, mt5_module=m)
    s = t.update()
    assert s["current_value"] == round(-2 + 98 - 30 + 10 - 51, 2)
    assert s["current_floating"] == -51.0


def test_drawdown_peak_and_worst(tmp_path):
    m = FakeMT5(equity=1000.0)
    t = DrawdownTracker(str(tmp_path / "c.json"), magic=None, mt5_module=m)
    t.update()
    m.equity = 900.0
    s = t.update()
    assert s["worst_drawdown"] == 100.0 and s["worst_drawdown_pct"] == 10.0
    m.equity = 950.0
    s = t.update()
    assert s["worst_drawdown"] == 100.0 and s["current_drawdown"] == 50.0


def test_save_retries_when_windows_reports_file_busy(tmp_path, monkeypatch):
    import goldbot.drawdown_log as dl
    monkeypatch.setattr(dl, "RETRY_WAIT", 0.0)
    real_replace, calls = dl.os.replace, []

    def flaky_replace(src, dst):
        calls.append(1)
        if len(calls) <= 2:
            raise PermissionError(5, "Access is denied")
        real_replace(src, dst)

    monkeypatch.setattr(dl.os, "replace", flaky_replace)
    t = DrawdownTracker(str(tmp_path / "c.json"), mt5_module=FakeMT5(equity=1000.0))
    assert t.update()["current_value"] == 1000.0
    assert len(calls) == 3
    assert (tmp_path / "c.json").exists()
    assert not list(tmp_path.glob("*.tmp"))  # temp file cleaned up


def test_save_gives_up_after_retries_and_cleans_up(tmp_path, monkeypatch):
    import goldbot.drawdown_log as dl
    import pytest
    monkeypatch.setattr(dl, "RETRY_WAIT", 0.0)

    def always_busy(src, dst):
        raise PermissionError(5, "Access is denied")

    monkeypatch.setattr(dl.os, "replace", always_busy)
    t = DrawdownTracker(str(tmp_path / "c.json"), mt5_module=FakeMT5())
    with pytest.raises(PermissionError):
        t.update()
    assert not list(tmp_path.glob("*.tmp"))


def test_busy_file_on_read_keeps_in_memory_worst(tmp_path, monkeypatch):
    import goldbot.drawdown_log as dl
    monkeypatch.setattr(dl, "RETRY_WAIT", 0.0)
    m = FakeMT5(equity=1000.0)
    t = DrawdownTracker(str(tmp_path / "c.json"), mt5_module=m)
    t.update()
    m.equity = 700.0
    t.update()                      # worst 300 recorded
    monkeypatch.setattr(t, "_load", lambda: None)  # file busy on every read
    m.equity = 900.0
    assert t.update()["worst_drawdown"] == 300.0


def test_combined_file_merges_two_writers(tmp_path):
    path = str(tmp_path / "combined.json")
    a_mt5, b_mt5 = FakeMT5(equity=1000.0), FakeMT5(equity=1000.0)
    a = DrawdownTracker(path, mt5_module=a_mt5)
    b = DrawdownTracker(path, mt5_module=b_mt5)
    a.update(); b.update()
    a_mt5.equity = 800.0
    a.update()                      # process A records a 200 drawdown
    b_mt5.equity = 950.0
    s = b.update()                  # process B must not erase it
    assert s["worst_drawdown"] == 200.0
