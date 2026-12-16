"""Reine Fälle IND: Indikatoren und Signale (indicator_* mit jeder Methode, Ausgabe und Art, jede Eingabeform: Vektor,
Vektor mit Handelstagen, Tabelle mit trading_days "auto", "filled" und "all"; signal_* mit Band und Verzögerung, auch auf
einer Spalte mit der Rolle "stufe"; momentum_score, signal_state, signal_combine, signal_analysis). Die Kalendertagstabelle
mit Attribut filled und Rollen kommt vorbereitet aus eingaben.pkl (series_align und series_roles gehören zu KON)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402

E = eingaben()
df = daten.mkdaten(700, 3, 103)
p = df["A1"].to_numpy(); q = df["A2"].to_numpy()
tr = np.ones(len(p), dtype=bool); tr[::7] = False
kal = E["ind_tab"]
C = ["A1", "A2"]


def formen(f, **kw):
    """Vektor, Vektor mit Handelstagen und Tabelle mit jeder Handelstagsregel."""
    f(p, **kw)
    f(p, trading=tr, **kw)
    f(data=df, columns=C, **kw)
    for t in ("auto", "filled", "all"):
        f(data=kal, columns=C, trading_days=t, **kw)


@fall
def ind_ma_jede_methode():
    for m in ("sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"):
        s.indicator_ma(p, n=10, method=m)
    formen(s.indicator_ma, n=20)
    s.indicator_ma(p, method="ema", lambda_=0.9, start="first")
    s.indicator_ma(p, n=10, method="ema", start="first")
    s.indicator_ma(p, n=10, method="zlema", zlema_form="fractional_lag")
    s.indicator_ma(p, n=10, method="tillson", v=0.5)
    s.indicator_ma(p, n=9, method="alma", offset=0.5, sigma=4)


@fall
def ind_adaptive_filter_cog_trend():
    for m in ("kama", "frama", "mama", "ehlers"):
        s.indicator_adaptive_ma(p, method=m)
    s.indicator_adaptive_ma(p, n=10, method="kama", fast=3, slow=20)
    s.indicator_adaptive_ma(p, method="mama", fast_limit=0.6, slow_limit=0.04)
    formen(s.indicator_adaptive_ma)
    for t, kw in (("supersmoother", {}), ("butterworth", {"poles": 2}), ("butterworth", {"poles": 3}), ("gauss", {"poles": 1}),
                  ("gauss", {"poles": 4}), ("highpass", {}), ("bandpass", {"bandwidth": 0.3}), ("laguerre", {"gamma": 0.6}),
                  ("roofing", {"period2": 8}), ("decycler", {}), ("ultimate", {}), ("kalman", {"q": 0.1})):
        s.indicator_filter(p, type=t, **kw) if t in ("laguerre", "kalman") else s.indicator_filter(p, period=20, type=t, **kw)
    formen(s.indicator_filter, period=20, type="supersmoother")
    s.indicator_cog(p, n=8); formen(s.indicator_cog, n=10)
    s.indicator_trend_mode(q); formen(s.indicator_trend_mode)


@fall
def ind_oszillatoren():
    for m in ("wilder", "cutler", "chande", "ehlers"):
        s.indicator_rsi(p, method=m)
    s.indicator_rsi(p, method="ehlers", gamma=0.7)
    formen(s.indicator_rsi)
    formen(s.indicator_connors_rsi)
    s.indicator_connors_rsi(p, n_rsi=2, n_streak=3, n_rank=50)
    for sc in ("price", "percent"):
        for m in ("ema", "sma", "wilder"):
            s.indicator_macd(p, scale=sc, ma=m)
    formen(s.indicator_macd)
    s.indicator_stochastic(p); s.indicator_stochastic(p, scale="williams", smooth_k=1)
    s.indicator_stochastic(p, source="rsi", rsi_n=10, smooth_d=5)
    formen(s.indicator_stochastic)
    formen(s.indicator_cci); s.indicator_cci(p, n=10, c=0.02)
    formen(s.indicator_schaff); s.indicator_schaff(p, fast=10, slow=30, cycle=8, factor=0.3)
    formen(s.indicator_trix); s.indicator_trix(p, n=10, signal=5)
    formen(s.indicator_tsi, signal=7); s.indicator_tsi(p, long=20, short=10, signal=5)


@fall
def ind_trend_und_baender():
    formen(s.indicator_adx); s.indicator_adx(p, n=7)
    formen(s.indicator_aroon); s.indicator_aroon(p, n=10)
    for o in ("atr", "tr", "natr"):
        s.indicator_atr(p, output=o)
    formen(s.indicator_atr)
    s.indicator_bands(p, type="bollinger"); s.indicator_bands(p, type="bollinger", n=10, k=1.5, ma="ema", lag=1)
    s.indicator_bands(p, type="keltner"); s.indicator_bands(p, type="keltner", atr_n=5, ma="sma")
    s.indicator_bands(p, type="donchian"); s.indicator_bands(p, type="donchian", n=10, lag=1)
    s.indicator_bands(p, type="envelope", n=20, k=0.05, ma="wma")
    formen(s.indicator_bands, type="bollinger")
    formen(s.indicator_ichimoku); s.indicator_ichimoku(p, tenkan=5, kijun=20, senkou=40)
    formen(s.indicator_sar); s.indicator_sar(p, af_start=0.01, af_step=0.01, af_max=0.1)
    s.indicator_stop(p, type="chandelier"); s.indicator_stop(p, type="supertrend", n=10, k=2)
    formen(s.indicator_stop, type="supertrend")


@fall
def ind_statistik():
    for u, m in (("return", "sma"), ("ratio", "ema"), ("vol", "hma"), ("return", "tillson")):
        s.indicator_distance(p, n=20, unit=u, ma=m)
    s.indicator_distance(p, n=20, unit="vol", ma="sma", vol_n=10); s.indicator_distance(p, n=20, unit="ratio", ma="tillson_gd", v=0.8)
    formen(s.indicator_distance, n=20, unit="return", ma="sma")
    for o in ("depth", "duration", "max", "ulcer", "vix_fix"):
        s.indicator_drawdown(p, output=o, n=100) if o in ("max", "ulcer") else s.indicator_drawdown(p, output=o)
    s.indicator_drawdown(p, window=50); s.indicator_drawdown(p, output="max", n=100, window=20)
    formen(s.indicator_drawdown)
    for t in ("dreiss", "kaufman", "white"):
        s.indicator_efficiency(p, type=t)
    formen(s.indicator_efficiency, type="kaufman")
    s.indicator_quantile(p, stat="median"); s.indicator_quantile(p, stat="quantile", prob=0.9, n=30)
    s.indicator_quantile(p, stat="mad", constant=1.0); s.indicator_quantile(p, stat="percent_rank", ties="below", current="exclude", n=50)
    s.indicator_quantile(p, stat="percent_rank")
    formen(s.indicator_quantile, stat="median")
    for st in ("sum", "mean", "min", "max", "range", "var", "sd", "wilder_sum"):
        s.indicator_rolling(p, n=20, stat=st)
    s.indicator_rolling(p, n=20, stat="zscore", sample=False); s.indicator_rolling(p, n=20, stat="sd", sample=False)
    for st in ("sum", "mean", "min", "max"):
        s.indicator_rolling(p, stat=st, cumulative=True)
    formen(s.indicator_rolling, n=20, stat="mean")


@fall
def ind_regression_korrelation():
    for o in ("value", "forecast", "angle", "t", "slope", "intercept", "r2", "cor"):
        s.indicator_regression(p, n=20, output=o)
    s.indicator_regression(p, n=60, output="clenow", ppy=252)
    s.indicator_regression(p, n=20, output="slope", log=True)
    for o in ("t", "slope", "intercept", "r2", "cor"):
        s.indicator_regression(p, n=20, output=o, y=q)
    s.indicator_regression(data=df, columns=["A1"], n=20, output="slope", y="A2")
    formen(s.indicator_regression, n=20, output="value")
    s.indicator_regression(data=df, columns=C, n=60, output="clenow")
    s.indicator_correlation(p, y=q); s.indicator_correlation(p, y=q, output="cov", n=30)
    s.indicator_correlation(p, y=q, trading=tr)
    s.indicator_correlation(data=df, columns=["A1"], y="A2")
    s.indicator_correlation(data=kal, columns=["A1"], y="A2", trading_days="filled")


@fall
def ind_roc_volatilitaet_sharpe():
    for t in ("return", "log", "diff", "sign"):
        s.indicator_roc(p, n=10, type=t)
    s.indicator_roc(p, n=12, skip=2, unit="days")
    s.indicator_roc(data=df, columns=C, n=12, skip=1, unit="months")
    s.indicator_roc(p, n=20, accel=20); s.indicator_roc(p, n=20, accel=10, smooth=5)
    s.indicator_roc(p, n=20, accel=10, smooth=5, ma="ema"); s.indicator_roc(p, n=20, accel=10, smooth=5, ma="wilder")
    formen(s.indicator_roc, n=5)
    s.indicator_volatility(p, ppy=252); s.indicator_volatility(p, method="ewma", lambda_=0.9, ppy=252)
    s.indicator_volatility(p, method="chaikin", roc_n=5)
    s.indicator_volatility(p, ppy=252, output="percentile"); s.indicator_volatility(p, ppy=252, output="percentile", regime_n=100)
    s.indicator_volatility(data=df, columns=C)
    s.indicator_volatility(data=kal, columns=C, trading_days="filled", method="ewma")
    s.indicator_volatility(p, trading=tr, ppy=252)
    s.indicator_sharpe(p, n=60, rf=0.01, ppy=252); s.indicator_sharpe(p, n=60, method="sortino", rf=0.0, ppy=252)
    s.indicator_sharpe(data=df, columns=C, n=60, rf=0.02)
    s.indicator_sharpe(data=kal, columns=C, n=60, rf=0.02, trading_days="all")


@fall
def ind_persistenz_turbulenz():
    s.indicator_persistence(p, n=256); s.indicator_persistence(p, n=256, scales=20)
    s.indicator_persistence(p, n=128, method="peng"); s.indicator_persistence(p, n=128, method="peng", order=2, scales=6)
    formen(s.indicator_persistence, n=128, method="peng")
    s.indicator_turbulence(data=df, columns=["A1", "A2", "A3"], n=100)
    s.indicator_turbulence(df, columns=["A1", "A2"], n=100, per_asset=True)
    s.indicator_turbulence(p, n=100)
    s.indicator_turbulence(data=kal, columns=C, n=100, trading_days="filled")
    for o in ("ratio", "z", "z_homo"):
        s.indicator_variance_ratio(p, n=100, output=o)
    s.indicator_variance_ratio(p, n=100, q=5)
    formen(s.indicator_variance_ratio, n=100)


@fall
def ind_momentum_und_zustand():
    s.momentum_score(df, ["A1", "A2", "A3"])
    s.momentum_score(df, ["A1", "A2"], type="13612w")
    s.momentum_score(df, ["A1", "A2"], lookbacks=[2, 4], weights=[0.7, 0.3])
    s.momentum_score(df, ["A1", "A2"], lookbacks=[21, 63], unit="days")
    sg = s.signal_sma(p, 50)
    s.signal_state(sg); s.signal_state(sg, initial=True)


@fall
def ind_signale():
    s.signal_sma(p, 50); s.signal_sma(p, 50, band=1, lag=1); s.signal_sma(p, 30, trading=tr)
    s.signal_sma(data=kal, column="A1", n=30, lag=1)
    s.signal_ema(p, 50); s.signal_ema(data=df, column="A2", n=40, band=0.5, lag=1)
    s.signal_crossover(p, 20, 60); s.signal_crossover(p, 20, 60, type="ema", band=0.5, lag=1)
    s.signal_crossover(data=kal, column="A1", fast=10, slow=40, lag_column="A2")
    s.signal_momentum(p, 100); s.signal_momentum(p, 100, threshold=2, band=1, lag=1)
    s.signal_momentum(data=df, column="A1", n=60)
    s.signal_drawdown(p); s.signal_drawdown(p, 10, 5, window=100, lag=1)
    s.signal_drawdown(data=df, column="A1", sell_dd=8, buy_dd=4)
    s.signal_volatility(p, ppy=252); s.signal_volatility(p, 30, threshold=15, band=2, ppy=252, lag=1)
    s.signal_volatility(data=df, column="A1", n=20)
    r = s.indicator_rsi(p)
    s.signal_threshold(r, buy=30, sell=70); s.signal_threshold(r, buy=30, sell=70, band=2, lag=1)
    s.signal_threshold(data=kal, column="zins", buy=2.5, sell=3.0, lag=2)
    s.signal_cross(p, y=q); s.signal_cross(p, y=q, band=0.5, lag=1, trading=tr)
    s.signal_cross(data=df, column="A1", y="A2", lag=1)
    a, b = s.signal_sma(p, 50), s.signal_momentum(p, 100)
    s.signal_combine(a, b); s.signal_combine(a, b, s.signal_ema(p, 30), op="or")


@fall
def ind_signalanalyse():
    d = df.copy(); d["sig"] = s.indicator_rsi(d["A1"].to_numpy())
    d["sig2"] = s.indicator_roc(d["A1"].to_numpy(), n=20)
    repr(s.signal_analysis(d, "sig", "A1"))
    s.signal_analysis(d, d["sig2"].to_numpy(), "A1", horizon=10, step=5, bins=3, splits=2, degree=1)
    s.signal_analysis(d, "sig", "A2", breaks=[0, 30, 50, 70, 100], signal2="sig2", bins2=2, degree=0)
    s.signal_analysis(kal, np.asarray(s.indicator_rsi(kal["A1"].to_numpy()), dtype=float), "A1", horizon=30)


ausfuehren()
