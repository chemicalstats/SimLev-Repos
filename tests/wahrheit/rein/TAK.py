"""Reine Fälle TAK: Taktik (tactical_rules mit jeder Bedingungsform, tactical_rotation mit Canary und Gewichtung,
tactical_target_volatility mit jedem Risikomaß, Schätzer, Bezug und Bereich, tactical_conditional_volatility,
tactical_glidepath, tactical_blend, tactical_simulation mit jedem Pflegerhythmus und Toleranz). Steuerprofil und Sparplan
für tactical_simulation kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402

E = eingaben()
df = daten.mkdaten(2520, 3, 29)
df["A4"] = daten.kurse(2520, 29004, mu=1e-4, sd=0.003)
m = df["A1"].rolling(60, min_periods=1).mean()


@fall
def tak_regeln():
    s.tactical_rules(df, [{"when": "A1 > A2", "weights": {"A1": 0.7, "A3": 0.3}}], {"A3": 1.0})


@fall
def tak_rotation():
    s.tactical_rotation(df, ["A1", "A2"], top=1, safe="A3")


@fall
def tak_zielvolatilitaet():
    s.tactical_target_volatility(df, {"A1": 0.6, "A2": 0.4}, "A3", target=10)


@fall
def tak_regeln_formen():
    w = s.tactical_rules(df, [{"when": (df["A1"] > m).to_numpy(), "weights": {"A1": 1.0}},
                              {"when": {"buy": (df["A2"] > df["A3"]).to_numpy(), "sell": (df["A2"] < df["A3"]).to_numpy()}, "weights": {"A2": 0.5, "A3": 0.5}},
                              {"when": lambda d: d["A3"] > 100, "weights": {"A3": 1.0}},
                              {"when": "A1 > grenze", "weights": {"A1": 0.5, "A2": 0.5}}], {"A4": 1.0}, env={"grenze": 110})
    s.tactical_blend(w, w)


@fall
def tak_rotation_varianten():
    s.tactical_rotation(df, ["A1", "A2", "A3"], top=2, safe="A4", absolute=False, type="13612w", every="week", weighting="inverse_vol", vol_window=30)
    s.tactical_rotation(df, ["A1", "A2"], top=1, safe="A4", canary=["A3"], breadth=1, lookbacks=[2, 4], every="quarter")
    s.tactical_rotation(df, ["A1", "A2", "A3"], top=3, absolute=False)


@fall
def tak_zielvolatilitaet_varianten():
    w = {"A1": 0.6, "A2": 0.4}
    for r in ("sd", "downside", "es", "var", "lpm"):
        s.tactical_target_volatility(df, w, "A4", target=12, risk=r, every="week")
    for r in ("sd", "es", "var"):
        s.tactical_target_volatility(df, w, "A4", risk=r, estimator="ewma", lambda_=0.9, alpha=0.1, every="day")
    s.tactical_target_volatility(df, w, "A4", risk="lpm", lpm_order=2, exponent=2, min_exposure=0.2, max_exposure=1, risk_floor=0.75)
    s.tactical_target_volatility(df, w, "A4", reference="median", cushion=20, cushion_window=126, scope="portfolio", every="quarter")
    s.tactical_target_volatility(df, w, "A4", ppy="rolling", window=30, **{"lambda": 0.94})
    s.tactical_target_volatility(df, s.tactical_rotation(df, ["A1", "A2"], top=1, absolute=False), "A4", ppy=252)


@fall
def tak_bedingte_volatilitaet():
    w = {"A1": 0.5, "A2": 0.5}
    s.tactical_conditional_volatility(df, w, "A4")
    s.tactical_conditional_volatility(df, w, "A4", target=12, upper=0.7, lower=None, every="week", min_history=2)
    s.tactical_conditional_volatility(df, w, "A4", scaling="fixed", high_exposure=0.4, low_exposure=1.0, base=0.8, every="day", ppy=252)
    s.tactical_conditional_volatility(df, s.tactical_rotation(df, ["A1", "A2"], top=1, absolute=False), "A4", every="quarter", window=40,
                                      base=0.8, min_exposure=0.1, max_exposure=0.9)


@fall
def tak_gleitpfad_mischung():
    g1 = s.tactical_glidepath(df, {"A1": 0.9, "A4": 0.1}, {"A1": 0.3, "A4": 0.7})
    g2 = s.tactical_glidepath(df["date"], to={"A2": 1.0}, start="1926-01-01", end="1931-12-31", every="month", **{"from": {"A1": 1.0}})
    s.tactical_glidepath(df, {"A1": 1.0}, {"A3": 1.0}, every="quarter")
    r = s.tactical_rotation(df, ["A1", "A2"], top=1, safe="A4")
    s.tactical_blend(g1, r); s.tactical_blend(g1, r, shares=[0.7, 0.3])
    s.tactical_blend(g1, g2, r, shares=[1, 1, 2])


@fall
def tak_simulation():
    r = s.tactical_rotation(df, ["A1", "A2"], top=1, safe="A4")
    s.tactical_simulation(df, r)
    for rb in ("month", "quarter", "year"):
        s.tactical_simulation(df, r, rebalance=rb, tolerance=5)
    s.tactical_simulation(df, s.tactical_target_volatility(df, {"A1": 0.6, "A2": 0.4}, "A4"), rebalance="month", tolerance=20,
                          tolerance_type="relative", lag=0, asset_args={"spread": 0.1, "partial_exemption": {"A1": 30, "A2": 30, "A4": 0}},
                          tax=E["tp"], dca=E["dca"], start_value=5000)


ausfuehren()
