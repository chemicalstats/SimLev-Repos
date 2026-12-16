"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

* globaler Zustand G: ``bytearray(32)`` in diesem Modul, mit ``threading.Lock``; beim Laden und
  mit ``simlev_seed(None)`` aus Uhrzeit (ns), Prozessnummer und Zähler;
* Kindprozess (seit 1.7.0): G merkt sich die Prozessnummer, unter der er gesetzt wurde, und ob er aus einem festen
  Startwert stammt (``simlev_seed(s)``). Wird G in einem anderen Prozess benutzt (Fork, z. B. ``multiprocessing``,
  ``os.fork``) und stammt er nicht aus einem festen Startwert, setzt :func:`_global_check` dort zuerst einen neuen
  Zustand wie ``simlev_seed(None)``; nach ``simlev_seed(s)`` bleiben alle Kinder gleich und wiederholbar;

Diese Datei enthält: _LOCK, _G, _COUNTER, _PID, _FEST, _entropy_state(), next_seed(), streams(), state_hex(),
  _count(), sample(), pooled_draw(), _apply(), pnorm(), qnorm(), lgamma(), pt(), check_seed(), Stream(),
  resolve_seed(), main_stream()  Hauptstrom einer zufälligen Funktion: ``Stream(resolve_seed(seed, fn))``,
  _global_check(), _with_state(), _draw().
Hüllen im Modul simlev._ext: src/_ext_gsp.cpp (slc_lgamma, slc_pnorm, slc_pt_mt, slc_qnorm); src/_ext_gzu.cpp
  (slc_pooled_draw, slc_sample, slc_seed, slc_seed31, slc_seed_entropy, slc_streams); Rechnung in slc_gzu_rng.cpp,
  slc_gzu_sample.cpp (src/core/, Kopien von core/).
"""
from __future__ import annotations

import os
import threading
import time

import numpy as np

from . import _ext

__all__ = ["simlev_seed", "streams", "next_seed", "state_hex", "sample", "check_seed", "Stream", "resolve_seed",
           "main_stream"]


_LOCK = threading.RLock()
_G = bytearray(32)
_COUNTER = [0]


_PID = [os.getpid()]   # Prozessnummer, unter der G gesetzt wurde (seit 1.7.0)
_FEST = [False]        # G aus einem festen Startwert (simlev_seed(s))


def _entropy_state(buf):
    _COUNTER[0] += 1
    pid = os.getpid()
    if buf is _G:
        _PID[0] = pid
        _FEST[0] = False
    _ext.slc_seed_entropy(buf, time.time_ns() & 0xFFFFFFFFFFFFFFFF, pid & 0xFFFFFFFFFFFFFFFF,
                          _COUNTER[0] & 0xFFFFFFFFFFFFFFFF)


with _LOCK:
    _entropy_state(_G)


def simlev_seed(seed=None):
    """Zufallszustand von SimLev setzen.

    Setzt den globalen Zufallszustand der C-Bibliothek von SimLev. Mit einer ganzen Zahl entsteht ein
    reproduzierbarer Zustand; ohne Argument (oder mit ``None``) ein neuer Zustand aus Uhrzeit, Prozessnummer und
    einem Zähler, der nicht reproduzierbar ist (wie R ohne ``set.seed()``). Beim Laden des Pakets geschieht
    dasselbe.

    Args:
        seed: ganze Zahl mit |seed| < 2^53 oder ``None`` (neuer, nicht reproduzierbarer Zustand).

    Returns:
        ``seed``, unsichtbar.

    Details:
        Der Zufallszustand von SimLev ist unabhängig von ``set.seed()`` und ``.Random.seed``; er wird in R, Python
        und Julia gleich gesetzt und liefert dort bei gleichem ``seed`` und gleicher Aufruffolge bitgleiche
        Ziehungen. Generator ist xoshiro256** (Blackman, Vigna 2021) mit SplitMix64-Seeding (Steele, Lea, Flood
        2014); unabhängige Ströme je Einheit entstehen durch Sprünge um 2^128 Schritte.

        Die zufälligen Funktionen von SimLev (Argument ``seed``, z. B. ``bootstrap()``, ``bootstrap_study()``,
        ``scenario_copula()``, ``regime_hmm()``) ziehen aus diesem Zustand:

        - Mit ``seed = None`` zieht ein Aufruf **genau einmal** einen Startwert k aus dem globalen Zustand (ganze
          Zahl von 0 bis 2^31 - 1) und rechnet dann wie mit ``seed = k``. ``bootstrap()`` und
          ``bootstrap_study()`` legen k unter ``$seed`` ab; damit lässt sich das Ergebnis wiederholen. Nach
          ``simlev_seed(s)`` ist daher auch eine Folge von Aufrufen mit ``seed = None`` reproduzierbar.
          Ausnahmen: ``regime_hmm()`` mit ``n_start < 2`` und ``param_search()`` mit ``method = "grid"`` ziehen
          keinen Startwert; der globale Zustand bleibt dann unverändert.
        - Mit ``seed = s`` bleibt der globale Zustand unberührt.
        - Funktionen mit ``cores`` geben jedem Pfad einen eigenen Strom (Sprung um 2^128 je Pfad); das Ergebnis
          hängt nicht von ``cores`` oder ``chunk_size`` ab.
        - ``set.seed()``, ``RNGkind()`` und ``.Random.seed`` wirken auf SimLev nicht; SimLev liest, setzt und
          löscht ``.Random.seed`` nie.
        - Kindprozesse (seit 1.7.0): Ein Fork (``os.fork()``, ``multiprocessing`` mit der Startart ``fork``) kopiert
          den Zustand. SimLev erkennt das Kind an der Prozessnummer: Stammt der Zustand vom Laden des Pakets oder
          aus ``simlev_seed()`` ohne Argument, setzt das Kind vor dem ersten Zug einen eigenen neuen Zustand; Kinder
          ohne Startwert ziehen so verschiedene Zahlen. Nach ``simlev_seed(s)`` im Elternprozess bleiben alle Kinder
          gleich und wiederholbar (jedes zieht wie der Elternprozess). Verschiedene und wiederholbare Kinder: im
          i-ten Kind ``seed = Basis + i`` übergeben oder zu Beginn ``simlev_seed(Basis + i)`` rufen. Serielle Läufe
          ändert das nicht. Mit den Startarten ``spawn`` und ``forkserver`` lädt das Kind SimLev neu und hat einen
          eigenen Zustand aus Uhrzeit, Prozessnummer und Zähler, auch nach ``simlev_seed(s)`` im Elternprozess.

    Literatur:
        Blackman, D., Vigna, S. (2021). Scrambled linear pseudorandom number generators. *ACM Transactions on
        Mathematical Software* 47(4), Art. 36.

        Steele, G. L., Lea, D., Flood, C. H. (2014). Fast splittable pseudorandom number generators. *Proceedings
        OOPSLA 2014*, 453–472.

    Hinweise (Python):
        Der Zustand wird in R, Python und Julia gleich gesetzt und liefert dort bei gleichem ``seed`` und gleicher
        Aufruffolge bitgleiche Ziehungen. Generator ist xoshiro256** (Blackman, Vigna 2021) mit
        SplitMix64-Seeding (Steele, Lea, Flood 2014); unabhängige Ströme je Einheit entstehen durch
        Sprünge um 2^128 Schritte.

    Beispiel::

        import simlev
        x = [0.010, -0.020, 0.015, 0.003, -0.007, 0.012, -0.004, 0.009, 0.002, -0.011, 0.006, 0.001]
        y = [0.004, -0.006, 0.011, -0.002, 0.001, 0.008, -0.009, 0.005, 0.003, -0.004, 0.002, 0.000]
        simlev.simlev_seed(42); s1 = simlev.sharpe_test(x, y, method="bootstrap", B=50, ppy=52)
        simlev.simlev_seed(42); s2 = simlev.sharpe_test(x, y, method="bootstrap", B=50, ppy=52)
        print(s1.equals(s2))   # True: dieselbe Aufruffolge nach demselben simlev_seed()
    """
    if seed is None:
        with _LOCK:
            _entropy_state(_G)
    else:
        s = check_seed(seed, "simlev_seed")
        with _LOCK:
            _ext.slc_seed(_G, s)
            _PID[0] = os.getpid()
            _FEST[0] = True
    return seed


def next_seed():
    """Nächster Startwert aus G (0 ... 2^31 - 1); G rückt um eine Ausgabe vor."""
    _global_check()
    with _LOCK:
        return _ext.slc_seed31(_G)


def streams(stream, n):
    """Ströme je Einheit U_i = J^i(S_0), i = 1 ... n (Liste von :class:`Stream`)."""
    base = stream if isinstance(stream, Stream) else Stream(stream)
    n = int(n)
    if n < 0:
        raise ValueError("Ströme: Anzahl negativ")
    buf = bytearray(32 * n)
    if n:
        _ext.slc_streams(bytearray(base.state), buf)
    return [Stream(state=buf[32 * i:32 * (i + 1)]) for i in range(n)]


def state_hex(stream=None):
    """Zustand als 4 Hex-Wörter (Gleichlauf, Prüfung)."""
    if stream is None:
        _global_check()
        with _LOCK:
            b = bytes(_G)
    else:
        b = bytes(stream.state)
    return ["%016x" % v for v in np.frombuffer(b, dtype=np.uint64)]


def _count(n):
    if isinstance(n, bool) or not isinstance(n, (int, np.integer, float)) or not (0 <= n <= 2 ** 52) or n != int(n):
        raise ValueError("interner Fehler: n muss eine ganze Zahl >= 0 sein")
    return int(n)


def sample(n, size=None, replace=False, prob=None, stream=None):
    """Stichprobe aus 1 ... n (wie R's ``sample.int``); Ergebnis ``int32``."""
    n = _count(n)
    size = n if size is None else _count(size)
    pr = None if prob is None else np.ascontiguousarray(prob, dtype=np.float64)
    out = np.empty(size, dtype=np.int32)
    _with_state(stream, _ext.slc_sample, out, n, bool(replace), pr)
    return out


def pooled_draw(nr, cw, L, nper, n, stream=None):
    """Länderblöcke von ``bootstrap_pooled`` im Kern (seit 1.6.5; ``sl_pooled_draw``): Land und Zeile
    je Periode und Pfad als int64-Felder (nper x n), dieselben Züge wie die Schleife bis 1.6.4."""
    nper, n = int(nper), int(n)
    c = np.empty(nper * n, dtype=np.int32)
    r = np.empty(nper * n, dtype=np.int32)
    _with_state(stream, _ext.slc_pooled_draw, c, r, np.ascontiguousarray(nr, dtype=np.int64),
                np.ascontiguousarray(cw, dtype=np.float64), float(L), nper, n)
    return (np.ascontiguousarray(c.reshape(n, nper).T, dtype=np.int64),
            np.ascontiguousarray(r.reshape(n, nper).T, dtype=np.int64))


# ── Verteilungen (Parameter skalar) ─────────────────────────────────────────

def _apply(fn, x, *par):
    a0 = np.asarray(x, dtype=np.float64)
    a = np.ascontiguousarray(a0)            # ascontiguousarray macht aus einer Zahl ein 1-D-Feld
    out = np.empty_like(a)
    fn(a.reshape(-1), out.reshape(-1), *par)
    return out.reshape(a0.shape) if a0.ndim else float(out.reshape(-1)[0])   # Zahl bleibt Zahl


# ── Startwert, Ströme, Ziehung auf dem Zustand ───────────────────────────────────

def check_seed(seed, fn="simlev_seed"):
    """Seed prüfen: ganze Zahl mit ``|seed| < 2**53`` wie R (``int``, NumPy-Ganzzahl oder ganzzahliger ``float``,
    kein ``bool``; Länge 1 wie Einzelwert). Seit 1.6.4 ohne Eingabewert in der Meldung und
    wie R auch ``42.0`` (bis 1.6.3 nur ``int``); mit dem Namen ``fn`` der Funktion (Baustein
    ``ut1.seed``; bis dahin "seed: ganze Zahl erwartet") und ohne ``OverflowError`` bei ``10**400``."""
    import math
    from ._ipr_pruefen import _to_float, chk_scalar, chk_stop
    seed = chk_scalar(seed)
    ok = isinstance(seed, (int, float, np.integer, np.floating)) and not isinstance(seed, (bool, np.bool_)) and \
        math.isfinite(_to_float(seed)) and float(seed) == math.trunc(float(seed)) and abs(float(seed)) < 2 ** 53
    if not ok:
        chk_stop("ut1.seed", fn)
    return int(seed)


class Stream:
    """Zufallsstrom (32 Byte Zustand). ``Stream(seed)`` wie ``simlev_seed(seed)``, aber eigenständig."""

    __slots__ = ("state",)

    def __init__(self, seed=None, state=None):
        self.state = bytearray(32)
        if state is not None:
            self.state[:] = bytes(state)
        else:
            _ext.slc_seed(self.state, check_seed(seed))

    def hex(self):
        return state_hex(self)


def resolve_seed(seed, fn="simlev_seed"):
    """``None`` -> :func:`next_seed`, sonst geprüft (G bleibt unberührt; ``fn`` für die Meldung)."""
    return next_seed() if seed is None else check_seed(seed, fn)


def main_stream(seed, fn="simlev_seed"):
    """Hauptstrom einer zufälligen Funktion: ``Stream(resolve_seed(seed, fn))``."""
    return Stream(resolve_seed(seed, fn))


def _global_check():
    if _in_unit():
        raise RuntimeError("interner Fehler: globaler Zufallszustand in paralleler Einheit")
    if not _FEST[0] and _PID[0] != os.getpid():   # seit 1.7.0: Kindprozess ohne festen Startwert
        with _LOCK:
            if not _FEST[0] and _PID[0] != os.getpid():
                _entropy_state(_G)


def _with_state(stream, fn, *args):
    """``fn(Zustand, *args)`` mit dem Zustand von ``stream`` bzw. dem globalen Zustand unter der Sperre (seit 1.6.3
    eine Fassung für _draw, sample und _boo_lib_models._run)."""
    if stream is None:
        _global_check()
        with _LOCK:
            fn(_G, *args)
    else:
        fn(stream.state, *args)


def _draw(fn, stream, n, *par, dtype=np.float64):
    out = np.empty(_count(n), dtype=dtype)
    _with_state(stream, fn, out, *par)
    return out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ils_lib import _in_unit  # noqa: E402
