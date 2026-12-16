"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

Diese Datei enthält:
  nprocs()
  mem_avail()
  mem_self()
  par_probe()
  load_running()
  par_plan()
Hüllen im Modul simlev._ext: src/_ext_gpa.cpp (slc_load_running, slc_mem_avail, slc_mem_self, slc_nprocs,
  slc_par_plan, slc_par_probe); Rechnung in slc_gpa_prep.cpp, slc_gpa_prep.h (src/core/, Kopien von core/).
"""
from __future__ import annotations


from . import _ext


def nprocs():
    """Höchstwert für Parallelität (seit 1.6.4; ``cores`` und Kern-Threads): Zahl der nutzbaren Prozessoren,
    mindestens 1, aus dem Kern (``sl_nprocs``; eine Quelle für R, Python und Julia; unter Linux seit 1.7.0 höchstens
    die dem Prozess erlaubten: Affinität und aufgerundetes CPU-Kontingent der cgroup)."""
    return int(_ext.slc_nprocs())


def mem_avail():
    """Freier Arbeitsspeicher in Bytes laut System (-1 unbekannt; Kern ``sl_mem_avail``, seit 1.6.4)."""
    return float(_ext.slc_mem_avail())


def mem_self():
    """Arbeitsspeicher des eigenen Prozesses in Bytes (-1 unbekannt; Kern ``sl_mem_self``, seit 1.6.4)."""
    return float(_ext.slc_mem_self())


def par_probe(sys_=1, self_bytes=None):
    """Messzeit vor dem Plan (Kern ``sl_par_probe``): Start eines weiteren Laufs des Systems in Sekunden."""
    return float(_ext.slc_par_probe(int(sys_), mem_self() if self_bytes is None else float(self_bytes)))


def load_running():
    """Laufende Prozesse laut System einschließlich des eigenen (-1 unbekannt; Kern ``sl_load_running``, seit 1.6.4).
    """
    return float(_ext.slc_load_running())


def par_plan(n, unit_s, unit_bytes=0.0, sys_=1, nprocs_=None, max_runs=None, env=None, mem=None, self_bytes=None,
             running=None):
    """Planer für ``cores = "auto"`` (seit 1.6.4, Kern ``sl_par_plan``; gleiche Regel wie R ``.sl_par_plan``):
    ``(Läufe, Kern-Threads je Lauf)`` für ``n`` weitere Einheiten mit Rechenzeit ``unit_s`` (Sekunden) und
    Ergebnisgröße ``unit_bytes`` je Einheit. ``sys_`` 1 = Python (Fork-Prozess). ``nprocs_``, ``mem``, ``self_bytes``,
    ``running`` und ``env`` lassen sich für Proben der Regel vorgeben (Testschalter für andere Rechnergrößen und
    Fremdlast, nicht öffentlich); sonst Zahl der Prozessoren, freier Speicher laut System, Speicher des eigenen
    Prozesses, laufende Prozesse und ``SIMLEV_THREADS``."""
    np_ = nprocs() if nprocs_ is None else int(nprocs_)
    return tuple(_ext.slc_par_plan(int(sys_), np_, np_ if max_runs is None else int(max_runs),
                                   env_threads() if env is None else int(env), int(n), float(unit_s),
                                   float(unit_bytes), mem_avail() if mem is None else float(mem),
                                   mem_self() if self_bytes is None else float(self_bytes),
                                   load_running() if running is None else float(running)))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_lib import env_threads  # noqa: E402
