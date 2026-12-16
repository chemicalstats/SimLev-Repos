"""Reine Fälle WRA: Fonds-Wrapper (wrapper_config, wrapper_nav)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()
df = daten.mkdaten(1260, 2, 11)


@fall
def wra_nav_standard():
    s.wrapper_nav(df, s.wrapper_config(E["st"]))


@fall
def wra_nav_rebalancing():
    s.wrapper_nav(df, s.wrapper_config(E["st"], rebalance=E["rb"]))


ausfuehren()
