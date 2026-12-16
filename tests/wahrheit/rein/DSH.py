"""Reine Fälle DSH: Dashboard (export_dashboard) auf einem vorbereiteten Ergebnis"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()


@fall
def dsh_svg():
    s.export_dashboard(E["res"], os.path.join(ORT, "dsh_1.svg"))


@fall
def dsh_svg_steuer_gross():
    s.export_dashboard(E["res_steuer"], os.path.join(ORT, "dsh_2.svg"), width=20, height=12)


ausfuehren()
