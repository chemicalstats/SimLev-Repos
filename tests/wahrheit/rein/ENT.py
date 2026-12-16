"""Reine Fälle ENT: Entnahme (withdrawal_rule mit jeder Regel, withdrawal_simulation mit jeder Renditequelle, Steuer
nach Abgeltung, Kirchensteuer mit Günstigerprüfung und Tarif, Einkommen, Laufzeit; withdrawal_max_rate,
withdrawal_horizon mit jeder Verteilung, withdrawal_cohorts, withdrawal_paths, withdrawal_perfect_rate). Bootstrap-
Pfade, Studien, Steuerprofile, Ergebnisse und Wrapper-Anteilswert kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402

E = eingaben()
df = daten.mkdaten(7560, 1, 23)
df["cpi"] = 100.0 * 1.0001 ** np.arange(len(df)); df["inf"] = 2.0; df["cape"] = 15.0 + 10.0 * (np.arange(len(df)) % 900) / 900.0
df["basis"] = 1.5
g = np.random.default_rng(5)
mat = 1.0 + g.normal(0.05, 0.15, (25, 40)).clip(-0.6, 1.0)
REGELN = ("constant", "percent", "vanguard", "guyton_klinger", "floor_ceiling", "clyatt", "ratchet", "endowment",
          "one_over_n", "vpw", "abw", "cape", "sensible", "hebeler")


@fall
def ent_simulation_konstant():
    x = s.withdrawal_cohorts(df, price="A1", years=20)
    s.withdrawal_simulation(x, s.withdrawal_rule("constant", rate=4), years=20)


@fall
def ent_hoechste_rate():
    x = s.withdrawal_cohorts(df, price="A1", years=20)
    s.withdrawal_max_rate(x, s.withdrawal_rule("percent", rate=4), years=20)


@fall
def ent_horizont():
    s.withdrawal_horizon("uniform", min=20, max=30)


@fall
def ent_kohorten():
    s.withdrawal_cohorts(df.rename(columns={"A1": "value"}), years=10)


@fall
def ent_jede_regel():
    x = s.withdrawal_cohorts(df, price="A1", years=20, cape="cape", inflation="cpi", step="year")
    for r in REGELN:
        s.withdrawal_simulation(x, s.withdrawal_rule(r))
    s.withdrawal_simulation(x, s.withdrawal_rule("vanguard", rate=5, ceiling=4, floor=2))
    s.withdrawal_simulation(x, s.withdrawal_rule("guyton_klinger", rate=5, cut=5, cpr_years=10, inflation_cap=6, skip_inflation=False, **{"raise": 5}))
    s.withdrawal_simulation(x, s.withdrawal_rule("ratchet", raise_=8, ratchet_threshold=1.2, ratchet_gap=2))
    s.withdrawal_simulation(x, s.withdrawal_rule("endowment", smoothing=50, min_real=20000, max_real=60000))
    s.withdrawal_simulation(x, s.withdrawal_rule("vpw", age=60, max_age=95, max_rate=12, stock_share=80))
    s.withdrawal_simulation(x, s.withdrawal_rule("abw", exp_return=3, fv=200000))
    s.withdrawal_simulation(x, s.withdrawal_rule("cape", cape_a=1.5, cape_b=0.4))
    s.withdrawal_simulation(x, s.withdrawal_rule("sensible", extra=20))
    s.withdrawal_simulation(x, s.withdrawal_rule("hebeler", smoothing=60, exp_return=4))
    s.withdrawal_simulation(x, s.withdrawal_rule("clyatt", floor95=90))
    s.withdrawal_simulation(x, s.withdrawal_rule("floor_ceiling", ceiling=10, floor=10))


@fall
def ent_renditequellen():
    s.withdrawal_simulation(mat, frequency="year", inflation=2, timing="end", keep_paths=3, gamma=1)
    s.withdrawal_simulation(np.repeat(mat, 4, axis=0) ** 0.25, frequency="quarter", inflation=np.full((100, 40), 1.005))
    s.withdrawal_simulation(E["lang_res"], years=5)
    s.withdrawal_simulation(E["lang_res"], periods=20, frequency="quarter", start_value=E["lang_res"])
    s.withdrawal_simulation([E["res"], E["res_steuer"]], frequency="month", years=2)
    s.withdrawal_simulation(E["studie_ent"], inflation="inf")
    s.withdrawal_simulation(E["studie_ent_q"], strategy="a", inflation=1.5, keep_paths=False)
    s.withdrawal_simulation(E["wnav"], years=10)


@fall
def ent_steuer_einkommen_laufzeit():
    x = s.withdrawal_cohorts(df, price="A1", years=20, base_rate="basis")
    s.withdrawal_simulation(x, tax=E["tp"], income={"start": 5, "end": 20, "amount": 10000})
    s.withdrawal_simulation(x, tax=E["tp_kirche_guenst"], partial_exemption=15, sale_cost=0.1, cost_basis=60, loss_carryforward=5000,
                            income=[{"start": 1, "end": 3, "amount": 5000}, {"start": 10, "amount": 12000}])
    s.withdrawal_simulation(x, tax=E["tp_tarif"], vorabpauschale=False, horizon=15)
    s.withdrawal_simulation(x, tax=E["tp_guenst_ohne"], horizon=s.withdrawal_horizon("normal", mean=15, sd=3, min=5, max=20))
    s.withdrawal_simulation(E["lang_res"], start_value=E["lang_res"], tax=E["tp"], years=5)
    s.withdrawal_simulation(E["lang_res"], start_value=E["lang_res_bar"], tax=E["tp"], years=5, base_rate=0.5)
    s.withdrawal_simulation(mat, tax=E["tp"], base_rate=np.full((25, 40), 2.0))


@fall
def ent_hoechste_rate_varianten():
    s.withdrawal_max_rate(mat, s.withdrawal_rule("constant"), success=0.9, lower=1, upper=10, tol=0.05)
    s.withdrawal_max_rate(mat, s.withdrawal_rule("guyton_klinger"), inflation=2, tax=E["tp"])
    s.withdrawal_max_rate(mat)


@fall
def ent_laufzeitverteilungen():
    s.withdrawal_horizon("fixed", years=25)
    s.withdrawal_horizon("discrete", years=[20, 25, 30], prob=[0.2, 0.5, 0.3])
    s.withdrawal_horizon("normal", mean=25, sd=5, min=10, max=40, seed=2)
    repr(s.withdrawal_horizon("triangular", min=15, max=35, mode=25))
    s.withdrawal_horizon("sample", years=[18, 22, 27, 31, 35])


@fall
def ent_kohorten_varianten():
    s.withdrawal_cohorts(df, price="A1", years=10, frequency="quarter", wrap=True, inflation="inf", inflation_type="rate_pa")
    s.withdrawal_cohorts(df, price="A1", periods=30, frequency="month", inflation="cpi", cape="cape", base_rate="basis")
    s.withdrawal_cohorts(E["lang_res"], years=5, step="year")
    s.withdrawal_cohorts(df, price="A1", years=12, inflation="cpi", inflation_type="level")


@fall
def ent_pfade():
    s.withdrawal_paths(E["boot_ent"], column="a")
    s.withdrawal_paths(E["boot_ent"], column="a", inflation="cpi", frequency="quarter", cape="cape")
    s.withdrawal_paths(E["boot_ent"], column="a", inflation="inf", frequency="month", start="2010-01-01")
    s.withdrawal_paths(E["boot_ent_alt"], column="a", inflation="cpi", inflation_type="level", dates=None)
    s.withdrawal_paths(E["boot_ent_alt"], column="a", inflation=2)
    s.withdrawal_paths(E["studie_ent"], inflation="cpi")
    s.withdrawal_paths(E["studie_ent"], strategy="a", inflation=2)
    s.withdrawal_paths([E["res"], E["res_steuer"]], frequency="month", inflation=1)


@fall
def ent_perfekte_rate():
    s.withdrawal_perfect_rate(mat)
    s.withdrawal_perfect_rate(mat[:, 0], legacy=0.5)
    s.withdrawal_perfect_rate(s.withdrawal_paths(E["boot_ent"], column="a", inflation="cpi"))


@fall
def ent_zusammenfassung():
    w = s.withdrawal_simulation(mat, inflation=2)
    repr(w); repr(w.summary()) if hasattr(w, "summary") else None


ausfuehren()
