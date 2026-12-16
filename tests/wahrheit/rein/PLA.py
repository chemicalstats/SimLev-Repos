"""Reine Fälle PLA: Planung (dca_plan in seinen Formen, planning_goal, planning_lumpsum_vs_dca mit Geldzins und
Simulationsargumenten). Strategie und Steuerprofil kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402

E = eingaben()
df = daten.mkdaten(2520, 2, 17)


@fall
def pla_ziel():
    u = np.array(daten.pm_folge(3000, 31)).reshape(1000, 3)
    s.planning_goal(1.0 + 0.02 + 0.15 * (u - 0.5) * np.array([0.5, 1.0, 1.5]), 10000, 20000, 10, contributions=100, n_sim=500, seed=1)


@fall
def pla_einmal_gegen_sparplan():
    s.planning_lumpsum_vs_dca(df, E["st"], amount=10000, months=12, horizon=5, step=6, cores=1)


@fall
def pla_sparplan_bausteine():
    repr(s.dca_plan(100, 1))
    s.dca_plan(value=250, span=3, days=[5, 20], unit="month", anchor="end", start="1925-02-01", skip=True)
    s.dca_plan(value=1000, span=1, unit="quarter", fill_deficits=True)
    s.dca_plan(value=5000, span=1, unit="year", drawdown="worth")


@fall
def pla_ziel_varianten():
    u = np.array(daten.pm_folge(2000, 33)).reshape(500, 4)
    r = 1.0 + 0.03 + 0.2 * (u - 0.5) * np.array([0.2, 0.6, 1.0, 1.4])
    repr(s.planning_goal(r, 50000, 80000, 8, n_grid=51, n_sim=300, seed=2))
    s.planning_goal(r[:, :1], 1000, 5000, 15, contributions=200, n_sim=200, seed=3)
    s.planning_goal(r, 100, 10000, 5, contributions=[1500, 1500, 1500, 1500, 1500], n_grid=11, n_sim=100, seed=4)


@fall
def pla_einmal_varianten():
    repr(s.planning_lumpsum_vs_dca(df, E["st"], amount=5000, months=6, horizon=3, step=12, cores=1, cash_rate=2))
    s.planning_lumpsum_vs_dca(df, E["st"], months=24, horizon=4, step=12, cores=1, sim_args={"tax": E["tp"], "rebalance": E["rb"]})


ausfuehren()
