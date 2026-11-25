"""Hilfe-Punkte mit Wirkung auf Meldungen und Druck in Python (Gegenstück zu tests/methodik/test-hilfe-entnahme.R;
Sollwerte und Herleitungen dort): ratchet_threshold = 0 abgelehnt, Hinweise der PWR bei negativem Wert und bei
Überlauf, Zusatz der SWR-Zeile bei timing = "end"; dazu die statische Hilfeprüfung (tests/werkzeuge/doku/hilfe.py)."""
import contextlib
import io
import math
import os
import sys

import numpy as np
import pytest

import simlev as sl


def _hinweis(f, *a, **k):
    e = io.StringIO()
    with contextlib.redirect_stderr(e):
        r = f(*a, **k)
    return r, e.getvalue()


def test_ratchet_threshold_groesser_null():
    for v in (0, -1):
        with pytest.raises(Exception, match="ratchet_threshold"):
            sl.withdrawal_rule("ratchet", ratchet_threshold=v)
    sl.withdrawal_rule("ratchet", ratchet_threshold=1e-9)


def test_pwr_negativ_mit_hinweis():
    R = np.array([[1.05], [0], [1.05], [1.05], [1.05]])
    p, h = _hinweis(sl.withdrawal_perfect_rate, R, legacy=0.5)
    assert "1 Pfad(e) mit negativer PWR" in h
    assert p[0] == pytest.approx(-0.5 / (1.05 ** 3 + 1.05 ** 2 + 1.05) * 100, rel=1e-12)
    R2 = np.array([[1.05, 1.05], [1.02, 1.02], [0.97, 0.97], [1.04, 1.04], [1.05, 7.0]])
    p2, h2 = _hinweis(sl.withdrawal_perfect_rate, R2)
    assert h2 == ""
    r = [1.05, 1.02, 0.97, 1.04]
    soll = math.prod(r) / (1 + sum(math.prod(r[i:]) for i in range(4))) * 100
    assert p2[0] == pytest.approx(soll, rel=1e-12) and p2[1] == pytest.approx(soll, rel=1e-12)


def test_pwr_ueberlauf_na_mit_hinweis():
    R = np.array([[1e200, 1.05], [1e200, 1.05], [1e200, 1.05]])
    p, h = _hinweis(sl.withdrawal_perfect_rate, R)
    assert "1 Pfad(e) ohne PWR (NA)" in h
    assert math.isnan(p[0])
    assert p[1] == pytest.approx(1.05 ** 3 / (1.05 ** 3 + 1.05 ** 2 + 1.05) * 100, rel=1e-12)


def test_swr_zeile_zusatz():
    R = np.exp(np.random.default_rng(1).normal(0.04, 0.1, (20, 30)))
    a, _ = _hinweis(sl.withdrawal_simulation, R, sl.withdrawal_rule("constant", rate=4), start_value=1e6, inflation=2)
    b, _ = _hinweis(sl.withdrawal_simulation, R, sl.withdrawal_rule("constant", rate=4), start_value=1e6, inflation=2,
                    timing="end")
    za = [z for z in str(a).splitlines() if "SWR" in z]
    zb = [z for z in str(b).splitlines() if "SWR" in z]
    assert za and not any("jährlich, Jahresbeginn" in z for z in za)
    assert any("(jährlich, Jahresbeginn)" in z for z in zb)
    assert sl.summary(b)["timing"] == "end" and sl.summary(a)["frequency"] == "year"


def test_hilfe_statisch():
    # jede Funktion hat Hilfe in jeder ihrer Sprachen, Argumente gleich der Signatur, Julia-Signaturzeilen passen
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    sys.path.insert(0, os.path.join(root, "tests", "werkzeuge", "doku"))
    import hilfe
    K, reg = hilfe.inventar(root)
    assert hilfe.pruefe_statisch(root, K, reg, None) == []
