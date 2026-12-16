"""Reine Fälle STU: Studien (bootstrap_study, bootstrap_study_metrics, sensitivity_grid, sensitivity_leverage, sensitivity_rebalancing)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()
df = daten.mkdaten(1260, 2, 7)


@fall
def stu_bootstrap_stationaer():
    s.bootstrap_study(df, E["boot_cfg"], method="stationary", n=40, strategies={"S": E["st"]}, seed=3, cores=1)


@fall
def stu_kennzahlen():
    s.bootstrap_study_metrics(E["res"])


@fall
def stu_sensitivity_grid():
    s.sensitivity_grid(df, E["st"], {"rebalance.unit": ["month", "year"]}, sim_args=E["sim_args"], cores=1)


@fall
def stu_sensitivity_leverage():
    s.sensitivity_leverage(df[["date", "A1"]], "A1", leverages=[1, 2, 3], rate=1, expense=0.5, cores=1)


@fall
def stu_sensitivity_rebalancing():
    s.sensitivity_rebalancing(df, E["st"], frequencies={"m": ["month", 1], "q": ["quarter", 1]}, cores=1)


ausfuehren()
