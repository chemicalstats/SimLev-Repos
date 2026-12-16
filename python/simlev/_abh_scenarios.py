"""Szenarien mit eigenen Annahmen und Stresstests (Gegenstück zu ``r/R/abh_scenarios.R``).

- :func:`scenario_copula`  Szenarien aus t- bzw. Gauss-Copula mit empirischen
  Rändern, optional unter Stress

Diese Datei enthält:
  _scen_frame()  Szenario-Tabelle aus Daten (Renditen in Prozent je Periode, Zustände verzögert).
  _scen_cop_out()
  _scen_stress_check()
  _scen_copula_vine()
Hüllen im Modul simlev._ext: src/_ext_abh.cpp (slc_scen_cop_draw, slc_scen_cop_fit, slc_scen_cop_margins,
  slc_vine_sim, slc_vine_paare); Rechnung in slc_abh_cop.cpp, slc_abh_cop.h, slc_abh_dep.cpp, slc_abh_dep.h,
  slc_abh_scen.cpp, slc_abh_scen.h, slc_abh_vine.cpp, slc_abh_vine.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

from . import _ext
from . import _gpa_lib, _gzu_lib
from . import _gnu_dependence as _dep_gnu, _abh_dependence as _dep_abh, _kon_dependence as _dep_kon_dependence
from ._r import fmt as _fmt
from ._ind_util import _is_num_scalar
from ._ipr_pruefen import _match_arg
from ._gnu_util import _message
from ._r.stats_sort import _warn as _st_warn
from ._ipr_pruefen import chk_msg, chk_stop
from ._ipr_pruefen import flach_stop   # seit 1.7.0

__all__ = ["scenario_copula"]


def _scen_frame(x, assets, states, frequency, fn):
    """Szenario-Tabelle aus Daten (Renditen in Prozent je Periode, Zustände verzögert).

    Seit 1.6.4 vor der Rechnung geprüft (R ``.scen_frame``): Namen ohne NA, doppelte und ``'date'``, keine
    gemeinsame Spalte; Kursdaten wie ``_e4_data``, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten."""
    assets = _dep_abh._e4_names(assets, fn, "assets")
    states = _dep_abh._e4_names(states, fn, "states", null_ok=True)
    _dep_abh._e4_disjoint(assets, states, fn, "assets", "states")
    cols = [*assets, *(states or [])]
    if isinstance(x, pd.DataFrame) and "date" in x.columns:
        _dep_abh._e4_data(x, cols, fn)
    elif isinstance(x, pd.DataFrame):
        _dep_gnu.chk_cols(x, cols, fn)
        for k in cols:
            _dep_kon_dependence._e4_numcol(x, k, fn)
    elif not (isinstance(x, np.ndarray) and x.ndim == 2 and x.dtype.kind in "fiu"):
        _dep_gnu.chk_stop("e4.szenarien", fn)
    else:                                                      # seit 1.6.5: Matrix ohne Namen hat V1, V2, ... (wie R)
        _dep_gnu.chk_cols(pd.DataFrame(np.zeros((0, x.shape[1])), columns=["V%d" % (j + 1) for j in range(x.shape[1])]),
                      cols, fn)
    if isinstance(x, pd.DataFrame) and "date" in x.columns:
        if len(x) < 2:
            _dep_gnu.chk_stop("e4.wenige", fn)                         # seit 1.6.4 (0 oder 1 Zeile)
        rd = _dep_abh._dep_returns(x, assets, states, frequency)
        for a in _dep_abh._as_names(assets):
            xa = np.ascontiguousarray(np.asarray(rd[a].to_numpy(dtype=np.float64), dtype=np.float64).ravel())
            pa = np.empty(xa.size)
            _ext.abh_pct_returns(xa, pa)
            rd[a] = pa                                       # Renditen in Prozent (seit 1.7.0 im Kern)
        ok = _dep_abh._complete_rows(*[rd[c].to_numpy() for c in rd.columns])
        if int(np.sum(ok)) < 2:
            _dep_gnu.chk_stop("e4.wenige", fn)
        return rd.loc[ok]
    if isinstance(x, pd.DataFrame):
        S = x
    else:
        # sonst eine Zahlenmatrix (geprüft oben; seit 1.6.4 ohne die unerreichbaren Zweige für dict und Vektor)
        a = np.asarray(x)
        S = pd.DataFrame(a, columns=["V%d" % (j + 1) for j in range(a.shape[1])])
    for k in cols:                                             # seit 1.6.5: nur endliche Werte
        if not np.isfinite(S[k].to_numpy(dtype=np.float64)).all():
            _dep_gnu.chk_stop("e3.werte", fn, "Spalte '%s'" % k)
    return S


def scenario_copula(x, assets, *, n=10000, family=("t", "gaussian"), stress=None, frequency=("week", "day", "month"),
                     seed=None, families=None, structure=None, truncation=None, criterion=("bic_aic", "aic", "bic"),
                     independence=None, copula=None):
    """Szenarien aus einer Copula mit empirischen Rändern.

    Passt eine t-Copula (oder Gauß-Copula) an die Periodenrenditen an: Korrelationsmatrix aus Kendalls Tau (ρ =
    sin(πτ/2); liegt ihr kleinster Eigenwert unter 1e-6, werden Eigenwerte unter 1e-6 auf 1e-6 angehoben und die
    Matrix wieder auf Korrelationen normiert), Freiheitsgrade per Profil-Likelihood auf den Rängen, Ränder empirisch. Mit ``stress`` wird bedingt
    simuliert: Die genannten Anlagen werden in ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 %
    der Wochen), die übrigen folgen der bedingten Copula-Verteilung - so zeigt sich, was die Abhängigkeitsstruktur
    für die anderen Anlagen in solchen Phasen erwarten lässt (einschließlich gemeinsamer Abstürze bei der
    t-Copula).

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Anlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Experimentell: Die Copula-Familien ``galambos``, ``tawn1`` und ``tawn2`` sind seit 1.7.1 experimentell (Grund bei
    ``copula_fit()``, Abschnitt „Experimentell“): nur mit Namen in ``families``, nicht in der Standardliste und nicht in
    ``"all"``. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
    ``SIMLEV_EXPERIMENTAL=0`` schaltet ihn ab.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus) oder fertige Tabelle von
            Periodenrenditen ohne ``date``.
        assets: Zeichenvektor der Kurs- bzw. Renditespalten.
        n: Anzahl Szenarien (ganze Zahl, Standard 10000).
            Seit 1.6.4 höchstens 10^8.
        family: Copula: ``"t"`` (Standard) oder ``"gaussian"`` (eine elliptische Copula für alle Reihen; nicht
            zusammen mit ``families``, ``structure`` oder ``copula``).
        stress: Optional benannte Liste von Quantilbändern je Anlage als Anteile ``[von, bis]`` mit 0 <= von < bis
            <= 1, z. B. ``{"aktien": [0, 0.05]}`` (schlechteste 5 % der Perioden). Unbenannte Einträge, unbekannte
            Anlagen und ungültige Bänder sind ein Fehler. ``None`` (Standard) = unbedingte Simulation.
            Die Randverteilungen sind empirisch und enden am historischen Minimum bzw. Maximum: Stress-Szenarien
            werden je Anlage nie schlechter als deren schlechteste beobachtete Periode (ein Portfolio kann darunter
            liegen), und ein Band unter 1/T häuft sich auf
            diesem Wert. Reicht ein Band unter 1/T bzw. über 1 - 1/T (T = Anzahl Perioden), kommt seit 1.6.5 ein
            Hinweis.
        frequency: Renditefrequenz bei Kursdaten: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder ``"month"``.
        seed: Startwert der Ziehung. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und
            der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal ein Startwert aus dem
            Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe liefern dann
            verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.
        families: Seit 1.6.6: Kandidaten je Paar wie in ``copula_vine_fit()`` (``"all"`` oder Namen; ein Name ohne
            Rotation steht für alle zum Vorzeichen von Kendalls Tau passenden Drehungen). Mit ``families``,
            ``structure`` oder ``copula`` rechnet die Funktion mit einer Paar-Copula (zwei Reihen) bzw. Vine-Copula
            (ab drei Reihen) statt der einen elliptischen Copula. ``None`` (Standard) = bisheriger Weg.
        structure: Seit 1.6.6: ``"rvine"``, ``"cvine"`` oder ``"dvine"`` (ab drei Reihen; ohne Angabe bei gesetztem
            ``families`` ``"rvine"``). ``None`` (Standard) = bisheriger Weg, sofern ``families`` und ``copula``
            fehlen.
        truncation, criterion, independence: Seit 1.6.6: wie in ``copula_vine_fit()`` (Kürzung, ``"bic_aic"``, ``"aic"``
            oder ``"bic"``, Unabhängigkeitstest); nur zusammen mit ``families`` oder ``structure``. Seit 1.7.1 gilt ohne
            ``criterion`` mit ``families = "all"`` oder ohne ``families`` der neue Standard von ``copula_vine_fit()``
            (sechs Familien, Unabhängigkeit nach dem BIC, sonst Familie nach dem AIC; bei zwei Reihen simuliert die
            Funktion dann unabhängig, wenn das Paar unabhängig ist), mit einer eigenen Familienliste wie bis 1.7.0
            ``"aic"``; ``criterion = "aic"`` gibt die Wahl der Vergleichspakete.
        copula: Seit 1.6.6: fertige Anpassung aus ``copula_vine_fit()`` an dieselben ``assets`` (wiederverwendbar
            für mehrere Stress-Fälle; die Ränder kommen aus ``x``). Dann sind ``families``, ``structure``,
            ``truncation``, ``criterion`` und ``independence`` nicht anzugeben.

    Returns:
        Objekt der Klasse ``SimLevScenarios`` mit ``scenarios`` (DataFrame mit ``n`` Zeilen, eine Spalte je
        Anlage, in der Einheit der Eingangsrenditen, bei Kursdaten Prozent je Periode), ``prob`` und ``prior`` (je
        1 / n), ``effective_n`` (= n), ``copula`` (Liste: ``family``, ``correlation``, ``df``; ``Inf`` bei
        ``"gaussian"``; seit 1.6.6 im neuen Weg ``family`` = Struktur ``"rvine"``/``"cvine"``/``"dvine"`` bzw. Name
        der Paar-Copula, ``correlation`` = sin(πτ/2) (nur beschreibend), ``df`` = NA und ``vine`` (Ergebnis von
        ``copula_vine_fit()``) bzw. bei zwei Reihen ``pair`` (Tabelle der Paar-Copula) und ``criterion``),
        ``stress``, ``summary`` (``var``, ``mean_prior``, ``sd_prior`` der Historie,
        ``mean_post``, ``sd_post`` der Szenarien), ``correlation`` (Pearson-Korrelation der Szenarien),
        ``assets``, ``frequency``, ``kind`` (``"copula"``). Methode ``print``; weiter mit ``scenario_risk()``.

    Details:
        Die Periodenrenditen werden wie bei ``scenario_entropy_pooling()`` gebildet (einfache Renditen in Prozent
        je Periode aus Kursdaten; eine fertige Tabelle ohne ``date`` wird unverändert verwendet). Die Ränder sind
        die empirischen Quantilfunktionen mit linearer Interpolation zwischen den Stützstellen (i - 0.5)/T für den
        i-kleinsten von T historischen Werten (außerhalb konstant); simulierte Werte liegen daher nie außerhalb
        der historischen Spannweite. Die Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der
        Obergrenze 100, gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind dann von der Gauß-Copula kaum zu
        unterscheiden). Bei einer Anlage in
        ``stress`` wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren werden deren Werte gemeinsam aus
        der Copula gezogen und nur Ziehungen behalten, die in allen Bändern liegen (Verwerfungsverfahren, exakt
        bedingt; bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine ``n`` Treffer liefert, bricht
        die Funktion ab; seit 1.7.0 schon früher, sobald die bisherige Trefferquote auch mit einem Zuschlag von rund
        fünf Standardabweichungen keine ``n`` Treffer bis 5e7 Ziehungen erwarten lässt).

        Seit 1.6.6 (neuer Weg mit ``families``, ``structure`` oder ``copula``): Paar- bzw. Vine-Copula aus
        ``copula_vine_fit()``, Simulation über die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte
        Zahlen in der Ziehreihenfolge der Vine). Mit ``stress`` steht die Stress-Anlage mit dem schmalsten Band
        (Gleichstand: die zuerst genannte) vorn in der Ziehreihenfolge und wird gleichverteilt im Band gezogen;
        jede Vine erlaubt jede Reihe als erste, das Modell bleibt dasselbe wie ohne ``stress``. Weitere
        Stress-Anlagen stehen so früh wie möglich; eine Ziehung wird verworfen, sobald eine ihr Band verfehlt
        (exakt bedingt; Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen je Szenario). Ohne
        die neuen Angaben rechnet die Funktion Bit für Bit wie bis 1.6.5.

    Literatur:
        Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009), Insurance: Mathematics and Economics 44(2),
        182-198; Dissmann, J., Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational Statistics &
        Data Analysis 59, 52-69; Czado, C. (2019), Analyzing Dependent Data with Vine Copulas, Springer (Paar-
        und Vine-Copula wie bei ``copula_vine_fit``).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        e = rng.normal(size=n)
        d["aktien"] = 100 * np.cumprod(1 + 0.01 * e)
        d["anleihen"] = 100 * np.cumprod(1 + 0.004 * (0.3 * e + rng.normal(size=n)))
        cs = simlev.scenario_copula(d, ["aktien", "anleihen"], n=2000, stress={"aktien": [0, 0.05]}, seed=1)
        print(simlev.scenario_risk(cs, {"aktien": 0.6, "anleihen": 0.4}))
    """
    # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula;
    # ohne diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
    if families is not None or structure is not None or copula is not None:
        return _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation,
                                 criterion, independence, copula)
    if (truncation is not None or not (isinstance(criterion, (tuple, list)) and list(criterion) == ["bic_aic", "aic", "bic"])
            or independence is not None):
        chk_stop("co2.copula_alt")
    family = _match_arg(family, ("t", "gaussian"), "family", fn="scenario_copula")
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="scenario_copula")
    fn = "scenario_copula"
    n = int(_dep_kon_dependence._e4_count(n, fn, "n"))
    S = _scen_frame(x, assets, None, frequency, fn)
    assets = _dep_abh._as_names(assets)
    X = S[assets].to_numpy(dtype=np.float64)
    Tn, k = X.shape
    flach_stop(fn, X, list(assets))                   # seit 1.7.0: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    Xc = np.ascontiguousarray(X.T)                    # spaltenweise (Spalten, Zeilen)
    # seit 1.7.0 im Kern (core/slc_abh_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
    # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
    th = _gpa_lib.nthreads() if family == "t" else 1
    Rb = np.empty((k, k)); flat = np.zeros(k, dtype=np.uint8)
    nu, korr, rand, sdk = _ext.slc_scen_cop_fit(Xc, int(Tn), int(k), 0 if family == "t" else 1, int(th), Rb, flat)
    if sdk:
        _st_warn("the standard deviation is zero")
    R = np.ascontiguousarray(Rb.T)
    # seit 1.6.6: Hinweis bei nu an der Obergrenze 100 (Szenarien unverändert)
    if rand & 1:
        _message(chk_msg("bi.copula_nu_rand", fn, _fmt.format(nu, digits=6)))
    if stress is not None:
        _scen_stress_check(stress, assets, Tn, fn)
    rs = _gzu_lib.main_stream(seed, "scenario_copula")                         # Hauptstrom
    st = [] if stress is None else [assets.index(a) + 1 for a in stress.keys()]
    lo = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[0]) for b in stress.values()]
    hi = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[1]) for b in stress.values()]
    # seit 1.7.0 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
    # 5e7 Zeilen), übrige Anlagen bedingt
    Zb = np.empty((k, n)); res = []
    _gzu_lib._with_state(rs, lambda state: res.append(_ext.slc_scen_cop_draw(
        state, int(n), int(k), Rb, float(nu), np.array(st, dtype=np.int32), np.array(lo, dtype=np.float64),
        np.array(hi, dtype=np.float64), int(th), Zb)))
    hits, drawn = res[0]
    if hits < n:
        chk_stop("c.m_draw", _fmt.sprintf("%.1e", hits / drawn), _fmt.sprintf("%.0e", drawn))
    cop = {"family": family, "correlation": pd.DataFrame(R, index=assets, columns=assets) if not korr else R, "df": nu}
    return _scen_cop_out(Xc, Tn, Zb, n, 0 if math.isfinite(nu) else 1, nu, th, assets, frequency, stress, cop)


def _scen_cop_out(Xc, Tn, Zb, n, art, nu, th, assets, frequency, stress, cop):
    """Ränder, Zusammenfassung und Ergebnis beider Wege (seit 1.7.0 im Kern, ``sl_scen_cop_margins``):
    ``Y[:, j] = approx((1..T - 0.5) / T, sort(X[:, j]), V[:, j], rule = 2)`` mit V = pt bzw. pnorm der Ziehung
    (art 0, 1) oder der gleichverteilten Ziehung der Vine (art 2). Xc, Zb spaltenweise (Spalten, Zeilen)."""
    k = len(assets)
    Yb = np.empty((k, n)); summ = np.empty((4, k)); Cb = np.empty((k, k))
    sd0 = _ext.slc_scen_cop_margins(Xc, int(Tn), int(k), Zb, int(n), int(art), float(nu), int(th), Yb, summ, Cb)
    Y = Yb.T
    out = SimLevScenarios()
    out["scenarios"] = pd.DataFrame(Y, columns=assets)
    ew = np.empty(1)
    _ext.abh_equal_w(float(n), ew)
    w1 = ew[0]                                                  # gleiche Gewichte (seit 1.7.0 im Kern)
    out["prob"] = np.full(n, w1)
    out["prior"] = np.full(n, w1)
    out["assets"] = assets
    out["states"] = None
    out["effective_n"] = n
    out["copula"] = cop
    out["stress"] = stress
    out["summary"] = pd.DataFrame({"var": assets, "mean_prior": summ[0].copy(), "mean_post": summ[1].copy(),
                                   "sd_prior": summ[2].copy(), "sd_post": summ[3].copy()})
    if sd0:
        _st_warn("the standard deviation is zero")
    out["correlation"] = pd.DataFrame(np.ascontiguousarray(Cb.T), index=assets, columns=assets)
    out["frequency"] = frequency
    out["kind"] = "copula"
    return out


def _scen_stress_check(stress, assets, Tn, fn):
    """Stress-Angabe prüfen wie der bisherige Weg (R ``.scen_stress_check``); Ergebnis Liste (Name, Band)."""
    from collections.abc import Mapping as _Mapping
    if not isinstance(stress, _Mapping) or not len(stress) or any(str(k) == "" for k in stress.keys()):
        chk_stop("c.m_ll_t")
    unk = [a for a in stress.keys() if a not in assets]
    if unk:
        raise ValueError(chk_msg("m.ll_t", ", ".join("'%s'" % u for u in unk), ", ".join(assets)))
    for a, b in stress.items():
        ba = np.atleast_1d(np.asarray(b, dtype=object))
        good = (ba.size == 2 and all(_is_num_scalar(v) for v in ba) and all(math.isfinite(float(v)) for v in ba)
                and float(ba[0]) >= 0 and float(ba[1]) <= 1 and float(ba[0]) < float(ba[1]))
        if not good:
            chk_stop("c.m_ll_t_2", a)
    for a, b in stress.items():
        ba = np.atleast_1d(np.asarray(b, dtype=object))
        if float(ba[0]) < 1 / Tn or float(ba[1]) > 1 - 1 / Tn:
            _message(chk_msg("c.copula_rand", fn, a, Tn))


def _cop_zahl(v):
    return isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_))


def _cop_text(v):
    return isinstance(v, str)


def _scen_cop_form(x, art):
    """Form eines Felds für ``co2.copula_veraendert`` wie R ``.scen_cop_form``: ``"fehlt"`` (nicht vorhanden oder None),
    sonst die Abmessungen ``"r x c"`` (Matrix, Tabelle) bzw. die Länge; passt die Art nicht (``zahl``: Zahlen ohne
    logische Werte, ``text``: Zeichenketten, ``tabelle``: Tabelle oder Abbildung), folgt ``", keine Zahlen"``,
    ``", kein Text"`` bzw. ``", keine Tabelle"``."""
    if x is None:
        return "fehlt"
    a = None
    if isinstance(x, (pd.DataFrame, pd.Series)):
        a = x.to_numpy()
        shp = x.shape
    elif isinstance(x, dict):
        shp = (len(x),)
    else:
        try:
            a = x if isinstance(x, np.ndarray) else np.asarray(x, dtype=object)
        except ValueError:
            a = None
        shp = a.shape if a is not None else (len(x) if hasattr(x, "__len__") else 1,)
    f = "1" if len(shp) == 0 else " x ".join(str(int(s)) for s in shp)
    if art == "tabelle":
        ok = isinstance(x, (pd.DataFrame, dict))
    elif a is None:
        ok = False
    elif a.dtype.kind in "iuf":
        ok = art == "zahl"
    elif a.dtype.kind == "U":
        ok = art == "text"
    else:
        pruef = _cop_zahl if art == "zahl" else _cop_text
        ok = all(pruef(v) for v in a.ravel())
    if ok:
        return f
    return f + {"zahl": ", keine Zahlen", "text": ", kein Text", "tabelle": ", keine Tabelle"}[art]


def _scen_cop_unveraendert(copula):
    """Übergebenes Objekt (``copula`` aus ``copula_vine_fit()``) gegen die Formen seiner Felder prüfen, bevor es in den
    Kern geht (wie R ``.scen_cop_unveraendert``, gleiche Folge: assets, matrix, pairs, pairs.var1, pairs.var2,
    pairs.family, pairs.par1, pairs.par2, tau; das erste abweichende Feld wird gemeldet)."""
    def bad(name, ist, soll):
        chk_stop("co2.copula_veraendert", name, ist, soll)

    def chk(name, x, art, soll):
        f = _scen_cop_form(x, art)
        if f != soll:
            bad(name, f, soll)

    a = copula.get("assets")
    fa = _scen_cop_form(a, "text")
    if a is None or "," in fa or " x " in fa or fa in ("0", "1"):
        bad("assets", fa, "mindestens 2")
    d = int(fa)
    ne = _ext.slc_vine_paare(d)   # Zahl der Paare aus dem Kern (sl_vine_paare)
    dd = "%d x %d" % (d, d)
    chk("matrix", copula.get("matrix"), "zahl", dd)
    p = copula.get("pairs")
    fp = _scen_cop_form(p, "tabelle")
    if p is None or not isinstance(p, (pd.DataFrame, dict)):
        bad("pairs", fp, "Tabelle")
    for s in ("var1", "var2", "family"):
        chk("pairs." + s, p[s] if s in p else None, "text", str(ne))
    for s in ("par1", "par2"):
        chk("pairs." + s, p[s] if s in p else None, "zahl", str(ne))
    chk("tau", copula.get("tau"), "zahl", dd)


def _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                      independence, copula):
    """Neuer Weg (seit 1.6.6) wie R ``.scen_copula_vine``: Paar- bzw. Vine-Copula, Simulation im Kern."""
    from . import _abh_vine as _vine
    fn = "scenario_copula"
    if not (isinstance(family, (tuple, list)) and list(family) == ["t", "gaussian"]):
        chk_stop("co2.copula_family")
    frequency = _match_arg(frequency, ("week", "day", "month"))
    n = int(_dep_kon_dependence._e4_count(n, fn, "n"))
    if copula is not None:
        if not isinstance(copula, _vine.SimLevVine):
            chk_stop("co2.copula_copula")
        if (families is not None or structure is not None or truncation is not None or independence is not None
                or not (isinstance(criterion, (tuple, list)) and list(criterion) == ["bic_aic", "aic", "bic"])):
            chk_stop("co2.copula_fest")
        _scen_cop_unveraendert(copula)                 # Felder und Formen vor jedem Kernaufruf
    S = _scen_frame(x, assets, None, frequency, fn)
    assets = _dep_abh._as_names(assets)
    X = S[assets].to_numpy(dtype=np.float64)
    Tn, k = X.shape
    if copula is not None and list(copula["assets"]) != list(assets):
        chk_stop("co2.copula_assets", ", ".join(copula["assets"]))
    if stress is not None:
        _scen_stress_check(stress, assets, Tn, fn)
    fit = _vine._vine_fit_X(X, assets, families, structure, truncation, criterion, independence, None, fn) \
        if copula is None else copula
    ed = _vine._vine_edges(fit)
    st = [] if stress is None else [assets.index(a) + 1 for a in stress.keys()]
    lo = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[0]) for b in stress.values()]
    hi = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[1]) for b in stress.values()]
    rs = _gzu_lib.main_stream(seed, fn)                                       # Hauptstrom
    U = np.zeros(k * n, dtype=np.float64)
    res = []
    _gzu_lib._with_state(rs, lambda state: res.append(_ext.slc_vine_sim(
        state, ed["M"], int(ed["d"]), ed["var1"], ed["var2"], ed["fam"], ed["rot"], ed["par"], int(n),
        np.array(st, dtype=np.int32), np.array(lo, dtype=np.float64), np.array(hi, dtype=np.float64), _gpa_lib.nthreads(),
        U)))
    hits, drawn, flag = res[0]
    if hits < n:
        chk_stop("c.m_draw", _fmt.sprintf("%.1e", hits / drawn), _fmt.sprintf("%.0e", drawn))
    if len(st) > 1 and drawn > 100 * n:
        _message(chk_msg("co2.copula_treffer", _fmt.sprintf("%.1e", n / drawn), _fmt.sprintf("%.0e", drawn), n))
    if flag:
        _message(chk_msg("co2.vine_umkehr", fn))
    tauM = fit["tau"].to_numpy(dtype=np.float64)
    tc = np.empty(tauM.size)
    _ext.abh_tau_cor(np.ascontiguousarray(np.asarray(tauM, dtype=np.float64).ravel()), tc)
    R = pd.DataFrame(tc.reshape(tauM.shape), index=list(assets), columns=list(assets))   # seit 1.7.0 im Kern
    if k == 2:
        cop = {"family": fit["pairs"]["family"][0], "correlation": R, "df": _fmt.NA_REAL, "pair": fit["pairs"],
               "criterion": fit["criterion"]}
    else:
        cop = {"family": fit["structure"], "correlation": R, "df": _fmt.NA_REAL, "vine": fit}
    return _scen_cop_out(np.ascontiguousarray(X.T), Tn, U, n, 2, _fmt.NA_REAL, 1, assets, frequency, stress, cop)


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["scenario_copula"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sze_scenarios import SimLevScenarios  # noqa: E402
