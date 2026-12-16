"""Reine Fälle DSH: Dashboard (export_dashboard und die Zeichnung des Ergebnisses in jedem Stil, mit Vergleich,
eigenen Farben und Fenster) auf vorbereiteten Ergebnissen; Dateien nur im Ausgabeordner des Laufs."""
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


@fall
def dsh_stile():
    p = E["res"].plot(); repr(p); p.svg[:10]
    E["res"].plot(style="compact", width=800)
    E["res"].plot(style="custom", panels=["perf", "drawdown", "monthly", "correlation", "comparison"], compare=E["res_vergleich"],
                  colors={"primary": "red", "secondary": "#336699", "grid": "3"}, rolling_window=0.5)
    E["res"].plot(style="custom", panels=["distribution", "rolling", "stats"])
    E["res_steuer"].plot(compare=E["res_vergleich"], height=900)
    s.export_dashboard(E["res"], os.path.join(ORT, "dsh_3.svg"), style="compact", compare=E["res_vergleich"])


ausfuehren()
