#!/usr/bin/env python3
"""Eigenschaftstests von SimLev (Gesetze ohne Sollwert, über die Python-Fassung).

Aufruf aus der Repo-Wurzel, mit LC_ALL=C.UTF-8:

    python3 tests/eigenschaften/run.py [--kurz | --voll] [--nur GRUPPE ...] [--id ID ...] [--liste] [--still]

--kurz (Standard) wenige Startwerte, --voll alle; --nur wählt Gruppen (Dateiname ohne .py, z. B. engine steuer),
--id einzelne Eigenschaften; --liste druckt die angemeldeten Eigenschaften als Tabelle (Tabulator getrennt: id,
Gruppe, gilt, Verweis, Quelle, Felder, Bausteine, Gesetz) und rechnet nichts; --still zeigt nur Zeilen, die nicht OK sind.

Gruppen sind die Module tests/eigenschaften/<gruppe>.py (alle *.py außer gemeinsam.py, run.py und _*).
Ergebnis je Eigenschaft: OK, ERWARTET (bekannt verletzt, Verweis), VERSTOSS (unerwartet verletzt oder Ausnahme),
MANGEL (Voraussetzung fehlt), BEHOBEN (erwartet verletzt, aber erfüllt: Verweis prüfen). Ende 1 bei VERSTOSS.

Python: ist die C-Erweiterung in python/ an Ort und Stelle gebaut, wird python/ vorangestellt; sonst gilt
PYTHONPATH bzw. das installierte simlev.
"""
from __future__ import annotations

import argparse
import glob
import importlib
import os
import sys
import time
import traceback

sys.dont_write_bytecode = True          # kein __pycache__ im Repository
HIER = os.path.dirname(os.path.abspath(__file__))
WURZEL = os.path.normpath(os.path.join(HIER, "..", ".."))
_PY = os.path.join(WURZEL, "python")
if glob.glob(os.path.join(_PY, "simlev", "_ext*.so")) or glob.glob(os.path.join(_PY, "simlev", "_ext*.pyd")):
    sys.path.insert(0, _PY)
sys.path.insert(0, HIER)

import gemeinsam as G  # noqa: E402

AUSGENOMMEN = {"gemeinsam", "run"}


def gruppen_finden() -> list[str]:
    out = []
    for p in sorted(glob.glob(os.path.join(HIER, "*.py"))):
        n = os.path.splitext(os.path.basename(p))[0]
        if n in AUSGENOMMEN or n.startswith("_"):
            continue
        out.append(n)
    return out


def laden(namen: list[str]) -> dict:
    """Lädt die Gruppenmodule; {datei: (modul, [Eigenschaft])}."""
    out = {}
    for n in namen:
        vor = len(G.angemeldet())
        m = importlib.import_module(n)
        neu = G.angemeldet()[vor:]
        bu = getattr(m, "BUCHSTABE", None)
        gr = getattr(m, "GRUPPE", n)
        if not bu:
            raise SystemExit(f"{n}.py: BUCHSTABE fehlt")
        for e in neu:
            e.gruppe = gr
            if not e.id.startswith(bu + "-"):
                raise SystemExit(f"{n}.py: {e.id} passt nicht zum Buchstaben {bu}")
        out[n] = (m, neu)
    ids = [e.id for _, es in out.values() for e in es]
    doppelt = sorted({i for i in ids if ids.count(i) > 1})
    if doppelt:
        raise SystemExit(f"doppelte Kennungen: {', '.join(doppelt)}")
    return out


def ausfuehren(e: G.Eigenschaft, kurz: bool) -> tuple[str, G.Kontext, float, str]:
    k = G.Kontext(e=e, kurz=kurz)
    t0 = time.perf_counter()
    fehler = ""
    try:
        e.funktion(k)
        if not k.abweichungen and k.vergleiche_n == 0:
            fehler = "keine Prüfung ausgeführt"
    except G.Mangel as m:
        return "MANGEL", k, time.perf_counter() - t0, str(m)
    except Exception:  # noqa: BLE001
        fehler = "Ausnahme: " + traceback.format_exc(limit=6).strip().replace("\n", "\n      ")
    dt = time.perf_counter() - t0
    if fehler:
        return "VERSTOSS", k, dt, fehler
    if k.abweichungen:
        return ("ERWARTET" if e.gilt == "erwartet" else "VERSTOSS"), k, dt, ""
    return ("BEHOBEN" if e.gilt == "erwartet" else "OK"), k, dt, ""


def kurztext(s: str, n: int = 90) -> str:
    s = " ".join(s.split())
    return s if len(s) <= n else s[: n - 1] + "…"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--kurz", action="store_true", help="wenige Startwerte (Standard)")
    g.add_argument("--voll", action="store_true", help="alle Startwerte, auch Eigenschaften nur für --voll")
    ap.add_argument("--nur", nargs="+", metavar="GRUPPE", default=None)
    ap.add_argument("--id", nargs="+", metavar="ID", default=None)
    ap.add_argument("--liste", action="store_true")
    ap.add_argument("--still", action="store_true")
    a = ap.parse_args(argv)
    kurz = not a.voll

    alle = gruppen_finden()
    namen = alle
    if a.nur:
        unbekannt = [n for n in a.nur if n not in alle]
        if unbekannt:
            print(f"unbekannte Gruppe(n): {', '.join(unbekannt)}; vorhanden: {', '.join(alle)}", file=sys.stderr)
            return 2
        namen = a.nur
    if os.environ.get("LC_ALL") != "C.UTF-8":
        print("Hinweis: LC_ALL ist nicht C.UTF-8", file=sys.stderr)
    geladen = laden(namen)

    if a.liste:
        print("id\tgruppe\tgilt\tverweis\tquelle\tfelder\tbausteine\tgesetz")
        for n, (_, es) in geladen.items():
            for e in es:
                f = ", ".join(f"{k}: {v.text()}" for k, v in e.felder.items())
                print("\t".join([e.id, e.gruppe, e.gilt, e.verweis, e.quelle, f, ", ".join(e.bausteine), e.gesetz]))
        return 0

    zaehler = {s: 0 for s in ("OK", "ERWARTET", "VERSTOSS", "MANGEL", "BEHOBEN")}
    zeiten = []
    gefunden = set()
    t_alle = time.perf_counter()
    for n, (_, es) in geladen.items():
        t_g = time.perf_counter()
        zg = {s: 0 for s in zaehler}
        for e in es:
            if a.id and e.id not in a.id:
                continue
            gefunden.add(e.id)
            if e.nur_voll and kurz:
                continue
            st, k, dt, info = ausfuehren(e, kurz)
            zaehler[st] += 1
            zg[st] += 1
            if a.still and st == "OK":
                continue
            v = f" [{e.verweis}]" if st in ("ERWARTET", "BEHOBEN") else ""
            vh = f" max {k.max_verhaeltnis:.2g}·Schranke" if k.max_verhaeltnis > 0 and st == "OK" else ""
            print(f"{st:<9} {e.id:<6} {dt:6.2f} s  {kurztext(e.gesetz, 70)}{v}{vh}")
            if st in ("VERSTOSS", "ERWARTET", "MANGEL"):
                if info:
                    print(f"      {info}")
                for ab in k.abweichungen[:3]:
                    fall = f" ({ab.fall})" if ab.fall else ""
                    print(f"      {ab.feld}{fall}: {kurztext(ab.text, 150)}")
                if len(k.abweichungen) > 3:
                    print(f"      … {len(k.abweichungen) - 3} weitere")
            for t in k.notizen[:3]:
                print(f"      Notiz: {kurztext(t, 150)}")
        zeiten.append((n, time.perf_counter() - t_g, zg))
    if a.id:
        fehlt = [i for i in a.id if i not in gefunden]
        if fehlt:
            print(f"unbekannte Kennung(en): {', '.join(fehlt)}", file=sys.stderr)
            return 2
    gesamt = time.perf_counter() - t_alle
    print()
    print(f"Zusammenfassung ({'--kurz' if kurz else '--voll'}):")
    for n, dt, zg in zeiten:
        teile = ", ".join(f"{s} {c}" for s, c in zg.items() if c)
        print(f"  {n:<14} {dt:7.1f} s   {teile or '–'}")
    teile = ", ".join(f"{s} {c}" for s, c in zaehler.items())
    print(f"  {'gesamt':<14} {gesamt:7.1f} s   {sum(zaehler.values())} Eigenschaften: {teile}")
    return 1 if zaehler["VERSTOSS"] else 0


if __name__ == "__main__":
    sys.exit(main())
