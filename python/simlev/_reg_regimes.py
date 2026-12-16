"""Regime-Erkennung mit einem Gauss'schen Hidden-Markov-Modell (Gegenstück zu ``r/R/reg_regimes.R``).

- :func:`regime_hmm`     schätzt K Marktphasen aus den Periodenrenditen einer
  oder mehrerer Reihen (Baum-Welch, mehrere Startwerte); liefert gefilterte
  und geglättete Wahrscheinlichkeiten sowie den Viterbi-Pfad
- :func:`regime_states`  legt die Regime auf einen Tageskalender
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from ._ipr_pruefen import chk_msg, chk_stop   # seit 1.6.5
from ._ipr_pruefen import flach_stop   # seit 1.7.0
from . import _reg_dependence_core as _core
from . import _gzu_lib
from . import (
    _gnu_dependence as _dep_gnu, _reg_dependence as _dep_reg, _abh_dependence as _dep_abh, _ipr_pruefen as _dep_ipr,
    _gnu_util as _dep_gnu_util, _gnu_data_prep as _dep_gnu_data_prep, _ind_dependence as _dep_ind,
    _kon_dependence as _dep_kon
)
from ._r import fmt as _fmt
from ._r.rlist import RList
from . import _ext
from ._reg_util import _cov2cor
from ._kon_util import _kal_ppy
from ._reg_util import _which_max

__all__ = ["regime_hmm", "regime_states", "SimLevHMM"]

_NA = _fmt.NA_REAL       # R's NA_real_


def _e4_dates(dv, fn):
    """Datumsvektor (Datum/Zeitpunkt oder Text, wie R Date/character), keine Zahl, keine Kategorie, nicht leer
    (R ``regime_states``)."""
    import datetime as _dt
    ok = False
    if _dep_gnu.chk_is_factor(dv):
        ok = False
    elif isinstance(dv, (str, _dt.date, np.datetime64)):
        ok = True
    elif isinstance(dv, (pd.Series, pd.Index)):
        # seit 1.6.5: Fehlwerte (NaN, pd.NA, None, NaT) in Text- und Objektspalten wie R und Julia; eine
        # Zahlenspalte bleibt abgelehnt
        ok = len(dv) >= 1 and (pd.api.types.is_datetime64_any_dtype(dv.dtype) or
                               (getattr(dv.dtype, "kind", "O") not in "fiubc" and
                                all(isinstance(v, (str, _dt.date, np.datetime64)) or _dep_kon._e4_isna(v) for v in dv)))
    elif isinstance(dv, (list, tuple, np.ndarray)):
        a = np.asarray(dv)
        ok = a.ndim == 1 and a.size >= 1 and (a.dtype.kind in "MU" or
                                              all(isinstance(v, (str, _dt.date, np.datetime64)) or v is None for v in a.tolist()))
    if not ok:
        _dep_gnu.chk_stop("e4.daten", fn)
    return dv


def _hmm_em(X, k, init, max_iter, tol, ridge):
    """Baum-Welch-EM des Gauss'schen HMM aus einem Startwert (``.hmm_em``).

    Args:
        X: Matrix Perioden x Spalten.
        k: Anzahl Zustände.
        init: dict ``mu`` (k x Spalten), ``S`` (Liste k Kovarianzmatrizen),
            ``A`` (Übergangsmatrix k x k); Startverteilung gleichverteilt.
        max_iter, tol: Höchstzahl Iterationen und relative Abbruchschranke
            (Abbruch, wenn sich die Log-Likelihood um weniger als
            ``tol * (1 + |logL|)`` ändert).
        ridge: Matrix, die jeder Kovarianzmatrix im M-Schritt zugeschlagen wird.

    Returns:
        dict ``mu``, ``S``, ``A``, ``p0``, ``ll``, ``filtered``, ``smoothed``,
        ``lB``, ``iter``; ``ll``, ``filtered``, ``smoothed`` und ``lB`` zu den
        gelieferten (zuletzt geschätzten) Parametern.
    """
    # E- und M-Schritte im Kern (core/slk_reg_research.h, hmm_em; bis 1.4.3 hier in Python); ein Fehler dort
    # verwirft wie in R den Startwert (regime_hmm fängt ihn ab)
    ni = int(max_iter)                     # max_iter = 0: nur der E-Schritt zum Startwert
    if ni < 0:                             # R: seq_len(max_iter) scheitert
        raise ValueError("argument of length 0")
    r = _core.hmm_em(np.asarray(X, dtype=np.float64), int(k), init["mu"], init["S"], init["A"], ni, float(tol), ridge)
    if r is None:
        raise ValueError(chk_msg("m.hmm_em"))
    return r


def _hmm_init_cl(X, cl, k, ridge):
    """HMM-Startwert aus einer Einteilung der Perioden in k Gruppen (``.hmm_init_cl``).

    Mittelwert und Kovarianz (plus ``ridge``) je Gruppe, Übergangsmatrix 0.9
    auf der Diagonale, Rest gleich verteilt.
    """
    return _hmm_init_kern(X, np.asarray(cl, dtype=np.float64).ravel(), k, 0, ridge)


def _hmm_init_kern(X, cl, k, win, ridge):
    """Startwert im Kern (``core/slk_reg_research.h``, ``hmm_init``, reg_hmm_init; bis 1.6.6 hier): Mittelwert
    (leere Klasse NaN) und Kovarianz (unter zwei Zeilen NA) plus ``ridge`` je Klasse, Übergangsmatrix; ``cl = None``:
    Klassen aus der Rangeinteilung von :func:`_hmm_init_rank`. ``None``, wenn die Einteilung scheitert."""
    X = np.asarray(X, dtype=np.float64)
    if X.ndim == 1:
        X = X.reshape(-1, 1)
    Tn, d = X.shape
    k = int(k)
    rid = np.broadcast_to(np.asarray(ridge, dtype=np.float64), (d, d))   # wie cov + ridge (Zahl oder Matrix)
    parts = [np.ravel(X, order="F")] + ([cl] if cl is not None else []) + [np.ravel(rid, order="F")]
    o = np.empty(int(k * d + d * d * k + k * k + 1))
    x_hmm_init = np.ascontiguousarray(np.asarray(np.concatenate(parts), dtype=np.float64).ravel())
    _ext.reg_hmm_init(x_hmm_init, float(Tn), float(d), float(k), float(win), 1.0 if cl is None else 0.0, o)
    if o[k * d + d * d * k + k * k] != 0:
        return None
    mu = o[:k * d].reshape((k, d), order="F")
    S = [o[k * d + j * d * d:k * d + (j + 1) * d * d].reshape((d, d), order="F") for j in range(k)]
    A = o[k * d + d * d * k:k * d + d * d * k + k * k].reshape((k, k), order="F")
    return {"mu": mu, "S": S, "A": A}


def _hmm_init_rank(X, k, win, ridge):
    """Deterministischer HMM-Startwert (``.hmm_init_rank``).

    Rangeinteilung einer rollierenden Volatilität (Wurzel des gleitenden
    Mittelwerts von ``rowSums(X^2)`` über ``win`` Perioden; fehlende
    Anfangswerte = Median) in k gleich große Gruppen (``cut(rank(vol), k)``),
    daraus :func:`_hmm_init_cl`.
    """
    r = _hmm_init_kern(X, None, k, win, ridge)
    if r is not None:
        return r
    # ohne endliche Volatilität ranken alle Perioden in ihrer Reihenfolge (R rank mit na.last); Klassen cut(1:n, k) seit
    # 1.7.0 im Kern (ind_cut_seq); scheitert cut (k < 2), kommt die Meldung von cut wie bisher
    n = np.asarray(X).shape[0]
    cl = np.empty(n + 1)
    _ext.ind_cut_seq(float(n), float(k), cl)
    if cl[n] != 0:
        _dep_reg._cut_n(np.arange(1.0, n + 1), k)
    return _hmm_init_cl(X, cl[:n].astype(np.int64), k, ridge)


class SimLevHMM(RList):
    """Ergebnis von :func:`regime_hmm` (R-Klasse ``SimLevHMM``)."""

    r_class = ("SimLevHMM",)

    def format(self):
        x = self
        lines = [_fmt.sprintf("Hidden-Markov-Modell: %d Zustände auf %s (%s), %d Perioden, logL %.1f, BIC %.1f\n",
                              int(x["k"]), ", ".join(x["columns"]), x["frequency"], len(x["dates"]),
                              float(x["loglik"]), float(x["bic"]))]
        mu = np.asarray(x["means"], dtype=np.float64)
        vo = np.asarray(x["volatility"], dtype=np.float64)
        share = np.asarray(x["share"], dtype=np.float64)
        dur = np.asarray(x["duration"], dtype=np.float64)
        for j in range(int(x["k"])):
            lines.append(_fmt.sprintf("  Z%d: Anteil %.0f %%, erwartete Dauer %.1f Perioden, Rendite %s %% p. a., Vola %s %%",
                                      j + 1, 100 * share[j], dur[j], "/".join(_dep_abh._sprintf_vec("%.1f", mu[j, :])),
                                      "/".join(_dep_abh._sprintf_vec("%.1f", vo[j, :]))))
        if x.get("iterations") is not None:    # seit 1.6.5: Schritte der Schätzung
            lines.append(_fmt.sprintf("  Schritte: %d%s%s", int(x["iterations"]),
                                      "" if x.get("converged") else " (Grenze erreicht)",
                                      _fmt.sprintf(", %d Startwert(e) verworfen", int(x["n_failed"]))
                                      if int(x.get("n_failed") or 0) > 0 else ""))
        if x.get("bic_1") is not None:         # seit 1.7.0: Vergleich mit dem Modell ohne Regime
            lines.append(_fmt.sprintf("  Ohne Regime (ein Zustand): logL %.1f, BIC %.1f%s", float(x["loglik_1"]),
                                      float(x["bic_1"]), " - nach BIC besser" if x["bic_1"] < x["bic"] else ""))
        lines.append("\nÜbergangsmatrix")
        T = x["transition"]
        lines.append(_fmt.print_matrix(pd.DataFrame(_fmt.r_round(np.asarray(T, dtype=np.float64), 3),
                                                    index=T.index, columns=T.columns)))
        F = np.asarray(x["filtered"], dtype=np.float64)
        last = F[F.shape[0] - 1, :]
        w = _which_max(last)
        lines.append(_fmt.sprintf("\nAktueller Zustand (gefiltert): Z%d mit %.0f %%", w + 1, 100 * _dep_ind._rmax(last)))
        return "\n".join(lines)

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def _plot_hmm(x, data=None, width=900, height=380):
    """``plot.SimLevHMM`` (SVG): gefilterte Wahrscheinlichkeit des unruhigsten Zustands über der Zeit.

    Zeichnet wie Julia mit den Bausteinen der Rastergrafiken (``_grid_svg``, ``_grid_lines`` aus _iau_svg.py).
    ``data`` wird wie in R angenommen und nicht verwendet.
    Liefert ``(svg, data)``: ``filtered`` (``date``, ``probability``).
    """
    del data  # R plot.SimLevHMM(x, data = NULL, ...): data bleibt ungenutzt
    k = int(x["k"])
    top = np.asarray(x["filtered"], dtype=np.float64)[:, k - 1].copy()
    dates = np.asarray(x["dates"]).astype("datetime64[D]")
    data = {"filtered": pd.DataFrame({"date": dates, "probability": top})}
    lab = "P(Z%d | bis t)" % k
    svg = _grid_svg(["p"], lambda _: (lambda c, box: _grid_lines(
        c, box, [(_dep_gnu._days(x["dates"]), top, "#B5562B", lab)], ylim=(0.0, 1.0), hline=[(0.5, "grey")], dates=True,
        ylabel=lab, title="Gefilterte Wahrscheinlichkeit des unruhigsten Zustands (Z%d)" % k)),
        width=width, height=height)
    return svg, data


def regime_hmm(data, columns, *, k=2, frequency=("week", "day", "month"), n_start=5, max_iter=5000, tol=1e-7, seed=1):
    """Hidden-Markov-Modell für Marktregime.

    Gauß'sches HMM mit ``k`` Zuständen (eigener Mittelwert und eigene Kovarianzmatrix je Zustand) auf den
    Periodenrenditen der Spalten, geschätzt mit dem Baum-Welch-Algorithmus aus mehreren Startwerten. Die Zustände
    werden nach Volatilität sortiert (Zustand 1 = ruhigster; bei mehreren Spalten nach der Wurzel der mittleren
    Varianz über die Spalten, bei Gleichstand in der Reihenfolge der Schätzung). Für Handelsregeln und bedingte Analysen sind die
    **gefilterten** Wahrscheinlichkeiten maßgeblich - sie nutzen bei gegebenen Parametern nur Daten bis zum
    jeweiligen Zeitpunkt (die Parameter selbst sind auf der ganzen Historie geschätzt);
    geglättete Wahrscheinlichkeiten und der Viterbi-Pfad verwenden die ganze Historie und dienen nur der
    Beschreibung.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Spalte ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Grenzen (seit 1.7.1):
        Zeigen die Daten keine Regime, ist die Likelihood flach: ``loglik`` und die Zustände hängen dann vom Start ab;
        maßgeblich ist der Vergleich mit ``bic_1``. Seit 1.7.1 wird ein Zustand, der in einem Schritt weniger Gewicht
        als d + 1 Perioden trägt, in diesem Schritt nicht neu geschätzt, und jede Varianz eines Zustands ist
        mindestens 1/1000 der Varianz der Daten (Volatilität mindestens rund 3 % der Daten); bis 1.7.0 konnte ein
        Zustand auf eine einzelne Periode zusammenfallen, und ein Ausreißer in der letzten Periode führte oft zum
        Abbruch („Schätzung fehlgeschlagen“). Ein einzelner Ausreißer kann weiterhin als eigener Zustand erscheinen
        und den BIC zu Regimen kippen. Ausreißer-Grenze in einer Simulationsstudie (nur simulierte Daten;
        normalverteilte Renditen ohne Regime, ein Wert auf Mittelwert plus m Standardabweichungen gesetzt): Bei 250
        Perioden meldet der BIC ab m = 7 fast immer Regime, darunter in keinem Lauf; bei 1 250 Perioden ab m = 8. In
        der ersten Periode liegt die Grenze eine Stufe tiefer (m = 6 bzw. 7), und der zweite Zustand umfasst dort oft
        nur diese Periode (Anteil 1/T), auch unterhalb der Grenze. Bei dicken Rändern (t-Verteilung mit 5
        Freiheitsgraden) oder GARCH(1,1)-Volatilität ohne Regime meldet der BIC-Vergleich meist Phasen, bei 250 /
        500 / 1 250 / 2 500 Perioden in 34 / 71 / 100 / 100 % (t) bzw. 23 / 56 / 98 / 100 % (GARCH) der Läufe; die
        Zustände sind dann Phasen hoher und niedriger Schwankung, keine getrennten Regime. Schwache Regime
        (Volatilität 2 % und 3 % je Periode) erkennt der BIC erst mit vielen Perioden: in 1 / 5 / 38 / 91 % der Läufe.

    Args:
        data: DataFrame mit Spalte ``date`` (Date oder umwandelbar) und den Kursspalten (Niveaus, keine Renditen);
            fehlende Kurse werden fortgeschrieben. Das Argument ``data`` von ``plot()`` wird nicht verwendet.
        columns: Zeichenvektor der Kursspalten (eine oder mehrere; bei mehreren ein multivariates Modell mit
            Kovarianzmatrix je Zustand).
        k: Anzahl Zustände (ganze Zahl >= 2, Standard 2); es werden mindestens ``k * max(50, 5 * d)`` Perioden
            benötigt (d = Zahl der Spalten; seit 1.7.0, bis 1.6.6 ``50 * k``), sonst Abbruch. Kommen weniger als 10
            Datenwerte (Perioden mal Spalten) auf einen Parameter, erscheint eine Warnung. Spalten ohne Schwankung (z. B. konstante Kurse) sind ein Fehler.
            Seit 1.6.4 höchstens 10^8.
        frequency: Periodenlänge der Renditen: ``"week"`` (Standard, ISO-Wochen), ``"day"`` oder ``"month"``. Bei
            ``"day"`` entfallen Tage, an denen alle Renditen 0 sind (z. B. fortgeschriebene Wochenenden).
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        n_start: Anzahl Startwerte (ganze Zahl, Standard 5): der erste aus Quantilen einer rollierenden
            Volatilität (ist sie nirgends bestimmbar, aus ``k`` gleich langen aufeinanderfolgenden Zeitabschnitten),
            die übrigen zufällig; es zählt das Ergebnis mit der höchsten Log-Likelihood.
            Seit 1.6.4 höchstens 10^8.
        max_iter, tol: Höchstzahl Baum-Welch-Iterationen je Start (Standard 5000, bis 1.7.0 300) und relative
            Abbruchschranke: Abbruch, wenn sich die Log-Likelihood um weniger als ``tol * (1 + |logL|)`` ändert
            (Standard 1e-7). Seit 1.6.4 max_iter eine ganze Zahl von 0 bis 10^8, tol eine Zahl ≥ 0.
        seed: Startwert (Standard 1) für die zufälligen Startzuordnungen (nur bei ``n_start > 1``). Mit Startwert
            (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt
            unverändert; mit ``None`` wird genau einmal ein Startwert aus dem Zufallszustand von SimLev gezogen
            (siehe ``simlev_seed()``), wiederholte Aufrufe liefern dann verschiedene Ergebnisse.
            ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevHMM``, eine Liste mit

        - ``transition``: Übergangsmatrix k x k (Zeile = von, Spalte = nach; Namen ``Z1``, ..., ``Zk``).
        - ``means``: Matrix Zustand x Spalte: mittlere Log-Rendite, annualisiert (mal ``ppy``), in Prozent p. a.
        - ``volatility``: Matrix Zustand x Spalte: Volatilität, annualisiert (mal √(ppy)), in Prozent p. a.
        - ``correlation``: Liste der Korrelationsmatrizen je Zustand.
        - ``filtered``, ``smoothed``: Matrizen Perioden x Zustand der gefilterten bzw. geglätteten
          Wahrscheinlichkeiten (Anteil).
        - ``viterbi``: wahrscheinlichster Zustandspfad (ganze Zahlen 1 bis k).
        - ``dates``: Perioden-Enddaten (eine je Zeile von ``filtered``).
        - ``columns``, ``k``, ``frequency``: Einstellungen.
        - ``loglik``, ``bic``: Log-Likelihood und BIC zu den gelieferten Parametern (nach dem letzten M-Schritt
          neu berechnet, ebenso ``filtered`` und ``smoothed``).
        - ``loglik_1``, ``bic_1``: Log-Likelihood und BIC des Modells mit einem Zustand (seit 1.7.0): eine
          Normalverteilung mit Mittelwert und Kovarianz der Daten (plus Ridge-Zuschlag), d + d(d + 1)/2 Parameter.
          Ist ``bic_1`` kleiner als ``bic``, erscheint ein Hinweis: nach BIC zeigen die Daten dann keine Regime, die
          Zustände können Scheinphasen sein.
        - ``iterations``, ``converged``, ``n_failed``: Baum-Welch-Schritte des gewählten Starts, ob die
          Abbruchschranke erreicht wurde (seit 1.7.0 auch, wenn sie genau im letzten erlaubten Schritt erfüllt war;
          sonst Warnung) und Zahl der verworfenen Startwerte. Mit dem Standard max_iter = 5000 (seit 1.7.1) erreichten
          in einer Simulationsstudie (nur simulierte Daten, 250 bis 2 500 Perioden, Reihen mit und ohne Regime) alle
          Schätzungen die Schranke, mit 300 bei Reihen ohne Regime nur rund 60 bis 85 %.
        - ``initial``: Startverteilung der Zustände (Anteile).
        - ``duration``: erwartete Dauer je Zustand in Perioden, 1 / (1 - p_jj).
        - ``ppy``: Perioden je Jahr, geschätzt als (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25).
        - ``share``: mittlere geglättete Wahrscheinlichkeit je Zustand (Anteil).

        ``print()`` fasst die Zustände zusammen, ``plot()`` zeichnet die gefilterte Wahrscheinlichkeit des
        unruhigsten Zustands.

    Details:
        Eingabe ist ein DataFrame mit Kursniveaus; geschätzt wird auf den Log-Renditen von Periodenende zu
        Periodenende. Die Zustände werden danach mit ``regime_states()`` auf einen Tageskalender gelegt, z. B. als
        Signal oder als Bedingung für ``regime_subset()`` und ``dependence_analysis()``.

    Quellen und Abweichungen:
        Angelehnt an Hamilton (1989): gefilterte Wahrscheinlichkeiten wie im Hamilton-Filter; abweichend:
        Gauß'sches HMM ohne autoregressiven Teil (eigener Mittelwert und eigene Kovarianzmatrix je Zustand),
        geschätzt mit dem EM-Verfahren nach Baum u. a. (1970) statt durch numerische Maximierung der Likelihood.
        Vorwärts-Rückwärts-Rekursion mit Skalierung, Neuschätzung der Startverteilung und Viterbi-Pfad nach
        Rabiner (1989) bzw. Viterbi (1967); BIC nach Schwarz (1978) mit k - 1 + k(k - 1) + kd + kd(d + 1)/2
        Parametern. Eigene Festlegungen von SimLev: Ridge-Zuschlag auf die Kovarianzmatrizen, Startwerte aus einer
        Rangeinteilung der rollierenden Volatilität und zufälligen Zuordnungen, Sortierung der Zustände nach
        Volatilität. Anwendung auf Regime-Allokation wie bei Nystrup u. a. (2015); abweichend werden die Parameter
        einmal auf der ganzen Historie geschätzt (dort adaptiv), die gefilterten Wahrscheinlichkeiten sind also
        nur bei gegebenen Parametern frei von Zukunftsinformation.

    Literatur:
        Hamilton, J. D. (1989), A new approach to the economic analysis of nonstationary time series and the
        business cycle, Econometrica 57(2), 357-384, doi:10.2307/1912559; Baum, L. E., Petrie, T., Soules, G. &
        Weiss, N. (1970), Annals of Mathematical Statistics 41(1), 164-171, doi:10.1214/aoms/1177697196; Rabiner,
        L. R. (1989), A tutorial on hidden Markov models and selected applications in speech recognition,
        Proceedings of the IEEE 77(2), 257-286, doi:10.1109/5.18626; Viterbi, A. J. (1967), IEEE Transactions on
        Information Theory 13(2), 260-269, doi:10.1109/TIT.1967.1054010; Schwarz, G. (1978), Estimating the
        dimension of a model, Annals of Statistics 6(2), 461-464, doi:10.1214/aos/1176344136; Nystrup, P., Hansen,
        B. W., Madsen, H. & Lindström, E. (2015), Regime-based versus static asset allocation: Letting the data
        speak, Journal of Portfolio Management 42(1), 103-109, doi:10.3905/jpm.2015.42.1.103.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 2920
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        vol = np.resize(np.repeat([0.006, 0.02], [500, 200]), n)   # ruhig / turbulent
        d["aktien"] = 100 * np.exp(np.cumsum(rng.normal(2e-4, vol)))
        hmm = simlev.regime_hmm(d, "aktien", k=2)
        print(hmm["volatility"])
    """
    frequency = _dep_ipr._match_arg(frequency, ("week", "day", "month"), "frequency", fn="regime_hmm")
    kv = np.atleast_1d(np.asarray(k, dtype=object))
    ok = (kv.size == 1 and isinstance(kv[0], (int, float, np.integer, np.floating)) and not isinstance(kv[0], (bool, np.bool_))
          and math.isfinite(float(kv[0])) and float(kv[0]) == float(_fmt.r_round(float(kv[0]))) and float(kv[0]) >= 2)
    fn = "regime_hmm"                                          # seit 1.6.4 vor der Rechnung
    if not ok or _dep_gnu.chk_is_factor(k):                         # seit 1.6.4 ohne Wert
        chk_stop("c.m_regime_hmm")
    _dep_gnu.chk_max(kv[0], _dep_gnu.SL_MAX_N, fn, "k")
    columns = _dep_abh._e4_names(columns, fn, "columns")
    _dep_abh._e4_data(data, columns, fn)
    n_start = _dep_kon._e4_count(n_start, fn, "n_start")
    max_iter = _dep_kon._e4_count(max_iter, fn, "max_iter", lo=0)
    tol = _dep_gnu.chk_num1(tol, fn, "tol", lo=0)
    k = int(float(kv[0]))
    rd = _dep_abh._dep_returns(data, columns, None, frequency)
    X = rd[columns].to_numpy(dtype=np.float64)
    Tn, d = X.shape
    # seit 1.7.0 Mindestzahl k * max(50, 5 * Spalten) Perioden (bis 1.6.6 50 * k), Zahl der Parameter und Merker
    # "weniger als 10 Datenwerte je Parameter" im Kern (hmm_mindest, reg_hmm_mindest)
    mz = np.empty(3)
    _ext.reg_hmm_mindest(float(Tn), float(d), float(k), mz)
    if Tn < mz[0]:
        raise ValueError(chk_msg("m.regime_hmm", Tn, int(mz[0])))
    flach_stop(fn, X, list(columns))              # seit 1.7.0 die eine Prüfung (Standardabweichung <= 1e-10)
    if mz[2] == 1:
        _sw.warn(_dep_gnu.chk_msg("c.hmm_parameter", fn, int(mz[1]), Tn, d))
    dd = _dep_gnu._days(rd["date"].to_numpy())
    ppy = float(_kal_ppy(dd, None, 0))   # seit 1.7.0 im Kern: (Tn - 1) / Spanne in Jahren
    # ridge diag(1e-10 + 1e-6 mittlere Varianz) und Fenster max(4, round(ppy / 12)) im Kern (hmm_prep, reg_hmm_prep;
    # bis 1.6.6 hier); seit 1.7.0 dazu loglik und BIC des Modells mit einem Zustand (Vergleich ohne Regime)
    pr = np.empty(int(d * d + 3))
    _ext.reg_hmm_prep(np.ascontiguousarray(np.asarray(np.ravel(X, order="F"), dtype=np.float64).ravel()), float(Tn),
                      float(d), float(ppy), pr)
    ridge = pr[:d * d].reshape((d, d), order="F")
    win = int(pr[d * d])

    rs = _gzu_lib.main_stream(seed, "regime_hmm") if n_start >= 2 else None   # Hauptstrom, nur bei Zufallsstarts
    inits = []
    for s in range(1, int(n_start) + 1):
        if s == 1:
            inits.append(_hmm_init_rank(X, k, win, ridge))
        else:
            inits.append(_hmm_init_cl(X, np.asarray(_gzu_lib.sample(k, Tn, replace=True, stream=rs), dtype=np.int64), k, ridge))
    fits = []
    n_failed = 0
    for i in inits:
        try:
            fits.append(_hmm_em(X, k, i, max_iter, tol, ridge))
        except Exception:  # noqa: BLE001 - tryCatch(error = NULL)
            n_failed += 1                      # seit 1.6.5
            continue
    if not fits:
        chk_stop("c.m_regime_hmm_3")
    wm = np.empty(1)
    _ext.reg_which_max(np.ascontiguousarray(np.asarray([fi["ll"] for fi in fits], dtype=np.float64).ravel()), wm)
    j = int(wm[0])                                       # bester Start (which.max) im Kern seit 1.7.0
    f = fits[j - 1 if j > 0 else None]
    converged = bool(int(f["abbruch"]) == 1)   # seit 1.7.0 aus dem Abbruchmerker (bis 1.6.6 iter < max_iter)
    if not converged:
        _sw.warn(_dep_gnu.chk_msg("c.hmm_grenze", fn, int(max_iter)))
    # Ordnung nach Volatilität (stabil) und Kennzahlen im Kern (hmm_order, reg_hmm_order; bis 1.6.6 hier)
    xs = [np.ravel(f["mu"], order="F")] + [np.ravel(s, order="F") for s in f["S"]] + \
        [np.ravel(f["A"], order="F"), np.ravel(f["p0"]), np.ravel(f["smoothed"], order="F")]
    ho = np.empty(int(k + k * k + 2 * k * d + 3 * k + 1))
    x_hmm_order = np.ascontiguousarray(np.asarray(np.concatenate(xs), dtype=np.float64).ravel())
    _ext.reg_hmm_order(x_hmm_order, float(Tn), float(d), float(k), float(ppy), float(f["ll"]), ho)
    o = ho[:k].astype(np.int64) - 1
    h = k + k * k
    A = ho[k:h].reshape((k, k), order="F")
    S = [f["S"][i] for i in o]
    # Viterbi-Pfad aus lB, log(A) und log(p0) im Kern (seit 1.7.0, reg_viterbi; NA/NaN: rs.viterbi_na)
    xv = np.concatenate([np.ravel(f["lB"][:, o], order="F"), np.ravel(A, order="F"), np.ravel(f["p0"][o])])
    vo = np.empty(int(Tn + 1))
    _ext.reg_viterbi(np.ascontiguousarray(np.asarray(xv, dtype=np.float64).ravel()), float(Tn), float(k), vo)
    if vo[Tn] != 0:
        chk_stop("rs.viterbi_na", fn)
    path = vo[:Tn].astype(np.int64)
    zn = ["Z%d" % (j + 1) for j in range(k)]
    bic = float(ho[h + 2 * k * d + 2 * k])
    # seit 1.7.0: Hinweis, wenn das Modell mit einem Zustand nach BIC besser ist
    if pr[d * d + 2] < bic:
        _dep_gnu_util._message(chk_msg("c.hmm_ein_zustand", fn, float(pr[d * d + 2]), bic, k))
    out = SimLevHMM()
    out["transition"] = pd.DataFrame(A, index=zn, columns=zn)
    out["means"] = pd.DataFrame(ho[h:h + k * d].reshape((k, d), order="F"), index=zn, columns=columns)
    out["volatility"] = pd.DataFrame(ho[h + k * d:h + 2 * k * d].reshape((k, d), order="F"), index=zn, columns=columns)
    out["correlation"] = [_cov2cor(s) for s in S]
    out["filtered"] = f["filtered"][:, o]
    out["smoothed"] = f["smoothed"][:, o]
    out["viterbi"] = path
    out["dates"] = rd["date"].to_numpy()
    out["columns"] = columns
    out["k"] = k
    out["loglik"] = f["ll"]
    out["bic"] = bic
    out["loglik_1"] = float(pr[d * d + 1])     # seit 1.7.0
    out["bic_1"] = float(pr[d * d + 2])
    out["initial"] = pd.Series(ho[h + 2 * k * d + k:h + 2 * k * d + 2 * k], index=zn)
    out["duration"] = pd.Series(ho[h + 2 * k * d:h + 2 * k * d + k], index=zn)
    out["frequency"] = frequency
    out["ppy"] = ppy
    out["share"] = ho[h + 2 * k * d + 2 * k + 1:]
    out["iterations"] = int(f["iter"])          # seit 1.6.5
    out["converged"] = converged
    out["n_failed"] = int(n_failed)
    return out


def regime_states(x, dates, *, type=("filtered", "smoothed", "viterbi"), output=("state", "probability"),
                  state_prob=None, lag=1):
    """Regime auf einen Tageskalender legen.

    Ordnet jedem Tag den Zustand bzw. die Wahrscheinlichkeit zu, die zum Ende der letzten abgeschlossenen Periode
    (plus ``lag`` Tage) bekannt war. Mit ``type = "filtered"`` (Standard) nutzt jeder Wert nur Renditen bis zum jeweiligen Periodenende. Die
    Parameter des Modells (Mittelwerte, Kovarianzen, Übergangsmatrix) schätzt ``regime_hmm()`` aber aus der ganzen
    Historie: frei von Zukunftsinformation ist das Ergebnis nur für Tage nach dem Ende der Schätzdaten (für einen
    Backtest das Modell auf einem früheren Abschnitt schätzen). Bis 1.6.6 versprach die Hilfe das ohne Einschränkung.

    Args:
        x: Objekt der Klasse ``SimLevHMM`` aus ``regime_hmm()``.
        dates: Zieldaten: Date-Vektor (oder umwandelbar) oder DataFrame mit Spalte ``date``, z. B. derselbe
            Datensatz wie in ``regime_hmm()``.
        type: ``"filtered"`` (Standard), ``"smoothed"`` oder ``"viterbi"`` (die beiden letzten nutzen die ganze
            Historie - nur zur Beschreibung; es erscheint eine Warnung).
        output: ``"state"`` (Standard: Nummer 1 bis k des wahrscheinlichsten Zustands bzw. Viterbi-Zustand) oder
            ``"probability"`` (Wahrscheinlichkeit von ``state_prob`` als Anteil; nicht mit ``type = "viterbi"``).
        state_prob: Zustandsnummer (1 bis k) für ``output = "probability"``; Standard ``x["k"]``, der unruhigste
            Zustand.
            Seit 1.6.4 eine ganze Zahl von 1 bis k.
        lag: Verzögerung in Kalendertagen (Standard 1): Der Wert einer Periode gilt ab Periodenende + ``lag``
            Tage; 0 = schon am Periodenende.
            Seit 1.6.4 eine ganze Zahl ≥ 0.

    Returns:
        numpy-Vektor (float) mit einem Wert je Datum in ``dates``: Zahlen 1.0 bis k (Zustand) bzw.
        Wahrscheinlichkeiten als Anteil; ``NaN`` vor dem ersten Periodenende + ``lag``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 2920
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        vol = np.resize(np.repeat([0.006, 0.02], [500, 200]), n)
        d["aktien"] = 100 * np.exp(np.cumsum(rng.normal(2e-4, vol)))
        hmm = simlev.regime_hmm(d, "aktien", k=2)
        print(pd.Series(simlev.regime_states(hmm, d)).value_counts())
    """
    type = _dep_ipr._match_arg(type, ("filtered", "smoothed", "viterbi"), "type", fn="regime_states")
    output = _dep_ipr._match_arg(output, ("state", "probability"), "output", fn="regime_states")
    fn = "regime_states"                                       # seit 1.6.4 vor der Rechnung
    if not isinstance(x, SimLevHMM):
        _dep_gnu.chk_stop("klasse", fn, "x", "regime_hmm()")
    if state_prob is None:
        state_prob = x["k"]
    if isinstance(dates, pd.DataFrame):
        _dep_gnu.chk_cols(dates, ["date"], fn)
    _e4_dates(dates["date"] if isinstance(dates, pd.DataFrame) else dates, fn)
    state_prob = _dep_gnu.chk_int1(state_prob, fn, "state_prob", lo=1, hi=x["k"])
    lag = _dep_gnu.chk_int1(lag, fn, "lag", lo=0)
    if type != "filtered":
        _sw.warn(chk_msg("c.m_regime_states"))
    src = dates["date"] if isinstance(dates, pd.DataFrame) else dates
    d = _dep_gnu_data_prep._to_date(src, "regime_states: dates")
    P = {"filtered": x["filtered"], "smoothed": x["smoothed"], "viterbi": None}[type]
    if output == "probability" and P is None:
        chk_stop("c.m_regime_states_2")
    # Auswahl im Kern (regime_pick, reg_regime_pick; bis 1.6.6 hier): Wert der letzten Periode mit Ende + lag <= Tag,
    # Zustand als erstes Maximum der Zeile (max.col "first"); NA davor und bei fehlendem Datum
    M = np.asarray(x["viterbi"], dtype=np.float64).reshape(-1, 1) if P is None else np.asarray(P, dtype=np.float64)
    dv = np.atleast_1d(np.asarray(_dep_gnu._days(d), dtype=np.float64))
    ref = np.asarray(_dep_gnu._days(x["dates"]), dtype=np.float64)
    nd = dv.size
    art = 1 if (output == "state" and P is not None) else 0
    r = np.empty(int(nd + 1))
    x_regime_pick = np.ascontiguousarray(np.asarray(np.concatenate([np.ravel(M, order="F"), ref, dv]),
                                                    dtype=np.float64).ravel())
    _ext.reg_regime_pick(x_regime_pick, float(ref.size), float(M.shape[1]), float(nd), float(art),
                         float(int(state_prob) if output == "probability" else 1), float(lag), r)
    return r[:nd].copy()


# plot.SimLevHMM (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_hmm, "SimLevHMM")``
from ._iau_svg import _grid_lines, _grid_svg, _plot_method  # noqa: E402

SimLevHMM.plot = _plot_method(_plot_hmm, "SimLevHMM")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__) + ["_hmm_em", "_hmm_init_cl", "_hmm_init_rank"])
