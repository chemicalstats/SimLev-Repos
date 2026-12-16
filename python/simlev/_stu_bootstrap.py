"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale (Gegenstück zu ``r/R/stu_bootstrap.R``).

- :func:`bootstrap_study` – Strategien auf Bootstrap-Pfaden auswerten
- :func:`bootstrap_study_metrics` – Standard-Kennzahlen einer Simulation

Diese Datei enthält: _quantile7(), _rel_dates(), SimLevBootstrapStudy(), SummarySimLevBootstrapStudy(),
  _path_frame(), _sim_call(), _anniv_ends(), _result_index(), _CHUNK_KENNUNG, _chunk_stem(), _chunk_kenndaten(),
  _chunk_meldung(), _chunk_tmp_weg(), _chunk_pruefen(), _logical_fill(), _wq_meldung(), _cat_summary_study(),
  _DARK3, _plot_study().
"""
from __future__ import annotations

import contextlib
import io
import math
import os
import pickle
import time
import warnings
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._sim_base import _study_scope  # Prüf-Cache je Studie (seit 1.5.1)
from . import _gzu_lib as _sl_gzu, _gmo_lib_linalg as _sl_gmo
from ._r.rlist import RList
from ._ipr_pruefen import _match_arg
from ._ipr_pruefen import _e5_choice
from ._gnu_data_prep import _to_date
from ._ipr_pruefen import chk_date1, chk_int1, chk_msg, chk_name1, chk_nofactor, chk_scalar, chk_stop, chk_choice
from ._gnu_util import _stats
from . import _ext as _cext
from ._gnu_util import _fmt1
from ._ueb_util import _is_strategy
from ._gnu_util import _message
from ._kon_util import _unique as _uniq

__all__ = ["bootstrap_study_metrics", "bootstrap_study", "SimLevBootstrapStudy", "SummarySimLevBootstrapStudy"]

from ._gnu_util import _quiet


def _quantile7(x, probs):
    """``stats::quantile(x, probs, names = FALSE, type = 7)``."""
    st = _stats()
    r = st.quantile(np.asarray(x, dtype=np.float64), np.atleast_1d(np.asarray(probs, dtype=np.float64)),
                    names=False, type=7)
    return np.asarray(r, dtype=np.float64).ravel()


def _rel_dates(d):
    """datetime64[D]-Array → int-Tage seit 1970."""
    a = np.asarray(d).astype("datetime64[D]")
    return a.astype(np.int64)


@_quiet
def bootstrap_study_metrics(res):
    """Standard-Kennzahlen für :func:`bootstrap_study` (benannter Vektor).

    Fasst ein Ergebnis von ``simulation()`` zu einem benannten Kennzahlenvektor zusammen. Standardwert des
    Arguments ``metrics`` von ``bootstrap_study()``, ``sensitivity_grid()``, ``sensitivity_rebalancing()`` und
    ``sensitivity_leverage()``; eigene Kennzahlfunktionen müssen ebenfalls ein ``SimLevResult`` entgegennehmen und
    einen benannten numerischen Vektor liefern.

    Args:
        res: ``SimLevResult`` aus ``simulation()``.

    Returns:
        Benannter numerischer Vektor mit

        - cagr, ttwror: CAGR und annualisierte TTWROR als Anteil (0.05 = 5 Prozent). Mit Sparplan (Einzahlungen
          nach dem Starttag, ``res["external_flows"]``) ist ``cagr`` die geldgewichtete Jahresrendite (XIRR, siehe
          ``simulation()``), ``ttwror`` die zeitgewichtete.
        - final_value: Endwert des Depots (Währungseinheiten).
        - max_drawdown, avg_drawdown: Maximaler und mittlerer Drawdown (Mittel über Zeilen mit Drawdown > 0), als
          positiver Anteil.
        - dd_q50, dd_q90: Median und 90-Prozent-Quantil der Drawdowns über alle Zeilen, als Anteil.
        - ulcer_index: Ulcer Index (Drawdowns als Anteil).
        - longest_drawdown: Längste Drawdown-Phase in Zeilen der Daten.
        - sharpe, sortino, calmar, omega: Kennzahlen aus ``res["statistics"]``, wie in ``simulation()`` berechnet.
        - mean, sd, skewness, kurtosis, lpm, hpm: Momente und partielle Momente der Renditen je Zeile aus
          ``res["statistics"]``.
        - taxes: Gezahlte Steuern gesamt (Währungseinheiten; 0 ohne Steuerbericht).
        - trades: Käufe plus Verkäufe je Jahr, summiert über alle Assets.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        res = simlev.simulation(d, simlev.create_strategy(aktien=simlev.asset_config(asset_class="etf")))
        print(simlev.bootstrap_study_metrics(res))
    """
    from ._sim_result import SimLevResult
    if not (isinstance(res, SimLevResult) or (isinstance(res, RList) and "SimLevResult" in getattr(res, "r_class", ()))):
        chk_stop("klasse", "bootstrap_study_metrics", "res", "simulation()")   # seit 1.6.4
    s = _res_get(res, "statistics", {})
    worth = np.asarray(_res_get(res, "worth"), dtype=np.float64)
    tr = _res_get(res, "tax_report")
    taxes = _get(tr, "total_taxes_paid") if tr is not None else None

    def flach(v):
        if v is None:
            return np.zeros(0)
        if isinstance(v, Mapping):
            vals = [np.asarray(x, dtype=np.float64).ravel() for x in v.values() if x is not None]
            return np.concatenate(vals) if vals else np.zeros(0)
        return np.asarray(v, dtype=np.float64).ravel()

    # seit 1.7.0 im Kern (stu_study_dq): Quantile der Drawdowns, Käufe plus Verkäufe
    dd = np.asarray(_res_get(res, "drawdowns"), dtype=np.float64).ravel()
    b, sl = flach(_res_get(res, "buys")), flach(_res_get(res, "sells"))
    dq = np.empty(4)
    x_study_dq = np.ascontiguousarray(np.asarray(np.concatenate([dd, b, sl]), dtype=np.float64).ravel())
    _cext.stu_study_dq(x_study_dq, float(dd.size), float(b.size), float(sl.size), dq)
    if dq[3] != 0:   # NA/NaN: Fehler von quantile wie bisher
        _quantile7(dd, [0.5, 0.9])

    items = [("cagr", _res_get(res, "cagr")), ("ttwror", _res_get(res, "ttwror")), ("final_value", worth[-1]),
             ("max_drawdown", _get(s, "max_drawdown")), ("avg_drawdown", _get(s, "average_drawdown")),
             ("dd_q50", dq[0]), ("dd_q90", dq[1]), ("ulcer_index", _get(s, "ulcer_index")),
             ("longest_drawdown", _get(s, "longest_drawdown")), ("sharpe", _get(s, "sharpe")),
             ("sortino", _get(s, "sortino")), ("calmar", _get(s, "calmar")), ("omega", _get(s, "omega")),
             ("mean", _get(s, "mean")), ("sd", _get(s, "sd")), ("skewness", _get(s, "skewness")),
             ("kurtosis", _get(s, "kurtosis")), ("lpm", _get(s, "lpm")), ("hpm", _get(s, "hpm")),
             ("taxes", 0.0 if taxes is None else taxes),
             ("trades", dq[2])]
    items = [(k, float(v)) for k, v in items if v is not None]
    return pd.Series([v for _, v in items], index=[k for k, _ in items], dtype=np.float64)


# ═══════════════════════════════════════════════════════════════════════════
# bootstrap_study()
# ═══════════════════════════════════════════════════════════════════════════

class SimLevBootstrapStudy(RList):
    """Ergebnis von :func:`bootstrap_study` (R-Klasse ``SimLevBootstrapStudy``)."""

    r_class = ("SimLevBootstrapStudy",)

    def summary(self, metrics=("cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"),
                probs=(0.05, 0.25, 0.5, 0.75, 0.95)):
        return _summary_study(self, metrics=metrics, probs=probs)

    def format(self) -> str:
        head = _sp("SimLev Bootstrap-Studie '%s': %d Pfade, Strategien: %s, %d Ergebniszeilen, %.1f s\n",
                   self["method"], int(self["n_paths"]), ", ".join(self["strategies"]), len(self["results"]),
                   float(self["elapsed"]))
        return _strip1(head + _cat_summary_study(self.summary()))


class SummarySimLevBootstrapStudy(RList):
    """Zusammenfassung einer Bootstrap-Studie (R-Klasse ``summary.SimLevBootstrapStudy``)."""

    r_class = ("summary.SimLevBootstrapStudy",)

    def format(self) -> str:
        return _strip1(_cat_summary_study(self))


def _path_frame(P, date_col, burn_in: int):
    """Pfad als interner Rahmen ``_Frame`` (seit 1.6.5): Spalte date und die Pfadspalten, umgewandelt wie
    ``_to_frame`` eine Tabelle ``DataFrame({"date": dates, **Pfad})`` umwandelt, ohne die ersten ``burn_in`` Zeilen."""
    from ._sim_base import _Frame
    from ._kon_sim_base import _column
    names = ["date"] + [str(c) for c in P.columns]
    cols, kinds = {"date": date_col[1][burn_in:].copy()}, {"date": date_col[0]}
    for nm, c in zip(names[1:], P.columns):
        k, a = _column(P[c])
        cols[nm], kinds[nm] = a[burn_in:], k
    # seit 1.7.0: jede Pfadzeile ist ein Handelstag (filled alle False, wie _pfad_filled)
    nr = len(cols["date"])
    return _Frame(names, cols, kinds, pd.DataFrame({nm: np.zeros(nr, dtype=bool) for nm in names[1:]}, columns=names[1:]))


def _sim_call(df, strategy, args):
    """``simulation()`` mit den aufgelösten sim_args (R: ``.sim_call``)."""
    from ._sim_blocks import _sim_call as call
    return call(df, strategy, args)


def _anniv_ends(dates, frequency, who=None):
    from ._ent_withdrawal import _anniv_ends as _ae
    return _ae(dates, frequency, who)


def _result_index(res):
    from ._aus_withdrawal import result_index
    return result_index(res)


# Chunk-Dateien von bootstrap_study(chunk_dir) (seit 1.6.3 je Sprache; R: .chunk_stem, .chunk_pruefen): Stamm
# chunk_<Nr>_seed<Seed>[_<keep_returns>][_keep<k>], Kennung R "_r.rds", Python "_py.pkl" (pickle), Julia "_jl.bin";
# bis 1.6.2 "<Stamm>.rds" in allen Sprachen. Liegt zu einem Chunk ohne eigene Datei eine fremde oder alte vor: Fehler
# (gleiche Meldung in R, Python und Julia).
_CHUNK_KENNUNG = (".rds", "_r.rds", "_py.pkl", "_jl.bin")


def _chunk_stem(ci, seed, keep_returns, keep_paths):
    return "chunk_%05d_seed%d%s%s" % (ci, int(seed), ("_" + keep_returns) if keep_returns != "none" else "",
                                      ("_keep%d" % int(keep_paths)) if keep_paths > 0 else "")


def _chunk_kenndaten(setup, method, ids, specs, dates, burn_in, keep_returns, keep_paths, keep_aux, chunk_size):
    """Seit 1.7.0 (R: ``.chunk_kenndaten``): Kenndaten des Laufs für eine Zwischendatei als ein Text (Verfahren, Zahl
    der Pfade, chunk_size, Pfadlänge, Daten, Parameter je Kombination, Pfade des Chunks mit Kombination und Gewicht,
    Daten der Pfadzeilen, burn_in, keep_*, Strategien); Zahlen mit 17 signifikanten Stellen."""
    def g(v):
        a = np.atleast_1d(np.asarray(v, dtype=object)).ravel()
        return ",".join("%.17g" % float(z) if isinstance(z, (int, float, bool, np.number, np.bool_)) else str(z)
                        for z in a)
    ret = np.asarray(setup["ex"]["ret"], dtype=np.float64)
    ids = np.asarray(ids, dtype=np.int64)
    par = [";".join("%s=%s" % (k, g(v)) for k, v in p.items()) for p in setup["base_p"]]
    dd = np.asarray(dates)
    teile = ["simlev-chunk-1", str(method), str(int(setup["n_paths"])), g(chunk_size), str(int(setup["n_out"])),
             "%dx%d" % ret.shape, g(ret[0, :]), g(ret[-1, :]), *par, ",".join(str(int(i)) for i in ids),
             ",".join(str(int(c)) for c in np.asarray(setup["combo_of_path"])[ids - 1]),
             g(np.asarray(setup["weights"], dtype=np.float64)[ids - 1]), str(dd[0]), str(dd[-1]), str(int(float(burn_in))),
             str(keep_returns), str(keep_paths), ",".join(map(str, keep_aux or [])), ",".join(specs.keys())]
    return "|".join(teile)


def _chunk_meldung(datei):
    return chk_msg("m.chunk_fremd", datei)


def _chunk_tmp_weg(d, eigen, fn):
    """Seit 1.6.5 (R ``.chunk_tmp_weg``): verwaiste Zwischendateien ``<Chunk-Datei>.tmp<Prozessnummer>`` der
    eigenen Sprache vor dem Rechnen entfernen, mit Hinweis."""
    import re
    pat = re.compile(r"^chunk_.*" + re.escape(eigen) + r"\.tmp[0-9]+$")
    f = sorted(x for x in os.listdir(d) if pat.match(x))
    k = 0
    for x in f:
        try:
            os.remove(os.path.join(d, x))
            k += 1
        except OSError:
            pass
    if k:
        _message(chk_msg("b1.chunk_tmp", fn, k))
    return k


def _chunk_pruefen(d, n_chunks, seed, keep_returns, keep_paths, eigen):
    for ci in range(1, n_chunks + 1):
        st = _chunk_stem(ci, seed, keep_returns, keep_paths)
        if os.path.exists(os.path.join(d, st + eigen)):
            continue
        for k in _CHUNK_KENNUNG:
            if k != eigen and os.path.exists(os.path.join(d, st + k)):
                _stop(_chunk_meldung(st + k))


@_quiet
@_study_scope
def bootstrap_study(data, config, method="stationary", n=1000, strategies=None, *, params=None, ess=False,
                    ess_grid=None, path_length=None, dates=None, start="2000-01-01", burn_in=0,
                    sim_args=None, metrics=bootstrap_study_metrics, benchmark=None, chunk_dir=None, keep_paths=0,
                    keep_returns=("none", "year", "quarter", "month"), keep_aux=None, max_tries=10, chunk_size=25,
                    seed=None, cores="auto", progress=True):
    """Strategien auf Bootstrap-Pfaden auswerten.

    Erzeugt Bootstrap-Pfade wie ``bootstrap()``, berechnet je Pfad die Signale, simuliert alle Strategien mit
    ``simulation()`` auf DEMSELBEN Pfad (Common Random Numbers, gepaarter Vergleich) und speichert nur Kennzahlen.
    Pfade werden nach der Auswertung verworfen; der Speicherbedarf ist daher unabhängig von ``n``. Entspricht der
    Pipeline aus '06 Bootstraps' (Chunks, Parallelisierung), ohne die Pfade zwischenzuspeichern.

    Reihen ohne Schwankung (seit 1.7.0):
        Läufe (Strategie und Pfad) ohne Sharpe Ratio (Pfad ohne Schwankung) nennt ein Sammelhinweis mit ihrer Zahl.

    Args:
        data: DataFrame oder Matrix mit den in ``config`` genannten Spalten (Index-Spalten als Brutto-Renditen je
            Zeile oder, bei ``input = "prices"``, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile ist ein
            Simulationsschritt ("Tag"); eine Datumsspalte ``date`` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne ``dates``) und die Kalendertage je Zeile der Hebelprodukte (ohne ``days``); ``vol_unit = "days"`` setzt sie voraus.
        config: Objekt aus ``bootstrap_config()``.
        method: Verfahren (Standard ``"stationary"``, seit 1.7.0 auch in ``bootstrap()``, bis 1.6.6 dort ``"raw"``). In
            Klammern die Einträge von ``params``, die das Verfahren verwendet:

            - "raw": IID-Zeilen-Bootstrap (Efron 1979); zerstört Zeitabhängigkeit (Nullmodell): ruhige und unruhige
            Phasen gehen verloren. Keine Parameter. Bis 1.6.6 der Standard von ``bootstrap()``.
            - "block": Moving Block Bootstrap (Künsch 1989) (``block_length``)
            - "circular": Circular Block Bootstrap (Politis & Romano 1992) (``block_length``)
            - "stationary": Stationärer Bootstrap (Politis & Romano 1994), geometrisch verteilte Blöcke (``L``)
            - "wild": Wild Bootstrap mit gemeinsamem Gewicht je Zeile für alle Reihen (``wild_type``); erhält die
              Chronologie
            - "regime": Volatilitätsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilität des
              Referenzindex (``n_regimes``, ``vol_window``); die obere Grenze des obersten Regimes ist um 1e-10
              erhöht, damit die größte Volatilität dazugehört. Die rollierende Volatilität der ersten Zeile ist 0 (ein Wert, also die kleinste Volatilität); die ersten ``vol_window`` - 1 Zeilen (bei ``vol_unit = "days"`` die Zeilen, deren Fenster vor dem ersten Datum beginnt) rechnen mit einem kürzeren Fenster ab der ersten Zeile. Die Übergangsmatrix zählt die Regimewechsel mit
              Laplace-Glättung 0,1 je Feld. Jeder Pfad beginnt in einem Regime aus der stationären Verteilung der
              Übergangsmatrix (Regime ohne Zeilen ausgenommen) und zieht je Tag gleichverteilt eine Zeile des
              aktuellen Regimes.
            - "evt": GPD-Tails des Referenzindex plus empirischer Bulk (``tail_prob``, ``both_tails``). Rand nach
              McNeil und Frey (2000), in Stufen nach eigener Festlegung: GPD-ML ab 30, Momente ab 20, empirisch ab 5 Werten jenseits der
              Schwelle.
              Auch die Stufe "empirisch" zieht aus einer GPD (Skala = Standardabweichung der Überschreitungen, fester Formparameter 0,1), nicht aus den beobachteten Überschreitungen; bei den Stufen Momente und empirisch ist die Skala mindestens 1e-3 (absolut, in Renditeeinheiten). Die GPD-ML läuft mit projiziertem BFGS in (log sigma, xi) mit xi im Kasten [-0,999; 10] vom
              ersten Startwert mit endlicher Likelihood in der Reihenfolge PWM (Hosking, Wallis 1987), Momente, (sd, 0,1);
              endet sie an einer Kastengrenze, gilt die Momente-Stufe. Mit weniger als 5 Werten (z. B. 60 Monatsrenditen bei ``tail_prob = 0.05``) oder lauter
              gleichen Werten bricht SimLev seit 1.7.0 mit einem Rat ab (größeres ``tail_prob`` oder ``method =
              "raw"``; bis 1.6.6 sehr breite Ersatzwerte bzw. eine Grenzlösung mit Warnung). Übrige Indizes nach
              ``cross`` in ``bootstrap_config()`` (seit 1.7.0; Standard "joint": unverändert aus dem historischen
              Randtag, "ratio": über das Verhältnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren Indizes ist
              der Randtag seit 1.7.0 der Tag, dessen Überschreitung der gezogenen am nächsten liegt (bis 1.6.6 ein
              zufälliger Tag des Rands)
            - "tails": Empirische Tail-Schichtung des Referenzindex (``tail_prob``): zieht mit Wahrscheinlichkeit
            ``tail_prob`` eine Zeile aus dem linken Rand, ebenso aus dem rechten Rand, sonst aus der Mitte, je gleich verteilt über die Zeilen des Teils (ein leerer Rand fällt in die Mitte). Linker Rand sind die Zeilen unter dem ``tail_prob``-Quantil (Typ 7), rechter Rand die über dem (1 - ``tail_prob``)-Quantil, Mitte die übrigen. Bei zwei nicht leeren Rändern hat eine Randzeile also die Wahrscheinlichkeit ``tail_prob`` / (Zeilen des Rands), eine Zeile der Mitte (1 - 2 ``tail_prob``) / (Zeilen der Mitte); dieselbe Verteilung wie "raw" ergibt sich nur, wenn jeder Rand genau den Anteil ``tail_prob`` der Zeilen hat.
            - "reset": Chronologie mit zufällig gespiegelten Segmenten (``p_break``); erhält die Chronologie.
            Gespiegelt wird je Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2 mu - v (seit 1.7.0; bis
            1.6.6 um 1, 2 - v, Pfade ohne Drift). Seit 1.7.1 beginnt an Tag 1 und mit Wahrscheinlichkeit ``p_break``
            vor jedem weiteren Tag ein Segment, und jedes Segment, auch das erste, wird mit Wahrscheinlichkeit 1/2
            gespiegelt; damit ist jeder Tag mit 1/2 gespiegelt, und alle Pfade ändern sich bei gleichem Seed (bis
            1.7.0 begann jeder Pfad ungespiegelt und wechselte an jedem Bruch: Die Drift der Pfade hing am Anfang der
            Daten, je Datensatz bis etwa 2,8 Prozentpunkte p. a.). Sichtbar wechselt die Spiegelung je Tag mit
            Wahrscheinlichkeit ``p_break``/2 (bis 1.7.0 ``p_break``), die Autokorrelation der Renditen (Lag 1) sinkt
            auf das (1 - ``p_break``)-Fache, die Summe der quadrierten Abweichungen vom Spaltenmittel ist in jedem
            Pfad die der Daten; mit ``p_break`` = 0 ist jeder Pfad die Daten oder ihr volles Spiegelbild.
            Simulationsstudie mit bekannter Wahrheit (nur simulierte Daten, echte Märkte nicht geprüft; 500 bis 5000
            Tage, ``p_break`` 0,005 bis 0,1, je 200 Datensätze mit 500 Pfaden): Das Mittel der Pfade trifft das
            Datenmittel im Rahmen des Monte-Carlo-Fehlers, auch bei starkem oder schwachem Datenanfang (mittlere
            Abweichung je Zelle höchstens 0,06 Prozentpunkte p. a.; je Datensatz von null nicht zu unterscheiden bei
            einer Auflösung von 0,15 Prozentpunkten p. a. bei 500 Tagen bis 0,06 bei 5000). Bei wenigen Segmenten (in
            der Studie 500 Tage mit ``p_break`` 0,005 und 0,02, n · ``p_break`` 2,5 und 10) lag der Median des größten
            Rückgangs der Pfade bei 93,9 bis 95,9 % dessen des Datenerzeugers, sonst bei 96,8 bis 103,1 %.
            Eine Bruttorendite ab 2 (Tagesrendite ab +100 %) oder ein Spiegelbild <= 0 ist seit 1.7.0 ein Fehler (bis
            1.6.6 still verworfene Pfade).
            - "garch", "gjr_garch": (GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung
              über ``cross`` in ``bootstrap_config()``). Geschätzt per Maximum Likelihood unter Normalverteilung
              mit der C-Bibliothek von SimLev (GJR mit α + γ ≥ 0, also auch γ < 0; bis Version 1.0.0 γ ≥ 0; GJR: BFGS
              von sieben Rasterpunkten; GARCH: Trust-Region-Newton mit Schranken vom besten von 20 nur ausgewerteten
              Startpunkten; der Varianzfilter der Likelihood startet mit der Stichprobenvarianz s^2), notfalls mit
              festen Werten für die Dynamik und Momentschätzern für omega und mu ( alpha = 0,08, beta = 0,88, bei GJR gamma = 0,04, omega = s^2 (1 - alpha -
              beta - gamma/2), mu = Stichprobenmittel); seit 1.6.6 zusätzlich je ein Lauf von den besten Startpunkten der übrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zählt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewöhnliche Daten wie bisher, bei einem extremen Ausreißer das bessere innere Optimum statt der Randlösung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw.
              "momente" (bis 0.10.0 "rugarch"/"optim"). Seit 1.7.0: Landet die Schätzung am Rand (keine Reaktion auf Schocks, max(alpha, alpha + gamma) <= 1e-6, oder seit 1.7.1 omega <= 1e-6 × Stichprobenvarianz, bis 1.7.0 nur omega = 0; auf Reihen ohne Schwankungscluster häufig), rechnet SimLev mit konstanter Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu = Stichprobenmittel; Weg "konstant" mit Hinweis); bis 1.6.6 lief die Randlösung weiter (Abbruch "omega muss > 0 sein" oder gekoppelte Reihen ohne Streuung). Mit omega nahe 0 hat das Modell kein Langfrist-Niveau; bis 1.7.0 standen die Pfade dann fast still (in einer Simulationsstudie Pfadvolatilität bis 1e-5 der Daten, ohne Warnung). Bei "gjr_garch" rechnen Persistenz, Startvarianz und Warnung mit dem Anteil kappa = mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa gamma; bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig): Die Pfade ziehen diese Residuen, kappa beschreibt also ihre Dynamik. Die Schätzung selbst begrenzt alpha + beta + gamma/2 < 1 (Normalverteilung, kappa = 1/2); mit einem extremen Tag in den Daten kann die Persistenz der Pfade deshalb über 1 liegen (in der Studie bis 1,77), ihr Modell hat dann keine endliche Langfrist-Varianz. Startvarianz der Pfade ist omega / (1 - Persistenz), wenn die Langfrist-Volatilität zwischen dem 0,5- und dem 2-Fachen der Stichprobenvolatilität liegt und die Persistenz unter 0,9999, sonst seit 1.7.1 die Stichprobenvarianz (bis 1.7.0 omega / (1 - Persistenz) bis Persistenz 0,9999: in der Studie am ersten Tag bis 2,6-fache Volatilität der Daten); danach laufen die Pfade zum geschätzten Niveau. SimLev warnt einmal je Aufruf mit einer gemeinsamen Meldung: seit 1.7.1 ab einer Persistenz von 0.99 (bis 1.7.0 ab 0.999), ab Persistenz 1 mit eigenem Text (bis 1.7.0 "nahe IGARCH") und bei einer Langfrist-Volatilität außerhalb des 0,5- bis 2-Fachen. Schocks klingen dann kaum ab, und lange Pfade aus kurzen Historien werden deutlich unruhiger als die Historie (in einer Probe mit 500 Tagen Historie, 30 Jahren Pfadlänge und Persistenz ab 0.999 im Median rund 74 % mehr Volatilität, im 95-%-Quantil rund das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft; Persistenz 0,90 bis 0,98, je Lauf 100 Pfade zu 2500 Tagen): Eine Explosion (Pfadvolatilität über dem Doppelten der Daten oder ein Pfad über dem Fünffachen) kam bei 250 / 500 / 1250 / 2500 / 5000 Tagen Historie in 3,1 / 1,2 / 0,35 / 0,05 / 0 % der Läufe vor, gewarnt wurde in 8,7 / 7,6 / 3,4 / 1,1 / 0,05 %; ohne Warnung blieb einer von 8400 Läufen (Persistenz 0,983, ein seltener Zug). Ursache ist meist eine geschätzte Persistenz nahe 1. Mit dicken Rändern der Schocks (t-Verteilung, 5 Freiheitsgrade) oder einem extremen Tag in den Daten blieben 0,3 bis 0,5 % der Läufe ohne Warnung. Auf Reihen ohne Schwankungscluster endet die Schätzung in 43 bis 63 % der Läufe als "konstant" ("gjr_garch" 16 bis 27 %). Pfade mit einer Tagesrendite unter -100 % sind ungültig und werden neu gezogen (max_tries, knockout_rate). Mit einem extremen Tag in den Daten (in der Studie -30 %, das Residuum z liegt dann um -12 bis -20) geschieht das, wenn dieses Residuum in einem Pfad auf einen unruhigen Tag trifft: im Zellmittel bis 3,7 % der Versuche, in einzelnen Läufen bis 29 %. Die übrigen Pfade sind dann eine Auslese ohne diese Abstürze. Urteil der Studie (nur simulierte Daten): trägt eingeschränkt; die Grenze sind Ausreißer: Mit einem einzelnen extremen Tag in den Daten steigt der Anteil ungültiger Versuche (knockout_rate), und mit einem solchen Tag oder Schocks mit dicken Rändern (t-Verteilung, 5 Freiheitsgrade) explodieren vereinzelt Pfade ohne Warnung (Zahlen oben). Die Drift der Pfade ist
              der ML-Schätzwert mu (``garch_drift = "model"``, Standard) oder das Stichprobenmittel (``garch_drift =
              "sample"``); beide liegen meist innerhalb der Schätzunsicherheit, über lange Pfade aber deutlich
              auseinander (in einer Probe 4,2 % statt 8,3 % geometrische Rendite p. a.). Bei ``garch_drift = "sample"`` wird nur die Drift ersetzt; Residuen, kappa,
              Persistenz und Startvarianz bleiben die der Schätzung mit dem ML-Schätzwert mu. Mit ``garch_resid = "raw"`` kommt zur ersetzten Drift etwa mean(z) mal die mittlere Volatilität hinzu (siehe ``garch_resid``). Gezogen werden die standardisierten Residuen, zentriert und auf Streuung 1 gebracht (Standard) oder seit 1.7.1 roh (``garch_resid``).
            - "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch": Markov-Switching-GARCH-Familie: eigene ML-Schätzung
              des MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung mit Mittelwert 0 auf den Nettorenditen (Bruttorendite - 1, ohne Abzug des Stichprobenmittels), Varianzmodell
              "sGARCH" oder "gjrGARCH" je Regime (GJR mit α + γ ≥ 0, also auch γ < 0; BFGS mit analytischem
              Gradienten von 12 bzw. bei "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden hält), wird mit dieser Untergrenze neu geschätzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen); "ms_ar_garch_m" zusätzlich mit AR- und
              GARCH-in-Mean-Termen je Regime, "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten
              (``ms_n_regimes``/``ms_garch_model``, ``ms_ar_n_regimes``/``ms_ar_garch_model`` bzw.
              ``tvtp_n_regimes``/``tvtp_garch_model``). Vorgehen in zwei Stufen: zuerst die ML-Schätzung des MS-GARCH
              (omega, alpha, beta, gamma je Regime und die Übergangsmatrix P), dann je Regime das Mittel mu_s (bei "ms_garch" seit 1.7.1 mit den geglätteten Regimewahrscheinlichkeiten der Schätzung gewichtet (Kim 1994) und alle um dieselbe Größe verschoben, so dass Summe pi_s mu_s mit der stationären Verteilung pi von P das Stichprobenmittel ist, also auch das erwartete Mittel der Pfade; bis 1.7.0 und bei den beiden anderen Verfahren das Mittel der Tage des Viterbi-Pfads, dann weicht das Pfadmittel bei zwei Regimen, phi = lambda = 0 und fester Übergangsmatrix P um (pi_2 - Anteil_2) (mu_2 - mu_1) vom Stichprobenmittel ab, wenn der Anteil des Regimes auf dem Viterbi-Pfad von pi abweicht), bei "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in [-0.5,
              0.5] und lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Übergänge
              (Logit je Übergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes minus 1,
              delta in [-3, 3]). Regressor der zeitvariablen Übergänge ist bei der Schätzung die vorhergesagte Varianz der Mischung (Summe der Varianzpfade, gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten) geteilt durch die Langfrist-Varianz des Viterbi-Regimes des Tages, im Pfad die Varianz des aktuellen Regimes geteilt durch dessen Langfrist-Varianz, jeweils minus 1, im Pfad auf [-0.99, 10] begrenzt; delta wird nur für Regime mit mindestens 50 Viterbi-Tagen (ohne den letzten Tag) und nur für Übergänge mit mindestens 5 Wechseln auf dem Viterbi-Pfad geschätzt, sonst ist es 0. Simuliert wird seit 1.7.0 das geschätzte Modell: alle K Varianzpfade laufen parallel,
              h_k,t = omega_k + (alpha_k + gamma_k 1(eps_t-1 < 0)) eps_t-1^2 + beta_k h_k,t-1 für jedes Regime k mit
              demselben Schock; im aktuellen Regime s = s_t ist eps_t = sqrt(h_s,t) z_t mit z_t aus den
              standardisierten Residuen des Regimes (Rendite minus bedingtes Mittel des Viterbi-Regimes, geteilt durch die Wurzel der vorhergesagten Varianz der Mischung, also aller Varianzpfade gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten; je Regime mit mindestens 10 Viterbi-Tagen danach zentriert und auf Streuung 1 gebracht) und die Rendite r_t = mu_s + phi_s r_t-1 + lambda_s sqrt(h_s,t) +
              eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade starten seit 1.7.1 aus den Daten: Start-Regime j aus der stationären Verteilung pi von P, h_k = Summe_t xs_t,j h_k,t / Summe_t xs_t,j, das Mittel des gefilterten Varianzpfads k der Schätzung (Filterstart Stichprobenvarianz wie in der Likelihood), gewichtet mit den geglätteten Wahrscheinlichkeiten xs_t,j des Regimes j (Rückwärtsschritt nach Kim 1994; das Gegenstück zu E[h_k | s = j] auf den Daten, eigene Festlegung). Dieser Start bleibt in der Größe der Daten, auch wenn die Schätzung am Rand liegt (Persistenz nahe 1, z. B. beta ≈ 1 und alpha ≈ 0). Bis 1.7.0 begannen die Pfade im stationären Zustand des Modells, h_k = E[h_k | s]; der wird bei Persistenz nahe 1 beliebig groß (in einer Simulationsstudie am ersten Tag bis 615 % Volatilität gegen 1 % der Daten, bei längeren Pfaden Abbruch „Keine gültigen Pfade“). Hat ein Pfad im Mittel mehr als die doppelte Stichprobenvolatilität (mittlere Varianz des jeweiligen Regimes über dem 4-Fachen der Stichprobenvarianz), warnt SimLev einmal je Aufruf. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft): Bei schwach getrennten Regimen (Volatilität je Regime 0,96 % und 1,21 % je Tag) sind Regimeanteile, -dauern und Persistenz auch mit 10 000 Tagen nicht bestimmbar; bei einem kurzen Regime (mittlere Dauer 5 Tage) liegt die geschätzte Persistenz in 15 bis 24 % der Fälle am Rand (≥ 0,999). SimLev gibt den Hinweis „Regime kaum getrennt“, wenn das kleinste Verhältnis der Volatilitäten zweier Regime (Wurzel aus dem Verhältnis der Startvarianzen h_k bei Start in k) unter 1,5 liegt (eigene Grenze; in der Studie bei schwach getrennten Regimen in 75 bis 90 % der Schätzungen, bei klar getrennten mit Verhältnis um 2 in höchstens 12 % bei 1250 Tagen und höchstens 1 % ab 5000 Tagen). Die Langfrist-Varianz je Regime E[h_s | s] (Normierung der zeitvariablen Übergänge) folgt aus pi: mit q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2 gilt q_.k = (I -
              beta_k P')^-1 (omega_k pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d; E[eps^2] =
              Summe d_j. Ohne stationäre Lösung gilt je Regime die Stichprobenvarianz. Mindestzahlen: Das Regimemittel braucht
              bei "ms_garch" eine Summe der geglätteten Wahrscheinlichkeiten von mindestens 10, bei den anderen beiden 10 Tage des
              Viterbi-Pfads, andernfalls gilt das Stichprobenmittel; AR- und GARCH-in-Mean-Terme werden nur für Regime mit
              mindestens 30 Viterbi-Tagen geschätzt (sonst 0); ein Regime mit weniger als 10 Viterbi-Tagen zieht seine
              Residuen aus allen Tagen, und seine Stichprobenvarianz (ohne stationäre Lösung) ist die aller Tage. Bis 1.6.6 lief ein einziger
              Varianzpfad mit Glättung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega / (1 -
              alpha - beta - gamma/2) (Pfade in Proben bis 271 % zu unruhig).

            Bei "wild" und "reset" muss ``path_length`` der Länge der Historie entsprechen.
        n: Anzahl Pfade (Standard 1000); bei ``ess = True`` das Gesamtbudget, das auf die Parameterkombinationen
            verteilt wird. Pfade, die nach ``max_tries`` Versuchen ungültig bleiben, fehlen im Ergebnis.
        strategies: Benannte, nicht leere Liste. Jedes Element ist entweder direkt eine Strategie
            (``create_strategy()``) oder eine Liste mit
            Seit 1.6.4 ohne doppelte Namen.

            - strategy: Strategie (Pflicht).
            - signal: Optional Funktion, die den Pfad-DataFrame (alle Zeilen einschließlich ``burn_in``) erhält
              und entweder einen DataFrame (ersetzt den Pfad-DataFrame) oder eine benannte Liste von Spalten
              gleicher Länge zurückgibt, z. B. ``{"buy": ..., "sell": ...}``; ``NA`` in logischen Spalten wird zu
              ``False``.
            - args: Liste von Argumenten für ``simulation()``, die ``sim_args`` für diese Strategie überschreiben.
            - map: Spalten-Aliase als benannter Zeichenvektor Alias -> Pfadspalte, z. B. ``{"letf": "eu_l2"}``.

            Die Asset-Namen der Strategien müssen Spaltennamen des Pfads (bzw. Aliase aus ``map``) sein. Schlägt
            Signal, Simulation oder Kennzahlberechnung für einen Pfad fehl, fehlt diese Zeile im Ergebnis; die
            Funktion warnt mit der Anzahl und der häufigsten Fehlermeldung (alle in ``errors``). Schlagen alle
            Kombinationen fehl, bricht sie mit dieser Meldung ab. Warnungen aus Signal, Simulation und Kennzahlen
            werden je Pfad gesammelt, dedupliziert und am Ende als eine Warnung ausgegeben (mit Anzahl der
            betroffenen Pfade; alle in ``warnings``); bei ``cores > 1`` ebenso.
        params: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
            (Standard ``{}`` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:

            - L: Erwartete Blocklänge in Zeilen für "stationary" (Zahl >= 1) oder ``"auto"`` (Standard seit 1.6.5, bis
              1.6.4 fest 20; ``bootstrap_block_length()``, Spalte ``stationary``; der gewählte Wert wird als Meldung ausgegeben).
            - block_length: Feste Blocklänge in Zeilen für "block" und "circular" (ganze Zahl; bei
              "block" höchstens Zeilen der Historie minus 1, bei "circular" höchstens Zeilen der Historie) oder
              ``"auto"`` (Standard seit 1.6.5, bis 1.6.4 fest 20; ``bootstrap_block_length()``, Spalte ``circular``).
            - wild_type: Gewichte beim Wild Bootstrap: 0 = Rademacher (Standard), 1 = Mammen, 2 = Standardnormal;
              andere Werte sind ein Fehler.
            - n_regimes: Anzahl Volatilitätsregime für "regime" (Standard 2).
            - vol_window: Fensterlänge der rollierenden Volatilität für "regime" (Standard 20) in der Einheit von
              ``vol_unit``; seit 1.6.5 höchstens so lang wie die Historie (bis 1.6.4 still gekürzt). ``n_regimes`` ist seit
              1.6.5 höchstens ein Regime je 10 Renditen.
            - vol_unit: Seit 1.6.5, nur "regime": ``"rows"`` (Standard, Fenster in Zeilen wie bis 1.6.4) oder ``"days"``
              (Fenster in Kalendertagen über die Spalte ``date``; Lücken wie Wochenenden zählen mit).
            - tail_prob: Tail-Wahrscheinlichkeit je Seite als Anteil für "evt" und "tails" (Standard 0.05 = 5
              Prozent).
            - both_tails: Logisch, nur "evt": auch den rechten Tail mit einer GPD modellieren (Standard ``True``).
            - p_break: Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass bei "reset" ein neues Segment
              beginnt (Standard 0.02).
            - garch_drift: Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, ``"model"`` (Standard, der
              ML-Schätzwert mu wie bis 1.6.6) oder ``"sample"`` (Stichprobenmittel der Renditen; ebenso für die
              gekoppelten Reihen).
            - garch_resid: Seit 1.7.1, nur "garch" und "gjr_garch": gezogene Residuen, ``"normalized"`` (Standard, wie bis 1.7.0: die
              standardisierten Residuen z = (r - mu) / sigma, zentriert und auf Streuung 1 gebracht) oder ``"raw"`` (z ohne diesen
              Schritt, wie im Python-Paket arch; ebenso für die gekoppelten Reihen; bei "gjr_garch" rechnet kappa mit diesen
              Residuen). Persistenz, Startvarianz und Warnung rechnen auch mit "raw" mit alpha + beta + kappa gamma (bei "garch" alpha + beta), nehmen also mean(z^2) = 1 an; die bedingte Varianz der Pfade folgt dann im Mittel dem Faktor alpha mean(z^2) + beta + kappa gamma je Schritt. Mit "normalized" ist die erwartete Drift der Pfade der Wert aus ``garch_drift``; mit "raw" kommt etwa mean(z)
              mal die mittlere Volatilität hinzu (in acht simulierten Reihen mit 1000 bzw. 2500 Tagen und ``garch_drift = "model"``
              -0,7 bis +2,7 Prozentpunkte p. a.; das Pfadmittel lag dann in allen acht näher am Stichprobenmittel der Renditen).
            - ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes: Anzahl Regime für "ms_garch", "ms_ar_garch_m" bzw.
              "tvtp_ms_garch" (Standard je 2). Hat die Reihe weniger deutlich getrennte Regime als angefordert (z.
              B. drei Regime auf einer Reihe mit nur einem oder zwei Volatilitätszuständen), kann ein Regime
              entarten: Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"), kaum oder keine Tage im Regimepfad,
              mitunter Persistenz nahe 1 mit unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann
              kaum über der mit einem Regime weniger. In diesem Fall die Anzahl Regime verkleinern.
            - ms_garch_model, ms_ar_garch_model, tvtp_garch_model: Varianzmodell je Regime: "sGARCH" (GARCH(1,1))
              oder "gjrGARCH" (GJR-GARCH(1,1), Standard je "gjrGARCH"); andere Werte sind ein Fehler.

            Der Eintrag ``garch_order`` (Standard ``[1, 1]``) ist vorhanden, ändert aber nichts: die
            GARCH-Verfahren schätzen immer GARCH(1,1).
        ess: Logisch (Standard ``False``): ESS-gewichtete Gittersuche über Hyperparameter (wie im Original). Das
            Budget ``n`` wird invers zur effektiven Stichprobengröße (ESS) je Kombination verteilt (ESS bei n Renditen der Historie: n / ``L`` bei "stationary", n / ``block_length`` bei "block" und "circular", n / (``n_regimes`` d) bei "regime" mit d = Mittel von 1 / max(1 - P_kk, 1e-6) über die Diagonale der geschätzten Übergangsmatrix, n (1 - 2 ``tail_prob``) bei "evt" (unabhängig von ``both_tails``) und "tails", n / (2 K) mit K Regimen bei der MS-GARCH-Familie, sonst n; mindestens 1); die Pfade
            erhalten Gewichte (Mittel 1), mit denen ``bootstrap_probability()`` und ``summary()`` rechnen. Für
            "raw", "garch" und "gjr_garch" gibt es kein Standardgitter (dann normaler Bootstrap). Die Gewichte
            gleichen die ESS aus, nicht den Anteil der Pfade: Kombinationen mit langen Blöcken (kleine ESS) erhalten
            mehr Pfade, beim Standardgitter von "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts
            (in einer Probe 34,5 %). Die Pfade liegen nach Kombination geordnet; wer nur einen Teil auswertet, sollte
            gleichmäßig über alle Pfade wählen (wie seit 1.7.0 ``dependence_validate()``).
        ess_grid: Benannte Liste von Wertevektoren je Hyperparameter (z. B. ``{"L": [20, 50, 100]}``); ``None``
            (Standard) = Standardgitter des Verfahrens (z. B. ``L`` bzw. ``block_length`` 5, 10, 20, 30, 50, 75,
            100 Zeilen, begrenzt auf die halbe Historienlänge). Nur bei ``ess = True`` verwendet.
        path_length: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); ``None`` (Standard) =
            Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren
            Historie erzeugen. Jeder Pfad hat ``path_length + 1`` Zeilen (Startzeile plus Schritte).
        dates, start: Kalender der Pfade: ``dates`` ist ein Datumsvektor der Länge ``path_length + 1``; ``None``
            (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag im Kalender der Daten ab ``start`` (Standard
            "2000-01-01"; bis 1.6.6 Kalendertage), siehe ``bootstrap_data()``. Mit ``keep_returns`` bricht die Studie
            ab, wenn die Pfadzeilen weiter auseinander liegen als die Periode.
        burn_in: Anzahl Anfangszeilen des Pfads, die nach der Signalberechnung verworfen werden (Signal-Vorlauf,
            z. B. 730 Tage für eine 430-Tage-SMA; Standard 0). Muss kleiner als ``path_length`` sein.
            Seit 1.6.4 eine ganze Zahl ≥ 0.
        sim_args: Benannte Liste gemeinsamer Argumente für ``simulation()`` (Standard ``{}``), z. B.
            ``{"start_value": 1000, "tax": tax_profile()}``: Argumente von ``simulation()`` außer ``data`` und
            ``strategy``, also auch Bausteine (z. B. ``dca = dca_plan(100, 1)``, ``tax = tax_profile()``) und
            Pfade zu Parametern der Bausteine (``"dca.value"``, siehe ``sensitivity_grid``). Alte Einzelargumente
            (bis 0.8.0, vor den Bausteinen, z. B. ``dca_value``) ergeben einen Fehler, der den Baustein nennt.
        metrics: Funktion ``SimLevResult -> benannter numerischer Vektor`` (Standard
            ``bootstrap_study_metrics()``); die Namen werden zu Spalten von ``results``.
            Seit 1.6.4 geprüft: eine Funktion.
            Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen nicht path, weight,
            combo, tries oder strategy heißen (sonst Fehler nach dem Rechnen).
        benchmark: Name einer Strategie aus ``strategies`` als Vergleich für die gepaarte Auswertung in
            ``summary()``; ``None`` (Standard) = keine. Seit 1.7.0 gelten dort sd, lpm und taxes als „kleiner ist
            besser“, Kennzahlen ohne feste Richtung (skewness, kurtosis, hpm, trades, eigene) als neutral (Anteil mit
            größerem Wert; Spalte ``direction``), dazu das Wilson-Intervall ``p_lower``, ``p_upper``.
            Gepaart wird je Pfad; ein Gleichstand (Differenz 0) zählt als nicht besser (bei "neutral" als nicht größer), Pfade mit nicht endlicher Differenz entfallen.
        chunk_dir: Optional (Standard ``None``) Verzeichnis für Zwischenergebnisse je Chunk (Dateien
            ``chunk_<Nr>_seed<Seed>_py.pkl``, bei ``keep_returns`` mit Frequenz-Suffix, bei ``keep_paths`` > 0 mit
            Suffix ``_keep<k>``, jeweils vor ``_py.pkl``; R schreibt ``_r.rds``, Julia ``_jl.bin``). Liegt zu einem
            Chunk nur eine Datei einer anderen Sprache oder der Form bis 1.6.2 (``chunk_<Nr>_seed<Seed>.rds``),
            bricht die Studie mit einer Meldung ab. Vorhandene Dateien werden gelesen statt neu gerechnet; so wird ein abgebrochener
            Lauf mit gleichem Seed fortgesetzt. Die Dateinamen tragen Chunk-Nummer, Seed, ``keep_returns`` und
            ``keep_paths``; seit 1.7.0 enthält jede Datei zusätzlich die Kenndaten des Laufs (Verfahren, Parameter je
            Kombination, Zahl der Pfade, ``chunk_size``, Pfadlänge, Daten, Pfade des Chunks mit Kombination und
            Gewicht, Daten der Pfadzeilen, ``burn_in``, ``keep_aux`` und Strategien). Eine Datei eines Laufs mit
            anderen Einstellungen oder ohne Kenndaten (geschrieben bis 1.6.6) bricht mit einer Meldung ab (bis 1.6.6
            still gelesen: z. B. mit ``ess = True`` und größerem ``n`` falsche Parameter je Pfad); dann ein eigenes
            Verzeichnis verwenden oder die Dateien löschen.
            Seit 1.6.4 ein einzelner, nicht leerer Text.
            Seit 1.6.4 werden die Dateien atomar geschrieben (temporärer Name, dann umbenannt); eine unvollständige
            oder beschädigte Datei bricht bei jedem cores mit derselben Meldung ab.
        keep_paths: Pfadmatrizen zusätzlich zurückgeben (Diagnose): ``True`` = alle Pfade, ``False`` oder 0
            (Standard) = keine, ganze Zahl k >= 1 = die ersten k Pfade (k größer als die Pfadzahl: alle); ``NA``,
            Text, Vektoren, negative oder nicht ganze Zahlen ergeben einen Fehler. Speicherbedarf: Alle behaltenen
            Pfadmatrizen bleiben im Ergebnis und gehen bei ``cores > 1`` auch durch die Prozessgrenze, ungefähr
            Pfade x (Pfadlänge + 1) x Reihen x 8 Byte (z. B. 10 000 Pfade x 7 300 Tage x 3 Reihen x 8 Byte = 1,75
            GB).
        keep_returns: ``"none"`` (Standard) oder ``"year"``, ``"quarter"``, ``"month"``: speichert je Strategie
            und Pfad die zeitgewichteten Brutto-Periodenrenditen (aus ``result_index()``, Perioden ab dem ersten
            Tag nach ``burn_in``). Die Studie kann dann direkt an ``withdrawal_simulation()`` bzw.
            ``withdrawal_paths()`` übergeben werden.
        keep_aux: Zeichenvektor mit Namen von Zusatzreihen aus ``config``, deren Brutto-Inflation je Periode
            ebenfalls gespeichert wird (Inflation für die Entnahmephase, Argument ``inflation`` von
            ``withdrawal_paths()``); nur zusammen mit ``keep_returns`` wirksam. Die Behandlung folgt ``aux_type``
            in ``bootstrap_config()``: ``"level"`` (Preisindex) = Periodenverhältnisse des kumulierten Niveaus in
            der Pfadspalte; ausdrücklich ``"rate"`` = Inflationsrate in Prozent pro Jahr (2 = 2 % p. a.; nicht je
            Datenperiode, kein Anteil), je Pfadzeile über die Kalendertage aus ``dates`` aufgezinst, Π (1 +
            r/100)^Tage/365.25 über die Zeilen der Periode (wie ``inflation_type = "rate_pa"`` in
            ``withdrawal_paths()``, das dann nicht erneut angegeben werden muss). Ohne Angabe in ``aux_type`` gilt
            die Reihe wie bisher als Niveau (Niveau-Variante des Pfads, Attribut ``aux_level``, siehe
            ``bootstrap()``: Verhältnis der kumulierten Zeilenverhältnisse an den Periodenenden), so dass jede
            Periode die Inflation der gezogenen Zeilen eines Preisindex enthält; eine Ratenspalte ergibt so keine
            Inflation in Prozent p. a. Sind gespeicherte Faktoren nicht endlich oder <= 0 (z. B. eine nicht
            gekennzeichnete Zinsreihe mit Vorzeichenwechsel), warnt die Funktion, und ``withdrawal_paths()``
            bricht mit dieser Reihe als Inflation ab. Standard ``None``.
            Seit 1.6.4 ohne doppelte Namen.
        max_tries: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
            endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig, eine nicht endliche
            Hebelrendite schon.
        chunk_size: Pfade je Arbeitspaket (Standard 25); Einheit der Parallelisierung und der Zwischenspeicherung.
            Seit 1.6.4 eine ganze Zahl ≥ 1.
        seed: Ganzzahliger Startwert (|seed| < 2^53); ``None`` (Standard) = genau einmal aus dem Zufallszustand
            von SimLev gezogen (siehe ``simlev_seed()``; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter ``seed``
            gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte
            je Pfad), so dass Pfad i unabhängig von ``cores`` (und bei ``bootstrap_study()`` von ``chunk_size``)
            ist und ``bootstrap()`` und ``bootstrap_study()`` mit gleichem Seed (und gleichen Daten, Verfahren,
            ``params``, ``ess`` und ``path_length``) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der
            Zufallszustand von SimLev unverändert; mit ``seed = None`` liefern wiederholte Aufrufe, außer bei gleichem gezogenem Startwert k (einer von 2^31 Werten), verschiedene
            Pfade. ``numpy.random.seed()`` wirkt nicht.
        cores: Anzahl Prozesse; parallelisiert wird über Chunks:
            ``"auto"`` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
            Mit ``"auto"`` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
            die Zahl der Prozesse und der Kern-Threads je Lauf selbst (Planer, gleiche Regel in R, Python
            und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder höherer Priorität), so viele,
            wie der freie Speicher trägt, und nur, wenn die
            Startkosten kleiner sind als der Gewinn (kleine Rechnungen bleiben bei einem Prozess; ohne ``fork``
            (Windows, macOS) immer einer).
            Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit ``cores = 1``, in
            Einheitenreihenfolge.
            Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
            ``"auto"``, nimmt aber höchstens so viele Prozesse (bis 1.6.4 immer so viele ohne Messung; ohne ``fork``
            nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
            In Julia erscheinen Ausgaben, die
            eigene Funktionen (etwa ``metrics``) direkt mit ``println`` schreiben, bei mehreren Aufgaben in der
            Reihenfolge, in der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge). Das Ergebnis
            hängt nicht von cores ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
            Der MS-GARCH-Fit der Vorberechnung nutzt ebenso viele
            Threads (mit ``"auto"`` die Kern-Threads; Ergebnis unabhängig davon).
        progress: Logisch: Fortschrittsmeldungen per ``message()`` (Standard ``True``; Meldung je Chunk bei jedem
            ``cores``, seit 1.6.4; bis dahin nur bei ``cores = 1`` und ``cores = "auto"``).

    Returns:
        Objekt der Klasse ``SimLevBootstrapStudy``, eine Liste mit

        - results: DataFrame mit einer Zeile je Pfad und Strategie: ``strategy``, ``path`` (Pfadnummer),
          ``weight`` (Pfadgewicht), ``combo`` (ESS-Kombination), ``tries`` (Versuche) und den Kennzahlen aus
          ``metrics`` (bei ``bootstrap_study_metrics()`` z. B. ``cagr`` und ``max_drawdown`` als Anteil).
        - method, n_paths, strategies, benchmark, config, params, seed, burn_in, path_length, elapsed: Metadaten
          (``elapsed`` in Sekunden).
        - ess_design, path_weights: ESS-Design (oder ``None``) und Gewichte aller Pfade.
        - paths: Liste der mit ``keep_paths`` behaltenen Pfadmatrizen.
        - returns, aux_returns: Bei ``keep_returns``: je Strategie bzw. Zusatzreihe eine Matrix (Perioden x Pfade)
          von Brutto-Periodenrenditen bzw. Brutto-Inflation (z. B. 1.05 bzw. 1.02), sonst ``None``.
        - returns_frequency, returns_dates: Frequenz und Periodenenden (Datum) der gespeicherten Renditen.
        - errors: DataFrame der Fehler der Einzelsimulationen (``strategy``, ``stage`` = "Signal", "Simulation"
          oder "Kennzahlen", ``message``, ``n`` = Anzahl Pfade, ``first_path``), nach Häufigkeit sortiert;
          ``None``, wenn keine.
        - warnings: DataFrame der deduplizierten Warnungen (``strategy``, ``message``, ``n`` = Anzahl Pfade mit
          dieser Warnung, ``first_path``); ``None``, wenn keine.

    Details:
        Ablauf je Pfad: Pfadmatrix erzeugen, mit ``dates`` zu einem DataFrame wie in ``bootstrap_data()`` machen
        (Spalte ``date`` plus Pfadspalten aus ``bootstrap_config()``), je Strategie optional ``signal`` und
        ``map`` anwenden, die ersten ``burn_in`` Zeilen verwerfen, ``simulation()`` mit ``sim_args`` aufrufen und
        ``metrics`` auswerten. Weiterverarbeitung: ``summary()`` und ``plot()`` (siehe SimLevBootstrap-methods),
        ``bootstrap_probability()``; mit ``keep_returns`` zusätzlich ``withdrawal_paths()`` bzw.
        ``withdrawal_simulation()`` (Entnahmephase auf den simulierten Strategiepfaden).

    Literatur:
        Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
        Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D.
        (1989), Econometrica 57(2) (Filter); Kim, C.-J. (1994), Dynamic Linear Models with Markov-Switching, Journal of Econometrics 60(1-2), 1-22 (Glättung: Start der Pfade und Regimemittel).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        cfg = simlev.bootstrap_config({"akt": "aktien"}, input="prices",
                                      letfs=[{"base": "akt", "leverage": 2, "finance": 2}])
        st = simlev.bootstrap_study(d, cfg, "stationary", 5, params={"L": 30}, path_length=500, seed=1, progress=False,
                                    strategies={"etf": simlev.create_strategy(akt=simlev.asset_config(asset_class="etf")),
                                                "letf": simlev.create_strategy(akt_l2=simlev.asset_config(asset_class="etf"))})
        print(st["results"][["strategy", "path", "cagr", "max_drawdown"]].head())
    """
    _e5_choice(keep_returns, ("none", "year", "quarter", "month"), "bootstrap_study", "keep_returns")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    keep_returns = _match_arg(keep_returns, ("none", "year", "quarter", "month"))
    fn = "bootstrap_study"
    # seit 1.6.4: config vor keep_aux, keep_aux nur Text ohne Doppel; einheitliche Eingabeprüfung (R gleich)
    if not _is_config(config):
        chk_stop("klasse", "bootstrap_study", "config", "bootstrap_config()")
    if keep_aux is not None:
        ka = [keep_aux] if isinstance(keep_aux, str) else (
            list(np.asarray(keep_aux, dtype=object).ravel()) if isinstance(keep_aux, (list, tuple, np.ndarray, pd.Series))
            else [keep_aux])
        if not all(isinstance(a, str) for a in ka) or not all(a in config["aux_names"] for a in ka):
            chk_stop("ut2.keep_aux", "bootstrap_study")
        keep_aux = ka
        if len(set(keep_aux)) != len(keep_aux):
            chk_stop("e2.doppelt", fn, "keep_aux")
    t0 = time.time()
    if strategies is None or not isinstance(strategies, Mapping) or _is_strategy(strategies) or not len(strategies) \
            or any(str(k) == "" for k in strategies.keys()):
        chk_stop("ut2.strategies", "bootstrap_study")
    specs = {}
    for k, s in strategies.items():
        if isinstance(s, Mapping) and s.get("strategy") is not None and not _is_strategy(s):
            specs[str(k)] = dict(s)
        else:
            specs[str(k)] = {"strategy": s}
    snames = list(specs.keys())
    from ._stu_sensitivity import _e2_check_strategy, _e2_sim_args
    for sp0 in specs.values():
        _e2_check_strategy(sp0.get("strategy"))   # wie simulation(), vor dem Ziehen (seit 1.6.4)
    benchmark = chk_scalar(benchmark)
    if benchmark is not None and (not isinstance(benchmark, str) or benchmark not in snames):
        chk_stop("ut2.benchmark_name", "bootstrap_study")
    sim_args = _e2_sim_args(sim_args, fn)
    if not callable(metrics):
        chk_stop("e2.funktion", fn, "metrics")
    chunk_dir = chk_name1(chunk_dir, fn, "chunk_dir", null_ok=True)
    if chunk_dir is not None and os.path.exists(chunk_dir) and not os.path.isdir(chunk_dir):
        chk_stop("e2.verzeichnis", fn, "chunk_dir")
    burn_in = chk_int1(burn_in, fn, "burn_in", lo=0)
    chunk_size = chk_int1(chunk_size, fn, "chunk_size")
    chk_date1(start, fn, "start")
    start = chk_scalar(start)
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    # Argumente für simulation() je Strategie einmal auflösen (Bausteine, Pfade; alte flache Namen: Fehler)
    from ._ueb_sim_blocks import _sim_args_set
    sim_args = _sim_args_set({}, sim_args, "bootstrap_study")
    for nm0 in snames:
        specs[nm0]["sim"] = _sim_args_set(sim_args, specs[nm0].get("args"), "bootstrap_study")
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, fn)
    cores = setup["cores"]   # begrenzt
    keep_paths = _keep_count(keep_paths, setup["n_paths"], "bootstrap_study")   # True = alle Pfade
    n_out = setup["n_out"]
    chk_nofactor(dates, "bootstrap_study", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.7.0 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    if dates is None:
        dates = _seq_dates(_to_date(start, "start"), n_out + 1, setup["cal"], fn)
    if len(np.atleast_1d(dates)) != n_out + 1:
        chk_stop("rs.dates_studie", fn, int(n_out) + 1)
    dates = _to_date(dates, "dates")
    if burn_in >= n_out:
        chk_stop("rs.burn_in", fn)
    if seed is None:                    # None -> einmal k aus G
        seed = _sl_gzu.next_seed()
    else:
        _sl_gzu.check_seed(seed, "bootstrap_study")
    n_paths = setup["n_paths"]
    streams = _sl_gzu.streams(seed, n_paths)                                          # U_i = J^i(S_0)
    ids = np.arange(1, n_paths + 1)
    chunk_size = float(chunk_size)
    keys = np.ceil(ids / chunk_size)
    # seit 1.6.4 über die Wechselstellen der (aufsteigenden) Schlüssel statt eines Vergleichs je Chunk über
    # alle Pfade; gleiche Chunks in gleicher Reihenfolge
    cut = np.concatenate([[0], np.flatnonzero(keys[1:] != keys[:-1]) + 1, [keys.size]]) if keys.size else np.zeros(0, int)
    chunks = [ids[cut[i]:cut[i + 1]].copy() for i in range(len(cut) - 1)]
    cached = [None] * len(chunks)
    kenn = lambda ci: _chunk_kenndaten(setup, method, chunks[ci - 1], specs, dates, burn_in, keep_returns,  # noqa: E731
                                       keep_paths, keep_aux, chunk_size)
    if chunk_dir is not None:
        os.makedirs(chunk_dir, exist_ok=True)
        _chunk_pruefen(chunk_dir, len(chunks), seed, keep_returns, keep_paths, "_py.pkl")
        _chunk_tmp_weg(chunk_dir, "_py.pkl", fn)   # seit 1.6.5
        # seit 1.6.4: vorhandene Zwischendateien vor dem Rechnen lesen; eine unvollständige oder
        # beschädigte Datei bricht bei jedem cores mit derselben Meldung ab (R: gleiche Prüfung)
        for ci in range(1, len(chunks) + 1):
            f = os.path.join(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) + "_py.pkl")
            if not os.path.exists(f):
                continue
            try:
                with open(f, "rb") as fh:
                    x = pickle.load(fh)
            except Exception:  # noqa: BLE001 (jede Lesestörung gilt als beschädigt)
                x = None
            # seit 1.7.0 mit Kenndaten des Laufs (dict kenndaten, ergebnis); Dateien eines anderen Laufs oder ohne
            # Kenndaten (bis 1.6.6) brechen ab
            if isinstance(x, list) and len(x) == len(chunks[ci - 1]):
                chk_stop("b2.chunk_alt", fn, ci)
            if (not isinstance(x, dict) or list(x.keys()) != ["kenndaten", "ergebnis"]
                    or not isinstance(x["ergebnis"], list) or len(x["ergebnis"]) != len(chunks[ci - 1])):
                chk_stop("chunk_kaputt", fn, ci)
            if x["kenndaten"] != kenn(ci):
                chk_stop("b2.chunk_kenndaten", fn, ci)
            cached[ci - 1] = x["ergebnis"]
    burn_in = int(burn_in)
    sim_rows = np.arange(burn_in + 1, n_out + 2)
    dsim = dates[sim_rows - 1]
    ret_ends = _anniv_ends(dsim, keep_returns, fn) if keep_returns != "none" else None
    if ret_ends is not None and len(ret_ends) < 2:
        chk_stop("rs.burn_in_kurz", fn)

    def per_ret(v):
        v = np.asarray(v, dtype=np.float64)[np.asarray(ret_ends) - 1]
        return _ret_paar(v[1:], v[:-1])   # Quotienten im Kern

    at = _get(config, "aux_type")
    sets = list(_get(config, "aux_type_set", []) or [])
    rate_set = [s for s in sets if _aux_type_of(at, s) == "rate"]
    rate_aux = [a for a in (keep_aux or []) if a in rate_set]
    rate_aux = list(dict.fromkeys(rate_aux))
    day_sim = np.asarray(_rel_dates(dsim), dtype=np.float64)

    def aux_level_of(P, a):
        if a in rate_aux:   # seit 1.7.0 im Kern (stu_rate_level)
            v = np.asarray(P[a].to_numpy(), dtype=np.float64)[sim_rows[1:] - 1]
            o_rl = np.empty(int(len(v) + 1))
            x_rate_level = np.ascontiguousarray(np.asarray(np.concatenate([v, day_sim]), dtype=np.float64).ravel())
            _cext.stu_rate_level(x_rate_level, float(len(v)), o_rl)
            return o_rl
        if _aux_type_of(at, a) == "level":
            return P[a].to_numpy()[sim_rows - 1]
        return P.attrs["aux_level"][a].to_numpy()[sim_rows - 1]

    from ._kon_sim_base import _column
    date_col = _column(pd.DataFrame({"date": dates})["date"])   # Datumsspalte wie _to_frame (seit 1.6.5, _path_frame)

    # seit 1.6.6: Hinweise je Pfad gesammelt und nach der Rechnung gleiche nur einmal mit Anzahl ausgegeben
    from ._stu_util import _hinweise_ausgeben
    from ._gnu_util import _hinweise_sammeln

    def eval_path(i):
        return _hinweise_sammeln(eval_path0, i)

    def eval_path0(i):
        dp = _draw_path(setup, i, streams[i - 1], config, method, max_tries)
        if dp["path"] is None:
            return None
        P = dp["path"]
        df0 = fr0 = None
        rows = {}
        for nm in snames:
            sp = specs[nm]
            if sp.get("signal") is None and sp.get("map") is None:
                # seit 1.6.5 (Studienkern): ohne Signalfunktion und map der interne Rahmen _Frame statt einer
                # pandas-Tabelle (dieselben Spalten wie _to_frame aus der Tabelle; simulation() kopiert ihn), einmal je Pfad
                if fr0 is None:
                    fr0 = _path_frame(P, date_col, burn_in)
                df = fr0
            else:
                if df0 is None:
                    df0 = pd.DataFrame({"date": dates, **{c: P[c].to_numpy() for c in P.columns}})   # ein Aufbau (seit 1.6.1)
                # Kopie, weil Signalfunktion oder map den Rahmen ändern (seit 1.6.3; simulation() ändert ihn nicht)
                df = df0.copy()
            wr = []

            def fail(stage, msg, wr=wr):
                return {"row": None, "ret": None, "err": {"stage": stage, "message": msg}, "warn": _uniq(wr)}

            def run(fn, wr=wr):
                with warnings.catch_warnings(record=True) as wl:
                    warnings.simplefilter("always")
                    try:
                        return fn()
                    finally:
                        wr.extend(str(w.message) for w in wl)

            if sp.get("signal") is not None:
                try:
                    sg = run(lambda: sp["signal"](df))
                except Exception as e:  # noqa: BLE001
                    rows[nm] = fail("Signal", str(e))
                    continue
                if sg is None:
                    rows[nm] = fail("Signal", "Signal-Funktion lieferte NULL")
                    continue
                if isinstance(sg, pd.DataFrame):
                    df = sg
                else:
                    for k2, v in sg.items():
                        v = _logical_fill(v)
                        df[k2] = v
            if sp.get("map") is not None:
                for a2, col in dict(sp["map"]).items():
                    # wie R df[[a]] <- df[[col]]: fehlt col, entfällt a (seit 1.6.4; vorher KeyError)
                    if col in df.columns:
                        df[a2] = df[col]
                    elif a2 in df.columns:
                        df = df.drop(columns=[a2])
            if burn_in > 0 and df is not fr0:
                df = df.iloc[burn_in:].reset_index(drop=True)
            args = sp["sim"]
            try:
                with contextlib.redirect_stderr(io.StringIO()):
                    res = run(lambda: _sim_call(df if df is fr0 else _pfad_filled(df), sp["strategy"], args))
            except Exception as e:  # noqa: BLE001
                rows[nm] = fail("Simulation", str(e))
                continue
            try:
                m = run(lambda: metrics(res))
            except Exception as e:  # noqa: BLE001
                rows[nm] = fail("Kennzahlen", str(e))
                continue
            if m is None:
                rows[nm] = fail("Kennzahlen", "metrics() lieferte NULL")
                continue
            if isinstance(m, Mapping):
                m = pd.Series(list(m.values()), index=list(m.keys()), dtype=np.float64)
            m = pd.Series(np.asarray(m, dtype=np.float64), index=list(m.index) if isinstance(m, pd.Series) else None)
            row = pd.Series(np.concatenate([[float(i), float(setup["weights"][i - 1]),
                                             float(setup["combo_of_path"][i - 1]), float(dp["tries"])], m.to_numpy()]),
                            index=["path", "weight", "combo", "tries"] + list(m.index), dtype=np.float64)
            rows[nm] = {"row": row, "ret": per_ret(_result_index(res)["value"].to_numpy()) if ret_ends is not None
                        else None, "warn": _uniq(wr)}
        aux_ret = None
        if ret_ends is not None and keep_aux:
            aux_ret = {a: per_ret(aux_level_of(P, a)) for a in keep_aux}
        return {"id": i, "rows": rows, "aux": aux_ret, "path": P if i <= keep_paths else None, "hoch": dp["hoch"] is True}

    def run_chunk(ci):
        f = None
        if chunk_dir is not None:
            f = os.path.join(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) + "_py.pkl")
        if cached[ci - 1] is not None:
            return cached[ci - 1]
        out = [eval_path(int(i)) for i in chunks[ci - 1]]
        if f is not None:   # seit 1.6.4 atomar: erst unter einem temporären Namen, dann umbenennen
            tmp = "%s.tmp%d" % (f, os.getpid())
            with open(tmp, "wb") as fh:
                pickle.dump({"kenndaten": kenn(ci), "ergebnis": out}, fh)
            os.replace(tmp, f)
        if progress:                # seit 1.6.4 bei jedem cores (bis dahin nur cores = 1 und "auto")
            _message("  Chunk %d/%d fertig (%.0f s)" % (ci, len(chunks), time.time() - t0))
        return out

    if progress:
        _message("Bootstrap-Studie '%s': %d Pfade x %d Strategien, %d Chunks, %s Kern(e)"
                 % (method, n_paths, len(specs), len(chunks), cores if cores == "auto" else "%d" % int(cores)))
    res = _par_lapply(range(1, len(chunks) + 1), run_chunk, cores)
    res = [r for ch in res for r in ch]
    _hinweise_ausgeben([r.get("hinweise") for r in res if isinstance(r, dict)])
    if any(isinstance(r, dict) and r.get("hoch") is True for r in res):
        _warn(chk_msg("b1.ms_pfad_hoch", fn))
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte (R: gleiche
    # Prüfung nach dem Rechnen); ohne Namen (Liste, Array) gelten sie als leer
    # seit 1.6.5: je Strategie dieselben Kennzahlen in jedem Pfad; andere Reihenfolge
    # wird nach Namen eingeordnet, andere Menge ist ein Fehler (bis 1.6.4 still nach Position bzw. numpy-Rohfehler)
    ref = {}
    for r in res:
        if r is None:
            continue
        for nm0 in snames:
            rw = r["rows"][nm0]["row"]
            if rw is None:
                continue
            mn = list(rw.index)[4:]
            if (any(not isinstance(k, str) or k == "" for k in mn) or len(set(mn)) != len(mn)
                    or any(k in ("path", "weight", "combo", "tries", "strategy") for k in mn)):
                chk_stop("kennzahl_namen", fn)
            if nm0 not in ref:
                ref[nm0] = mn
                continue
            if mn == ref[nm0]:
                continue
            fehlt = [k for k in ref[nm0] if k not in mn]
            extra = [k for k in mn if k not in ref[nm0]]
            if fehlt or extra:
                chk_stop("b1.kennzahl_pfad", fn, int(r["id"]), nm0,
                         "; ".join(([("fehlt " + ", ".join(fehlt))] if fehlt else [])
                                   + ([("zusätzlich " + ", ".join(extra))] if extra else [])))
            r["rows"][nm0]["row"] = rw[list(rw.index)[:4] + ref[nm0]]
    tab_parts = []
    for nm in snames:
        rws = [r["rows"][nm]["row"] for r in res if r is not None and r["rows"][nm]["row"] is not None]
        if not rws:
            continue
        cols = list(rws[0].index)
        mat = np.array([np.asarray(rw, dtype=np.float64) for rw in rws])
        d = pd.DataFrame({"strategy": [nm] * len(rws), **{c: mat[:, j] for j, c in enumerate(cols)}})   # einmal
        tab_parts.append(d)
    tab = pd.concat(tab_parts, ignore_index=True) if tab_parts else None

    def cond_tab(field):
        st, sg, ms, pa = [], [], [], []
        for r in res:
            if r is None:
                continue
            for nm in snames:
                v = r["rows"][nm].get(field)
                if not v:
                    continue
                if field == "err":
                    sg.append(v["stage"])
                    vv = [v["message"]]
                else:
                    vv = list(v)
                    sg.extend([None] * len(vv))
                st.extend([nm] * len(vv))
                ms.extend(vv)
                pa.extend([int(r["id"])] * len(vv))
        if not st:
            return None
        key = ["%s\r%s\r%s" % (a, "NA" if b is None else b, c) for a, b, c in zip(st, sg, ms)]
        cnt = {}
        for k in key:
            cnt[k] = cnt.get(k, 0) + 1
        first = [not d for d in _duplicated(key)]
        idx = [i for i, f0 in enumerate(first) if f0]
        out = pd.DataFrame({"strategy": [st[i] for i in idx], "stage": [sg[i] for i in idx],
                            "message": [ms[i] for i in idx], "n": [cnt[key[i]] for i in idx],
                            "first_path": [pa[i] for i in idx]})
        if field == "warn":
            out = out.drop(columns="stage")
        order = sorted(range(len(out)), key=lambda i: -out["n"].iloc[i])
        out = out.iloc[order].reset_index(drop=True)
        return out

    errs = cond_tab("err")
    warns = cond_tab("warn")
    first_err = None
    if errs is not None:
        first_err = "Strategie '%s', %s, %d-mal: %s" % (errs["strategy"].iloc[0], errs["stage"].iloc[0],
                                                       int(errs["n"].iloc[0]), errs["message"].iloc[0])
    if tab is None:
        if first_err is None:
            _stop(chk_msg("m.cond_tab_3"))
        _stop(chk_msg("m.cond_tab_4", n_paths * len(specs), len(errs), first_err))
    n_fail = n_paths * len(specs) - len(tab)
    if n_fail > 0:
        _warn(chk_msg("m.cond_tab", n_fail, "" if first_err is None else
                 "; häufigster Fehler (%s); alle Fehler in $errors" % first_err))
    if warns is not None:
        k = min(3, len(warns))
        txt = "; ".join("[Strategie '%s', %d von %d Pfaden] %s" % (warns["strategy"].iloc[j], int(warns["n"].iloc[j]),
                                                                   n_paths, warns["message"].iloc[j])
                        for j in range(k))
        _warn(chk_msg("m.cond_tab_2", len(warns), txt, "; ... und %d weitere" % (len(warns) - k) if len(warns) > k else ""))
    # seit 1.7.0: Läufe ohne Sharpe Ratio (Pfad ohne Schwankung) -> ein Sammelhinweis je Studie
    if "sharpe" in tab.columns:
        nna = int(np.isnan(tab["sharpe"].to_numpy(dtype=np.float64)).sum())
        if nna > 0:
            _message(chk_msg("k.studie_pfade", "bootstrap_study", nna, len(tab)))
    returns = aux_returns = None
    if ret_ends is not None:
        n_per = len(ret_ends) - 1

        def fill_mat(get):
            M = np.full((n_per, n_paths), _NAN)
            for r in res:
                if r is None:
                    continue
                v = get(r)
                if v is not None:
                    M[:, int(r["id"]) - 1] = v
            return M

        returns = {nm: fill_mat(lambda r, nm=nm: r["rows"][nm]["ret"]) for nm in snames}
        if keep_aux:
            aux_returns = {a: fill_mat(lambda r, a=a: (r["aux"] or {}).get(a)) for a in keep_aux}
        for a in (keep_aux or []):
            r = aux_returns[a]
            r = r[~np.isnan(r)]
            badv = r[~np.isfinite(r) | (r <= 0)] if r.size else r
            if badv.size:
                _warn(chk_msg("m.keep_aux_rate" if a in rate_aux else "m.keep_aux_niveau", a,
                              _fmt1(float(badv[0]), digits=4)))
    elapsed = time.time() - t0
    if progress:
        _message("Fertig: %d Ergebniszeilen in %.1f s." % (len(tab), elapsed))
    return SimLevBootstrapStudy([
        ("results", tab), ("method", method), ("n_paths", n_paths), ("strategies", snames),
        ("benchmark", benchmark), ("config", config), ("params", setup["base_p"][0]),
        ("ess_design", setup["design"]), ("seed", seed), ("burn_in", burn_in), ("path_length", n_out),
        ("elapsed", elapsed), ("paths", [r["path"] for r in res if r is not None and r["path"] is not None]),
        ("returns", returns), ("aux_returns", aux_returns),
        ("returns_frequency", keep_returns if keep_returns != "none" else None),
        ("returns_dates", dsim[np.asarray(ret_ends) - 1] if ret_ends is not None else None),
        ("path_weights", setup["weights"]), ("errors", errs), ("warnings", warns),
    ])


def _logical_fill(v):
    """Logische Spalten: ``NA`` -> ``FALSE``."""
    if isinstance(v, pd.Series):
        if v.dtype == bool:
            return v.to_numpy()
        if v.dtype == object and all(x is None or isinstance(x, (bool, np.bool_)) or
                                     (isinstance(x, float) and math.isnan(x)) for x in v):
            return np.array([bool(x) if isinstance(x, (bool, np.bool_)) else False for x in v], dtype=bool)
        if str(v.dtype) == "boolean":
            return v.fillna(False).to_numpy(dtype=bool)
        return v.to_numpy()
    a = np.asarray(v)
    if a.dtype == object and len(a) and all(x is None or isinstance(x, (bool, np.bool_)) for x in a):
        return np.array([bool(x) if x is not None else False for x in a], dtype=bool)
    return a


def _wq_meldung(code, laenge=0):
    """Rohwarnung und Rohfehler von R's ``.wquantile`` aus den Merkern des Kerns (seit 1.7.0)."""
    if laenge:
        _warn(_R_LAENGE)
    if code == 1:
        _stop(_R_NA_BED)
    if code == 2:
        _stop(_R_QUANT_NA)


def _cat_summary_study(x) -> str:
    def fv(v, m):
        if m in ("cagr", "ttwror", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "p_better"):
            return _sp("%8.2f%%", 100 * v)
        if m in ("final_value", "taxes"):
            return _sp("%10.0f", v)
        if m in ("mean", "sd", "lpm", "hpm"):   # seit 1.7.0 mit 4 gültigen Stellen (bis 1.6.6 drei Nachkommastellen)
            return _sp("%9.4g", v)
        return _sp("%9.3f", v)

    out = ["\n%s\n" % _LINE, "                 SimLev Bootstrap-Studie                       \n", "%s\n" % _LINE]
    bi = x.get("burn_in")   # seit 1.7.0 Zeilen mit Vorlauf (bis 1.6.6 "Tage")
    vl = _sp(" (davon %d Vorlauf)", int(bi)) if bi is not None and bi > 0 else ""
    out.append("  Verfahren: %s | Pfade: %d | Pfadlänge: %d Zeilen%s\n" % (x["method"], int(x["n_paths"]),
                                                                         int(x["path_length"]), vl))
    d = x["distribution"]
    if d is not None:
        qc = [c for c in d.columns if len(c) > 1 and c[0] == "q" and c[1].isdigit()]
        for m in _uniq(list(d["metric"])):
            dm = d[d["metric"] == m]
            lab = "cagr (mit Sparplan geldgewichtet, XIRR)" if m == "cagr" else m
            out.append(_sp("\n  %s\n  %-14s %10s %s\n", lab, "Strategie", "Mittel",
                           "".join(_sp("%10s", q) for q in qc)))
            for i in range(len(dm)):
                out.append(_sp("  %-14s %10s %s\n", dm["strategy"].iloc[i], fv(float(dm["mean"].iloc[i]), m),
                               "".join(_sp("%10s", fv(float(dm[q].iloc[i]), m)) for q in qc)))
    if x.get("paired") is not None:
        out.append("\n  Gepaarter Vergleich gegen '%s' (gleiche Pfade)\n" % x["benchmark"])
        p = x["paired"]
        neutral = "direction" in p.columns and bool((p["direction"] == "neutral").any())
        labs = [p["metric"].iloc[i] + "*" if "direction" in p.columns and p["direction"].iloc[i] == "neutral"
                else p["metric"].iloc[i] for i in range(len(p))]
        wk = max([14] + [len(t) for t in labs])   # seit 1.7.0: Spalte Kennzahl so breit wie der längste Name
        out.append(_sp("  %-14s %-*s %10s %8s %17s %11s %11s %11s\n", "Strategie", wk, "Kennzahl", "P(besser)", "SE",
                       "95%-Intervall", "Diff q05", "Diff Median", "Diff q95"))
        for i in range(len(p)):
            m = p["metric"].iloc[i]
            lab = labs[i]
            out.append(_sp("  %-14s %-*s %9.1f%% %7.1f%%  [%5.1f%%, %5.1f%%] %11s %11s %11s\n", p["strategy"].iloc[i],
                           wk, lab, 100 * float(p["p_better"].iloc[i]), 100 * float(p["se"].iloc[i]),
                           100 * float(p["p_lower"].iloc[i]), 100 * float(p["p_upper"].iloc[i]),
                           fv(float(p["diff_q05"].iloc[i]), m), fv(float(p["diff_median"].iloc[i]), m),
                           fv(float(p["diff_q95"].iloc[i]), m)))
        if neutral:
            out.append("  * ohne feste Richtung: Anteil der Pfade mit größerem Wert als der Benchmark\n")
    out.append("%s\n" % _LINE)
    return "".join(out)


_DARK3 = ["#E16A86", "#50A315", "#009ADE", "#B88A00", "#00AD9A", "#C86DD7"]


def _plot_study(x, metric="cagr", width=640, height=420):
    """Ungewichtete Dichten einer Kennzahl je Strategie als SVG (R: ``plot.SimLevBootstrapStudy``).

    Args:
        metric: Spalte von ``results`` (z. B. ``"cagr"``).
        width, height: Größe in Pixeln.
        file: Dateiname auf ``.svg`` (sonst wird nichts geschrieben).

    Returns:
        :class:`simlev.SimLevPlot`; ``data``: ``density`` (``strategy``, ``x``, ``density``: die gezeichneten
        Punkte der Kerndichte ``.sl_kde`` je Strategie im Wertebereich der Kennzahl). Gauß-Kerndichte mit Bandbreite
        nach Silverman (ist min(sd, IQR/1,34) = 0, gilt der Reihe nach sd, |x_1| oder 1), auf 512 Gitterpunkten direkt
        summiert, ab mehr als 1e8 / 512 Werten (rund 195 000) mit linearem Binning auf das Gitter.
    """
    from ._iau_svg import _esc, _jl_fmt, _jl_max, _jl_maximum, _jl_minimum, _jl_str as J
    tab = x["results"]
    strats = [str(v) for v in x["strategies"]]
    # seit 1.6.5: metric aus den Zahlenspalten von results; Strategien mit weniger als 2 endlichen Werten
    # fehlen mit Hinweis, sind es alle: Fehler (bis 1.6.4 innere Meldung von bw.nrd0 bzw. KeyError)
    num = [str(c) for c in tab.columns if tab[c].dtype.kind in "fiu" and str(c) not in ("path", "weight", "combo", "tries")]
    metric = chk_scalar(metric)
    chk_choice(metric, "plot", "metric", num)
    mv = tab[metric].to_numpy(dtype=np.float64)
    sv = tab["strategy"].to_numpy()
    dl = [mv[sv == st] for st in strats]
    okl = [int(np.isfinite(v).sum()) >= 2 for v in dl]
    if not any(okl):
        chk_stop("b1.plot_keine", "plot", metric)
    if not all(okl):
        _message(chk_msg("b1.plot_undef", "plot", metric, ", ".join(s for s, o in zip(strats, okl) if not o)))
    allv = np.concatenate([v for v, o in zip(dl, okl) if o])
    allv = allv[np.isfinite(allv)]
    dens = []
    for v, o in zip(dl, okl):
        if not o:
            dens.append(None)
            continue
        v = v[np.isfinite(v)]
        dd = _sl_gmo.kde(v)   # Gauß-Kerndichte wie .sl_kde in R (slc; nur Grafik)
        dens.append((np.asarray(_get(dd, "x"), dtype=np.float64), np.asarray(_get(dd, "y"), dtype=np.float64)))
    x0, x1 = (0.0, 1.0) if allv.size == 0 else (_jl_minimum(allv), _jl_maximum(allv))
    if x1 == x0:
        x1 = x0 + 1
    y1 = 1e-12
    for d in dens:
        if d is not None:
            y1 = _jl_max(y1, 0.0 if d[1].size == 0 else _jl_maximum(d[1]))
    ml, mr, mt, mb = 60, 20, 40, 50
    pw, ph = width - ml - mr, height - mt - mb

    def sx(v):
        return ml + (v - x0) / (x1 - x0) * pw

    def sy(v):
        return mt + ph - v / y1 * ph

    out = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%s\" height=\"%s\" viewBox=\"0 0 %s %s\" "
           "font-family=\"sans-serif\" font-size=\"12\">\n" % (J(width), J(height), J(width), J(height)),
           "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>\n",
           "<text x=\"%s\" y=\"22\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"bold\">%s</text>\n"
           % (J(width / 2), _esc("Verteilung %s (%s, %d Pfade)" % (metric, x["method"], int(x["n_paths"])))),
           "<rect x=\"%s\" y=\"%s\" width=\"%s\" height=\"%s\" fill=\"none\" stroke=\"black\"/>\n"
           % (J(ml), J(mt), J(pw), J(ph)),
           "<text x=\"%s\" y=\"%s\" text-anchor=\"middle\">%s</text>\n" % (J(ml + pw / 2), J(height - 12), _esc(metric)),
           "<text x=\"16\" y=\"%s\" text-anchor=\"middle\" transform=\"rotate(-90 16 %s)\">Dichte</text>\n"
           % (J(mt + ph / 2), J(mt + ph / 2))]
    rs, rx, ry = [], [], []
    for i, dd in enumerate(dens, start=1):
        col = _DARK3[(i - 1) % len(_DARK3)]
        if dd is None:
            out.append("<text x=\"%s\" y=\"%s\">%s</text>\n" % (J(width - mr - 95), J(mt + 16 * i + 4),
                                                                _esc(strats[i - 1] + " (nicht definiert)")))
            continue
        gx, gy = dd
        keep = [(a, b) for a, b in zip(gx.tolist(), gy.tolist()) if x0 <= a <= x1]
        pts = " ".join(_jl_fmt("%.2f", sx(a)) + "," + _jl_fmt("%.2f", sy(b)) for a, b in keep)
        out.append("<polyline fill=\"none\" stroke=\"%s\" stroke-width=\"1.5\" points=\"%s\"/>\n" % (col, pts))
        out.append("<line x1=\"%s\" y1=\"%s\" x2=\"%s\" y2=\"%s\" stroke=\"%s\" stroke-width=\"1.5\"/><text x=\"%s\" "
                   "y=\"%s\">%s</text>\n" % (J(width - mr - 120), J(mt + 16 * i), J(width - mr - 100), J(mt + 16 * i), col,
                                            J(width - mr - 95), J(mt + 16 * i + 4), _esc(strats[i - 1])))
        rs += [strats[i - 1]] * len(keep)
        rx += [a for a, _ in keep]
        ry += [b for _, b in keep]
    out.append("</svg>\n")
    data = {"density": pd.DataFrame({"strategy": np.array(rs, dtype=object), "x": np.array(rx, dtype=np.float64),
                                     "density": np.array(ry, dtype=np.float64)})}
    return "".join(out), data


from ._iau_svg import _plot_method  # noqa: E402

SimLevBootstrapStudy.plot = _plot_method(_plot_study, "SimLevBootstrapStudy")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), [
    "bootstrap_study_metrics", "bootstrap_study", "SimLevBootstrapStudy", "SummarySimLevBootstrapStudy"
])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._boo_bootstrap import (  # noqa: E402
    _duplicated, _pfad_filled, _aux_type_of, _is_config, _R_QUANT_NA, _boot_setup, _draw_path, _res_get, _R_LAENGE,
    _par_lapply
)
from ._ent_bootstrap import _sp, _strip1, _keep_count  # noqa: E402
from ._gnu_bootstrap import _stop, _get  # noqa: E402
from ._gnu_bootstrap import _NAN, _warn, _seq_dates, _ret_paar, _R_NA_BED  # noqa: E402
from ._sim_bootstrap import _LINE  # noqa: E402
from ._ueb_bootstrap import _summary_study  # noqa: E402
