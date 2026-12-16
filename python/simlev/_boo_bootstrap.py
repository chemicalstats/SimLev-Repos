"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale (Gegenstück zu ``r/R/boo_bootstrap.R``).

- :func:`bootstrap_config` – Spezifikation (Indizes,
  Hebelprodukte, Zusatzreihen)
- :func:`bootstrap` – erzeugt Preis-Pfade im Speicher
- :func:`bootstrap_validate` – bereinigt ein Bootstrap-Ergebnis
- :func:`bootstrap_data` – ein Pfad als ``DataFrame`` für :func:`simlev.simulation`
- :func:`bootstrap_probability` – Wahrscheinlichkeiten aus einer Studie
- :func:`bootstrap_block_length` – automatische Blocklänge (Politis & White 2004)

Diese Datei enthält: _as_char(), _nvec(), _duplicated(), _setdiff(), _boot_kalender(),
  _pfad_filled(), _par_lapply, BootstrapConfig(), _cat_config(), _aux_type_of(), _BOOT_METHODS, _is_config(),
  _PARAM_DEFAULTS, _METHOD_PARAMS, _check_param_names(), _get_base_params(), _ESS_GRIDS,
  _get_ess_grid(), _pget(), _ESS_METHODS, _ESS_PAR, _calculate_ess(), _resolve_auto(), _fit_garch11(),
  _garch_warnung(), _fit_cross(), _R_QUANT_NA, _TAIL_METH, _tail_fehler(), _tail_fit_dict(), _fit_tail(),
  _prepare_regime_info(), _prepare_ms_info(), _prepare_method_info(), _as_int(), _generate_returns(),
  _boot_path_spec(), _SRC_OK, _src_rows_ok(), _build_path(), _boot_days(), _span_days(), _boot_mem_check(),
  _ess_design(), _check_boot_params(), _reset_pruefen(), _atomic1(), _check_ess_grid(), _unwrap_params(),
  _modify_list(), _boot_setup(), _draw_path(), BootstrapResult(), _is_boot_result(), _res_get(), _R_LAENGE,
  _eval_condition(), _bootstrap_probability().
Hüllen im Modul simlev._ext: src/_ext_boo.cpp (slc_boot_path, slc_boot_path_src, slc_bst_ess_alloc,
  slc_bst_fit_tail, slc_bst_ms_info, slc_bst_regime_info, slc_bst_tail_info); Rechnung in slc_boo_bootpath.cpp,
  slc_boo_bst.cpp, slc_boo_bst.h, slc_gpa_prep.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
import sys
import time
import weakref
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._ipr_pruefen import env_from_caller
from ._r import parallel as _par
from . import _ext
from . import _gpa_lib as _sl_gpa, _gzu_lib as _sl_gzu
from . import _gmo_lib_models as _slm_gmo, _boo_lib_models as _slm_boo
from ._r.rlist import RList
from ._ipr_pruefen import _match_arg
from ._ipr_pruefen import _e5_choice
from ._gnu_data_prep import _to_date
from ._ipr_pruefen import (chk_bool1, chk_cores, chk_date1, chk_int1, chk_max, chk_msg, chk_name1, chk_num1,  # seit 1.6.4
                       chk_nofactor, chk_scalar, chk_stop, chk_choice, chk_fmt)
from ._ipr_pruefen import SL_MAX_N, SL_MAX_TAGE  # seit 1.6.4
from ._gnu_util import _days as _days_of
from ._gnu_util import _fmt1
from ._gnu_util import _message
from ._kon_util import _unique as _uniq
from ._gnu_util import _is_num
from ._gnu_util import _quiet

__all__ = [
    "bootstrap_config", "BootstrapConfig", "bootstrap_block_length", "bootstrap", "BootstrapResult",
    "bootstrap_validate", "bootstrap_data", "bootstrap_probability"
]


# ═══════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen
# ═══════════════════════════════════════════════════════════════════════════

def _as_char(x) -> str:
    """``as.character`` einer Zahl (15 signifikante Stellen)."""
    r = _fmt.as_character(x)
    if isinstance(r, str):
        return r
    return str(np.asarray(r, dtype=object).ravel()[0])


def _nvec(names, values, dtype=object) -> pd.Series:
    """Benannter Vektor als ``Series`` (Duplikate erlaubt)."""
    return pd.Series(list(values), index=list(names), dtype=dtype)


def _duplicated(seq):
    seen = set()
    out = []
    for s in seq:
        out.append(s in seen)
        seen.add(s)
    return out


def _setdiff(a, b):
    out = []
    for v in a:
        if v not in b and v not in out:
            out.append(v)
    return out


def _boot_kalender(data, ex):
    """Kalender der Daten (seit 1.7.0): Spalte date ohne NA und streng steigend (sonst, auch bei einer nicht lesbaren
    Datumsspalte, None: Pfadtage dann Montag bis Freitag, Hebelprodukte 7/5 Tage je Zeile). cal = Tage der
    Renditezeilen (Pfadtage ohne dates), tage = Kalendertage je Renditezeile seit der Vorzeile der Daten (Hebelprodukte
    ohne days; die erste Zeile ohne Vorzeile mit dem Abstand zur zweiten); R ``.boot_kalender``."""
    if not isinstance(data, pd.DataFrame) or "date" not in _data_cols(data) or len(data) < 2:
        return None
    try:
        d = np.asarray(_days_of(_to_date(data["date"], "data$date")), dtype=np.float64)
    except Exception:  # noqa: BLE001
        return None
    if d.size != len(data):
        return None
    d = np.floor(d)
    if np.isnan(d).any() or (np.diff(d) <= 0).any():
        return None
    r = np.asarray(ex["src_rows"], dtype=np.int64)
    tage = d[r - 1] - d[np.maximum(r - 2, 0)] + np.where(r == 1, d[1] - d[0], 0.0)
    return {"cal": d[r - 1] if r.size >= 2 else None, "tage": tage}


def _pfad_filled(df):
    """Pfadtabelle für simulation(): jede Pfadzeile ist ein Handelstag (seit 1.7.0 Attribut filled, alle False; ein
    Knock-out eines Hebelprodukts ändert den Kalender nicht; R ``.pfad_filled``)."""
    cn = [c for c in df.columns if str(c) != "date"]
    out = df.copy(deep=False)
    out.attrs = dict(df.attrs)
    out.attrs["filled"] = pd.DataFrame({c: np.zeros(len(df), dtype=bool) for c in cn}, columns=cn)
    return out


# ═══════════════════════════════════════════════════════════════════════════
# Zufall: Ströme aus simlev._gzu_lib; .par_lapply in _r.parallel
# ═══════════════════════════════════════════════════════════════════════════

# ``.par_lapply`` steht in Schicht 0 (``simlev._r.parallel``); dieser Name leitet weiter.
_par_lapply = _par.par_lapply


# ═══════════════════════════════════════════════════════════════════════════
# Konfiguration
# ═══════════════════════════════════════════════════════════════════════════

class BootstrapConfig(RList):
    """Bootstrap-Konfiguration (R-Klasse ``bootstrap_config``)."""

    r_class = ("bootstrap_config",)

    def format(self) -> str:
        return _strip1(_cat_config(self))


def _cat_config(x) -> str:
    out = ["SimLev Bootstrap-Konfiguration\n------------------------------\n"]
    idx = ", ".join("%s=%s" % (nm, ix["col"]) for nm, ix in zip(x["index_names"], x["indices"]))
    out.append("  Indizes:      %s\n" % idx)
    out.append("  Referenz:     %s (Kopplung: %s, Eingabe: %s)\n" % (x["regime_index"], x["cross"], x["input"]))
    if x["n_aux"]:
        sets = list(_get(x, "aux_type_set", []) or [])
        at = _get(x, "aux_type")
        parts = []
        for nm, col in zip(x["aux_names"], _values(x["aux"])):
            typ = " (%s)" % _aux_type_of(at, nm) if nm in sets else ""
            parts.append("%s=%s%s" % (nm, col, typ))
        out.append("  Zusatzreihen: %s\n" % ", ".join(parts))
    for lt in x["letfs"]:
        fin = lt["finance"]
        out.append(_sp("  Produkt %-8s Basis %s, L = %g, Zins = %s, TER = %g %%, Spread = %g %%\n",
                       lt["name"], lt["base"], float(lt["leverage"]), fin if isinstance(fin, str) else _fmt1(fin),
                       float(lt["expense"]), float(lt["spread"])))
    return "".join(out)


def _aux_type_of(at, nm):
    """``aux_type[[nm]]`` (oder ``None``)."""
    if at is None:
        return None
    if isinstance(at, pd.Series):
        if nm in at.index:
            v = at[nm]
            return v.iloc[0] if isinstance(v, pd.Series) else v
        return None
    if isinstance(at, Mapping):
        return at.get(nm)
    return None


def bootstrap_config(indices, *, letfs=(), regime_index=None, aux=None, aux_type=None,
                     cross=("joint", "ratio"), input=("returns", "prices")):  # noqa: A002
    """Bootstrap-Konfiguration erstellen.

    Beschreibt, welche Spalten eines Datensatzes gebootstrappt werden, welche Hebelprodukte (LETFs) daraus je Pfad
    abgeleitet werden und welche Zusatzreihen (Zinsen, Inflation, Kalendertage, ...) jeweils aus derselben
    historischen Zeile mitgezogen werden. Diese Zeile ist bei "wild" und "reset" die Zeile selbst, bei "evt" der gezogene Rand- oder Rumpftag und
    bei der GARCH- und MS-GARCH-Familie die Zeile des gezogenen standardisierten Residuums; daraus stammen
    auch Zins und Kalendertage der Hebelprodukte. Das Ergebnis ist die Eingabe ``config`` von ``bootstrap()`` und
    ``bootstrap_study()``.

    Args:
        indices: Benannter Zeichenvektor oder benannte Liste: Pfadname -> Spaltenname in ``data``, z. B. ``{"us":
            "us_index_l1_return", "eu": "eu_index_l1_return"}``. Die Pfadnamen werden zu Spaltennamen der
            erzeugten Pfade.
        letfs: Liste von Hebelprodukten (Standard: keine). Jedes Element ist eine Liste mit

            - base: Name des Basisindex (Pfadname aus ``indices``), Pflicht.
            - leverage: Hebel L als Zahl ungleich 0 (Standard 2; negativ für Short-Produkte).
            - finance: Finanzierungszins in Prozent p. a. (3.5 = 3,5 Prozent) als Skalar oder Name einer
              Zusatzreihe aus ``aux``, deren Werte ebenfalls in Prozent p. a. vorliegen (Standard 3.5).
            - expense: TER in Prozent p. a. (Standard 0.5; muss >= 0 sein).
            - spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
            - days: Kalendertage je Zeile: Skalar oder Name einer Zusatzreihe. Seit 1.7.0 ohne Angabe die
              Kalendertage der gezogenen Zeile in den Daten (Abstand zur Vorzeile in ``data$date``; bis 1.6.6
              Standard 1), ohne Datumsspalte 7/5 (eine Pfadzeile = ein Handelstag Montag bis Freitag).
            - rate_basis, ter_basis: Tagesbasis für Zins und Spread bzw. TER (Standard 360 bzw. 365).
            - name: Spaltenname im Pfad (Standard ``<base>_l<L>``, z. B. "eu_l2", bei negativem Hebel
              ``<base>_inv<|L|>``, z. B. "us_inv1").

            Zahlen sind einzelne endliche Zahlen, ``base`` und ``name`` ein einzelner Text, ``finance`` und ``days``
            eine Zahl oder ein Name aus ``aux``; andere Werte (Listen, Felder, bool, NaN) ergeben einen Fehler (seit
            1.6.3).

            Tagesrendite (MSCI Daily Leveraged/Short, plus Fondskosten): r = 1 + L (R - 1) + (1 - L) i · d / 360 -
            TER · d / 365
            - s · m(L) · d / 360 mit Brutto-Indexrendite R, Tagen je Zeile d, i, TER und s als Anteil
              (Prozentangabe / 100) und m(L) = max(L-1,0) + max(-L,0); 360 und 365 stehen für ``rate_basis`` und
              ``ter_basis``. Fällt r auf 0 oder darunter, bleibt das Produkt ab diesem Tag bei 0 (Totalverlust).
              Für L = 2 und konstantem Zins entspricht das dem Original (Finanzierung auf L - 1); für
              Short-Produkte wird - anders als im Original - der Zinsertrag auf Kapital und Leerverkaufserlös
              gutgeschrieben (MSCI-Methodik: -R + 2i).
        regime_index: Pfadname des Referenzindex für die Verfahren "regime", "evt", "tails" und die GARCH-Familie
            (Standard ``None`` = erster Index).
        aux: Optional (Standard ``None`` = keine) benannter Zeichenvektor Zusatzreihen: Pfadname -> Spaltenname,
            z. B. ``{"rate": "eu_rate", "cpi": "eu_cpi"}``. Zusatzreihen werden nicht simuliert, sondern aus
            denselben historischen Zeilen gezogen wie die Renditen; wie sie in den Pfad und in die
            Weiterverarbeitung eingehen, legt ``aux_type`` fest.
        aux_type: Optional (Standard ``None`` = keine Angabe) benannter Zeichenvektor: Art je Zusatzreihe, Name
            aus ``aux`` -> ``"level"`` oder ``"rate"``. Ein leerer Vektor (``character(0)``) gilt wie ``None``.
            Nicht genannte Reihen stehen wie ``"rate"`` mit ihren Originalwerten im Pfad, behalten aber in der
            Weiterverarbeitung das bisherige Verhalten (siehe unten).

            - "level": Niveau, z. B. ein Preisindex (CPI). Die Reihe wird in Zeilenverhältnisse zerlegt (Wert je
              Zeile / Wert der Vorzeile); der Pfad enthält das Niveau, das sich durch Kumulieren der Verhältnisse
              der gezogenen Zeilen ergibt. Startwert (Pfadzeile 1) ist der Wert der ersten verwendeten
              Historienzeile, bei ``input = "prices"`` der Wert der Zeile davor (Startzeile der Kurse). So
              entstehen keine Sprünge an Blockgrenzen. Bei ``input = "returns"`` hat die erste Historienzeile
              mangels Vorzeile das Verhältnis 1. Die Werte müssen positiv und endlich sein.
            - "rate": Rate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil wie 0.02), z. B.
              ein Zins oder eine Inflationsrate: Werte der gezogenen Zeilen unverändert (keine Normierung auf 100;
              Pfadzeile 1 wiederholt den Wert der ersten gezogenen Zeile). Als Inflation wird die Rate je
              Pfadzeile über die Kalendertage seit der Vorzeile aufgezinst, Π (1 + r/100)^Tage/365.25; eine
              konstante Rate 2 ergibt damit je Jahr 1.02^Tage/365.25 (1,02 bei 365,25 Tagen), bei Kalender- wie
              Handelstagsdaten.

            Eine ausdrückliche Angabe gilt einheitlich in allen Funktionen, die die Reihe weiterverarbeiten:
            ``keep_aux`` in ``bootstrap_study()``, ``inflation`` in ``withdrawal_paths()`` und
            ``withdrawal_simulation()`` (``"level"`` = Preisindex, ``"rate"`` = Inflationsrate in Prozent p. a.;
            ``inflation_type`` muss nicht erneut angegeben werden) und ``withdrawal_cohorts()`` mit einer Tabelle
            aus ``bootstrap_data()``. Widersprechende Angaben dort (z. B. ``inflation_type = "level"`` bei
            ``"rate"``) sind ein Fehler. Ohne Angabe gilt das bisherige Verhalten: Originalwerte im Pfad; als
            Inflation (``keep_aux``, ``withdrawal_paths()`` mit ``inflation_type = "level"``) dient die
            Niveau-Variante (Attribut ``aux_level``, siehe ``bootstrap()``), also die kumulierten
            Zeilenverhältnisse, als wäre die Reihe ein Preisindex; eine Rate in Prozent p. a. muss dann mit
            ``inflation_type = "rate_pa"`` in ``withdrawal_paths()`` angegeben werden. Der Finanzierungszins von
            Hebelprodukten (``finance``) ist ebenfalls in Prozent p. a. (einfache Verzinsung je Zeile über
            ``rate_basis``) und darf nicht ``"level"`` sein; ebenso die Tage je Zeile (``days``, Werte unverändert
            verwendet, am besten ohne Angabe).
        cross: Kopplung der Nicht-Referenzindizes bei den Verfahren "garch", "gjr_garch", "ms_garch", "ms_ar_garch_m",
            "tvtp_ms_garch" und (seit 1.7.0) "evt": ``"joint"`` (Standard seit 1.7.0; eigene GARCH(1,1)-Dynamik je
            Reihe, Kopplung nur über das gemeinsame Residuendatum; bei "evt" die übrigen Reihen unverändert aus dem
            historischen Randtag) oder ``"ratio"`` (bis 1.6.6 der Standard, bei "evt" immer: GARCH(1,1) auf das
            Verhältnis zur Referenz bzw. bei "evt" die gezogene Referenzrendite mal dem historischen Verhältnis).
            "ratio" passt für abgeleitete Reihen (derselbe Index in anderer Währung, z. B. EUR-Index = USD-Index x
            Wechselkurs); bei eigenständigen Anlagen verzerrt es Schwankung und Zusammenhang (in Proben Volatilität
            +18 bis 20 %, eine gegenläufige Anleihe fiel bei evt in Krisentagen mit den Aktien). Bei den übrigen
            Verfahren ohne Wirkung.
        input: ``"returns"`` (Standard; Brutto-Renditen > 0 je Zeile, wie im Original) oder ``"prices"``
            (Kursniveaus; Renditen werden intern als Verhältnis aufeinanderfolgender Zeilen gebildet, die erste
            Zeile entfällt).

    Returns:
        Objekt der Klasse ``bootstrap_config`` (Liste mit ``indices``, ``letfs`` (mit allen Standardwerten
        ergänzt), ``regime_index``, ``aux``, ``aux_type`` (Art je Zusatzreihe, vollständig), ``aux_type_set``
        (Namen der ausdrücklich angegebenen Arten), ``cross``, ``input``, ``n_indices``, ``n_letfs``, ``n_aux``,
        ``index_names``, ``letf_names``, ``aux_names``).

    Details:
        Eingabedaten (``data`` in ``bootstrap()``): ein DataFrame oder eine Matrix mit einer Zeile je Beobachtung
        (z. B. Kalendertage oder Handelstage) und den hier genannten Spalten. Mit ``input = "returns"`` enthalten
        die Index-Spalten Brutto-Renditen je Zeile (z. B. 1.002 für +0,2 Prozent), mit ``input = "prices"``
        Kursniveaus. Eine Datumsspalte ``date`` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne ``dates``) und die Kalendertage je Zeile der Hebelprodukte (ohne ``days``), und ``vol_unit = "days"`` setzt sie voraus; Zeilen mit fehlenden Werten in
        den verwendeten Spalten werden entfernt.

    Beispiel::

        import simlev
        cfg = simlev.bootstrap_config({"us": "us_ret", "eu": "eu_ret"}, regime_index="us",
                                      letfs=[{"base": "eu", "leverage": 2, "finance": "rate", "expense": 0.5}],
                                      aux={"rate": "eu_rate"})
        print(cfg["letf_names"])
    """
    # seit 1.7.0 Standard "joint" (bis 1.6.6 "ratio")
    _e5_choice(cross, ("joint", "ratio"), "bootstrap_config", "cross")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    _e5_choice(input, ("returns", "prices"), "bootstrap_config", "input")
    cross = _match_arg(cross, ("joint", "ratio"))
    input = _match_arg(input, ("returns", "prices"))  # noqa: A001
    inames = _names(indices)
    # seit 1.6.5: leere indices wie R mit der Meldung (bis 1.6.4 Rohfehler "list index out of range")
    if inames is None or not len(inames) or any(n == "" for n in inames):
        chk_stop("ut2.indices", "bootstrap_config")
    index_names = inames
    ivals = [chk_scalar(v) for v in _values(indices)]   # seit 1.6.4 Länge 1 wie Einzelwert
    icols = [str(v) for v in ivals]
    if any(_duplicated(index_names)):
        chk_stop("rs.index_doppelt", "bootstrap_config", ", ".join(n for n, d in zip(index_names, _duplicated(index_names)) if d))
    if aux is not None and (_names(aux) is None or any(n == "" for n in _names(aux))):
        chk_stop("ut2.aux", "bootstrap_config")
    aux_names = _names(aux) if aux is not None else []
    # seit 1.6.4: Spaltenangaben je ein Name (Text); bis 1.6.3 wurde jeder Wert mit str() umgewandelt
    for nm, v in zip(index_names, ivals):
        chk_name1(v, "bootstrap_config", "indices['%s']" % nm)
    if aux is not None:
        for nm, v in zip(aux_names, _values(aux)):
            chk_name1(v, "bootstrap_config", "aux['%s']" % nm)
    if letfs is not None and not isinstance(letfs, (list, tuple, Mapping)):
        chk_stop("liste", "bootstrap_config", "letfs")
    for i, lt in enumerate(list(letfs or []), start=1):
        if not isinstance(lt, Mapping):
            chk_stop("liste", "bootstrap_config", "letfs[[%d]]" % i)
    regime_index = chk_name1(regime_index, "bootstrap_config", "regime_index", null_ok=True)
    if aux_type is not None and not len(_values(aux_type) if not isinstance(aux_type, str) else [aux_type]):
        aux_type = None
    if aux_type is not None:
        at_names = _names(aux_type)
        at_vals = _values(aux_type) if at_names is not None else None
        if (at_names is None or any(n == "" for n in at_names)
                or not all(isinstance(v, str) for v in at_vals)):
            chk_stop("ut2.aux_type", "bootstrap_config")
        bad = _setdiff(at_names, aux_names)
        if bad:
            _stop(chk_msg("b1.m_bootstrap_config", "', '".join(bad), ", ".join(aux_names) if aux_names else "keine"))
        dup = [n for n, d in zip(at_names, _duplicated(at_names)) if d]
        if dup:
            _stop(chk_msg("m.bootstrap_config", dup[0]))
        bad = [i for i, v in enumerate(at_vals) if v not in ("level", "rate")]
        if bad:
            chk_stop("rs.aux_type_wert", "bootstrap_config", at_names[bad[0]])   # seit 1.6.4 ohne Eingabewert
    full = {nm: "rate" for nm in aux_names}
    if aux_type is not None:
        for k, v in zip(_names(aux_type), _values(aux_type)):
            full[k] = v
    aux_type_full = _nvec(aux_names, [full[n] for n in aux_names])

    def is_level(nm):
        return isinstance(nm, str) and full.get(nm) == "level"

    # LETF-Felder (seit 1.6.3 mit Typ und Länge wie in R): Zahlen einzeln und endlich, base und name einzelner Text,
    # finance und days Zahl oder Name einer Zusatzreihe
    def num1(v):
        return _is_num(v) and math.isfinite(float(v))

    def chk_num(i, v, nm):
        if not num1(v):
            chk_stop("zahl", "bootstrap_config", "letfs[[%d]]$%s" % (i, nm))

    def chk_col(i, v, nm):
        if not num1(v) and not isinstance(v, str):
            chk_stop("ut2.zahl_oder_aux", "bootstrap_config", "letfs[[%d]]$%s" % (i, nm))

    letf_list = []
    letf_felder = ("base", "leverage", "finance", "expense", "spread", "days", "rate_basis", "ter_basis", "name")
    for i, lt in enumerate(list(letfs or []), start=1):
        # seit 1.6.5: nur die neun Felder (bis 1.6.4 unbekannte still übergangen)
        if isinstance(lt, Mapping):
            for k in lt.keys():
                if not isinstance(k, str) or k == "":
                    chk_stop("e2.benannt", "bootstrap_config", "letfs[[%d]]" % i)
            for k in lt.keys():
                if k not in letf_felder:
                    chk_stop("b1.letf_feld", "bootstrap_config", k, i)
        lt = {k: chk_scalar(v) for k, v in lt.items()} if isinstance(lt, Mapping) else {}   # Länge 1 (seit 1.6.4)
        base = lt.get("base")
        if base is None:
            chk_stop("fehlt", "bootstrap_config", "letfs[[%d]]$base" % i)
        if not isinstance(base, str):
            chk_stop("text", "bootstrap_config", "letfs[[%d]]$base" % i)
        if base not in index_names:
            chk_stop("rs.letf_base", "bootstrap_config", "letfs[[%d]]$base" % i, base, ", ".join(index_names))
        lev = lt.get("leverage")
        lev = 2 if lev is None else lev
        chk_num(i, lev, "leverage")
        if lev == 0:
            chk_stop("rs.letf_null", "bootstrap_config", "letfs[[%d]]$leverage" % i)
        fin = lt.get("finance")
        fin = 3.5 if fin is None else fin
        chk_col(i, fin, "finance")
        if isinstance(fin, str) and fin not in aux_names:
            chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[%d]]$finance" % i, fin)
        if is_level(fin):
            chk_stop("ut2.finance_level", "bootstrap_config", "letfs[[%d]]$finance" % i, fin)
        if _is_num(fin) and fin < 0:
            _warn(chk_msg("m.chk_col", i))
        exp_ = lt.get("expense")
        exp_ = 0.5 if exp_ is None else exp_
        chk_num(i, exp_, "expense")
        if exp_ < 0:
            chk_stop("ut2.expense", "bootstrap_config", "letfs[[%d]]$expense" % i)
        # seit 1.7.0 ohne Angabe None: Kalendertage der gezogenen Zeile aus data$date, ohne Datum 7/5 je Zeile (Montag
        # bis Freitag; bis 1.6.6 Standard 1)
        days = lt.get("days")
        if days is not None:
            chk_col(i, days, "days")
            if isinstance(days, str) and days not in aux_names:
                chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[%d]]$days" % i, days)
            if is_level(days):
                chk_stop("rs.letf_days_level", "bootstrap_config", "letfs[[%d]]$days" % i, days)
        sp = lt.get("spread")
        sp = 0 if sp is None else sp
        rb = lt.get("rate_basis")
        rb = 360 if rb is None else rb
        tb = lt.get("ter_basis")
        tb = 365 if tb is None else tb
        chk_num(i, sp, "spread")
        chk_num(i, rb, "rate_basis")
        chk_num(i, tb, "ter_basis")
        # seit 1.6.4 Tagesbasis > 0, Tage je Zeile > 0, Spread >= 0
        lw = "LETF %d" % i
        chk_num1(rb, lw, "rate_basis", lo=0, lo_open=True)
        chk_num1(tb, lw, "ter_basis", lo=0, lo_open=True)
        if _is_num(days):
            chk_num1(days, lw, "days", lo=0, lo_open=True)
        chk_num1(sp, lw, "spread", lo=0)
        name = lt.get("name")
        if name is not None and not isinstance(name, str):
            chk_stop("text", "bootstrap_config", "letfs[[%d]]$name" % i)
        if name is None:
            name = (base + "_l" + _as_char(lev)) if lev > 0 else (base + "_inv" + _as_char(abs(lev)))
        letf_list.append({"name": name, "base": base, "leverage": lev, "finance": fin, "expense": exp_,
                          "spread": sp, "days": days, "rate_basis": rb, "ter_basis": tb})
    letf_names = [lt["name"] for lt in letf_list]
    if any(_duplicated(index_names + letf_names + aux_names)):
        chk_stop("rs.namen_eindeutig", "bootstrap_config")
    if regime_index is None:
        regime_index = index_names[0]
    elif regime_index not in index_names:
        chk_stop("rs.regime_index", "bootstrap_config", regime_index)
    aux_out = None if aux is None else _nvec(aux_names, [str(chk_scalar(v)) for v in _values(aux)])
    return BootstrapConfig([
        ("indices", [{"name": nm, "col": c} for nm, c in zip(index_names, icols)]),
        ("letfs", letf_list), ("regime_index", regime_index), ("aux", aux_out),
        ("aux_type", aux_type_full),
        ("aux_type_set", list(_names(aux_type)) if aux_type is not None else []),
        ("cross", cross), ("input", input),
        ("n_indices", len(index_names)), ("n_letfs", len(letf_list)), ("n_aux", len(aux_names)),
        ("index_names", list(index_names)), ("letf_names", letf_names), ("aux_names", list(aux_names)),
    ])


# ═══════════════════════════════════════════════════════════════════════════
# Interne Daten- und Parameterhelfer
# ═══════════════════════════════════════════════════════════════════════════

_BOOT_METHODS = ("raw", "block", "circular", "stationary", "wild", "regime", "evt",
                 "tails", "reset", "garch", "gjr_garch", "ms_garch",
                 "ms_ar_garch_m", "tvtp_ms_garch")


def _is_config(x) -> bool:
    return isinstance(x, BootstrapConfig) or (isinstance(x, RList) and "bootstrap_config" in getattr(x, "r_class", ()))


# seit 1.6.5: L und block_length Standard "auto" (bis 1.6.4 fest 20), vol_unit neu
_PARAM_DEFAULTS = (
    ("L", "auto"), ("block_length", "auto"), ("wild_type", 0), ("n_regimes", 2), ("vol_window", 20),
    ("vol_unit", "rows"),
    ("tail_prob", 0.05), ("both_tails", True), ("p_break", 0.02), ("garch_order", [1, 1]), ("garch_drift", "model"),
    ("garch_resid", "normalized"), ("ms_n_regimes", 2), ("ms_garch_model", "gjrGARCH"), ("ms_ar_n_regimes", 2),
    ("ms_ar_garch_model", "gjrGARCH"), ("tvtp_n_regimes", 2), ("tvtp_garch_model", "gjrGARCH"))


_METHOD_PARAMS = {
    "block": ("block_length",), "circular": ("block_length",), "stationary": ("L",), "wild": ("wild_type",),
    "regime": ("n_regimes", "vol_window", "vol_unit"), "evt": ("tail_prob", "both_tails"), "tails": ("tail_prob",),
    "reset": ("p_break",), "garch": ("garch_drift", "garch_resid"), "gjr_garch": ("garch_drift", "garch_resid"),
    "ms_garch": ("ms_n_regimes", "ms_garch_model"),
    "ms_ar_garch_m": ("ms_ar_n_regimes", "ms_ar_garch_model"), "tvtp_ms_garch": ("tvtp_n_regimes", "tvtp_garch_model")}


def _check_param_names(params, ess_grid, method, who):
    """Seit 1.6.5 (R ``.check_param_names``): unbekannte Namen in ``params`` und
    ``ess_grid`` sind ein Fehler, in ``ess_grid`` auch Namen, die das Verfahren nicht nutzt."""
    ok = [k for k, _ in _PARAM_DEFAULTS]
    for nm in (params or {}):
        if not isinstance(nm, str) or nm == "":
            chk_stop("e2.benannt", who, "params")
    for nm in (params or {}):
        if nm not in ok:
            chk_stop("b1.param_unbekannt", who, nm, "params", ", ".join(ok))
    use = _METHOD_PARAMS.get(method, ())
    for nm in (ess_grid or {}):
        if nm not in ok:
            chk_stop("b1.param_unbekannt", who, nm, "ess_grid", ", ".join(ok))
        if nm not in use:
            chk_stop("b1.gitter_verfahren", who, nm, method, ", ".join(use) if use else "keine")
    return True


def _get_base_params(params):
    """Standardparameter je Verfahren (R: ``.get_base_params``)."""
    p = dict(params or {})
    for nm, dv in _PARAM_DEFAULTS:
        if p.get(nm) is None:
            p[nm] = list(dv) if isinstance(dv, list) else dv
    return p


_ESS_GRIDS = {
    "raw": None, "stationary": {"L": [5, 10, 20, 30, 50, 75, 100]},
    "block": {"block_length": [5, 10, 20, 30, 50, 75, 100]},
    "circular": {"block_length": [5, 10, 20, 30, 50, 75, 100]},
    "wild": {"wild_type": [0, 1, 2]}, "regime": {"n_regimes": [2, 3, 4]},
    "evt": {"tail_prob": [0.01, 0.025, 0.05, 0.10]},
    "tails": {"tail_prob": [0.01, 0.025, 0.05, 0.10]},
    "reset": {"p_break": [0.01, 0.02, 0.05, 0.10]}, "garch": None, "gjr_garch": None,
    "ms_garch": {"ms_n_regimes": [2, 3]}, "ms_ar_garch_m": {"ms_ar_n_regimes": [2, 3]},
    "tvtp_ms_garch": {"tvtp_n_regimes": [2, 3]}}


def _get_ess_grid(method, n):
    """Standard-ESS-Gitter je Verfahren (R: ``.get_ess_grid``)."""
    g = _ESS_GRIDS.get(method)
    if g is None:
        return None
    g = {k: list(v) for k, v in g.items()}
    for nm in ("L", "block_length"):
        if nm in g:
            g[nm] = [v for v in g[nm] if v <= n / 2]
            if not g[nm]:
                g[nm] = [min(5, math.floor(n / 4))]
    return g


def _pget(params, nm, default):
    v = params.get(nm) if params is not None else None
    return default if v is None else v


_ESS_METHODS = ("raw", "wild", "reset", "garch", "gjr_garch", "stationary", "block", "circular", "regime", "evt",
                "tails", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
_ESS_PAR = {"stationary": ("L", 20), "block": ("block_length", 20), "circular": ("block_length", 20),
            "regime": ("n_regimes", 2), "evt": ("tail_prob", 0.05), "tails": ("tail_prob", 0.05),
            "ms_garch": ("ms_n_regimes", 2), "ms_ar_garch_m": ("ms_ar_n_regimes", 2),
            "tvtp_ms_garch": ("tvtp_n_regimes", 2)}


def _calculate_ess(n, method, params, info=None):
    """Effektive Stichprobengröße je Konfiguration (R: ``.calculate_ess``; seit 1.7.0 im Kern, boo_ess)."""
    q = np.zeros(0)
    if method in _ESS_PAR:
        nm, dflt = _ESS_PAR[method]
        q = np.atleast_1d(np.asarray(_pget(params, nm, dflt), dtype=np.float64)).ravel()
    tr = _get(info, "trans") if method == "regime" else None
    d = np.diag(np.asarray(tr, dtype=np.float64)) if tr is not None else np.zeros(0)
    code = _ESS_METHODS.index(method) + 1 if method in _ESS_METHODS else 0
    o_ess = np.empty(1)
    x_ess = np.ascontiguousarray(np.asarray(np.concatenate([q, d]), dtype=np.float64).ravel())
    _ext.boo_ess(x_ess, float(code), float(n), float(q.size), float(d.size), 1.0 if tr is not None else 0.0, o_ess)
    return float(o_ess[0])

@_quiet
def bootstrap_block_length(x, transform=("none", "abs", "squared")):
    """Optimale Blocklänge nach Politis & White (2004) mit Korrektur von Patton et al. (2009).

    Schätzt die optimale (erwartete) Blocklänge für den stationären und den zirkulären Block-Bootstrap nach
    Politis & White (2004) mit der Korrektur von Patton, Politis & White (2009) (Flat-Top-Lagfenster, c = 2, K_N =
    max(5, √log_10 n)).

    Args:
        x: Numerischer Vektor oder Matrix (Spalten = Reihen), z. B. (Log-)Renditen je Zeile. Nicht-endliche Werte
            werden je Spalte entfernt.
            Seit 1.6.4 nur Zahlen (Text, Wahrheitswerte und Faktoren ergeben einen Fehler).
        transform: Transformation vor der Schätzung: ``"none"`` (Standard, Reihe selbst), ``"abs"`` (|x - bar x|)
            oder ``"squared"`` ((x - bar x)^2).

    Returns:
        Matrix mit Spalten ``stationary`` (erwartete Blocklänge für den stationären Bootstrap, Parameter ``L``)
        und ``circular`` (feste Blocklänge für den zirkulären Block-Bootstrap, Parameter ``block_length``), eine
        Zeile je Reihe (Zeilennamen = Spaltennamen von ``x`` bzw. V1, V2, ...). Einheit: Zeilen (Beobachtungen)
        von ``x``; Werte sind nicht gerundet, mindestens 1 und höchstens ⌈min(3√(n), n/3)⌉; bei weniger als 20
        Beobachtungen 1.

    Details:
        Hinweis: Das Verfahren optimiert die Varianzschätzung des Mittelwerts. Für tägliche Aktienrenditen ergeben
        sich oft sehr kurze Blöcke, weil die Renditen kaum autokorreliert sind. Für Pfad-Simulationen mit
        Trendfolge-Signalen ist daher ``transform = "abs"`` (Volatilitäts-Clustering) und eine
        Sensitivitätsanalyse über mehrere Blocklängen zu empfehlen; die Blocklänge sollte die
        Signal-Lookback-Länge nicht weit unterschreiten.

        Mit ``params = {"L": "auto"}`` bzw. ``{"block_length": "auto"}`` verwenden ``bootstrap()`` und
        ``bootstrap_study()`` diese Schätzung (Maximum über alle Indizes, jeweils für Log-Renditen und deren
        Beträge).

        Wahl des Lagfensters (Regel von Patton, Politis & White): m-Dach ist der kleinste Lag k, ab dem ⌈K_N⌉
        aufeinanderfolgende Autokorrelationen (Lags k bis k + ⌈K_N⌉ - 1) dem Betrag nach unter c √(log_10 n / n)
        liegen; gibt es keinen solchen Lauf, gilt der größte auffällige Lag (ohne auffälligen Lag 1). Das Fenster
        ist M = min(2 m-Dach, ⌊⌈√n⌉ + K_N⌋). So rechnen Pattons eigener Code und die Pakete np (``b.star`` mit ``c = 2``; Standard dort 1,96) und arch
        (``optimal_block_length``). Liest man den Aufsatztext als den Lag vor diesem Lauf (so das R-Paket
        blocklength), wird die Blocklänge in Beispielen bis etwa 1 % kleiner, oft ist sie gleich.

    Literatur:
        Politis, D.N. & White, H. (2004), Econometric Reviews 23(1); Patton, A., Politis, D.N. & White, H. (2009),
        Econometric Reviews 28(4).

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        e = rng.normal(size=2000); x = np.empty(2000); x[0] = e[0]
        for t in range(1, 2000): x[t] = 0.5 * x[t - 1] + e[t]   # AR(1)
        print(simlev.bootstrap_block_length(x))
    """
    _e5_choice(transform, ("none", "abs", "squared"), "bootstrap_block_length", "transform")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    transform = _match_arg(transform, ("none", "abs", "squared"))
    # seit 1.6.4: nur Zahlen (vorher Text wie Zahlen, Kategorien als Codes; R: Text still 1); Kategorie mit eigener
    # Meldung
    if (isinstance(x, pd.Categorical) or (isinstance(x, pd.Series) and isinstance(x.dtype, pd.CategoricalDtype))):
        chk_stop("faktor", "bootstrap_block_length", "x")
    if isinstance(x, pd.DataFrame):
        for c in x.columns:
            if isinstance(x[c].dtype, pd.CategoricalDtype):
                chk_stop("spalte_faktor", "bootstrap_block_length", str(c))
    if isinstance(x, pd.DataFrame):
        ok = x.shape[1] >= 1 and all(x[c].dtype.kind in "iuf" for c in x.columns)
    elif isinstance(x, pd.Series):
        ok = x.dtype.kind in "iuf"
    elif isinstance(x, np.ndarray):
        ok = x.dtype.kind in "iuf"
    else:
        ok = _num_vec(x) is not None
    if not ok:
        chk_stop("e2.zahlen_matrix", "bootstrap_block_length", "x")
    if isinstance(x, pd.DataFrame):
        cols = [str(c) for c in x.columns]
        M = x.to_numpy(dtype=np.float64)
    else:
        M = np.asarray(x, dtype=np.float64)
        cols = None
        if M.ndim == 1:
            M = M.reshape(-1, 1)
    # seit 1.7.0 im Kern (boo_block_length: je Spalte endliche Werte, Umformung, Politis-White)
    tr = ("none", "abs", "squared").index(transform)
    res = np.empty(int(2 * M.shape[1]))
    x_block_length = np.ascontiguousarray(np.asfortranarray(M, dtype=np.float64).ravel(order="F"), dtype=np.float64)
    _ext.boo_block_length(x_block_length, float(M.shape[0]), float(M.shape[1]), float(tr), 1.0, res)
    rn = cols if cols is not None else ["V%d" % (j + 1) for j in range(M.shape[1])]
    return pd.DataFrame(res.reshape(-1, 2), index=rn, columns=["stationary", "circular"])


def _resolve_auto(params, returns, method=None, skip=()):
    """"auto"-Parameter auflösen (R: ``.resolve_auto``); seit 1.6.5 gilt ohne Angabe "auto" für den
    Blockparameter von ``method``; ``skip``: Namen, die das ESS-Gitter setzt."""
    params = dict(params or {})
    if method is not None:
        nm0 = {"stationary": "L", "block": "block_length", "circular": "block_length"}.get(method)
        if nm0 is not None and params.get(nm0) is None and nm0 not in skip:
            params[nm0] = "auto"
    for nm in ("L", "block_length"):
        if nm in skip:
            continue
        if isinstance(params.get(nm), str) and params.get(nm) == "auto":
            # seit 1.7.0 im Kern (boo_auto_block): log, Politis-White ohne Umformung und mit Betrag, Maximum
            # über Reihen und beide Formen der Spalte stationary bzw. circular, gerundet, mindestens 1
            R = np.asarray(returns, dtype=np.float64)
            R = R.reshape(R.shape[0], -1) if R.ndim != 1 else R.reshape(-1, 1)
            o_ab = np.empty(1)
            x_auto_block = np.ascontiguousarray(np.asarray(np.asfortranarray(R).ravel(order="F"), dtype=np.float64).ravel())
            _ext.boo_auto_block(x_auto_block, float(R.shape[0]), float(R.shape[1]), float(0 if nm == "L" else 1), o_ab)
            params[nm] = float(o_ab[0])
            _message("Automatische Blocklänge (%s, Politis-White, max. über Reihen und |r|): %d"
                     % (nm, int(params[nm])))
    return params


# ═══════════════════════════════════════════════════════════════════════════
# Modellanpassung (GARCH-Familie, Regime, EVT)
# ═══════════════════════════════════════════════════════════════════════════


@_quiet
def _fit_garch11(e, gjr=False, quiet=False, raw=False):
    """GARCH(1,1) / GJR-GARCH(1,1) schätzen (ML -> Momente), R: ``.fit_garch11``.

    Seit 1.0.0 wie R über die C-Bibliothek slc (``_gmo_lib_models.fit_garch11``):
    ML-Punktschätzer unter Normalverteilung (GJR: BFGS von allen sieben Rasterpunkten, α + γ >= 0, also auch
    γ < 0; GARCH: Trust-Region-Newton in den natürlichen Parametern mit den Schranken des Modells vom besten
    von 20 nur ausgewerteten Startpunkten), bei Fehlschlag die
    Momente mit Warnung; Methodenlabel ``"konstant"``, ``"ml"`` oder ``"momente"``. Der frühere
    Weg über die rugarch-Nachbildung (mit gosolnp und Uhrzeit-Seed) und Nelder-Mead entfällt. Seit 1.7.1 ``raw=True``:
    rohe Residuen (e - mu) / sigma ohne Zentrieren und Normieren (params ``garch_resid = "raw"``).
    """
    return _slm_gmo.fit_garch11(np.asarray(e, dtype=np.float64).ravel(), gjr=gjr, quiet=quiet, raw=raw)


def _garch_warnung(f):
    """Text der gemeinsamen GARCH-Warnung aus den Merkern ``f["warn"]`` des Kerns (seit 1.7.1), R: ``.garch_warnung``."""
    w = int(f["warn"])
    teile = []
    if w & 2:
        teile.append(chk_msg("m.garch_w_instat", f["persistence"]))
    elif w & 1:
        teile.append(chk_msg("m.garch_w_pers", f["persistence"]))
    if w & 4:
        teile.append(chk_msg("m.garch_w_lang", f["lv_ratio"]))
    return chk_msg("m.prepare_method_info", "; ".join(teile))


@_quiet
def _fit_cross(returns, config, base, drift="model", resid="normalized"):
    """Nicht-Referenzreihen als GARCH(1,1) modellieren (R: ``.fit_cross``); ``base`` 1-basiert. Seit 1.7.0
    ``drift = "sample"``: mu je Reihe = Stichprobenmittel (Kern, boo_mean_sample) statt ML-mu; seit 1.7.1
    ``resid = "raw"``: rohe Residuen je Reihe (wie params ``garch_resid``)."""
    k = returns.shape[1]
    n = returns.shape[0]
    others = [j for j in range(1, k + 1) if j != base]
    if not others:
        return {"cols": np.zeros(0, dtype=np.int64), "mu": np.zeros(0), "om": np.zeros(0), "al": np.zeros(0),
                "be": np.zeros(0), "ratio": np.zeros(0, dtype=bool), "s2": np.zeros(0), "z": np.zeros((n, 0))}
    ratio = config["cross"] == "ratio"
    fits = []
    for j in others:
        e = _ret_paar(returns[:, j - 1], returns[:, base - 1], 0) if ratio else returns[:, j - 1] - 1   # Verhältnis im Kern
        f = _fit_garch11(e, gjr=False, quiet=True, raw=resid == "raw")
        if drift == "sample":
            o_mu = np.empty(1)
            _ext.boo_mean_sample(np.ascontiguousarray(np.asarray(e, dtype=np.float64).ravel()), o_mu)
            f["mu"] = float(o_mu[0])
        _message("  Kopplung %s (%s): mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f [%s]"
                 % (config["index_names"][j - 1], config["cross"], f["mu"], f["omega"], f["alpha"], f["beta"],
                    f["method"]))
        fits.append(f)
    return {"cols": np.array([j - 1 for j in others], dtype=np.int64),
            "mu": np.array([f["mu"] for f in fits]), "om": np.array([f["omega"] for f in fits]),
            "al": np.array([f["alpha"] for f in fits]), "be": np.array([f["beta"] for f in fits]),
            "ratio": np.array([ratio] * len(others)), "s2": np.array([f["s2_init"] for f in fits]),
            "z": np.column_stack([f["z"] for f in fits])}


_R_QUANT_NA = "missing values and NaN's not allowed if 'na.rm' is FALSE"


_TAIL_METH = ("MLE", "Momente", "empirisch", "Default")


def _tail_fehler(code, ne=0, side="left", prob=None):
    if code == 1:
        _stop(_R_QUANT_NA)
    if code == 2:
        _stop(_R_NA_BED)
    # seit 1.7.0 Code 3 (weniger als 5 Überschreitungen) und 4 (alle gleich): Abbruch mit Rat
    seite = chk_msg("b2.rand_links" if side == "left" else "b2.rand_rechts")
    if code == 3:
        _stop(chk_msg("b2.evt_kurz", seite, int(ne), chk_fmt(prob)))
    if code == 4:
        _stop(chk_msg("b2.evt_gleich", int(ne), seite))


def _tail_fit_dict(code, out, meth, ne, mask, prob, side):
    """Ergebnis einer Seite von ``_fit_tail`` mit den Meldungen aus den Codes (seit 1.7.0)."""
    _tail_fehler(code, ne, side, prob)
    if out[2] >= 0.5:
        _warn(chk_msg("m.fit_tail_2", float(out[2]), side))
    return {"prob": prob, "thresh": float(out[0]), "scale": float(out[1]), "shape": float(out[2]),
            "pool": np.flatnonzero(mask) + 1, "method": _TAIL_METH[meth - 1]}

@_quiet
def _prepare_regime_info(base_ret, vol_window, n_regimes, vol_unit="rows", day=None):
    """Regime aus rollierender Volatilität (R: ``.prepare_regime_info``); seit 1.6.5 Fenster wahlweise in
    Kalendertagen (``vol_unit = "days"``, Tage der Renditezeilen in ``day``); seit 1.7.0 im Kern
    (``sl_bst_regime_info``)."""
    x = np.ascontiguousarray(np.asarray(base_ret, dtype=np.float64).ravel())
    dd = vol_unit == "days"
    K = int(float(n_regimes))
    vol = np.empty(x.size)
    reg = np.empty(x.size, dtype=np.int32)
    P = np.empty(max(K, 0) * max(K, 0))
    _ext.slc_bst_regime_info(x, np.ascontiguousarray(np.asarray(day, dtype=np.float64).ravel()) if dd else None,
                             float(vol_window) if dd else float(int(vol_window)), K, vol, reg, P)
    return {"regimes": reg, "trans": P.reshape((K, K), order="F"), "vol": vol}

@_quiet
def _prepare_ms_info(returns, config, base, K, garch_model, ar_gm, tvtp, cores=1):
    """MS-GARCH-Familie vorbereiten (R: ``.prepare_ms_info``; eigene ML-Schätzung
    :func:`simlev._boo_ms_garch._ms_garch_fit`); ``base`` 1-basiert."""
    from . import _boo_ms_garch as _msg
    from . import _gmo_ms_garch as _msg_gmo
    _msg_gmo._ms_garch_check(K, garch_model)
    ex = returns[:, base - 1] - 1
    n = len(ex)
    try:
        fit = _msg._ms_garch_fit(ex, K, garch_model, cores)   # cores Threads für die Starts
    except Exception as e:  # noqa: BLE001 - tryCatch(..., error = function(e) stop(...))
        _stop(chk_msg("m.prepare_ms_info", int(float(np.asarray(K).ravel()[0])), garch_model, str(e)))
    K = int(float(np.asarray(K).ravel()[0]))
    om, al, be, ga = fit["omega"], fit["alpha"], fit["beta"], fit["gamma"]
    P = fit["P"]
    reg = np.asarray(fit["regimes"], dtype=np.int64)
    # seit 1.7.0 im Kern (sl_bst_ms_info): Regimemittel, AR-M, Langfrist-Varianz, TVTP, Residuen, Pools, stationäre
    # Verteilung
    f64 = lambda v: np.ascontiguousarray(np.asarray(v, dtype=np.float64).ravel())   # noqa: E731
    mu = np.empty(K); phi = np.empty(K); lam = np.empty(K); unc = np.empty(K); stat = np.empty(K)
    delta = np.empty(K * K); z = np.empty(n); pool_n = np.empty(K, dtype=np.int64)
    h0 = np.empty(K * K); kenn = np.empty(3)   # seit 1.7.1: Start der Pfade aus den Daten, Kennzahlen
    _ext.slc_bst_ms_info(f64(ex), np.ascontiguousarray(reg.astype(np.int32)), f64(fit["s2"]), f64(om), f64(al), f64(be),
                         f64(ga), np.asfortranarray(np.asarray(P, dtype=np.float64)).ravel(order="F"),
                         1 if ar_gm else 0, 1 if tvtp else 0, 1, mu, phi, lam, unc, delta, z, stat, pool_n, h0, kenn)
    delta = delta.reshape((K, K), order="F")
    pools = [np.flatnonzero(reg == r + 1) + 1 if pool_n[r] > 0 else np.arange(1, n + 1) for r in range(K)]
    _message(_sp("MS-GARCH(%d, %s%s%s): P(stay) = %s", K, garch_model, ", AR-M" if ar_gm else "",
                 ", TVTP" if tvtp else "", "/".join(_sp("%.3f", float(v)) for v in np.diag(P))))
    # seit 1.7.1: Hinweis bei kaum getrennten Regimen (Kennzahl und Grenze im Kern)
    if kenn[2] == 1:
        _message(chk_msg("b1.ms_getrennt", K, garch_model, float(kenn[1])))
    return {"K": K, "mu": mu, "omega": om, "alpha": al, "beta": be, "gamma": ga, "phi": phi, "lambda": lam,
            "trans": P, "delta": delta, "unc": unc, "stat": stat,
            "pools": [np.asarray(p, dtype=np.int64) for p in pools], "z": z, "regimes": reg,
            "cross": _fit_cross(returns, config, base), "h0": h0.reshape((K, K), order="F"), "vref": float(kenn[0]),
            "trenn": float(kenn[1])}


def _prepare_method_info(returns, config, method, params, cores=1, day=None):
    """Verfahrensspezifische Vorberechnung (R: ``.prepare_method_info``)."""
    p = _get_base_params(params)
    base = config["index_names"].index(config["regime_index"]) + 1
    br = returns[:, base - 1]
    info = {"base": base}
    if method == "regime":
        info.update(_prepare_regime_info(br, p["vol_window"], p["n_regimes"], p["vol_unit"], day))
    if method in ("evt", "tails"):
        # seit 1.7.0 im Kern (sl_bst_tail_info): Ränder und Kern von evt bzw. tails
        both = method == "evt" and (p["both_tails"] is True or
                                    (isinstance(p["both_tails"], (bool, np.bool_)) and bool(p["both_tails"])))
        x = np.ascontiguousarray(np.asarray(br, dtype=np.float64).ravel())
        ol = np.empty(3); orr = np.empty(3)
        ml = np.zeros(x.size, dtype=np.uint8); mr = np.zeros(x.size, dtype=np.uint8); bk = np.zeros(x.size, dtype=np.uint8)
        m1, m2, n1, n2, code, seite = _ext.slc_bst_tail_info(x, float(p["tail_prob"]), 1 if method == "evt" else 2,
                                                             1 if both else 0, 0, ol, orr, ml, mr, bk)
        if method == "evt":
            if code != 0 and seite == 0:
                _tail_fehler(code, n1, "left", p["tail_prob"])
            info["left"] = _tail_fit_dict(0, ol, m1, n1, ml.astype(bool), p["tail_prob"], "left")
            info["right"] = _tail_fit_dict(code, orr, m2, n2, mr.astype(bool), p["tail_prob"], "right") if both else None
        else:
            if code != 0:
                _stop(_R_QUANT_NA)
            info["left"] = np.flatnonzero(ml) + 1
            info["right"] = np.flatnonzero(mr) + 1
        info["bulk"] = np.flatnonzero(bk) + 1
        if method == "evt":
            info["joint"] = config["cross"] == "joint"   # seit 1.7.0: Kopplung auch bei evt
        if method == "tails":
            info["p"] = p["tail_prob"]
    if method in ("garch", "gjr_garch"):
        f = _fit_garch11(br - 1, gjr=method == "gjr_garch", raw=p["garch_resid"] == "raw")
        # seit 1.7.0: Drift wahlweise das Stichprobenmittel (params garch_drift = "sample"; Standard "model" = ML-mu)
        if p["garch_drift"] == "sample":
            o_mu = np.empty(1)
            _ext.boo_mean_sample(np.ascontiguousarray(np.asarray(br - 1, dtype=np.float64).ravel()), o_mu)
            f["mu"] = float(o_mu[0])
        _message("%s(1,1) [%s]: mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f, gamma=%.4f, Persistenz=%.4f"
                 % (method.upper(), f["method"], f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"],
                    f["persistence"]))
        # seit 1.7.1 eine Warnung aus den Merkern des Kerns (Persistenz ab 0,99 bzw. ab 1, Langfrist-Volatilität außerhalb
        # 0,5- bis 2-fach der Daten); bis 1.7.0 nur ab Persistenz 0,999 mit dem Text "nahe IGARCH", auch über 1
        if f["warn"] > 0:
            _warn(_garch_warnung(f))
        info["garch"] = f
        info["cross"] = _fit_cross(returns, config, base, p["garch_drift"], p["garch_resid"])
    if method == "ms_garch":
        info["ms"] = _prepare_ms_info(returns, config, base, p["ms_n_regimes"], p["ms_garch_model"], False, False, cores)
    if method == "ms_ar_garch_m":
        info["ms"] = _prepare_ms_info(returns, config, base, p["ms_ar_n_regimes"], p["ms_ar_garch_model"], True, False, cores)
    if method == "tvtp_ms_garch":
        info["ms"] = _prepare_ms_info(returns, config, base, p["tvtp_n_regimes"], p["tvtp_garch_model"], True, True, cores)
    return info


# ═══════════════════════════════════════════════════════════════════════════
# Pfaderzeugung
# ═══════════════════════════════════════════════════════════════════════════

def _as_int(x) -> int:
    """``as.integer`` (Abschneiden)."""
    return int(float(x)) if not isinstance(x, (int, np.integer)) else int(x)


@_quiet
def _generate_returns(returns, method, p, info, n_out, stream):
    """Eine Renditematrix samt Quellzeilen erzeugen (R: ``.generate_returns``).

    Ziehungen aus dem Strom des Pfads (Kerne slc_boot)."""
    n, k = returns.shape

    def from_idx(idx):
        idx = np.asarray(idx, dtype=np.int64)
        if _src_rows_ok(returns):   # Zeilen liest der Pfadkern direkt aus returns (seit 1.6.3, ohne Kopie)
            return {"ret": None, "src": returns, "idx": idx}
        return {"ret": returns[idx - 1, :], "idx": idx}

    if method == "raw":
        g = from_idx(_slm_boo.boot_idx_iid(n, n_out, stream=stream))
    elif method == "block":
        g = from_idx(_slm_boo.boot_idx_block(n, n_out, _as_int(p["block_length"]), False, stream=stream))
    elif method == "circular":
        g = from_idx(_slm_boo.boot_idx_block(n, n_out, _as_int(p["block_length"]), True, stream=stream))
    elif method == "stationary":
        g = from_idx(_slm_boo.boot_idx_stationary(n, n_out, float(p["L"]), stream=stream))
    elif method == "regime":
        g = from_idx(_slm_boo.boot_idx_regime(info["regimes"], info["trans"], n_out, stream=stream))
    elif method == "tails":
        g = from_idx(_slm_boo.boot_idx_tails(n_out, info["p"], info["p"], info["bulk"], info["left"], info["right"], stream=stream))
    elif method == "wild":
        g = {"ret": _slm_boo.boot_wild(returns, _as_int(p["wild_type"]), stream=stream), "idx": np.arange(1, n + 1)}
    elif method == "reset":
        g = {"ret": _slm_boo.boot_reset(returns, p["p_break"], stream=stream), "idx": np.arange(1, n + 1)}
    elif method == "evt":
        lt, rt = info["left"], info["right"]
        g = _slm_boo.boot_evt(returns, info["base"] - 1, n_out, lt["prob"], lt["thresh"], lt["scale"], lt["shape"],
                           lt["pool"], 0 if rt is None else rt["prob"], math.inf if rt is None else rt["thresh"],
                           0 if rt is None else rt["scale"], 0 if rt is None else rt["shape"],
                           np.zeros(0, dtype=np.int64) if rt is None else rt["pool"], info["bulk"], stream=stream,
                           joint=bool(info.get("joint", False)))
    elif method in ("garch", "gjr_garch"):
        f, cr = info["garch"], info["cross"]
        g = _slm_boo.boot_garch(n_out, info["base"] - 1, k, f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"],
                             f["s2_init"], f["z"], np.arange(1, n + 1), cr["cols"], cr["mu"], cr["om"], cr["al"],
                             cr["be"], cr["ratio"], cr["s2"], cr["z"], stream=stream)
    elif method in ("ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"):
        m = info["ms"]
        cr = m["cross"]
        g = _slm_boo.boot_ms_garch(n_out, info["base"] - 1, k, int(m["K"]), m["mu"], m["omega"], m["alpha"], m["beta"],
                                m["gamma"], m["phi"], m["lambda"], m["trans"], m["delta"], m["unc"], m["stat"],
                                m["pools"], m["z"], cr["cols"], cr["mu"], cr["om"], cr["al"], cr["be"], cr["ratio"],
                                cr["s2"], cr["z"], h_start=m["h0"], vref=m["vref"], stream=stream)
    else:
        _stop(chk_msg("m.from_idx", method))
    return g


@_quiet
def _boot_path_spec(aux, config, aux_ratio, aux_start, tage=None):
    """Angaben für den Kern ``sl_boot_path`` (seit 1.6.0; wie ``.boot_path_spec`` in R) oder ``None`` (seit 1.6.3 ein
    interner Fehler in :func:`_build_path`): Zusatzreihen spaltenweise, Merker der Niveau-Reihen, Hebelprodukte als
    Zeilen (Basis, L, Zinsspalte, Zins, Tagespalte, Tage, rate_basis, ter_basis, expense, spread)."""
    try:
        inames = list(config["index_names"])
        anames = list(config["aux_names"]) if aux is not None else []
        lnames = list(config["letf_names"]) if config["n_letfs"] else []
        if len(set(inames + lnames + anames)) != len(inames) + len(lnames) + len(anames):
            return None
        auxT = ratioT = startv = level = None
        if aux is not None:
            aux = np.asarray(aux)
            if aux.dtype != np.float64 or aux.ndim != 2 or aux.shape[1] != len(anames):
                return None
            auxT = np.ascontiguousarray(aux.T)
            if aux_ratio is not None:
                ar = np.asarray(aux_ratio)
                if ar.dtype != np.float64 or ar.shape != aux.shape:
                    return None
                ratioT = np.ascontiguousarray(ar.T)
                if aux_start is not None:
                    startv = np.ascontiguousarray(np.asarray(aux_start, dtype=np.float64))
                    if startv.shape != (len(anames),):
                        return None
            at = _get(config, "aux_type")
            level = np.array([_aux_type_of(at, a) == "level" for a in anames], dtype=np.int32)
        letf = np.zeros((len(lnames), 10))
        for i, lt in enumerate(config["letfs"] if lnames else []):
            def col_or_val(v):
                return (float(anames.index(v)), 0.0) if isinstance(v, str) else (-1.0, float(v))
            # Tage je Zeile: Zusatzreihe, Zahl oder (seit 1.7.0 ohne Angabe) Kalendertage der gezogenen Zeile (-2),
            # ohne Kalender der Daten 7/5 (Montag bis Freitag)
            dd = col_or_val(lt["days"]) if lt.get("days") is not None else \
                ((-2.0, 0.0) if tage is not None else (-1.0, 7 / 5))
            letf[i] = [inames.index(lt["base"]), float(lt["leverage"]), *col_or_val(lt["finance"]),
                       *dd, float(lt["rate_basis"]), float(lt["ter_basis"]), float(lt["expense"]),
                       float(lt["spread"])]
    except (KeyError, ValueError, TypeError, IndexError):
        return None
    tg = np.ascontiguousarray(tage, dtype=np.float64) if tage is not None and (letf[:, 4] == -2).any() else None
    return {"auxT": auxT, "ratioT": ratioT, "start": startv, "level": level, "letf": letf,
            "cols": pd.Index(inames + lnames + anames), "anames": pd.Index(anames), "tage": tg}


_SRC_OK = (None, False)   # (schwacher Verweis auf die Quellrenditen, alle endlich und > 0?)


def _src_rows_ok(returns) -> bool:
    """Gilt für jede Zeilenauswahl von ``returns`` die Pfadprüfung von ``_build_path`` (alle Renditen endlich und
    > 0, float64, zeilenweise zusammenhängend)? Einmal je Matrix (Studie) geprüft."""
    ref, ok = _SRC_OK
    if ref is not None and ref() is returns:
        return ok
    ok = (isinstance(returns, np.ndarray) and returns.ndim == 2 and returns.dtype == np.float64
          and returns.flags.c_contiguous and bool(np.isfinite(returns).all()) and bool((returns > 0).all()))
    globals()["_SRC_OK"] = (weakref.ref(returns), ok)
    return ok


@_quiet
def _build_path(g, aux, config, start=100, aux_ratio=None, aux_start=None, spec=None):
    """Preis-Pfad aus Renditen bauen (R: ``.build_path``); ``DataFrame`` oder ``None``.

    Seit 1.6.0 mit ``spec`` (:func:`_boot_path_spec`) im Kern ``sl_boot_path`` (ein Aufruf je Pfad); seit 1.6.3 ohne
    Rückfall in Python (unerreichbar: ``bootstrap_config`` prüft die LETF-Felder, die Renditen sind float64-Matrizen
    mit ganzzahligen Zeilen)."""
    ret = g["ret"]
    src = g.get("src")
    idx = np.asarray(g["idx"], dtype=np.int64)
    if src is not None:   # Zeilen idx der geprüften Quelle (_src_rows_ok): Prüfung gilt schon, Kern liest selbst
        n_out, k = idx.size, src.shape[1]
        ret = src
    elif not isinstance(ret, np.ndarray) or ret.ndim != 2:
        # seit 1.6.4 ohne Vorprüfung auf nicht endliche Werte bzw. Werte <= 0: der Kern (sl_boot_path) prüft
        # dieselbe Bedingung und liefert dann 0 (None wie bisher)
        return None
    else:
        n_out, k = ret.shape
    na = 0 if spec is None or spec["auxT"] is None else spec["auxT"].shape[0]
    if (spec is None or ret.dtype != np.float64 or n_out < 1 or idx.shape != (n_out,)
            or k != len(spec["cols"]) - spec["letf"].shape[0] - na
            or (na and (idx.min() < 1 or idx.max() > spec["auxT"].shape[1]))):
        _stop("bootstrap: interner Fehler: Angaben für den Pfadkern unvollständig (.boot_path_spec)")
    nL = spec["letf"].shape[0]
    P = np.empty((k + nL + na, n_out + 1))
    lv = np.empty((na, n_out + 1)) if spec["ratioT"] is not None else None
    if src is not None:
        if not _ext.slc_boot_path_src(src.shape[0], k, src, np.ascontiguousarray(idx), spec["auxT"], spec["ratioT"],
                                      spec["start"], spec["level"], spec["letf"], spec.get("tage"), float(start), P,
                                      lv):
            return None
    elif not _ext.slc_boot_path(n_out, k, np.ascontiguousarray(ret), np.ascontiguousarray(idx), spec["auxT"],
                                spec["ratioT"], spec["start"], spec["level"], spec["letf"], spec.get("tage"),
                                float(start), P, lv):
        return None
    out = pd.DataFrame(P.T, columns=spec["cols"], copy=False)
    if lv is not None:
        out.attrs["aux_level"] = pd.DataFrame(lv.T, columns=spec["anames"], copy=False)
    return out


def _boot_days(data, ex, who):
    """Datum der Renditezeilen als Tage (seit 1.6.5, ``vol_unit = "days"``; R ``.boot_days``)."""
    if not isinstance(data, pd.DataFrame) or "date" not in _data_cols(data):
        chk_stop("b1.vol_days", who)
    d = _days_of(_to_date(data["date"], who + ": data$date"))[np.asarray(ex["src_rows"]) - 1]
    if np.isnan(d).any() or (len(d) > 1 and (np.diff(d) <= 0).any()):
        chk_stop("b1.vol_days", who)
    return d


def _span_days(day):
    return None if day is None or not len(day) else float(day[-1] - day[0] + 1)


def _boot_mem_check(setup, config, who):
    """Seit 1.6.5 (R ``.boot_mem_check``): Speicher aller Pfade gegen den freien Speicher laut System."""
    cols = config["n_indices"] + config["n_letfs"] + 2 * config["n_aux"]
    need = float(setup["n_paths"]) * (setup["n_out"] + 1) * cols * 8
    avail = _sl_gpa.mem_avail()
    if avail >= 0 and need > avail:
        chk_stop("b1.speicher", who, _sp("%.1f", need / 1e9))
    return need


@_quiet
def _ess_design(method, grid, budget, n_obs, params=None, base_ret=None, who="bootstrap", day=None):
    """ESS-Design (R: ``.ess_design``): ``DataFrame`` oder ``None``. Seit 1.6.5: jede Kombination vor der ESS-Rechnung
    geprüft, "regime" mit der Verweildauer der geschätzten Übergangsmatrix (P04-R13), immer genau ``budget``
    Pfade, Kombinationen ohne Pfad entfallen mit Hinweis."""
    if grid is None:
        grid = _get_ess_grid(method, n_obs)
    if grid is None or not len(grid):
        return None
    ess_params = ("L", "block_length", "n_regimes", "tail_prob", "ms_n_regimes", "ms_ar_n_regimes", "tvtp_n_regimes")
    non_ess = ("vol_window", "wild_type", "both_tails", "p_break", "garch_order")   # seit 1.6.4 ohne Textparameter
    nm = [str(k) for k in grid.keys()]
    vals = [list(np.atleast_1d(np.asarray(v, dtype=object)).ravel()) for v in grid.values()]
    # expand.grid: erster Faktor läuft am schnellsten
    rows = [[]]
    for v in vals:
        rows = [r + [x] for x in v for r in rows]
    design = pd.DataFrame({k: [r[i] for r in rows] for i, k in enumerate(nm)})
    for k, v in zip(nm, vals):
        # seit 1.6.4 bleiben Wahrheitswerte logisch wie in R expand.grid (bis 1.6.3 als 1.0/0.0, die
        # Parameterprüfung lehnte both_tails dann ab)
        if v and all(isinstance(x, (bool, np.bool_)) for x in v):
            design[k] = design[k].astype(bool)
            continue
        try:
            design[k] = design[k].astype(np.float64)
        except (TypeError, ValueError):
            pass
    rws = [{k: (bool(design[k].iloc[i]) if design[k].dtype == bool else float(design[k].iloc[i])) for k in nm}
           for i in range(len(design))]
    if base_ret is not None:
        for r in rws:
            _check_boot_params(method, _get_base_params(_modify_list(params or {}, r)), n_obs, who, _span_days(day))
    infos = []
    for r in rws:
        if method == "regime" and base_ret is not None:
            p = _get_base_params(_modify_list(params or {}, r))
            infos.append(_prepare_regime_info(base_ret, p["vol_window"], p["n_regimes"], p["vol_unit"], day))
        else:
            infos.append(None)
    design["ess_per_boot"] = [
        _calculate_ess(n_obs, method, {k: float(design[k].iloc[i]) for k in nm}, infos[i]) for i in range(len(design))]
    if any(k in non_ess for k in nm):
        ec = [k for k in nm if k in ess_params]
        if ec:
            grp = ["_".join(_as_char(float(design[k].iloc[i])) for k in ec) for i in range(len(design))]
        else:
            grp = ["all"] * len(design)
        design["ess_group"] = grp
        ids = {}
        group = np.array([ids.setdefault(gname, len(ids) + 1) for gname in grp], dtype=np.int32)
    else:
        group = None
    # seit 1.7.0 im Kern (sl_bst_ess_alloc): Anteile, Runden, genau budget Pfade, Gewichte
    m = len(design)
    nv = np.empty(m); wa = np.empty(m); ns = np.empty(m); tot = np.empty(m); wt = np.empty(m)
    _ext.slc_bst_ess_alloc(np.ascontiguousarray(design["ess_per_boot"].to_numpy(dtype=np.float64)), group, float(budget),
                           nv, wa, ns, tot, wt)
    design["n_variants"] = nv
    design["weight_alloc"] = wa
    design["n_sims"] = ns
    keep = ns > 0
    if not keep.all():
        _message(chk_msg("b1.ess_ohne_pfad", who, int((~keep).sum()), len(ns), _as_char(float(budget))))
        design = design.loc[keep].reset_index(drop=True)
    design["total_ESS"] = tot[keep]
    design["weight"] = wt[keep]
    design.attrs["param_names"] = nm
    return design


def _check_boot_params(method, p, n_obs, who="bootstrap", n_days=None):
    """Verfahrensparameter vor dem Ziehen prüfen (R: ``.check_boot_params``; seit 1.6.4 vor der Vorberechnung, ohne
    Eingabewert in den Meldungen, dazu ``n_regimes``, ``vol_window``, ``tail_prob``, ``both_tails`` und höchstens 64
    MS-GARCH-Regime)."""
    if method == "stationary" and (not _num1(p.get("L")) or float(_num_vec(p.get("L"))[0]) < 1):
        chk_stop("ut2.param_L", who)
    if method in ("block", "circular"):
        b = p.get("block_length")
        hi = n_obs - 1 if method == "block" else n_obs
        bv = float(_num_vec(b)[0]) if _num1(b) else None
        if bv is None or bv != _r_round0(bv) or bv < 1 or bv > hi:
            chk_stop("ut2.param_block", who, int(hi), int(n_obs), ", sonst gäbe es nur einen Blockstart" if method == "block" else "")
    if method == "wild":
        w = p.get("wild_type")
        if not _num1(w) or float(_num_vec(w)[0]) not in (0.0, 1.0, 2.0):
            chk_stop("ut2.param_wild", who)
    if method == "reset":
        pb = p.get("p_break")
        if not _num1(pb) or float(_num_vec(pb)[0]) < 0 or float(_num_vec(pb)[0]) > 1:
            chk_stop("ut2.param_p_break", who)
    if method == "regime":
        chk_int1(p.get("n_regimes"), who, "params$n_regimes", lo=1)
        chk_int1(p.get("vol_window"), who, "params$vol_window", lo=2)
        chk_choice(p.get("vol_unit"), who, "params$vol_unit", ["rows", "days"])
        # seit 1.6.5: Fenster höchstens so lang wie die Historie, höchstens ein Regime je 10 Beobachtungen
        days = p.get("vol_unit") == "days"
        span = n_days if days else n_obs
        if span is not None and float(_num_vec(p.get("vol_window"))[0]) > span:
            chk_stop("b1.vol_window", who, chk_fmt(span), "Kalendertage" if days else "Zeilen")
        mx = max(1, n_obs // 10)
        if float(_num_vec(p.get("n_regimes"))[0]) > mx:
            chk_stop("b1.n_regimes", who, int(mx), int(n_obs))
    if method in ("evt", "tails"):
        chk_num1(p.get("tail_prob"), who, "params$tail_prob", lo=0, hi=0.5, lo_open=True, hi_open=True)
    if method == "evt":
        chk_bool1(p.get("both_tails"), who, "params$both_tails")
    if method in ("garch", "gjr_garch"):
        chk_choice(p.get("garch_drift"), who, "params$garch_drift", ["model", "sample"])
        chk_choice(p.get("garch_resid"), who, "params$garch_resid", ["normalized", "raw"])   # seit 1.7.1
    kn = {"ms_garch": "ms_n_regimes", "ms_ar_garch_m": "ms_ar_n_regimes", "tvtp_ms_garch": "tvtp_n_regimes"}.get(method)
    # K < 2, nicht ganz usw. meldet _ms_garch_check (Vorberechnung); hier nur die Obergrenze des Kerns
    if kn is not None and _num1(p.get(kn)) and float(_num_vec(p.get(kn))[0]) > 64:
        chk_stop("ganz_bis", who, "params$" + kn, "2", "64")
    return True


def _reset_pruefen(ex, config, who):
    """Seit 1.7.0 (R: ``.reset_pruefen``): reset spiegelt um das Spaltenmittel; eine Bruttorendite >= 2 oder ein
    Spiegelbild <= 0 ist ein Fehler (Prüfung im Kern, boo_reset_check)."""
    ret = np.asarray(ex["ret"], dtype=np.float64)
    r = np.empty(3)
    x_reset_check = np.ascontiguousarray(np.asarray(np.asfortranarray(ret).ravel(order="F"), dtype=np.float64).ravel())
    _ext.boo_reset_check(x_reset_check, float(ret.shape[0]), float(ret.shape[1]), r)
    if r[0] != 0:
        i, j = int(r[1]), int(r[2])
        chk_stop("b2.reset_wert", who, chk_fmt(float(ret[i - 1, j - 1])), int(np.asarray(ex["src_rows"])[i - 1]),
                 config["index_names"][j - 1], chk_msg("b2.reset_ab2" if r[0] == 1 else "b2.reset_spiegel"))
    return True


def _atomic1(v) -> bool:
    """Atomarer Wert (Zahl, Text, Wahrheitswert) wie ein Element eines R-Vektors."""
    return v is None or isinstance(v, (str, bool, int, float, np.bool_, np.integer, np.floating))


def _check_ess_grid(g, who):
    """ESS-Gitter: ``None`` oder benannte Liste nicht leerer Wertevektoren (R: ``.check_ess_grid``, seit 1.6.4)."""
    if g is None:
        return
    if isinstance(g, Mapping) and any((isinstance(v, pd.Categorical) or (isinstance(v, pd.Series) and isinstance(v.dtype, pd.CategoricalDtype))) for v in g.values()):
        chk_stop("faktor", who, "ess_grid")
    ok = isinstance(g, Mapping) and len(g) > 0 and all(isinstance(k, str) and k != "" for k in g.keys())
    if ok:
        for v in g.values():
            if isinstance(v, (list, tuple)):
                vals = list(v)
                ok = ok and len(vals) > 0 and all(_atomic1(z) for z in vals)
            elif isinstance(v, (np.ndarray, pd.Series)):
                vals = list(np.asarray(v, dtype=object).ravel())
                ok = ok and len(vals) > 0 and all(_atomic1(z) for z in vals) and not isinstance(v, pd.Categorical)
                if isinstance(v, pd.Series) and isinstance(v.dtype, pd.CategoricalDtype):
                    ok = False
            else:
                ok = ok and _atomic1(v)   # seit 1.6.5 None wie R NA (Meldung b1.gitter_na unten)
    if not ok:
        chk_stop("e2.gitter", who)
    # seit 1.6.4 nur Zahlen (Wahrheitswerte erlaubt); R: is.numeric/is.logical
    for v in g.values():
        vals = list(np.asarray(v, dtype=object).ravel()) if isinstance(v, (list, tuple, np.ndarray, pd.Series)) else [v]
        if not all(z is None or z is pd.NA or isinstance(z, (int, float, bool, np.integer, np.floating, np.bool_))
                   for z in vals):
            chk_stop("gitter_zahlen", who)
    # seit 1.6.5: keine fehlenden Werte (bis 1.6.4 je Sprache andere Rohfehler)
    for v in g.values():
        vals = list(np.asarray(v, dtype=object).ravel()) if isinstance(v, (list, tuple, np.ndarray, pd.Series)) else [v]
        if any(z is None or z is pd.NA or (isinstance(z, (float, np.floating)) and math.isnan(float(z))) for z in vals):
            chk_stop("b1.gitter_na", who)


def _unwrap_params(params):
    """Einträge von ``params`` mit Länge 1 wie Einzelwerte; ``garch_order`` bleibt."""
    if not isinstance(params, Mapping):
        return params
    return {k: (v if k == "garch_order" else chk_scalar(v)) for k, v in params.items()}


def _modify_list(base, val):
    out = dict(base)
    for k, v in val.items():
        out[k] = v
    return out


@_quiet
def _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores=1, max_tries=10, progress=True,
                who="bootstrap"):
    """Gemeinsame Vorbereitung für bootstrap() und bootstrap_study() (R: ``.boot_setup``; seit 1.6.4 mit der
    einheitlichen Eingabeprüfung vor der Vorberechnung)."""
    if not _is_config(config):
        chk_stop("klasse", who, "config", "bootstrap_config()")
    method, n, path_length = chk_scalar(method), chk_scalar(n), chk_scalar(path_length)
    if not isinstance(method, str) or method not in _BOOT_METHODS:
        chk_stop("auswahl", who, "method", ", ".join('"%s"' % m for m in _BOOT_METHODS))
    if not _is_num(n) or math.isnan(float(n)) or n < 1:
        chk_stop("ut2.n_positiv", who)
    if path_length is not None and (not _num1(path_length) or path_length < 1 or
                                    float(path_length) != _r_round0(float(path_length))):
        chk_stop("ganz", who, "path_length", "1")
    _boot_data_check(data, who)
    chk_int1(n, who, "n")
    # seit 1.6.4 Obergrenzen (36 und 46): n <= 10^8, path_length <= 36 600 Tage (100 Jahre)
    chk_max(n, SL_MAX_N, who, "n")
    if path_length is not None:
        chk_max(path_length, SL_MAX_TAGE, who, "path_length")
    if params is not None and not isinstance(params, Mapping):
        chk_stop("liste", who, "params")
    params = _unwrap_params(params)
    ess = chk_bool1(ess, who, "ess")
    _check_ess_grid(ess_grid, who)
    _check_param_names(params, ess_grid if ess else None, method, who)   # seit 1.6.5
    chk_int1(max_tries, who, "max_tries")
    cores = chk_cores(cores, who)   # seit 1.6.4 höchstens Zahl der Prozessoren, mit Hinweis
    chk_bool1(progress, who, "progress")
    _boot_numcols(data, config, who)   # seit 1.6.4 nur Zahlenspalten
    ex = _extract_returns(data, config, who)
    n_obs = ex["ret"].shape[0]
    # seit 1.6.4: ess = True mit dem Standardgitter braucht für Blocklängen mindestens 4 Renditen
    if ess and ess_grid is None and method in ("stationary", "block", "circular") and n_obs < 4:
        chk_stop("ess_kurz", who, 4)
    n_out = _as_int(path_length if path_length is not None else n_obs)
    # seit 1.6.5: Hinweise bei langen Pfaden und GARCH-Schätzung auf wenigen Beobachtungen
    if n_out > 5 * n_obs:
        _message(chk_msg("b1.pfad_lang", who, int(n_out), int(n_obs)))
    if method in ("garch", "gjr_garch", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch") and n_obs < 500:
        _message(chk_msg("b1.garch_kurz", who, method, int(n_obs)))
    if method in ("wild", "reset") and n_out != n_obs:
        chk_stop("ut2.chronologie", who, method, int(n_obs))
    # seit 1.6.5: Datum der Renditezeilen nur für vol_unit = "days"
    day = None
    if method == "regime" and (params or {}).get("vol_unit") == "days":
        day = _boot_days(data, ex, who)
    grid0 = (ess_grid if ess_grid is not None else _get_ess_grid(method, n_obs)) if ess else None
    params = _resolve_auto(params, ex["ret"], method, tuple(grid0.keys()) if grid0 else ())   # Standard "auto"
    base = config["index_names"].index(config["regime_index"])
    design = _ess_design(method, ess_grid, _as_int(n), n_obs, params, ex["ret"][:, base], who, day) if ess else None
    if ess and design is None:
        _message("Keine Hyperparameter für ESS - nutze Standard-Bootstrap")
    if design is None:
        combos = [params]
        combo_of_path = np.ones(int(math.floor(float(n))) if float(n) >= 1 else 0, dtype=np.int64)
    else:
        pn = design.attrs["param_names"]
        combos = [_modify_list(params, {k: (bool(design[k].iloc[i]) if design[k].dtype == bool else float(design[k].iloc[i]))
                                        for k in pn}) for i in range(len(design))]   # logisch bleibt logisch (45)
        combo_of_path = np.repeat(np.arange(1, len(design) + 1), design["n_sims"].to_numpy().astype(np.int64))
    n_paths = len(combo_of_path)
    base_p = [_get_base_params(cp) for cp in combos]
    for bp in base_p:
        _check_boot_params(method, bp, n_obs, who, _span_days(day))   # seit 1.6.4 vor der Vorberechnung
    if method == "reset":
        _reset_pruefen(ex, config, who)   # seit 1.7.0
    infos = []
    for cp in combos:
        try:
            infos.append(_prepare_method_info(ex["ret"], config, method, cp, cores, day))
        except (ImportError, ModuleNotFoundError, NotImplementedError):
            raise
        except Exception as err:  # noqa: BLE001
            _stop(chk_msg("m.boot_setup", err))
    weights = np.ones(n_paths) if design is None else design["weight"].to_numpy()[combo_of_path - 1]
    o_w = np.empty(int(len(weights)))
    x_weights = np.ascontiguousarray(np.asarray(weights, dtype=np.float64).ravel())
    _ext.boo_weights(x_weights, o_w)   # seit 1.7.0 im Kern (boo_weights)
    weights = o_w
    kal = _boot_kalender(data, ex)
    ex["_tage"] = kal["tage"] if kal is not None else None
    return {"ex": ex, "n_obs": n_obs, "n_out": n_out, "design": design, "combos": combos, "base_p": base_p,
            "cal": kal["cal"] if kal is not None else None,
            "infos": infos, "combo_of_path": combo_of_path, "n_paths": n_paths, "weights": weights, "cores": cores}


@_quiet
def _draw_path(setup, i, stream, config, method, max_tries):
    """Einen gültigen Pfad mit eigenem Zufallsstrom erzeugen (R: ``.draw_path``); ``i`` 1-basiert.

    ``stream`` ist der SimLev-Strom des Pfads; Wiederholungen ziehen daraus weiter."""
    c_id = int(setup["combo_of_path"][i - 1])
    err = "Pfad ungültig (Indexrendite <= 0 oder nicht endlich)"
    ex = setup["ex"]
    hoch = False   # seit 1.7.1: ein Versuch mit zu großer Pfadvolatilität (MS-GARCH, Prüfung im Kern)
    for tr in range(1, int(max_tries) + 1):
        try:
            g = _generate_returns(ex["ret"], method, setup["base_p"][c_id - 1], setup["infos"][c_id - 1],
                                  setup["n_out"], stream)
        except (ImportError, ModuleNotFoundError):
            raise
        except Exception as e:  # noqa: BLE001
            err = str(e)
            g = None
        if g is not None:
            if g.get("hoch") is True:
                hoch = True
            if "_path_spec" not in ex:          # Angaben für den Kern sl_boot_path einmal je Lauf (seit 1.6.0)
                ex["_path_spec"] = _boot_path_spec(ex["aux"], config, ex["aux_ratio"], ex["aux_start"], ex.get("_tage"))
            P = _build_path(g, ex["aux"], config, aux_ratio=ex["aux_ratio"], aux_start=ex["aux_start"],
                            spec=ex["_path_spec"])
            if P is not None:
                return {"path": P, "tries": tr, "hoch": hoch}
    return {"path": None, "tries": int(max_tries), "err": err, "hoch": hoch}


# ═══════════════════════════════════════════════════════════════════════════
# bootstrap()
# ═══════════════════════════════════════════════════════════════════════════

class BootstrapResult(RList):
    """Ergebnis von :func:`bootstrap` (R-Klasse ``bootstrap_result``)."""

    r_class = ("bootstrap_result",)

    def format(self) -> str:
        P = self["paths"][0]
        ess = ""
        if self.get("ess") is True:
            ess = ", ESS-gewichtet (%d Kombinationen)" % len(self["ess_design"])
        return "SimLev Bootstrap '%s': %d Pfade, je %d Zeilen x %d Spalten (%s)%s" % (
            self["method"], len(self["paths"]), P.shape[0], P.shape[1], ", ".join(str(c) for c in _colnames(P)), ess)


@_quiet
def bootstrap(data, config, method="stationary", *, n=1000, params=None, ess=False, ess_grid=None, path_length=None,
              max_tries=10, seed=None, cores="auto", progress=True):
    """Bootstrap-Pfade erzeugen.

    Erzeugt ``n`` simulierte Preis-Pfade für alle Indizes der Konfiguration, leitet daraus die Hebelprodukte ab
    und zieht Zusatzreihen mit. Eingabe ist ein Datensatz mit historischen Renditen oder Kursen (Format siehe
    ``bootstrap_config()``); Ergebnis sind Pfadmatrizen im Speicher. Einen einzelnen Pfad macht
    ``bootstrap_data()`` zum DataFrame für ``simulation()``; ``withdrawal_paths()`` wandelt alle Pfade in
    Periodenrenditen für ``withdrawal_simulation()`` um. Für Strategievergleiche über viele Pfade ohne Speicherung
    der Pfade dient ``bootstrap_study()``.

    Args:
        data: DataFrame oder Matrix mit den in ``config`` genannten Spalten (Index-Spalten als Brutto-Renditen je
            Zeile oder, bei ``input = "prices"``, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile ist ein
            Simulationsschritt ("Tag"); eine Datumsspalte ``date`` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne ``dates``) und die Kalendertage je Zeile der Hebelprodukte (ohne ``days``); ``vol_unit = "days"`` setzt sie voraus.
            Seit 1.6.4 keine Faktorspalten (Kategorien).
            Seit 1.6.4 müssen die Spalten aus config Zahlen enthalten (Text, auch Zahlen als Text, ist ein Fehler).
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
            Seit 1.6.4 eine ganze Zahl ≥ 1.
            Seit 1.6.4 höchstens 10^8.
        params: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
            (Standard ``{}`` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:
            Seit 1.6.4 geprüft: n_regimes ganze Zahl ≥ 1, vol_window ganze Zahl ≥ 2, tail_prob > 0 und < 0.5, both_tails TRUE oder FALSE, MS-GARCH-Regime höchstens 64.
            Hinweis: Fenster und Blöcke zählen Zeilen der Basisrenditen auf dem Kalender der
            Simulation (mit ``vol_unit="days"`` Kalendertage).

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
            Seit 1.6.4 nur TRUE oder FALSE.
            Seit 1.6.4 braucht ess = True mit dem Standardgitter bei stationary, block und circular mindestens 4
            Renditen (sonst Fehler).
        ess_grid: Benannte Liste von Wertevektoren je Hyperparameter (z. B. ``{"L": [20, 50, 100]}``); ``None``
            (Standard) = Standardgitter des Verfahrens (z. B. ``L`` bzw. ``block_length`` 5, 10, 20, 30, 50, 75,
            100 Zeilen, begrenzt auf die halbe Historienlänge). Nur bei ``ess = True`` verwendet.
            Seit 1.6.4 eine benannte Liste nicht leerer Wertevektoren (kein Faktor).
            Seit 1.6.4 nur Zahlen (und Wahrheitswerte); Text wie ms_garch_model ist ein Fehler.
        path_length: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); ``None`` (Standard) =
            Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren
            Historie erzeugen. Jeder Pfad hat ``path_length + 1`` Zeilen (Startzeile plus Schritte).
            Seit 1.6.4 höchstens 36600 (100 Jahre in Tagen).
        max_tries: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
            endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig, eine nicht endliche
            Hebelrendite schon.
            Seit 1.6.4 eine ganze Zahl ≥ 1.
        seed: Ganzzahliger Startwert (|seed| < 2^53); ``None`` (Standard) = genau einmal aus dem Zufallszustand
            von SimLev gezogen (siehe ``simlev_seed()``; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter ``seed``
            gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte
            je Pfad), so dass Pfad i unabhängig von ``cores`` (und bei ``bootstrap_study()`` von ``chunk_size``)
            ist und ``bootstrap()`` und ``bootstrap_study()`` mit gleichem Seed (und gleichen Daten, Verfahren,
            ``params``, ``ess`` und ``path_length``) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der
            Zufallszustand von SimLev unverändert; mit ``seed = None`` liefern wiederholte Aufrufe, außer bei gleichem gezogenem Startwert k (einer von 2^31 Werten), verschiedene
            Pfade. ``numpy.random.seed()`` wirkt nicht.
        cores: Anzahl Prozesse:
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
            Das Ergebnis hängt nicht von cores
            ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
            Bei den MS-GARCH-Verfahren (``ms_garch``, ``ms_ar_garch_m``, ``tvtp_ms_garch``) rechnet der Fit
            seine Startpunkte zudem auf so vielen Threads (mit ``"auto"`` auf den Kern-Threads: Zahl der Prozessoren
            bzw. ``SIMLEV_THREADS``); das Ergebnis hängt davon nicht ab.
        progress: Logisch: Fortschritts- und Abschlussmeldung per ``message()`` ausgeben (Standard ``True``).
            Seit 1.6.4 nur TRUE oder FALSE.

    Returns:
        Objekt der Klasse ``bootstrap_result``, eine Liste mit

        - paths: Liste von Matrizen, eine je gültigem Pfad, mit ``path_length + 1`` Zeilen: Zeile 1 = Startwert
          100 für Indizes und Hebelprodukte, danach je Simulationsschritt. Spalten: Indizes, Hebelprodukte,
          Zusatzreihen in dieser Reihenfolge. Keine Datumsspalte. Zusatzreihen mit ``aux_type = "rate"`` (Prozent
          p. a.) und ohne Angabe in ``aux_type`` enthalten die Originalwerte der gezogenen Zeilen, solche mit
          ``"level"`` das kumulierte Niveau (Startwert = erste verwendete Historienzeile bzw. Startzeile der
          Kurse, danach die historischen Zeilenverhältnisse der gezogenen Zeilen kumuliert; keine Sprünge an
          Blockgrenzen). Bei Zusatzreihen trägt jede Matrix zusätzlich das Attribut ``aux_level``: diese
          Niveau-Variante für alle Zusatzreihen (für ``"level"``-Reihen identisch mit der Pfadspalte). Ihr
          Startwert (Zeile 1) ist die erste Historienzeile (bzw. Startzeile der Kurse) und damit für alle Pfade
          gleich; früher war es der Wert der Historienzeile vor dem ersten gezogenen Schritt (je Pfad
          verschieden). Die Zeilenverhältnisse sind unverändert die historischen Verhältnisse der gezogenen
          Zeilen, können aber durch die andere Startskalierung um 1 ulp von früheren Läufen abweichen
          (beabsichtigt; betrifft z. B. ``withdrawal_paths()`` mit ``inflation_type = "level"`` und ``keep_aux``).
          Es dient als Inflation für Reihen ohne Angabe in ``aux_type`` (``withdrawal_paths()`` mit
          ``inflation_type = "level"``, ``keep_aux`` in ``bootstrap_study()``); für Reihen mit ``aux_type =
          "rate"`` wird es dort nicht verwendet.
        - weights: Pfadgewichte (Mittel 1; ohne ESS alle 1).
        - method, config, seed: Verfahren, Konfiguration und verwendeter Seed.
        - params: Vollständige Parameterliste (bei ESS: der ersten Kombination).
        - ess, ess_design: Logisch, ob ESS verwendet wurde, und das ESS-Design (DataFrame je Kombination mit
          Parametern, ``ess_per_boot``, ``n_sims``, ``weight`` u. a.) bzw. ``None``.
        - param_values: Bei ESS: Parameterliste je Pfad, sonst ``None``.
        - knockout_rate: Anteil der ungültigen Versuche an allen Versuchen in Prozent (``100 *
          stats["knockout_rate"]``).
        - stats: Liste mit ``attempts`` (Versuche gesamt), ``success`` (gültige Pfade), ``null`` (Versuche ohne
          gültigen Pfad) und ``knockout_rate`` (``null / attempts``, als Anteil).

    Literatur:
        Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
        Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D.
        (1989), Econometrica 57(2) (Filter); Kim, C.-J. (1994), Dynamic Linear Models with Markov-Switching, Journal of Econometrics 60(1-2), 1-22 (Glättung: Start der Pfade und Regimemittel); Barone-Adesi, G., Giannopoulos, K. & Vosper, L. (1999), Journal of Futures Markets 19(5), 583-602 (gefilterte historische Simulation, Verfahren "garch" und "gjr_garch"); Bollerslev, T. (1986), Journal of Econometrics 31(3), 307-327 (GARCH(1,1)); Glosten, L. R., Jagannathan, R. & Runkle, D. E. (1993), Journal of Finance 48(5), 1779-1801 (GJR-GARCH).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(2)
        d = pd.DataFrame({"us": 1 + rng.normal(3e-4, 0.01, 1500)})
        d["eu"] = d["us"] * (1 + rng.normal(0, 0.004, 1500))
        d["rate"] = 2.0
        cfg = simlev.bootstrap_config({"us": "us", "eu": "eu"}, aux={"rate": "rate"},
                                      letfs=[{"base": "eu", "leverage": 2, "finance": "rate"}])
        b = simlev.bootstrap(d, cfg, method="stationary", n=5, params={"L": 50}, seed=1, progress=False)
        print(b["paths"][0].shape)
    """
    t0 = time.time()
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress,
                        "bootstrap")
    cores = setup["cores"]   # begrenzt
    _boot_mem_check(setup, config, "bootstrap")   # seit 1.6.5
    if seed is None:                    # None -> einmal k aus G
        seed = _sl_gzu.next_seed()
    else:
        _sl_gzu.check_seed(seed, "bootstrap")
    streams = _sl_gzu.streams(seed, setup["n_paths"])                                 # U_i = J^i(S_0)
    res = _par_lapply(
        range(1, setup["n_paths"] + 1),
        lambda i: _draw_path(setup, i, streams[i - 1], config, method, max_tries), cores)
    ok = np.array([r["path"] is not None for r in res], dtype=bool)
    tries = np.array([float(r["tries"]) for r in res])
    # seit 1.7.0 im Kern (boo_tries): Versuche, Erfolge, ungültige, Anteil ungültiger Versuche, Prozent
    ks = np.empty(5)
    x_tries = np.ascontiguousarray(np.concatenate([tries, ok.astype(np.float64)]), dtype=np.float64)
    _ext.boo_tries(x_tries, float(len(ok)), ks)
    st, nok = float(ks[0]), int(ks[1])
    if any(r.get("hoch") is True for r in res):
        _warn(chk_msg("b1.ms_pfad_hoch", "bootstrap"))
    if not ok.any():
        last = res[-1].get("err") if res else None
        _stop(chk_msg("m.bootstrap", int(st), last if last is not None else "unbekannt"))
    w = np.asarray(setup["weights"], dtype=np.float64)[ok]
    o_w = np.empty(int(len(w)))
    _ext.boo_weights(np.ascontiguousarray(np.asarray(w, dtype=np.float64).ravel()), o_w)   # Gewichte (boo_weights)
    w = o_w
    if progress:
        _message("Bootstrap '%s': %d Pfade x %d Tage in %.1f s (Knockout-Rate %.2f %%)."
                 % (method, nok, setup["n_out"], time.time() - t0, float(ks[4])))
    design = setup["design"]
    return BootstrapResult([
        ("paths", [r["path"] for r, o in zip(res, ok) if o]), ("weights", w), ("method", method),
        ("config", config), ("params", setup["base_p"][0]), ("ess", design is not None), ("ess_design", design),
        ("param_values", [setup["combos"][c - 1] for c, o in zip(setup["combo_of_path"], ok) if o]
         if design is not None else None),
        ("seed", seed), ("knockout_rate", float(ks[4])),
        ("stats", {"attempts": st, "success": nok, "null": float(ks[2]), "knockout_rate": float(ks[3])}),
        ("calendar", setup["cal"]),   # seit 1.7.0: Tage der Renditezeilen der Daten (Pfadtage ohne dates) oder None
    ])


def _is_boot_result(x) -> bool:
    return isinstance(x, BootstrapResult) or (isinstance(x, RList) and "bootstrap_result" in getattr(x, "r_class", ()))


@_quiet
def bootstrap_validate(result, *, min_rows=None, verbose=True):
    """Bootstrap-Ergebnis validieren und bereinigen.

    Entfernt leere, unvollständige (``NA``) oder nicht endliche Pfade sowie Pfade, deren Zeilenzahl von der
    häufigsten Zeilenzahl abweicht, und normiert die Gewichte neu auf Mittel 1 (wie im Original). Nützlich vor der
    Weiterverarbeitung von ``bootstrap()``-Ergebnissen, die z. B. von Hand verändert oder aus mehreren Läufen
    zusammengesetzt wurden. Die Funktion prüft nur Form und Gültigkeit der Pfade, nicht ihre Verteilung (Mittel, Schwankung, Wölbung)
    gegen die Daten; dafür ``dependence_validate()`` oder ein eigener Vergleich.

    Args:
        result: Objekt der Klasse ``bootstrap_result`` aus ``bootstrap()``.
        min_rows: Mindestzeilenzahl je Pfad; ``None`` (Standard) = keine Mindestlänge.
            Seit 1.6.4 eine ganze Zahl ≥ 0.
        verbose: Logisch: Anzahl entfernter und gültiger Pfade ausgeben (Standard ``True``).
            Seit 1.6.4 nur TRUE oder FALSE.

    Returns:
        Das bereinigte ``bootstrap_result`` (``paths``, ``weights`` und ``param_values`` gekürzt). Bleibt kein
        Pfad übrig, bricht die Funktion mit einem Fehler ab.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"r": 1 + rng.normal(3e-4, 0.01, 500)})
        b = simlev.bootstrap(d, simlev.bootstrap_config({"idx": "r"}), method="stationary", n=3, params={"L": 20},
                             seed=1, progress=False)
        b["paths"][1][9, 0] = np.nan       # einen Pfad beschädigen
        b = simlev.bootstrap_validate(b)
        print(len(b["paths"]))
    """
    if not _is_boot_result(result):
        chk_stop("klasse", "bootstrap_validate", "result", "bootstrap()")
    P = list(result.get("paths") or [])
    if not P:
        chk_stop("rs.keine_pfade", "bootstrap_validate")
    min_rows = chk_int1(min_rows, "bootstrap_validate", "min_rows", lo=0, null_ok=True)   # seit 1.6.4
    verbose = chk_bool1(verbose, "bootstrap_validate", "verbose")

    def valid(p):
        if p is None or not isinstance(p, (pd.DataFrame, np.ndarray)) or p.shape[0] == 0:
            return False
        # seit 1.6.5: nicht lesbare Werte (z. B. Textspalte) machen den Pfad ungültig wie in R und Julia
        # (bis 1.6.4 Rohfehler "could not convert string to float")
        try:
            a = p.to_numpy(dtype=np.float64) if isinstance(p, pd.DataFrame) else np.asarray(p, dtype=np.float64)
        except (TypeError, ValueError):
            return False
        return not np.isnan(a).any() and bool(np.isfinite(a).all())

    ok = np.array([valid(p) for p in P], dtype=bool)
    if ok.any():
        ln = [None if p is None else p.shape[0] for p in P]
        # seit 1.7.0 im Kern (boo_mode_len): häufigste Länge, bei Gleichstand die kleinste
        o_ml = np.empty(1)
        x_mode_len = np.ascontiguousarray(np.array([v for v, o in zip(ln, ok) if o], dtype=np.float64), dtype=np.float64)
        _ext.boo_mode_len(x_mode_len, o_ml)
        mode_len = float(o_ml[0])
        ok = ok & np.array([v == mode_len for v in ln])
        if min_rows is not None:
            ok = ok & np.array([v is not None and v >= min_rows for v in ln])
    if not ok.any():
        _stop(chk_msg("b1.m_bootstrap_validate"))
    if verbose and (~ok).any():
        sys.stdout.write("%d von %d Pfaden entfernt\n" % (int((~ok).sum()), len(ok)))
    out = BootstrapResult(result.items())
    out["paths"] = [p for p, o in zip(P, ok) if o]
    if result.get("weights") is not None:
        w = np.asarray(result["weights"], dtype=np.float64)[ok]
        o_w = np.empty(int(len(w)))
        x_weights = np.ascontiguousarray(np.asarray(w, dtype=np.float64).ravel())
        _ext.boo_weights(x_weights, o_w)   # seit 1.7.0 im Kern (boo_weights)
        out["weights"] = o_w
    if result.get("param_values") is not None:
        out["param_values"] = [p for p, o in zip(result["param_values"], ok) if o]
    if verbose:
        sys.stdout.write("%d valide Pfade, je %d Zeilen\n" % (len(out["paths"]), out["paths"][0].shape[0]))
    return out


@_quiet
def bootstrap_data(result, i=1, *, dates=None, start="2000-01-01"):
    """Bootstrap-Pfad als ``DataFrame`` für :func:`simlev.simulation`.

    Wandelt einen Pfad aus ``bootstrap()`` in einen DataFrame mit Datumsspalte um, der direkt an ``simulation()``
    übergeben werden kann. Die Spaltennamen sind die Pfadnamen aus ``bootstrap_config()`` (Indizes, Hebelprodukte,
    Zusatzreihen); die Strategie muss Assets mit diesen Namen verwenden.

    Args:
        result: ``bootstrap_result`` aus ``bootstrap()`` oder eine einzelne Pfadmatrix (z. B.
            ``result["paths"][[i]]``).
            Seit 1.6.4 auch wie beschrieben ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen heißen V1, V2, …)
            oder Tabelle aus Zahlenspalten.
        i: Pfadnummer (Standard 1); nur bei ``bootstrap_result`` verwendet.
            Seit 1.6.4 eine ganze Zahl von 1 bis zur Pfadzahl.
        dates: Datumsvektor mit genau so vielen Elementen wie der Pfad Zeilen hat (``path_length + 1``), z. B. ein
            Handelstagskalender; ``None`` (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag: ab ``start`` der erste
            Tag mit dem Wochentag des ersten Datentags, dann die Abstände der Tage in ``data$date`` von ``bootstrap()``
            der Reihe nach (bei längeren Pfaden wieder von vorn); ohne Datumsspalte Montag bis Freitag; mit Hinweis
            (bis 1.6.6 Kalendertage). Die Tabelle trägt das Attribut ``filled`` (jede Zeile ein Handelstag).
        start: Startdatum für ``dates = None`` (Zeichenkette oder Date, Standard "2000-01-01").
            Seit 1.6.4 ein einzelnes Datum (Date oder "JJJJ-MM-TT"), keine Zahl.

    Returns:
        DataFrame mit Spalte ``date`` (Klasse Date) und allen Pfadspalten (Kursniveaus mit Startwert 100;
        Zusatzreihen mit ``aux_type = "rate"`` (Prozent p. a.) und ohne Angabe als Originalwerte der gezogenen
        Zeilen, mit ``"level"`` als kumuliertes Niveau, z. B. ein durchgehender CPI ohne Sprünge an Blockgrenzen;
        siehe ``bootstrap_config()``). Bei einem ``bootstrap_result``, dessen Konfiguration Reihen ausdrücklich
        als ``aux_type = "rate"`` kennzeichnet, trägt der DataFrame das Attribut ``aux_type`` mit diesen Reihen
        (z. B. ``{"infl": "rate"}``); ``withdrawal_cohorts()`` behandelt sie als Inflationsrate in Prozent p. a.
        Ohne solche Angabe entfällt das Attribut (Ergebnis wie bisher). Umformungen wie ``transform()``,
        ``merge()``, ``cbind()`` oder CSV-Export entfernen das Attribut; dann in ``withdrawal_cohorts()``
        ``inflation_type = "rate_pa"`` angeben.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"r": 1 + rng.normal(3e-4, 0.01, 800)})
        cfg = simlev.bootstrap_config({"idx": "r"}, letfs=[{"base": "idx", "leverage": 2}])
        b = simlev.bootstrap(d, cfg, method="stationary", n=2, params={"L": 20}, path_length=400, seed=1, progress=False)
        x = simlev.bootstrap_data(b, i=2, start="2030-01-01")
        res = simlev.simulation(x, simlev.create_strategy(idx_l2=simlev.asset_config(asset_class="etf")))
        print(res["cagr"])
    """
    is_res = _is_boot_result(result)
    # seit 1.6.4: Pfadnummer als ganze Zahl von 1 bis zur Pfadzahl (vorher zählten 0 und -1 von hinten), start als
    # Datum
    if is_res:
        i = chk_int1(i, "bootstrap_data", "i", lo=1, hi=len(result["paths"]))
    elif isinstance(result, np.ndarray) and result.ndim == 2 and result.dtype.kind in "fiu" and result.shape[1] >= 1:
        # seit 1.6.4 wie dokumentiert auch ein einzelner Pfad: Zahlenmatrix (Spalten V1, V2, … wie
        # R as.data.frame) oder Tabelle aus Zahlenspalten (bis 1.6.3 Fehler wie R "$ operator is invalid")
        result = pd.DataFrame(np.asarray(result, dtype=np.float64), columns=["V%d" % (j + 1) for j in range(result.shape[1])])
    elif not (isinstance(result, pd.DataFrame) and result.shape[1] >= 1
              and all(result.iloc[:, j].dtype.kind in "fiu" for j in range(result.shape[1]))):
        chk_stop("pfad", "bootstrap_data")
    chk_date1(start, "bootstrap_data", "start")
    start = chk_scalar(start)
    P = result["paths"][int(i) - 1] if is_res else result
    # seit 1.6.5: eine Pfadspalte 'date' ist ein Fehler (bis 1.6.4 still mit den Pfadwerten überschrieben)
    if "date" in [str(c) for c in getattr(P, "columns", [])]:
        chk_stop("b1.pfad_date", "bootstrap_data")
    nr = P.shape[0]
    chk_nofactor(dates, "bootstrap_data", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.7.0 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    if dates is None:
        dates = _seq_dates(_to_date(start, "start"), nr, _res_get(result, "calendar") if is_res else None,
                           "bootstrap_data")
    if len(np.atleast_1d(dates)) != nr:
        chk_stop("rs.dates_pfad", "bootstrap_data", len(np.atleast_1d(dates)), int(nr))
    d = _to_date(dates, "dates")
    out = pd.DataFrame({"date": d})
    for c in P.columns:
        out[c] = P[c].to_numpy()
    out = _pfad_filled(out)
    if is_res:
        cfg = result["config"]
        sets = list(_get(cfg, "aux_type_set", []) or [])
        at = _get(cfg, "aux_type")
        keep = [s for s in sets if _aux_type_of(at, s) == "rate"]
        if keep:
            out.attrs["aux_type"] = _nvec(keep, ["rate"] * len(keep))
    return out


def _res_get(res, name, default=None):
    if isinstance(res, Mapping):
        v = res.get(name, default)
    else:
        try:
            v = res[name]
        except (KeyError, TypeError, AttributeError):
            v = getattr(res, name, default)
    return default if v is None else v


# ═══════════════════════════════════════════════════════════════════════════
# Gewichtete Quantile, Wahrscheinlichkeiten, Zusammenfassung
# ═══════════════════════════════════════════════════════════════════════════

_R_LAENGE = "longer object length is not a multiple of shorter object length"


def _eval_condition(cond, d, env):
    """Bedingung in ``d`` auswerten wie ``as.logical(eval(cond, d, env))``.

    Text in R-Syntax über :mod:`simlev._r.rexpr` (Spalten haben Vorrang vor
    ``env``; Ergebnis in R's Länge), Python-Funktionen ``DataFrame -> Vektor``
    (Skalar wird auf ``len(d)`` erweitert). Ergebnis: ``object``-Array mit
    ``True``/``False``/``None``.
    """
    if not callable(cond):
        from ._r import rexpr as _rexpr
        return _rexpr.as_logical(_rexpr.eval_r(str(cond), d, env=env))
    v = cond(d)
    # seit 1.6.5: Ergebnis wie Text über as.logical (R, Julia): Text "TRUE"/"FALSE" als Wahrheitswert,
    # anderer Text NA, pd.NA als NA, Matrix spaltenweise; bis 1.6.4 bool() je Element (jeder Text wahr, pd.NA Rohfehler)
    a = np.asarray(v.to_numpy(dtype=object) if hasattr(v, "to_numpy") else v, dtype=object)
    if a.ndim == 0:
        a = np.full(len(d), a.item(), dtype=object)
    elif a.ndim > 1:
        a = a.ravel(order="F")
    vals = []
    for z in a:
        if z is None or z is pd.NA:
            vals.append(None)
        elif isinstance(z, np.generic):
            vals.append(z.item())
        else:
            vals.append(z)
    from ._r import rexpr as _rexpr
    if not vals:
        return np.empty(0, dtype=object)
    return _rexpr.as_logical(vals)


@env_from_caller
def bootstrap_probability(study, *args, thresholds=None, env=None, **kwargs):
    """Wahrscheinlichkeiten aus einer Bootstrap-Studie.

    Wertet beliebige logische Bedingungen je Strategie über alle Pfade einer ``bootstrap_study()`` aus (mit den
    Pfadgewichten, also ESS-gewichtet), z. B. die gemeinsame Wahrscheinlichkeit, eine Mindestrendite zu erreichen
    und einen maximalen Drawdown nicht zu überschreiten (wie ``calc_metrics`` in '06 Bootstraps').

    Args:
        study: Objekt der Klasse ``SimLevBootstrapStudy`` aus ``bootstrap_study()``.
        *args: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. ``ttwror >= 0.13``, ``joint = ttwror
            >= 0.13 & max_drawdown <= 0.95``. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.
        thresholds: Optional (Standard ``None``) benannte Liste je Strategiename mit einer benannten Liste von
            Ausdrücken (``quote()``), z. B. ``{"sma": {"ziel": quote(cagr >= 0.08)}}``. Für eine hier genannte
            Strategie ersetzen diese Bedingungen die Bedingungen aus ``...`` (strategiespezifische Schwellen).
            Seit 1.6.4 geprüft: benannte Liste benannter Listen; ohne Bedingung (weder hier noch in ...) bricht die Funktion ab.
        env: Mapping für freie Variablen und Funktionen in Bedingungen.
        **kwargs: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. ``ttwror >= 0.13``, ``joint =
            ttwror >= 0.13 & max_drawdown <= 0.95``. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.

    Returns:
        DataFrame mit einer Zeile je Strategie und Bedingung: ``strategy``, ``condition`` (Name), ``probability``
        (gewichtete Wahrscheinlichkeit als Anteil), ``se`` (Monte-Carlo-Standardfehler √p(1-p)/n_eff mit
        effektiver Pfadzahl n_eff = (Σ w)^2 / Σ w^2) und ``n`` (Anzahl ausgewerteter Pfade), seit 1.7.0 dazu ``lower``
        und ``upper``: Wilson-Intervall 95 % (Wilson 1927) mit der effektiven Pfadzahl, (p + z^2/(2 n) -+ z sqrt(p (1
        - p)/n + z^2/(4 n^2))) / (1 + z^2/n) mit z = qnorm(0.975). Es bleibt auch bei p = 0 oder 1 sinnvoll (bei 1000
        Pfaden ohne Treffer obere Grenze 0,38 %), wo ``se`` 0 ist.

    Details:
        Die Bedingungen werden zeilenweise in ``study["results"]`` ausgewertet; verwendbar sind dort alle Spalten,
        also die Kennzahlen aus ``metrics`` (bei ``bootstrap_study_metrics()`` z. B. ``cagr``, ``ttwror``,
        ``max_drawdown`` als Anteil) sowie ``path``, ``weight``, ``combo`` und ``tries``. Zeilen mit
        ``NA``-Ergebnis zählen nicht. Freie Variablen in den Bedingungen (z. B. eine Schwelle ``thr``) werden in
        der Umgebung des Aufrufs gesucht (auch lokale Variablen einer aufrufenden Funktion), Spalten von
        ``study["results"]`` haben Vorrang.

    Hinweise (Python):
        Bedingungen als Zeichenketten in R-Syntax (Spaltennamen von
        ``study.results`` als Variablen, z. B. ``"cagr > 0 & max_drawdown <= 0.5"``;
        Vorrang, NA-Logik und Funktionen wie in R, siehe :mod:`simlev._r.rexpr`)
        oder Funktionen ``DataFrame -> bool-Array``. Unbenannte Bedingungen
        (``*args``) werden nach ihrem Text benannt, benannte über Schlüsselwörter
        (``joint="cagr > 0 & max_drawdown <= 0.5"``). Freie Variablen werden in
        ``env`` gesucht (Voreinstellung: Namensraum des Aufrufers).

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
        print(simlev.bootstrap_probability(st, "cagr > 0", joint="cagr > 0.05 & max_drawdown <= 0.3"))
    """
    if not _is_study(study):
        chk_stop("klasse", "bootstrap_probability", "study", "bootstrap_study()")
    # seit 1.6.4: thresholds als benannte Liste (je Strategie eine benannte Liste von Bedingungen)
    if thresholds is not None and not (
            isinstance(thresholds, Mapping) and len(thresholds) > 0 and
            all(isinstance(k, str) and k != "" for k in thresholds.keys()) and
            all(isinstance(t, Mapping) and len(t) > 0 and all(isinstance(k, str) and k != "" for k in t.keys())
                for t in thresholds.values())):
        chk_stop("e2.benannt", "bootstrap_probability", "thresholds")
    with np.errstate(all="ignore"):
        return _bootstrap_probability(study, args, kwargs, thresholds, env)


def _bootstrap_probability(study, args, kwargs, thresholds, env):
    conds = []
    for c in args:
        conds.append((c if isinstance(c, str) else getattr(c, "__name__", str(c)), c))
    for k, c in kwargs.items():
        conds.append((k, c))
    if not conds and thresholds is None:   # seit 1.6.4 (vorher leere Tabelle; R NULL)
        chk_stop("e2.bedingung", "bootstrap_probability")
    tab = study["results"]
    out = []
    for s in _uniq(list(tab["strategy"])):
        d = tab[tab["strategy"] == s].reset_index(drop=True)
        th = None if thresholds is None else thresholds.get(s)
        cl = list(th.items()) if th is not None else conds
        for cn, ce in cl:
            v = _eval_condition(ce, d, env)
            w = d["weight"].to_numpy(dtype=np.float64)
            # seit 1.7.0 im Kern (boo_wprob, boo_wprob_paired): R's Index- und Recycling-Regeln von w[ok] * v[ok]
            vd = np.array([math.nan if z is None else (1.0 if z else 0.0) for z in v], dtype=np.float64)
            # seit 1.7.0 mit Wilson-Intervall 95 % (intervall 1): lower, upper
            r = np.empty(8)
            x_wprob = np.ascontiguousarray(np.asarray(np.concatenate([vd, w]), dtype=np.float64).ravel())
            _ext.boo_wprob(x_wprob, float(vd.size), float(w.size), 0.0, 1.0, r)
            if r[5] != 0:
                _warn(_R_LAENGE)
            if r[4] != 0:
                _warn("NaNs produced")
            out.append({"strategy": s, "condition": cn, "probability": float(r[0]), "se": float(r[2]),
                        "n": int(r[3]), "lower": float(r[6]), "upper": float(r[7])})
    return pd.DataFrame(out, columns=["strategy", "condition", "probability", "se", "n", "lower", "upper"])


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), [
    "bootstrap_config", "BootstrapConfig", "bootstrap_block_length", "bootstrap", "BootstrapResult",
    "bootstrap_validate", "bootstrap_data", "bootstrap_probability", "_calculate_ess", "_ess_design", "_fit_garch11",
    "_get_base_params", "_get_ess_grid", "_prepare_regime_info"
])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ent_bootstrap import _sp, _num_vec, _num1, _r_round0, _strip1, _is_study  # noqa: E402
from ._gnu_bootstrap import (  # noqa: E402
    _names, _values, _stop, _get, _warn, _seq_dates, _data_cols, _boot_data_check, _ret_paar, _extract_returns,
    _R_NA_BED, _boot_numcols, _colnames
)
