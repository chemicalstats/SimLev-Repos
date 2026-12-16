"""Vine-Copulas (seit 1.6.6; Kern core/slc_abh_vine.cpp), Gegenstück zu r/R/abh_vine.R.

``copula_vine_fit()`` passt eine R-, C- oder D-Vine an d >= 2 Reihen an; ``SimLevVine`` mit ``print``/``summary``.
Die Hilfen ``_vine_*`` nutzt auch ``scenario_copula()`` (neuer Weg mit ``families``, ``structure``, ``copula``).
"""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

from . import _ext
from . import _gpa_lib
from . import _abh_dependence as _dep_abh, _gnu_dependence as _dep_gnu
from ._r import fmt as _fmt
from ._r.rlist import RList
from ._ind_util import _is_num_scalar
from ._ipr_pruefen import _match_arg
from ._gnu_util import _message
from ._ipr_pruefen import chk_choice, chk_msg, chk_stop

_VINE_STRUCT = ("rvine", "cvine", "dvine")
_VINE_ROT_AUTO = -1
_VINE_I_LEN = 9
_VINE_D_LEN = 8
_LAB = {"rvine": "R-Vine", "cvine": "C-Vine", "dvine": "D-Vine"}
_NA = _fmt.NA_REAL


def _vine_families(families, fn):
    """Familien der Vine wie R ``.vine_families``: (fam, rot) für den Kern."""
    if _dep_abh._cop_std(families):                # seit 1.7.1 die sechs Familien der Vergleichspakete
        b = ["gaussian", "t", "clayton", "gumbel", "frank", "joe"]
        return [_dep_abh._COP_FAM[x] for x in b], [_VINE_ROT_AUTO] * len(b)
    fams = _dep_abh._e4_names(families, fn, "families", no_date=False)
    if "all" in fams:
        chk_stop("co2.vine_all", fn)
    bad, fam, rot = [], [], []
    for f in fams:
        base = f.split("_", 1)[0]
        r = f.split("_", 1)[1] if "_" in f else ""
        ok = (base in _dep_abh._COP_FAM and base != "independence" and r in ("", "0", "90", "180", "270")
              and not (base in ("gaussian", "t", "frank") and r != ""))
        if not ok:
            bad.append(f)
            continue
        fam.append(_dep_abh._COP_FAM[base])
        rot.append(_VINE_ROT_AUTO if r == "" else int(r))
    if bad:
        raise ValueError(chk_msg("co2.vine_familie", fn, ", ".join("'%s'" % b for b in bad)))
    return fam, rot


_FAMNAME = {v: k for k, v in _dep_abh._COP_FAM.items()}


def _vine_famname(fam, rot):
    nm = _FAMNAME[int(fam)]
    return nm if int(rot) == 0 else "%s_%d" % (nm, int(rot))


def _vine_structure(structure, fn):
    if structure is None or (isinstance(structure, (list, tuple)) and tuple(structure) == _VINE_STRUCT):
        return "rvine"
    return chk_choice(structure, fn, "structure", list(_VINE_STRUCT))


def _vine_trunc(truncation, d, fn):
    if truncation is None:
        return 0
    t = truncation
    if not (_is_num_scalar(t) and math.isfinite(float(t)) and float(t) == round(float(t)) and 1 <= float(t) <= d - 1):
        chk_stop("co2.vine_truncation", fn, d - 1)
    return int(t)


def _vine_level(independence, fn):
    if independence is None:
        return 0.0
    v = independence
    if not (_is_num_scalar(v) and math.isfinite(float(v)) and 0 < float(v) < 1):
        chk_stop("co2.vine_independence", fn)
    return float(v)


def _vine_order(order, structure, assets, fn):
    if order is None:
        return None
    if structure == "rvine":
        chk_stop("co2.vine_order_r", fn)
    o = [order] if isinstance(order, str) else (list(order) if isinstance(order, (list, tuple, np.ndarray, pd.Series,
                                                                                    pd.Index)) else None)
    if (o is None or len(o) != len(assets) or not all(isinstance(z, str) for z in o) or len(set(o)) < len(o)
            or not all(z in assets for z in o)):
        chk_stop("co2.vine_order", fn, len(assets), ", ".join(assets))
    return [assets.index(z) + 1 for z in o]


def _vine_label(v1, v2, g):
    return "%s, %s" % (v1, v2) if g == "" else "%s, %s | %s" % (v1, v2, g)


def _vine_fit_X(X, assets, families, structure, truncation, criterion, independence, order, fn):
    """Anpassung auf der Renditetabelle X (Spalten = assets) wie R ``.vine_fit_X``."""
    d = len(assets)
    n = X.shape[0]
    if d < 2:
        chk_stop("co2.vine_reihen", fn)
    cf, cr = _vine_families(families, fn)
    structure = _vine_structure(structure, fn)
    std = _dep_abh._cop_std(families)
    crit = _dep_abh._cop_criterion(criterion, fn, "bic_aic" if std else "aic")    # seit 1.7.1 Standard "bic_aic"
    trunc = _vine_trunc(truncation, d, fn)
    level = _vine_level(independence, fn)
    ordv = _vine_order(order, structure, assets, fn)
    if n < 20:
        chk_stop("co2.vine_wenige", fn, n)
    for j in range(d):
        if len(np.unique(X[:, j])) < 2:
            chk_stop("co2.vine_konstant", fn, assets[j])
    if not std:
        _dep_abh._cop_experimentell(_dep_abh._e4_names(families, fn, "families", no_date=False), fn)   # seit 1.7.1
    U = np.empty((d, n), dtype=np.float64)                    # d x n zeilenweise = n x d spaltenweise
    for j in range(d):
        U[j, :] = _dep_abh._pobs(X[:, j])
    ne = d * (d - 1) // 2
    gmax = max(d - 2, 1)
    M = np.zeros(d * d, dtype=np.int32)
    EI = np.zeros(ne * _VINE_I_LEN, dtype=np.int32)
    EG = np.zeros(ne * gmax, dtype=np.int32)
    ED = np.zeros(ne * _VINE_D_LEN, dtype=np.float64)
    TM = np.zeros(d * d, dtype=np.float64)
    INF = np.zeros(2, dtype=np.int32)
    _ext.slc_vine_fit(U, int(n), int(d), np.array(cf, dtype=np.int32), np.array(cr, dtype=np.int32),
                      _VINE_STRUCT.index(structure), int(trunc), _dep_abh._cop_crit_code(crit), float(level),
                      None if ordv is None else np.array(ordv, dtype=np.int32), _gpa_lib.nthreads(), M, EI, EG, ED,
                      TM, INF)
    Mm = M.reshape(d, d, order="F")
    EI = EI.reshape(ne, _VINE_I_LEN)
    EG = EG.reshape(ne, gmax)
    ED = ED.reshape(ne, _VINE_D_LEN)
    ED = np.where(np.isnan(ED), _NA, ED)
    given = [", ".join(assets[g - 1] for g in EG[i] if g > 0) for i in range(ne)]
    fam = [_vine_famname(EI[i, 3], EI[i, 4]) for i in range(ne)]
    pairs = pd.DataFrame({"tree": EI[:, 0].astype(np.int64), "var1": [assets[k - 1] for k in EI[:, 1]],
                          "var2": [assets[k - 1] for k in EI[:, 2]], "given": given, "family": fam,
                          "par1": ED[:, 0], "par2": ED[:, 1], "tau": ED[:, 2], "loglik": ED[:, 3], "aic": ED[:, 4],
                          "bic": ED[:, 5], "lambda_lower": ED[:, 6], "lambda_upper": ED[:, 7]})
    if INF[0] != 0:
        _message(chk_msg("co2.vine_dpfad", fn, d))
    for i in range(ne):
        if int(EI[i, 6]) & 1:
            _message(chk_msg("co2.vine_rand", fn, fam[i], _vine_label(pairs["var1"][i], pairs["var2"][i], given[i]),
                             _fmt.format(float(ED[i, 0]), digits=6)))
        if int(EI[i, 6]) & 2:                                         # seit 1.7.0 zweiter Parameter am Rand
            _message(chk_msg("co2.vine_rand2", fn, fam[i], _vine_label(pairs["var1"][i], pairs["var2"][i], given[i]),
                             _fmt.format(float(ED[i, 1]), digits=6), "2" if fam[i].split("_", 1)[0] == "t" else "0.05"))
    if INF[1] != 0:
        _message(chk_msg("co2.vine_umkehr", fn))
    # Log-Likelihood, Parameterzahl, AIC und BIC im Kern (seit 1.7.0, abh_vine_ic)
    ks = np.empty(4)
    x_vine_ic = np.ascontiguousarray(np.asarray(np.concatenate([ED[:, 3], EI[:, 5].astype(np.float64)]),
                                                dtype=np.float64).ravel())
    _ext.abh_vine_ic(x_vine_ic, float(ne), float(n), ks)
    ll = float(ks[0])
    npar = int(ks[1])
    out = SimLevVine()
    out["assets"] = list(assets)
    out["n"] = int(n)
    out["structure"] = structure
    out["truncation"] = trunc if trunc > 0 else None
    out["criterion"] = crit
    out["independence"] = level if level > 0 else None
    out["matrix"] = Mm.astype(np.int64)
    out["order"] = [assets[Mm[i, i] - 1] for i in range(d - 1, -1, -1)]
    out["pairs"] = pairs
    out["loglik"] = ll
    out["aic"] = float(ks[2])
    out["bic"] = float(ks[3])
    out["npar"] = npar
    out["tau"] = pd.DataFrame(TM.reshape(d, d, order="F"), index=list(assets), columns=list(assets))
    return out


def _vine_edges(fit):
    """Matrix und Kanten eines Modells für den Kern (wie R ``.vine_edges``)."""
    p = fit["pairs"]
    a = list(fit["assets"])
    fams = list(p["family"])
    base = [f.split("_", 1)[0] for f in fams]
    rot = [int(f.split("_", 1)[1]) if "_" in f else 0 for f in fams]
    par = np.column_stack([p["par1"].to_numpy(dtype=np.float64), p["par2"].to_numpy(dtype=np.float64)])
    par = np.where(np.isnan(par), 0.0, par)
    M = np.asarray(fit["matrix"])
    return {"M": np.ascontiguousarray(M.T.astype(np.int32)).ravel(), "d": M.shape[0],
            "var1": np.array([a.index(v) + 1 for v in p["var1"]], dtype=np.int32),
            "var2": np.array([a.index(v) + 1 for v in p["var2"]], dtype=np.int32),
            "fam": np.array([_dep_abh._COP_FAM[b] for b in base], dtype=np.int32), "rot": np.array(rot, dtype=np.int32),
            "par": np.ascontiguousarray(par).ravel()}


def _vine_counts(fam):
    u = sorted(set(fam))
    k = [sum(1 for f in fam if f == x) for x in u]
    o = sorted(range(len(u)), key=lambda i: -k[i])
    return ", ".join("%d %s" % (k[i], u[i]) for i in o)


def _vine_num(fmt, v):
    return ["NA" if (isinstance(x, float) and math.isnan(x)) else _fmt.sprintf(fmt, float(x)) for x in v]


def _vine_tree_table(p):
    return pd.DataFrame({"Paar": [_vine_label(a, b, g) for a, b, g in zip(p["var1"], p["var2"], p["given"])],
                         "Familie": list(p["family"]), "par1": _vine_num("%.4f", p["par1"]),
                         "par2": _vine_num("%.4f", p["par2"]), "tau": _vine_num("%.3f", p["tau"]),
                         "loglik": [_fmt.sprintf("%.3f", float(x)) for x in p["loglik"]]})


class SimLevVine(RList):
    """Vine-Copula aus :func:`copula_vine_fit` (R-Klasse ``SimLevVine``)."""

    r_class = ("SimLevVine",)

    def _head(self):
        x = self
        extra = ""
        if x["truncation"] is not None:
            extra += _fmt.sprintf(", gekürzt nach Baum %d", int(x["truncation"]))
        if x["independence"] is not None:
            extra += _fmt.sprintf(", Unabhängigkeitstest auf Niveau %g", float(x["independence"]))
        return [_fmt.sprintf("SimLev-Vine-Copula: %s, %d Reihen, %d Beobachtungen, Kriterium %s%s",
                             _LAB[x["structure"]], len(x["assets"]), int(x["n"]),
                             _dep_gnu._cop_crit_text(x["criterion"]), extra),
                "Paare: " + _vine_counts(list(x["pairs"]["family"])),
                _fmt.sprintf("Log-Likelihood %.3f, AIC %.3f, BIC %.3f, %d Parameter", float(x["loglik"]),
                             float(x["aic"]), float(x["bic"]), int(x["npar"])),
                "Ziehreihenfolge: " + ", ".join(x["order"])]

    def _tree(self, t):
        p = self["pairs"]
        sub = p[p["tree"].to_numpy() == t].reset_index(drop=True)
        return _fmt.print_data_frame(_vine_tree_table(sub), row_names=False)

    def format(self):
        return "\n".join(self._head() + ["", "Baum 1", self._tree(1)])

    def summary(self):
        """``summary.SimLevVine``: druckt alle Bäume und gibt das Modell zurück."""
        lines = self._head()
        for t in sorted(set(int(z) for z in self["pairs"]["tree"])):
            lines += ["", "Baum %d" % t, self._tree(t)]
        print("\n".join(lines))
        return self


def copula_vine_fit(x, *, assets=None, families=None, structure=("rvine", "cvine", "dvine"), truncation=None,
                    criterion=("bic_aic", "aic", "bic"), independence=None, order=None,
                    frequency=("week", "day", "month")):
    """Vine-Copula an mehrere Reihen anpassen.

    Passt eine reguläre Vine-Copula (Paar-Copula-Konstruktion; Aas et al. 2009, Czado 2019) an d >= 2 Reihen an:
    Die gemeinsame Abhängigkeit wird in d (d - 1) / 2 bivariate Copulas zerlegt, angeordnet in d - 1 Bäumen; jedes
    Paar im Baum t ist auf t - 1 andere Reihen bedingt (vereinfachende Annahme: die Paar-Copula hängt nicht vom
    Wert der Bedingung ab). Die Ränder gehen nicht ein (Pseudo-Beobachtungen Rang / (n + 1) wie ``copula_fit()``).

    Baumwahl: ``structure = "rvine"`` (Standard) nach Dißmann et al. (2013): je Baum der maximale Spannbaum über
    |Kendalls Tau| der Paare unter der Nähebedingung (Kruskal; gleich große Gewichte in fester Paarnummerierung).
    ``"cvine"``: je Baum ein Stern um den Knoten mit der größten Summe |Tau| zu den übrigen (Czado, Schepsmeier &
    Min 2012) oder um die Wurzelfolge ``order``; ``"dvine"``: Pfad mit der größten Summe |Tau| im ersten Baum (bis
    15 Reihen exakt nach Held & Karp 1962, darüber genähert mit Hinweis) oder der Pfad ``order``.

    Schätzung sequentiell Baum für Baum (Aas et al. 2009): je Paar Auswahl der Familie nach ``criterion`` unter den
    Kandidaten (Anpassung wie ``copula_fit()`` im gemeinsamen C++-Kern); die Unabhängigkeits-Copula ist immer Kandidat
    (Kriterium 0, gewinnt ohne echt kleineres AIC bzw. BIC einer Familie; mit ``"bic_aic"`` gewinnt sie, wenn keine
    Familie ein BIC unter 0 hat, sonst die Familie mit dem kleinsten AIC). Danach werden die bedingten Werte u_{a|D,b} =
    h(u_{a|D} | u_{b|D}) für den nächsten Baum gebildet. Mit ``truncation = K`` sind alle Paare ab Baum K + 1 unabhängig
    (Brechmann, Czado & Aas 2012); mit ``independence = alpha`` wird je Paar vorab der Unabhängigkeitstest nach Genest &
    Favre (2007) gerechnet und bei p > alpha ohne Anpassung die Unabhängigkeit gesetzt. Gleichstände werden in fester
    Reihenfolge entschieden (Familien gaussian, t, clayton, gumbel, frank, joe, galambos, tawn1, tawn2, Rotationen 0,
    180, 90, 270); das Ergebnis hängt nicht von der Zahl der Threads ab. Liegt der Parameter der gewählten Familie eines
    Paars am Rand des Suchbereichs, gibt die Funktion einen Hinweis, seit 1.7.0 auch für den zweiten Parameter (ν der
    t-Copula an 2, ψ der Tawn-Copula an 0.05; Suchbereiche wie copula_fit()). Seit 1.7.0 gelten loglik, aic und bic
    eines Paars an den gezeigten Parametern: eine t-Copula mit gefundenem ν > 500 steht mit ν = 500 in der Tabelle und
    wird dort bewertet (wie in copula_fit(); bis 1.6.6 galten die Gütewerte für das gefundene ν, z. B. ν = ∞, und lagen
    um 0,006 bis 0,07 höher).

    Standard seit 1.7.1: sechs Familien und ``"bic_aic"``, je Paar wie ``copula_fit()`` (Grund und Studie dort; nur
    simulierte Daten, echte Märkte sind nicht geprüft). Bei unabhängigen Reihen wählt dieser Standard in der Studie für
    ein Paar bei 1 000 und 2 500 Werten in 2 % der Fälle eine Familie statt der Unabhängigkeit, bei 250 Werten in 8,3 %.
    Das AIC allein (bis 1.7.0 Standard) wählte in einem Abgleich mit simulierten unabhängigen Reihen (zwei und fünf
    Reihen, 250 bis 2 500 Werte) in 40 bis 44 % der Paare eine schwach abhängige Familie, mit den sechs Familien in rund
    34 bis 37 % (im ersten Baum mehr, 61 bis 76 %, weil dort die Paare mit dem größten |τ| gewählt werden), weil eine
    Familie mit freiem Parameter auf zufälligen Daten fast immer eine etwas höhere Likelihood erreicht und die Strafe
    von 2 je Parameter das nicht immer ausgleicht. Mit ihrem eigenen Standard (andere Familienmengen) wählten
    rvinecopulib dort in 34 bis 36 % und VineCopula in 51 bis 54 % der Paare eine Familie, mit derselben Familienmenge
    in jedem Datensatz wie SimLev. Abweichung von den Vergleichspaketen: rvinecopulib und VineCopula wählen mit
    denselben sechs Familien und der Unabhängigkeit als
    Kandidat nach dem AIC; diese Wahl gibt ``criterion = "aic"`` (in einem Abgleich mit simulierten Daten gleiche
    Struktur und Familie je Kante wie beide Pakete in allen Fällen). Die Wahl bis 1.7.0 gibt ``criterion = "aic"`` mit
    ``families = ["gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2"]``. Weitere Wege,
    schwache Paare als unabhängig zu setzen: ``independence = 0.05`` (Test vorab) oder ``criterion = "bic"`` (höhere
    Strafe).

    Mindestens 20 vollständige Zeilen (Perioden ohne fehlenden Wert); darunter bricht die Funktion mit einer Meldung
    ab. Mit weniger Zeilen sind Kendalls Tau und die Familienwahl je Paar nicht belastbar (dieselbe Grenze wie bei
    ``copula_fit()``); VineCopula und rvinecopulib rechnen auch dann.

    Laufzeit: Die Paare eines Baums laufen parallel auf den Kern-Threads (Umgebungsvariable ``SIMLEV_THREADS``, sonst
    alle Prozessoren). Gemessen für 10 Reihen mit den Standardfamilien bis 1.7.0 (neun Familien, AIC), Median aus drei
    Läufen auf einem sonst unbelasteten Rechner mit zwei Kernen: 500 Zeilen 3,8 s mit einem Thread und 2,0 s mit zwei; 2
    500 Zeilen 17,4 s bzw. 8,6 s; nur Gauß, t, Clayton, Gumbel und Frank (``families``) 12,0 s bzw. 6,6 s.

    Experimentell: Die Copula-Familien ``galambos``, ``tawn1`` und ``tawn2`` sind seit 1.7.1 experimentell (Grund bei
    ``copula_fit()``, Abschnitt „Experimentell“): nur mit Namen in ``families``, nicht in der Standardliste und nicht in
    ``"all"``. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
    ``SIMLEV_EXPERIMENTAL=0`` schaltet ihn ab.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus; Renditen wie ``scenario_copula()``)
            oder fertige Tabelle bzw. Matrix von Periodenrenditen ohne ``date``.
        assets: Spalten (mindestens zwei); ``None`` (Standard) = alle Spalten außer ``date``.
        families: Kandidaten je Paar: ``None`` oder ``"all"`` (Standard: seit 1.7.1 die sechs Familien der
            Vergleichspakete gaussian, t, clayton, gumbel, frank, joe; bis 1.7.0 dazu galambos, tawn1, tawn2, die seit
            1.7.1 experimentell sind, Abschnitt „Experimentell“) oder Namen wie in ``copula_fit()``. Anders als dort
            steht ein Name ohne Rotation für alle zum Vorzeichen von Kendalls Tau des Paars passenden Drehungen (0 und
            180 bei Tau >= 0, sonst 90 und 270); mit ``"_0"``, ``"_90"``, ``"_180"``, ``"_270"`` genau diese Drehung.
        structure: ``"rvine"`` (Standard), ``"cvine"`` oder ``"dvine"``.
        truncation: ``None`` (Standard, keine Kürzung) oder letzter angepasster Baum 1 ... d - 1.
        criterion: ``"bic_aic"`` (seit 1.7.1: Unabhängigkeit nach dem BIC, sonst Familie nach dem AIC), ``"aic"`` oder
            ``"bic"``. Ohne Angabe ``"bic_aic"`` mit der Standardliste (``families = None`` oder ``"all"``) und
            ``"aic"`` mit einer eigenen Familienliste (wie bis 1.7.0; solche Aufrufe rechnen unverändert). Bis 1.7.0 war
            der Standard immer ``"aic"``.
        independence: ``None`` (Standard, kein Test) oder Niveau in (0, 1).
        order: ``None`` oder alle Reihennamen: Pfad des D-Vine bzw. Wurzelfolge des C-Vine; bei der R-Vine nicht
            zulässig.
        frequency: Renditefrequenz bei Kursdaten: ``"week"`` (Standard), ``"day"`` oder ``"month"``.

    Returns:
        Objekt der Klasse ``SimLevVine``: ``assets``, ``n``, ``structure``, ``truncation``, ``criterion``,
        ``independence``, ``matrix`` (R-Vine-Matrix, untere Dreiecksmatrix mit Positionen in ``assets`` ab 1;
        Spalte i, Zeile k > i: Paar (M[i,i], M[k,i] | M[k+1,i], ..., M[d,i]) im Baum d - k + 1), ``order``
        (Ziehreihenfolge M[d,d], ..., M[1,1]), ``pairs`` (DataFrame je Paar: ``tree``, ``var1``, ``var2``,
        ``given``, ``family``, ``par1``, ``par2``, ``tau`` (empirisches Kendall-Tau der (bedingten) Pseudo-Beobachtungen des Paars, nicht das Tau der angepassten Copula),
        ``loglik``, ``aic``, ``bic``, ``lambda_lower``,
        ``lambda_upper``; Copula C(u_var1, u_var2)), ``loglik``, ``aic``, ``bic``, ``npar``, ``tau`` (Kendalls Tau
        der Reihen). Methoden ``print`` und ``summary``; weiter mit ``scenario_copula()`` (``copula=``).

    Literatur: Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009), Insurance: Mathematics and Economics 44(2),
    182-198; Dißmann, J., Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational Statistics & Data
    Analysis 59, 52-69; Czado, C. (2019), Analyzing Dependent Data with Vine Copulas, Springer.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        f = rng.normal(size=500)
        d = pd.DataFrame({"a": f + rng.normal(size=500), "b": f + rng.normal(size=500),
                          "c": rng.standard_t(4, size=500)})
        v = simlev.copula_vine_fit(d)
        print(v)
        simlev.summary(v)
    """
    from ._abh_scenarios import _scen_frame
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="copula_vine_fit")
    fn = "copula_vine_fit"
    if assets is None:
        cols = list(x.columns) if isinstance(x, pd.DataFrame) else (
            ["V%d" % (j + 1) for j in range(np.asarray(x).shape[1])] if np.ndim(x) == 2 else [])
        assets = [str(c) for c in cols if str(c) != "date"]
    S = _scen_frame(x, assets, None, frequency, fn)
    assets = _dep_abh._as_names(assets)
    X = S[assets].to_numpy(dtype=np.float64)
    return _vine_fit_X(X, assets, families, structure, truncation, criterion, independence, order, fn)
