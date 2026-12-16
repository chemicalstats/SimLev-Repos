"""Reine Fälle PLA: Planung (planning_goal, planning_lumpsum_vs_dca)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()
df = daten.mkdaten(2520, 2, 17)


@fall
def pla_ziel():
    import numpy as np
    u = np.array(daten.pm_folge(3000, 31)).reshape(1000, 3)
    s.planning_goal(1.0 + 0.02 + 0.15 * (u - 0.5) * np.array([0.5, 1.0, 1.5]), 10000, 20000, 10, contributions=100, n_sim=500, seed=1)


@fall
def pla_einmal_gegen_sparplan():
    s.planning_lumpsum_vs_dca(df, E["st"], amount=10000, months=12, horizon=5, step=6, cores=1)


ausfuehren()
