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
- Geprüfte Eingänge des Kerns ohne Bindung (über ctypes an der Erweiterung; die Aufrufer im Kern rufen die inneren
  Rechenfunktionen): je Eingang ein gültiger Aufruf und einer mit falscher Länge ("interner Fehler: …").

Aufrufe, die bei einem Fehler im Schutzcode den Prozess beenden könnten, laufen in einem eigenen Prozess.
"""
import contextlib
import ctypes
import io
import math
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


_WAECHTER = -12345.25      # Wächterwert hinter dem Ergebnisfeld der gewichteten Quantile


def _wq_probe(probe, x, w, p):
    """rv_wquantile über die Probe in ein Feld mit len(p) + 1 Plätzen (letzter = Wächter) -> (Rückgabe, Feld, Code)."""
    f = probe.schutz_wquantile
    f.restype = _I
    f.argtypes = [_I64, _P, _I64, _P, _I64, _P, _P, _P]
    x, w, p = _d(x), _d(w), _d(p)
    out = np.full(p.size + 1, _WAECHTER)
    code = ctypes.c_int(-7)
    rc = f(x.size, _z(x), w.size, _z(w), p.size, _z(p), _z(out), ctypes.byref(code))
    return rc, out, code.value


@pytest.mark.parametrize("fall", ["leer", "gleiche Gewichte", "Gewichte", "Gewichtssumme 0"])
def test_wquantile_schreibt_nur_np_werte(probe, fall):
    # Das Ergebnisfeld hat genau len(p) Plätze; der Kern füllt es zuerst mit NA und schreibt dahinter nichts. Sollwerte:
    # leer bzw. Gewichtssumme 0 -> NA; gleiche Gewichte -> Quantil Typ 7 (numpy "linear"); Gewichte (1, 1, 2) auf
    # (1, 2, 3): w~ = (1/4, 1/4, 1/2), r = (1/4, 1/2, 1), l = (0, 1/4, 1/2), n* = 1/(1/16 + 1/16 + 1/4) = 8/3, Median
    # a = (5/3) 0.5 / (8/3) = 5/16: Gewichte der Stellen clip((r - a) n*) - clip((l - a) n*) = (0, 1/2, 1/2) -> 2.5
    x, p = [1.0, 2.0, 3.0], [0.25, 0.5, 0.9]
    if fall == "leer":
        rc, out, code = _wq_probe(probe, [], [], p)
        assert np.isnan(out[:3]).all()
    elif fall == "gleiche Gewichte":
        rc, out, code = _wq_probe(probe, x, [2.0, 2.0, 2.0], p)
        np.testing.assert_allclose(out[:3], np.quantile(x, p), rtol=1e-15)
    elif fall == "Gewichte":
        rc, out, code = _wq_probe(probe, x, [1.0, 1.0, 2.0], [0.5])
        assert out[0] == pytest.approx(2.5, rel=1e-14)
        assert rc == 1 and code == 0 and out[1] == _WAECHTER
        return
    else:
        rc, out, code = _wq_probe(probe, x, [1.0, -1.0, 0.0], p)
        assert np.isnan(out[:3]).all()
    assert rc == 1 and code == 0
    assert out[3] == _WAECHTER


@pytest.mark.parametrize("w", [[1.0, -1.0], [2.0, -3.0], [0.0, -1.0]])
def test_wquantile_gewichtssumme_nicht_positiv(w):
    # Ungleiche Gewichte mit Summe <= 0: R's .wquantile endet mit NA (if (!(sum(w) > 0)) return(NA)); kein Fehler, kein
    # Fehlercode (Code 1 nur bei Summe NA)
    x, p = np.array([1.0, 2.0]), np.array([0.5, 0.9])
    r = np.full(4, 99.0)
    _ext.ent_wquantile(np.concatenate([x, np.asarray(w), p]), 2.0, 2.0, 2.0, r)
    assert np.isnan(r[:2]).all() and r[2] == 0.0 and r[3] == 0.0


# ── Geprüfte Eingänge des Kerns ohne Bindung (über ctypes an der Erweiterung) ───────────────────────────────────────
# Die Aufrufer im Kern rufen die inneren Rechenfunktionen slc_* ohne Längenprüfung; die Eingänge sl_* mit Kontext und
# Längen gehören zur C-Schnittstelle. Je Eingang ein gültiger Aufruf (bekannter Wert bzw. Gegenprobe) und ein Aufruf
# mit falscher Länge (SL_EARG, Text "interner Fehler: <funktion>: ...").

_P, _I64, _I = ctypes.c_void_p, ctypes.c_int64, ctypes.c_int
SL_EARG = 1


def _sl(name, *argtypes):
    """Kernfunktion name der Erweiterung mit Rückgabe int und den Argumenttypen (erstes Argument der Kontext)."""
    c = _kern_c()
    c.sl_ctx_alloc.restype = _P
    c.sl_ctx_msg.restype = ctypes.c_char_p
    c.sl_ctx_msg.argtypes = c.sl_ctx_free.argtypes = [_P]
    f = getattr(c, name)
    f.restype = _I
    f.argtypes = [_P] + list(argtypes)

    def ruf(*a):
        """-> (Status, Text des Kontexts bzw. None)"""
        cx = c.sl_ctx_alloc()
        assert cx
        try:
            st = f(cx, *a)
            return st, (c.sl_ctx_msg(cx).decode("utf-8") if st != 0 else None)
        finally:
            c.sl_ctx_free(cx)
    return ruf


def _d(v):
    return np.ascontiguousarray(np.asarray(v, dtype=np.float64))


def _z(a):
    return a.ctypes.data


def _ref(x):
    return ctypes.byref(x)


def test_eingang_cop_valid():
    f = _sl("sl_cop_valid", _I, _I, _I64, _P, _P)
    v = ctypes.c_int(-1)
    par = _d([0.5, 4.0])
    assert f(2, 0, 2, _z(par), _ref(v)) == (0, None) and v.value == 1         # t-Copula (Familie 2), rho 0.5, nu 4
    par2 = _d([1.5, 4.0])
    assert f(2, 0, 2, _z(par2), _ref(v)) == (0, None) and v.value == 0        # rho außerhalb (-1, 1)
    assert f(2, 0, 1, _z(par), _ref(v)) == \
        (SL_EARG, "interner Fehler: sl_cop_valid: par hat 1 statt mindestens 2 Werte")


def test_eingang_r_pow_rec():
    f = _sl("sl_r_pow_rec", _I64, _P, _I64, _P, _I64, _P, _P)
    x, y, out, nw = _d([2.0, 3.0, -4.0]), _d([2.0, 3.0]), np.zeros(3), ctypes.c_int64(-1)
    assert f(3, _z(x), 2, _z(y), 3, _z(out), _ref(nw)) == (0, None)
    assert out.tolist() == [4.0, 27.0, 16.0] and nw.value == 0                   # y mit Recycling wie R
    assert f(3, _z(x), 2, _z(y), 2, _z(out), _ref(nw)) == (SL_EARG, "interner Fehler: sl_r_pow_rec: out hat 2 statt "
                                                                    "mindestens 3 Werte")


def test_eingang_garch11_unpack():
    f = _sl("sl_garch11_unpack", _I, _I64, _P, _I64, _P)
    th, par = _d([0.001, np.log(2e-6), -2.0, 0.3, 1.5]), np.zeros(5)
    assert f(1, 5, _z(th), 5, _z(par)) == (0, None)
    e = np.exp(th[2:])
    a2, ag2, b = e / (1 + e.sum())                                               # (alpha/2, (alpha + gamma)/2, beta)
    np.testing.assert_allclose(par, [0.001, 2e-6, 2 * a2, b, 2 * ag2 - 2 * a2], rtol=1e-13)
    assert f(1, 4, _z(th), 5, _z(par)) == (SL_EARG, "interner Fehler: sl_garch11_unpack: theta hat 4 statt 5 Werte")


def test_eingang_hmm_fb():
    f = _sl("sl_hmm_fb", _I64, _I, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _P, _P)
    T, K = 4, 2
    Bm = np.array([[0.2, 0.6], [0.5, 0.3], [0.1, 0.9], [0.7, 0.2]])            # T x K
    Am = np.array([[0.9, 0.1], [0.3, 0.7]])                                    # Zeile = von
    p0 = _d([0.6, 0.4])
    B, A = _d(Bm.ravel(order="F")), _d(Am.ravel(order="F"))
    al, be, ga, xi, cs, tmp = (np.zeros(8), np.zeros(8), np.zeros(8), np.zeros(4), np.zeros(4), np.zeros(2))
    assert f(T, K, 8, _z(B), 4, _z(A), 2, _z(p0), 8, _z(al), 8, _z(be), 8, _z(ga), 4, _z(xi), _z(cs), _z(tmp)) == \
        (0, None)
    # skalierter Vorwärts-Rückwärts-Schritt als Gegenprobe
    a = np.zeros((T, K)); b = np.ones((T, K)); c = np.zeros(T)
    v = p0 * Bm[0]; c[0] = v.sum(); a[0] = v / c[0]
    for t in range(1, T):
        v = (a[t - 1] @ Am) * Bm[t]; c[t] = v.sum(); a[t] = v / c[t]
    for t in range(T - 2, -1, -1):
        b[t] = Am @ (Bm[t + 1] * b[t + 1]) / c[t + 1]
    g = a * b; g /= g.sum(axis=1, keepdims=True)
    x = sum(np.outer(a[t], Bm[t + 1] * b[t + 1]) * Am / c[t + 1] for t in range(T - 1))
    np.testing.assert_allclose(al, a.ravel(order="F"), rtol=1e-13)
    np.testing.assert_allclose(be, b.ravel(order="F"), rtol=1e-13)
    np.testing.assert_allclose(ga, g.ravel(order="F"), rtol=1e-13)
    np.testing.assert_allclose(xi, x.ravel(order="F"), rtol=1e-13)
    np.testing.assert_allclose(cs, c, rtol=1e-13)
    assert f(T, K, 7, _z(B), 4, _z(A), 2, _z(p0), 8, _z(al), 8, _z(be), 8, _z(ga), 4, _z(xi), _z(cs), _z(tmp)) == \
        (SL_EARG, "interner Fehler: sl_hmm_fb: B hat 7 statt 8 Werte")


def test_eingang_stationaere_verteilung():
    # P zeilenweise "von" (0.9 0.1; 0.2 0.8), spaltenweise abgelegt: pi = (2/3, 1/3); beide Eingänge gleich
    ex = _sl("sl_markov_stat_exact", _I, _I64, _P, _P, _P)
    st = _sl("sl_msgarch_stat", _I, _I64, _P, _P)
    P, p1, p2, g = _d([0.9, 0.2, 0.1, 0.8]), np.zeros(2), np.zeros(2), ctypes.c_int(-1)
    assert ex(2, 4, _z(P), _z(p1), _ref(g)) == (0, None) and g.value == 1
    np.testing.assert_allclose(p1, [2 / 3, 1 / 3], rtol=1e-14)
    assert st(2, 4, _z(P), _z(p2)) == (0, None) and p2.tobytes() == p1.tobytes()
    assert ex(2, 3, _z(P), _z(p1), _ref(g)) == (SL_EARG, "interner Fehler: sl_markov_stat_exact: P hat 3 statt 4 Werte")
    assert st(2, 5, _z(P), _z(p2)) == (SL_EARG, "interner Fehler: sl_msgarch_stat: P hat 5 statt 4 Werte")


def _ms_pack():
    return _sl("sl_msgarch_pack", _I, _I, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P)


def test_eingang_msgarch_pack_unpack():
    pack = _ms_pack()
    unpack = _sl("sl_msgarch_unpack", _I, _I, _I64, _P, _P, _P, _P, _P, _I64, _P)
    om, al, be, ga = _d([1e-6, 4e-6]), _d([0.05, 0.1]), _d([0.9, 0.8]), _d([0.04, -0.02])
    P = _d([0.97, 0.05, 0.03, 0.95])
    th = np.zeros(10)                                                          # 4 K + K (K - 1) mit GJR
    assert pack(2, 1, _z(om), 2, _z(al), 2, _z(be), 2, _z(ga), 4, _z(P), 10, _z(th)) == (0, None)
    o2, a2, b2, g2, P2 = np.zeros(2), np.zeros(2), np.zeros(2), np.zeros(2), np.zeros(4)
    assert unpack(2, 1, 10, _z(th), _z(o2), _z(a2), _z(b2), _z(g2), 4, _z(P2)) == (0, None)
    for u, v in ((o2, om), (a2, al), (b2, be), (g2, ga), (P2, P)):
        np.testing.assert_allclose(u, v, rtol=1e-12)                           # Umkehrung
    assert pack(2, 1, _z(om), 1, _z(al), 2, _z(be), 2, _z(ga), 4, _z(P), 10, _z(th)) == \
        (SL_EARG, "interner Fehler: sl_msgarch_pack: alpha hat 1 statt 2 Werte")
    assert unpack(2, 1, 9, _z(th), _z(o2), _z(a2), _z(b2), _z(g2), 4, _z(P2)) == \
        (SL_EARG, "interner Fehler: sl_msgarch_unpack: theta hat 9 statt 10 Werte")
    assert unpack(1001, 1, 10, _z(th), _z(o2), _z(a2), _z(b2), _z(g2), 4, _z(P2)) == \
        (SL_EARG, "interner Fehler: sl_msgarch_unpack: K = 1001 außerhalb [1, 1000]")


def test_eingang_msgarch_uncvar():
    # P mit gleichen Zeilen: Regime unabhängig, E[h_k] = (om_k + al_k V) / (1 - be_k), V = Mittel der E[h_k] = 3e-5
    f = _sl("sl_msgarch_uncvar", _I, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _I64, _P, _P, _P)
    P, pi = _d([0.5, 0.5, 0.5, 0.5]), _d([0.5, 0.5])
    om, al, be, ga = _d([1e-6, 4e-6]), _d([0.05, 0.1]), _d([0.9, 0.8]), _d([0.0, 0.0])
    H0, V, ok = np.zeros(4), ctypes.c_double(0), ctypes.c_int(-1)
    a = (2, 4, _z(P), 2, _z(pi), 2, _z(om), 2, _z(al), 2, _z(be), 2, _z(ga), 4, _z(H0), _ref(V), _ref(ok))
    assert f(*a) == (0, None) and ok.value == 1
    np.testing.assert_allclose(H0, [2.5e-5, 2.5e-5, 3.5e-5, 3.5e-5], rtol=1e-12)
    assert V.value == pytest.approx(3e-5, rel=1e-12)
    b = list(a); b[3] = 1
    assert f(*b) == (SL_EARG, "interner Fehler: sl_msgarch_uncvar: pi hat 1 statt 2 Werte")


def test_eingang_r_colsums_idx():
    # colMeans(x[c(1, 3, 3), ]) einer 4 x 3-Matrix ohne Kopie (Schrittweiten 1 und 4)
    f = _sl("sl_r_colsums_idx", _I64, _I64, _I64, _P, _I64, _I64, _I64, _P, _I64, _I, _I, _P)
    x = _d(1.0 + 0.5 * np.arange(12))
    idx, out = np.ascontiguousarray([0, 2, 2], dtype=np.int64), np.zeros(3)
    assert f(4, 3, 12, _z(x), 1, 4, 3, _z(idx), 0, 0, 1, _z(out)) == (0, None)
    assert out.tolist() == x.reshape(3, 4).T[[0, 2, 2]].mean(axis=0).tolist()
    assert f(4, 3, 11, _z(x), 1, 4, 3, _z(idx), 0, 0, 1, _z(out)) == \
        (SL_EARG, "interner Fehler: sl_r_colsums_idx: x hat 11 statt 12 Werte")


def test_eingang_r_rowsums_cols():
    f = _sl("sl_r_rowsums_cols", _I64, _I64, _I64, _I64, _P, _I, _I, _P)
    c0, c1 = _d([1.0, 2.0, 3.0]), _d([0.5, np.nan, 1.5])
    cols, out = (ctypes.c_void_p * 2)(_z(c0), _z(c1)), np.zeros(3)
    assert f(3, 2, 2, 3, cols, 1, 0, _z(out)) == (0, None) and out.tolist() == [1.5, 2.0, 4.5]   # na.rm = TRUE
    assert f(3, 2, 1, 3, cols, 1, 0, _z(out)) == \
        (SL_EARG, "interner Fehler: sl_r_rowsums_cols: cols hat 1 statt 2 Werte")


def test_eingang_r_dist1():
    f = _sl("sl_r_dist1", _I64, _I64, _I64, _P, _I64, _I64, _I, ctypes.c_double, _P, _P)
    x = _d([0.0, 3.0, 1.0, 0.0, 4.0, 1.0])                                     # Zeilen (0, 0), (3, 4), (1, 1)
    w, d = ctypes.c_int(0), ctypes.c_double(0)                                 # w = 1 nur bei nicht endlichen Werten
    assert f(3, 2, 6, _z(x), 1, 0, 1, 2.0, _ref(w), _ref(d)) == (0, None) and d.value == 5.0 and w.value == 0
    assert f(3, 2, 5, _z(x), 1, 0, 1, 2.0, _ref(w), _ref(d)) == \
        (SL_EARG, "interner Fehler: sl_r_dist1: x hat 5 statt 6 Werte")


def test_obergrenzen_der_rechenarten():
    # Zahl der Tests der p-Wert-Korrektur höchstens 1e8 (Laufzeit der harmonischen Summe), Markenzahl und Mindestzahl
    # der Achsenteilung höchstens 2^31 - 1 (werden zu Ganzzahlen); an der Grenze rechnet der Kern
    import re
    from simlev import _pz_ueb as Z
    from simlev._iau_svg import r_pretty
    p = [0.01, 0.02]
    np.testing.assert_allclose(Z._of_p_adjust(p, "bonferroni", 1e8), [1.0, 1.0])
    for m in (1e8 + 1, math.nan):
        with pytest.raises(ValueError, match=re.escape("interner Fehler: rv_op_19: par[0] = ")):
            Z._of_p_adjust(p, "BY", m)
    with pytest.raises(ValueError, match=re.escape("interner Fehler: rv_op_19: par[0] = 100000001 außerhalb (-Inf, 1e8]")):
        Z._of_p_adjust(p, "BY", 1e8 + 1)
    assert len(r_pretty(0.0, 1.0, 5, min_n=1)) == 6
    with pytest.raises(ValueError, match=re.escape("interner Fehler: rv_svix: par[3] = 2147483648 außerhalb (-Inf, 2^31 - 1]")):
        r_pretty(0.0, 1.0, 2 ** 31)
    with pytest.raises(ValueError, match=re.escape("interner Fehler: rv_svix: par[4] = 2147483648 außerhalb (-Inf, 2^31 - 1]")):
        r_pretty(0.0, 1.0, 5, min_n=2 ** 31)



# Nicht endliche Werte an Stellen, die der Kern in Ganzzahlen wandelt oder auf Gleichheit zaehlt: Die Huellen
# uebergeben dort Laengen und geprueft ganzzahlige Tage; der Kern lehnt den Wert ab, statt zu haengen (NaN ist nie
# sich selbst gleich) oder eine Ganzzahl ueberlaufen zu lassen.
@pytest.mark.parametrize("wert", [float("nan"), float("inf"), -float("inf")])
def test_haeufigste_laenge_nicht_endlich(wert):
    with pytest.raises(Exception, match="interner Fehler: rv_boot: x nicht endlich"):
        _ext.boo_mode_len(np.array([3.0, wert, 3.0]), np.empty(1))


def test_haeufigste_laenge_gleichstand_kleinste():
    out = np.empty(1)
    _ext.boo_mode_len(np.array([5.0, 3.0, 5.0, 3.0, 7.0]), out)
    assert out[0] == 3.0


@pytest.mark.parametrize("wert", [float("nan"), float("inf"), -float("inf"), 1e300])
@pytest.mark.parametrize("stelle", [0, 2])
def test_starttermine_tag_nicht_endlich(wert, stelle):
    tage = np.array([18262.0, 18263.0, 18264.0]); tage[stelle] = wert
    x = np.concatenate([tage, np.array([100.0, 101.0, 102.0])])
    with pytest.raises(Exception, match="interner Fehler: rv_ofps: Tag nicht endlich"):
        _ext.pla_ls_start_dates(x, 3.0, 1.0, 18300.0, np.empty(7))


@pytest.mark.parametrize("wert", [float("inf"), -float("inf"), 1e300, float("nan")])
def test_monatstabelle_jahr_nicht_endlich(wert):
    x = np.array([0.01, 0.02, wert, 2020.0, 1.0, 2.0])
    with pytest.raises(Exception):
        _ext.dsh_monthly(x, 2.0, 1.0, np.empty(13))


@pytest.mark.parametrize("wert", [float("nan"), float("inf"), -float("inf"), 1e300, 0.0, 5.0])
@pytest.mark.parametrize("feld", ["land", "zeile"])
def test_ret_pooled_index_nicht_gueltig(wert, feld):
    land = np.array([1.0, 1.0]); zeile = np.array([1.0, 2.0])
    (land if feld == "land" else zeile)[0] = wert
    with pytest.raises(Exception, match="interner Fehler: ret_pooled"):
        _ext.slc_ret_pooled(np.array([1.01, 1.02, 0.99, 1.0]), 4, land, zeile, np.array([0], dtype=np.int64),
                            np.array([1], dtype=np.int32), None, np.empty(2), np.empty(2))
