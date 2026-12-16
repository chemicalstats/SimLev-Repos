"""Schutzcode des Kerns: Eingabeprüfungen, die keine Hülle auslöst (die Hüllen liefern immer passende Angaben),
direkt über die Python-Erweiterung erreicht.

- Vorbereitung der Engine (slk_sim_prepare.h): eine Anlage mit Signalstil braucht beide Signalreihen; fehlt eine,
  lehnt der Kern die Eingabe ab (sonst liest er eine fehlende Reihe).
- Monatsfolge des Kalenders (slc_gka_kal.cpp, sl_kal_seq_month): Schritt k höchstens 1e12 Monate bzw. Jahre dem Betrag
  nach; die Grenze selbst ist erlaubt.
- Engine (slk_sim_engine.h, setup_prepared): leere Tage oder keine Anlage lehnt schon die Prüfung vor der
  Vorbereitung ab.
- Engine: Stückzahl beim Kauf nicht mehr endlich (Abbruch an der Kaufstelle, nicht erst bei der Bewertung), Jahr ohne
  zvE im Tarifweg (keine Jahreszeile), Tarifparameter zu kurz (Eingabe abgelehnt).
- Kalender: interne Argumentprüfungen von sl_kal_asof (Längen < 0, über ctypes an der Erweiterung) und sl_kal_spalte
  (Rolle, Füllart außerhalb der Auswahl); Fenster je Zeile von sl_kal_fenster (Zeilen bzw. Kalendertage).
- Kleine C++-Probe ``schutz_kern.cpp`` (hier übersetzt, über ctypes geladen; die übrigen Kernfunktionen kommen aus der
  Erweiterung): ``prepare`` mit fehlenden Angaben bzw. ohne Signalreihe, ``Engine::setup`` ohne eine Ausgabereihe.

Aufrufe, die bei einem Fehler im Schutzcode den Prozess beenden könnten, laufen in einem eigenen Prozess.
"""
import contextlib
import ctypes
import io
import os
import subprocess
import sys
import sysconfig
import tempfile
import textwrap
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _ext

_PFAD = os.path.dirname(os.path.dirname(os.path.abspath(sl.__file__)))
GRENZE = 10 ** 12          # Betrag des Schritts in sl_kal_seq_month
MONAT, JAHR = 2, 4         # SL_KAL_MONAT, SL_KAL_JAHR (core/slc_gka_kal.h)


def _engine_args():
    """Argumente von _ext.sim_engine_run aus einer kleinen Simulation mit einer Signalanlage."""
    n = 60
    rng = np.random.default_rng(7)
    d = pd.DataFrame({"date": pd.bdate_range("2020-01-01", periods=n).date,
                      "A": 100 * np.cumprod(1 + rng.normal(0, 0.01, n)),
                      "kauf": rng.random(n) < 0.3, "verkauf": rng.random(n) < 0.3})
    st = sl.create_strategy(A=sl.asset_config(share=1.0, trading="signal", signal_buy="kauf",
                                              signal_sell="verkauf"))
    aufz = []
    orig = _ext.sim_engine_run

    def merke(*a):
        aufz.append(a)
        return orig(*a)
    _ext.sim_engine_run = merke
    try:
        sl.simulation(d, st, start_value=1000)
    finally:
        _ext.sim_engine_run = orig
    assert len(aufz) == 1, "Simulation ruft sim_engine_run nicht genau einmal"
    a = list(aufz[0])
    assert int(np.frombuffer(a[7], dtype=np.int32)[0]) == 1, "Anlage A ohne Signalstil"
    return a


def _mutiere(a, was):
    """Argumente mit einer fehlerhaften Angabe: sig_buy/sig_sell der Signalanlage fehlt, keine Tage, keine Anlage."""
    b = list(a)
    if was in ("sig_buy", "sig_sell"):
        b[3 if was == "sig_buy" else 4] = [None]
    elif was == "keine Tage":
        prep = list(b[0])
        prep[3] = None if prep[3] is None else np.zeros(0, dtype=np.int32)
        prep[4] = None if prep[4] is None else np.zeros(0, dtype=np.int32)
        b[0] = tuple(prep)
        b[1] = np.zeros(0)
        for i in (2, 3, 4, 5, 6, 15):
            if b[i] is not None:
                b[i] = [None if x is None else np.zeros(0) for x in b[i]]
    elif was == "keine Anlage":
        prep = list(b[0])
        prep[2] = np.zeros(0)
        b[0] = tuple(prep)
        for i in (2, 3, 4, 5, 6, 15):
            if b[i] is not None:
                b[i] = []
        b[7] = np.zeros(0, dtype=np.int32)
        b[8] = np.zeros(0)
    else:
        raise ValueError(was)
    return b


def _im_prozess(was):
    """sim_engine_run mit fehlerhafter Angabe in einem eigenen Prozess; -> (Ende, Ausgabe)."""
    code = textwrap.dedent("""
        import sys
        sys.path.insert(0, %r)
        import test_schutz as T
        from simlev import _ext
        a = T._mutiere(T._engine_args(), %r)
        try:
            _ext.sim_engine_run(*a)
            print("ERGEBNIS")
        except (ValueError, TypeError) as e:
            print("FEHLER", type(e).__name__, e)
        """ % (os.path.dirname(os.path.abspath(__file__)), was))
    env = dict(os.environ, PYTHONPATH=_PFAD + os.pathsep + os.environ.get("PYTHONPATH", ""),
               PYTHONDONTWRITEBYTECODE="1")
    r = subprocess.run([sys.executable, "-B", "-s", "-c", code], env=env, capture_output=True, text=True, timeout=300)
    return r.returncode, (r.stdout + r.stderr).strip()


@pytest.mark.parametrize("was", ["sig_buy", "sig_sell"])
def test_signalanlage_ohne_eine_signalreihe(was):
    rc, aus = _im_prozess(was)
    assert rc == 0, "Prozess endete mit %d ohne %s: %s" % (rc, was, aus[-300:])
    assert aus.startswith("FEHLER ValueError") and "Eingabe passt nicht" in aus, "ohne %s: %s" % (was, aus[-300:])


def test_signalanlage_vollstaendig_laeuft():
    out = _ext.sim_engine_run(*_engine_args())
    assert out[11] is None, "Engine meldet einen Fehler: %r" % (out[11],)


@pytest.mark.parametrize("was", ["keine Tage", "keine Anlage"])
def test_engine_leere_eingabe(was):
    rc, aus = _im_prozess(was)
    assert rc == 0, "Prozess endete mit %d (%s): %s" % (rc, was, aus[-300:])
    assert aus.startswith("FEHLER ValueError") and "Eingabe passt nicht" in aus, "%s: %s" % (was, aus[-300:])


@pytest.mark.parametrize("unit", [MONAT, JAHR])
@pytest.mark.parametrize("k", [GRENZE, -GRENZE])
def test_monatsfolge_grenze_erlaubt(k, unit):
    day = np.array([18000.0, 18031.0, np.nan])
    out = np.empty(3)
    _ext.slc_kal_seq_month(day, k, unit, out)
    assert np.isnan(out[2]) and np.isfinite(out[:2]).all()


@pytest.mark.parametrize("unit", [MONAT, JAHR])
@pytest.mark.parametrize("k", [GRENZE + 1, -GRENZE - 1])
def test_monatsfolge_ueber_grenze(k, unit):
    with pytest.raises(ValueError, match="kal_seq_month"):
        _ext.slc_kal_seq_month(np.array([18000.0]), k, unit, np.empty(1))


def test_monatsfolge_falsche_einheit():
    with pytest.raises(ValueError, match="kal_seq_month"):
        _ext.slc_kal_seq_month(np.array([18000.0]), 1, 3, np.empty(1))


# ── Engine: Überlauf beim Kauf, Jahr ohne zvE, Tarifparameter ───────────────

S_BUY_FEE, EV_NONFINITE = 2, 102   # Stelle .buy_with_fee (Kauf) und Ereigniscode (core/slk_sim_engine.h)


def _aufzeichnen(d, st, **kw):
    """Argumente von _ext.sim_engine_run aus sl.simulation(d, st, **kw); ein Fehler der Hülle nach dem Lauf zählt nicht."""
    aufz = []
    orig = _ext.sim_engine_run

    def merke(*a):
        aufz.append(a)
        return orig(*a)
    _ext.sim_engine_run = merke
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            sl.simulation(d, st, **kw)
    except ValueError:
        pass
    finally:
        _ext.sim_engine_run = orig
    assert len(aufz) == 1, "Simulation ruft sim_engine_run nicht genau einmal"
    return list(aufz[0])


def test_kauf_stueckzahl_unendlich_an_der_kaufstelle():
    # Kurs 1e-100, Startwert 1e300: der erste Kauf ergibt 1e400 Stück; der Kern bricht am ersten Tag an der Kaufstelle
    # ab (Stelle, Tag 1, Anlage 0, Code, Stückzahl), nicht erst bei der Bewertung des Tages (Stelle 0)
    d = pd.DataFrame({"date": pd.to_datetime(["2020-01-01", "2020-01-02"]).date, "A": [1e-100, 1e-100]})
    a = _aufzeichnen(d, sl.create_strategy(A=sl.asset_config(share=1.0)), start_value=1e300)
    err = _ext.sim_engine_run(*a)[11]
    assert err is not None and err[:4] == (S_BUY_FEE, 1, 0, EV_NONFINITE) and err[4] == float("inf"), err


def _tarif_args():
    d = pd.DataFrame({"date": pd.bdate_range("2021-01-04", "2022-12-30").date})
    d["A"] = np.linspace(100, 150, len(d))
    d["B"] = 100.0
    st = sl.create_strategy(A=sl.asset_config(share=0.5, tax_regime="capital_gains"), B=sl.asset_config(share=0.5))
    zve = pd.DataFrame({"year": [2021, 2022], "taxable_income": [40000.0, 50000.0]})
    with contextlib.redirect_stdout(io.StringIO()):
        a = _aufzeichnen(d, st, start_value=10000, liquidate=True,
                         tax=sl.tax_profile(base_rate=0, guenstigerpruefung=True, income=sl.income_tariff(zve)))
    assert np.asarray(a[14]).tolist() == [2021.0, 40000.0, 2022.0, 50000.0], "zvE je Jahr erwartet"
    assert len(a[13]) >= 7, "Tarifparameter erwartet"
    return a


def _tarifjahre(out):
    from simlev._sim_engine import _ROW_FIELDS
    rv = np.frombuffer(out[8], dtype=np.float64).reshape(-1, len(_ROW_FIELDS))
    return rv[:, 0].tolist(), rv[:, 1].tolist()


def test_tarifweg_jahr_ohne_zve():
    # Ohne zvE eines Jahres (alle Hüllen verlangen es für jedes Jahr) entsteht für dieses Jahr keine Jahreszeile;
    # der zvE wird nicht als 0 angesetzt
    a = _tarif_args()
    out = _ext.sim_engine_run(*a)
    assert out[11] is None and _tarifjahre(out) == ([2021.0, 2022.0], [40000.0, 50000.0])
    a[14] = np.array([2021.0, 40000.0])
    out = _ext.sim_engine_run(*a)
    assert out[11] is None and _tarifjahre(out) == ([2021.0], [40000.0])


@pytest.mark.parametrize("laenge", [1, 3, 6])
def test_tarifparameter_zu_kurz(laenge):
    a = _engine_args()
    a[13] = np.ones(laenge)
    with pytest.raises(ValueError, match="Eingabe passt nicht"):
        _ext.sim_engine_run(*a)


# ── Kalender: interne Argumentprüfungen, Fenster ──────────────────────────────

def _kern_c():
    """Die Erweiterung als C-Bibliothek (ctypes); ihre Symbole danach global (für die C++-Probe)."""
    return ctypes.CDLL(_ext.__file__, mode=os.RTLD_NOW | os.RTLD_GLOBAL)


@pytest.mark.parametrize("nt,nx", [(-1, 0), (0, -1)])
def test_kal_asof_laenge_negativ(nt, nx):
    c = _kern_c()
    c.sl_ctx_alloc.restype = ctypes.c_void_p
    c.sl_ctx_msg.restype = ctypes.c_char_p
    c.sl_ctx_msg.argtypes = c.sl_ctx_free.argtypes = [ctypes.c_void_p]
    c.sl_kal_asof.argtypes = [ctypes.c_void_p, ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64, ctypes.c_void_p,
                              ctypes.c_int, ctypes.c_void_p]
    cx = c.sl_ctx_alloc()
    assert cx
    try:
        t = np.array([1.0, 2.0])
        pos = np.zeros(1, dtype=np.int64)
        st = c.sl_kal_asof(cx, nt, t.ctypes.data, nx, t.ctypes.data, 0, pos.ctypes.data)
        assert st == 1 and c.sl_ctx_msg(cx).decode("utf-8") == "interner Fehler: kal_asof"   # SL_EARG
    finally:
        c.sl_ctx_free(cx)


@pytest.mark.parametrize("rolle,fuell", [(-1, 0), (3, 0), (0, -1), (0, 8)])
def test_kal_spalte_auswahl_ausserhalb(rolle, fuell):
    # Rollen 0 bis 2 (Kurs, Stufe, Ereignis), Füllarten 0 bis 7 (keine bis Null; core/slc_gka_kal.h)
    with pytest.raises(ValueError, match="interner Fehler: kal_spalte"):
        _ext.slc_kal_spalte(np.array([1.0, np.nan, 3.0]), rolle, fuell, np.empty(3))


def test_kal_spalte_auswahl_grenzen_erlaubt():
    for rolle, fuell in ((0, 0), (2, 7)):
        w = np.empty(3)
        _ext.slc_kal_spalte(np.array([1.0, 2.0, 3.0]), rolle, fuell, w)


def test_kal_fenster():
    # Erste Zeile des Fensters (1-basiert): modus 1 = Kalendertage (day[j] > day[i] - breite, die Grenze selbst nicht),
    # modus 0 = die letzten breite Zeilen
    day = np.array([0.0, 1.0, 2.0, 5.0, 6.0, 10.0])
    lo = np.zeros(6, dtype=np.int64)
    _ext.slc_kal_fenster(day, 1, 3.0, lo)
    assert lo.tolist() == [1, 1, 1, 4, 4, 6]
    _ext.slc_kal_fenster(day, 0, 3.0, lo)
    assert lo.tolist() == [1, 1, 1, 2, 3, 4]
    with pytest.raises(ValueError, match="kal_fenster"):
        _ext.slc_kal_fenster(day, 0, 0.5, lo)


# ── C++-Probe: prepare und Engine::setup mit fehlenden Angaben ──────────────

_KERN = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "core"))


@pytest.fixture(scope="module")
def probe():
    """Übersetzt schutz_kern.cpp gegen core/ (gemeinsame Bibliothek, Datei im Temp-Verzeichnis, nach dem Laden
    gelöscht) und lädt sie; fehlende Kernfunktionen kommen aus der zuvor global geladenen Erweiterung."""
    quelle = os.path.join(os.path.dirname(os.path.abspath(__file__)), "schutz_kern.cpp")
    assert os.path.isfile(os.path.join(_KERN, "slk_sim_engine.h")), "core/ nicht gefunden: " + _KERN
    cxx = (sysconfig.get_config_var("CXX") or "c++").split()
    fd, so = tempfile.mkstemp(suffix=".so", prefix="simlev_schutz_")
    os.close(fd)
    try:
        r = subprocess.run(cxx + ["-std=gnu++17", "-O0", "-fPIC", "-shared", "-ffp-contract=off", "-fno-fast-math",
                                  "-I", _KERN, "-o", so, quelle], capture_output=True, text=True, timeout=300)
        assert r.returncode == 0, "Probe nicht übersetzbar: " + (r.stdout + r.stderr)[-1500:]
        _kern_c()
        lib = ctypes.CDLL(so)
    finally:
        os.remove(so)
    return lib


def test_prepare_vollstaendig(probe):
    assert probe.schutz_prepare_angabe(0) == 0


@pytest.mark.parametrize("was", range(1, 16))
def test_prepare_angabe_fehlt(probe, was):
    # 1: keine Tage, 2: keine Anlage, 3 bis 15: ein Zeiger fehlt -> Rückgabe 1 (Angaben fehlen)
    assert probe.schutz_prepare_angabe(was) == 1


@pytest.mark.parametrize("style,was,rc", [(1, 0, 0), (1, 1, 1), (1, 2, 1), (0, 1, 0), (0, 2, 0)])
def test_prepare_signalreihe(probe, style, was, rc):
    # Signalstil ohne Kauf- oder Verkaufsreihe -> 1; ohne Signalstil dürfen die Reihen fehlen
    assert probe.schutz_prepare_signal(style, was) == rc


@pytest.mark.parametrize("fehlt,rc", [(0, 3), (1, 3), (2, 3), (3, 3), (4, 3), (5, 0)])
def test_setup_ausgabereihe_fehlt(probe, fehlt, rc):
    # fehlt eine der fünf Ausgabereihen (worth, money, flows, total, share) einer Anlage -> Rückgabe 3
    assert probe.schutz_setup_bericht(fehlt) == rc
