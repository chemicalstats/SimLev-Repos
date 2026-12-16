"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/por_data_prep.R``).

Diese Datei enthält:
  _PORTFOLIO_TEMPLATES
  portfolio_template()  Portfolio-Vorlagen.
  _template_list()
"""
from __future__ import annotations

from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._ipr_pruefen import quiet_fp

__all__ = ["portfolio_template"]


_PORTFOLIO_TEMPLATES = {
    "60_40": {"stocks": 0.60, "bonds": 0.40},
    "permanent": {"stocks": 0.25, "long_bonds": 0.25, "cash": 0.25, "gold": 0.25},
    "all_weather": {"stocks": 0.30, "long_bonds": 0.40, "inter_bonds": 0.15, "gold": 0.075, "commodities": 0.075},
    "golden_butterfly": {"stocks": 0.20, "small_value": 0.20, "long_bonds": 0.20, "short_bonds": 0.20, "gold": 0.20},
    "three_fund": {"stocks": 0.48, "intl_stocks": 0.32, "bonds": 0.20},
    "hfea": {"stocks_3x": 0.55, "long_bonds_3x": 0.45},
    "stocks_gold": {"stocks": 0.80, "gold": 0.20},
}


def portfolio_template(name=None, *, map=None, **kwargs):  # noqa: A002 - R-Argumentname
    """Portfolio-Vorlagen.

    Bekannte statische Allokationen mit Rollen-Namen (z. B. ``stocks``, ``long_bonds``, ``gold``). Über ``map``
    werden die Rollen den Spalten des Datensatzes zugeordnet. Die Vorlagen sind Ausgangspunkte zum Vergleich,
    keine Empfehlungen.

    Args:
        name: Name der Vorlage als Zeichenkette (siehe Tabelle). Ohne ``name`` (Standard ``None``) liefert
            ``portfolio_template()`` die Liste aller Vorlagen; ``map`` und ``...`` sind dann nicht erlaubt.
        map: Benannter Zeichenvektor Rolle -> Spaltenname im Datensatz, z. B. ``{"stocks": "msci_world"}``.
            Standard ``None``; Rollen ohne Eintrag behalten ihren Namen und müssen dann als Spalte vorliegen.
            Unbekannte Rollen und mehrere Rollen auf derselben Spalte sind ein Fehler.
        **kwargs: Weitere Argumente für ``strategy_from_weights()`` bzw. ``asset_config()`` (z. B. ``spread``,
            ``partial_exemption``, ``wrapper``). Benannte Werte je Asset, auch die Namen einer ``wrapper``-Liste,
            beziehen sich auf die Namen nach ``map`` (Spaltennamen); Rollen ohne ``map``-Eintrag behalten ihren
            Namen.

    Returns:
        Mit ``name``: Objekt der Klasse ``strategy`` für ``simulation()``; ohne ``name``: DataFrame aller Vorlagen
        mit ``template``, ``role`` und ``weight`` (Anteil, 0.6 = 60 %).

    Details:
        - ``60_40`` | Aktien 60, Anleihen 40
        - ``permanent`` | Permanent Portfolio (H. Browne): je 25 Aktien, lange Anleihen, Geldmarkt, Gold
        - ``all_weather`` | vereinfachtes All Weather: 30/40/15/7.5/7.5
        - ``golden_butterfly`` | je 20 Aktien, Small Value, lange und kurze Anleihen, Gold
        - ``three_fund`` | Aktien Heimat 48, international 32, Anleihen 20
        - ``hfea`` | 55 3x-Aktien, 45 3x-lange Anleihen
        - ``stocks_gold`` | Aktien 80, Gold 20

        Gewichte in der Tabelle in Prozent; in der Strategie als Anteile.

    Beispiel::

        import simlev
        st = simlev.portfolio_template(name="permanent", map={"stocks": "msci_world", "long_bonds": "bund_10y",
                                                             "cash": "geldmarkt", "gold": "gold_eur"})
        print(st)
    """
    if name is None:
        if map is not None or kwargs:
            _chk().chk_stop("a.m_portfolio_template")
        return _template_list()
    name = _chk().chk_name1(name, "portfolio_template", "name")   # seit 1.6.4
    w = _PORTFOLIO_TEMPLATES.get(name)
    if w is None:
        _chk().chk_stop("a.m_portfolio_template_2", name, ", ".join(_PORTFOLIO_TEMPLATES))
    roles = list(w.keys())
    vals = list(w.values())
    if map is not None:
        mn, mv = _named(map)
        mvals = list(map.values()) if isinstance(map, Mapping) else list(np.asarray(map, dtype=object).ravel())
        if mn is None or any(k is None or k == "" for k in mn) or \
                not all(isinstance(v, str) and v != "" for v in mvals):
            _chk().chk_stop("a.m_portfolio_template_3")
        unk = []
        for k in mn:
            if k not in roles and k not in unk:
                unk.append(k)
        if unk:
            _chk().chk_stop("a.m_portfolio_template_4", ", ".join("'%s'" % k for k in unk), name, ", ".join(roles))
        lookup = {}
        for k, v in zip(mn, mv):
            lookup.setdefault(k, v)
        roles = [str(lookup[r]) if r in lookup else r for r in roles]
        u = _dup_names(roles)
        if u:
            raise ValueError(_chk().chk_msg("a.m_portfolio_template_5", ", ".join("'%s'" % k for k in u)))
    return strategy_from_weights(pd.Series(vals, index=roles, dtype=np.float64), **kwargs)


def _template_list():
    """Alle Portfolio-Vorlagen als ``DataFrame`` mit ``template``, ``role`` und ``weight``."""
    t, r, w = [], [], []
    for n, d in _PORTFOLIO_TEMPLATES.items():
        for k, v in d.items():
            t.append(n)
            r.append(k)
            w.append(v)
    return pd.DataFrame({"template": np.array(t, dtype=object), "role": np.array(r, dtype=object),
                         "weight": np.array(w, dtype=np.float64)})


quiet_fp(globals(), ["portfolio_template"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_data_prep import _chk  # noqa: E402
from ._sim_data_prep import _dup_names, _named, strategy_from_weights  # noqa: E402
