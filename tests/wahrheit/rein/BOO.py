"""Reine Fälle BOO: Bootstrap (bootstrap_config, bootstrap mit jedem Verfahren und seinen Parametervarianten,
ESS-Gitter, Hebelprodukte und Zusatzreihen, bootstrap_block_length, bootstrap_data, bootstrap_validate,
bootstrap_pooled, bootstrap_probability). Die Studie für bootstrap_probability kommt vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, garch_daten, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

E = eingaben()
kurse = garch_daten(400, 2, seed=51, gjr=0.05)
cfg_p = s.bootstrap_config({"a": "A1", "b": "A2"}, input="prices")
cfg_ratio = s.bootstrap_config({"a": "A1", "b": "A2"}, input="prices", cross="ratio", regime_index="b")
# Brutto-Renditen mit Zins (Rate, % p. a.) und Preisindex (Niveau) als Zusatzreihen
ret = pd.DataFrame({"date": kurse["date"].iloc[1:].to_numpy(),
                    "ra": (kurse["A1"].to_numpy()[1:] / kurse["A1"].to_numpy()[:-1]),
                    "rb": (kurse["A2"].to_numpy()[1:] / kurse["A2"].to_numpy()[:-1])})
ret["zins"] = 2.0 + 0.001 * np.arange(len(ret)) % 1.0
ret["cpi"] = 100.0 * np.exp(0.0001 * np.arange(len(ret)))
cfg_aux = s.bootstrap_config({"a": "ra", "b": "rb"}, aux={"zins": "zins", "cpi": "cpi"}, aux_type={"zins": "rate", "cpi": "level"},
                             letfs=[{"base": "a", "leverage": 2, "finance": "zins", "expense": 0.6, "spread": 0.3},
                                    {"base": "b", "leverage": -1, "finance": 2.0, "days": 1, "rate_basis": 365, "ter_basis": 360, "name": "b_kurz"}])
cfg_ohne_typ = s.bootstrap_config({"a": "ra"}, aux={"cpi": "cpi"})
K = dict(n=4, seed=1, cores=1, progress=False)


@fall
def boo_konfiguration():
    repr(cfg_p); repr(cfg_aux); repr(cfg_ohne_typ)
    s.bootstrap_config({"a": "ra"}, letfs=[{"base": "a"}])


@fall
def boo_blockverfahren():
    s.bootstrap(kurse, cfg_p, **K)
    s.bootstrap(kurse, cfg_p, "stationary", params={"L": 15}, **K)
    s.bootstrap(kurse, cfg_p, "raw", **K)
    s.bootstrap(kurse, cfg_p, "block", **K)
    s.bootstrap(kurse, cfg_p, "block", params={"block_length": 10}, path_length=600, **K)
    s.bootstrap(kurse, cfg_p, "circular", **K)
    s.bootstrap(kurse, cfg_p, "circular", params={"block_length": 25}, **K)


@fall
def boo_wild_reset_tails():
    for w in (0, 1, 2):
        s.bootstrap(kurse, cfg_p, "wild", params={"wild_type": w}, **K)
    s.bootstrap(kurse, cfg_p, "reset", **K)
    s.bootstrap(kurse, cfg_p, "reset", params={"p_break": 0.0}, **K)
    s.bootstrap(kurse, cfg_p, "tails", params={"tail_prob": 0.1}, **K)


@fall
def boo_regime_evt():
    s.bootstrap(kurse, cfg_p, "regime", **K)
    s.bootstrap(kurse, cfg_p, "regime", params={"n_regimes": 3, "vol_window": 10, "vol_unit": "days"}, **K)
    s.bootstrap(kurse, cfg_p, "evt", params={"tail_prob": 0.1}, **K)
    s.bootstrap(kurse, cfg_ratio, "evt", params={"tail_prob": 0.1, "both_tails": False}, **K)
    s.bootstrap(kurse.iloc[:150], cfg_p, "evt", params={"tail_prob": 0.1}, **K)     # Rand mit Momenten bzw. empirisch


@fall
def boo_garch():
    s.bootstrap(kurse, cfg_p, "garch", **K)
    s.bootstrap(kurse, cfg_ratio, "garch", params={"garch_drift": "sample", "garch_resid": "raw"}, **K)
    s.bootstrap(kurse, cfg_p, "gjr_garch", **K)
    s.bootstrap(kurse, cfg_ratio, "gjr_garch", params={"garch_drift": "sample", "garch_resid": "raw"}, **K)


@fall
def boo_ms_garch():
    k = kurse.iloc[:250]
    s.bootstrap(k, cfg_p, "ms_garch", params={"ms_garch_model": "sGARCH"}, **K)
    s.bootstrap(k, cfg_ratio, "ms_garch", **K)
    s.bootstrap(k, cfg_p, "ms_ar_garch_m", params={"ms_ar_garch_model": "sGARCH"}, **K)
    s.bootstrap(k, cfg_p, "tvtp_ms_garch", params={"tvtp_garch_model": "sGARCH"}, **K)


@fall
def boo_ess_gitter():
    s.bootstrap(kurse, cfg_p, "stationary", ess=True, n=20, seed=2, cores=1, progress=False)
    s.bootstrap(kurse, cfg_p, "block", ess=True, ess_grid={"block_length": [5, 20]}, n=10, seed=3, cores=1, progress=False)
    s.bootstrap(kurse, cfg_p, "regime", ess=True, ess_grid={"n_regimes": [2, 3]}, n=10, seed=4, cores=1, progress=False)
    s.bootstrap(kurse, cfg_p, "garch", ess=True, n=4, seed=5, cores=1, progress=False)


@fall
def boo_hebel_zusatzreihen():
    b = s.bootstrap(ret, cfg_aux, "stationary", path_length=500, max_tries=3, **K)
    s.bootstrap(ret, cfg_ohne_typ, "block", params={"block_length": 5}, **K)
    s.bootstrap_validate(b)
    s.bootstrap_validate(b, min_rows=100, verbose=False)
    s.bootstrap_data(b)
    s.bootstrap_data(b, 2, start="2010-01-01")
    s.bootstrap_data(b["paths"][0], dates=pd.date_range("2001-01-01", periods=501))
    s.bootstrap_data(np.asarray(b["paths"][1])[:, :2])


@fall
def boo_blocklaenge():
    rr = np.diff(np.log(kurse[["A1", "A2"]].to_numpy()), axis=0)
    s.bootstrap_block_length(rr)
    s.bootstrap_block_length(rr[:, 0], transform="abs")
    s.bootstrap_block_length(rr, transform="squared")


@fall
def boo_gepoolt():
    lang = daten.mkdaten(2600, 2, 53); kurz = daten.mkdaten(1300, 2, 54)
    for d in (lang, kurz):
        d["cpi"] = 100.0 * np.exp(0.00008 * np.arange(len(d)))
    s.bootstrap_pooled({"x": lang, "y": kurz}, ["A1", "A2"], n=20, years=5, seed=1)
    s.bootstrap_pooled({"x": lang, "y": kurz}, ["A1", "A2"], weights=[0.7, 0.3], inflation="cpi", frequency="quarter",
                       n=20, years=3, L=4, country_weights=[2, 1], target={"A1": 6, "A2": 3, "cpi": 2}, seed=2)
    s.bootstrap_pooled({"x": lang}, ["A1"], frequency="month", n=20, periods=30, target=5, seed=3)


@fall
def boo_wahrscheinlichkeit():
    s.bootstrap_probability(E["studie"], "cagr > 0", joint="cagr > 0.05 & max_drawdown <= 0.3")
    s.bootstrap_probability(E["studie"], thresholds={"a": {"ziel": "ttwror >= 0.01"}})


ausfuehren()
