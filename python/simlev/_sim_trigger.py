"""Vorberechnung der Event-Trigger-Spalte (Gegenstück zu ``sim_compute_rebal_trigger.R``)."""
from __future__ import annotations

from typing import Any, Mapping, Sequence

import numpy as np

from . import _ext
from ._ipr_pruefen import chk_choice, chk_df, chk_msg, chk_name1, chk_num1, chk_stop

__all__ = ["rebalance_trigger"]


def _col(df: Any, name: str):
    """Spalte ``name`` von ``df`` oder ``None``."""
    return df[name] if name in df.columns else None


_FN = "rebalance_trigger"
_TYPES = ("abs_leverage", "rel_leverage", "vol_band", "combined")
_SUB_FIELDS = ("type", "threshold", "lev_col", "vol_col", "triggers", "df", "combine")


def _trig_series(df, name, arg):
    """Spalte als float64-Feld (numerisch, ohne ±Inf; eine Spalte nur aus NA zählt als Zahlenspalte)."""
    from ._kon_sim_base import _column
    col = _col(df, name)
    if col is None:   # mit Funktions- und Argumentnamen (bis dahin "Spalte '<name>' fehlt.")
        chk_stop("e2.spalte_von", _FN, arg, "df")
    kind, arr = _column(col)
    if kind == "logical" and all(v is None for v in arr):
        arr, kind = np.full(len(arr), np.nan), "numeric"
    if kind == "factor":
        chk_stop("spalte_faktor", _FN, name)
    if kind != "numeric":
        chk_stop("spalte_typ", _FN, name, chk_msg("typ.numerisch"))
    v = np.asarray(arr, dtype=np.float64)
    if np.isinf(v).any():
        chk_stop("e1.spalte_endlich", _FN, name)
    return v


def rebalance_trigger(
    df: Any,
    type: str,
    *,
    threshold: float = 10,
    lev_col: str = "target_leverage",
    vol_col: str = "sigma_ewma",
    triggers: Sequence[Mapping[str, Any]] | None = None,
    out_col: str = "rebal_trigger",
    combine: str = "or",
):
    """Logische Trigger-Spalte für ``simulation(..., rebalance=rebalance_plan(event_col=...))`` vorberechnen.

    Berechnet eine binäre Trigger-Spalte, die ``simulation`` über ``event_col`` konsumiert. Die gesamte
    Schwellenwert-/Bandlogik liegt hier, außerhalb der Engine — der Nutzer kann sie nach Bedarf anpassen oder
    ersetzen.

    Zeitpunkt: Ein Auslöser am Tag t entsteht aus den Werten desselben Tages, und ``simulation`` schichtet am Tag t
    zum Kurs dieses Tages um (ebenso wirken Gewichte aus ``event_weight`` am Tag t zum Kurs von t). Spalten, die den
    Schlusskurs von t enthalten (z. B. ein aus Kursen berechneter Hebel oder eine Schwankung), vorher um einen Tag
    verschieben, sonst handelt die Simulation mit Wissen vom Tagesende.

    Vier Trigger-Typen sind implementiert:

    - ``"abs_leverage"``: Trigger, wenn die absolute Abweichung des Ziel-Hebels vom zuletzt gehaltenen Hebel
      größer als ``threshold`` ist.
    - ``"rel_leverage"``: Trigger, wenn die relative Abweichung des Ziel-Hebels vom zuletzt gehaltenen Hebel
      größer als ``threshold`` ist.
    - ``"vol_band"``: Trigger, wenn die Volatilität relativ zum letzten Rebalancing-Referenzwert um mehr als
      ``threshold`` abweicht.
    - ``"combined"``: OR-Verknüpfung mehrerer Sub-Trigger-Specs aus ``triggers`` (seit 1.6.5 mit
      ``combine = "and"`` UND-Verknüpfung).

    Der Referenzwert (gehaltener Hebel bzw. Volatilität) ist der erste nicht fehlende Wert (in der Regel der erste
    Tag; bei führenden ``NA``, etwa in der Anlaufphase einer EWMA-Volatilität, der erste Tag mit Wert; bis dahin
    wird nicht ausgelöst) und wird nur an Tagen fortgeschrieben, an denen dieser Trigger auslöst (nicht an
    kalendarischen Rebalancing-Tagen in ``simulation``). Ausgelöst wird bei einer Abweichung *größer* als die
    Schwelle; ``NA``-Werte lösen nicht aus. Seit 1.6.5 mit einer kleinen Toleranz, damit eine Abweichung genau auf
    der Schwelle nicht je nach Rundung auslöst (absolut: Abweichung größer als ``threshold + 1e-12 * max(1,
    |Referenz|)``, relativ: größer als ``threshold + 1e-12``). Bei ``"rel_leverage"`` und ``"vol_band"`` löst seit
    1.7.0 nach einem Referenzwert 0 (etwa nach einem Ausstieg auf Hebel 0 oder bei einer Reihe, die mit 0 beginnt)
    der erste Wert ungleich 0 aus und wird neue Referenz: der Wiedereinstieg löst aus wie der Ausstieg (bis 1.6.6
    ersetzte er seit 1.6.5 die Referenz, ohne auszulösen; bis 1.6.4 wurde dann nie mehr ausgelöst). Beispiel: Hebel
    1, 1, 0, 0, 0, 1,5 mit ``threshold = 10`` löst an Tag 3 und Tag 6 aus.

    Args:
        df: ``data.frame`` mit täglichen Feldern (mindestens eine Zeile). Muss die relevanten numerischen Spalten
            (``lev_col`` bzw. ``vol_col``) enthalten, sonst Fehler.
        type: Character. Trigger-Typ: ``"abs_leverage"``, ``"rel_leverage"``, ``"vol_band"`` oder ``"combined"``.
            Kein Standardwert; andere Werte führen zu einem Fehler.
        threshold: Numerisch. Auslöseschwelle **in Prozent** (Paket-Konvention). Bedeutung je Typ:
            ``"abs_leverage"`` in Prozentpunkten des Hebels (``10`` = 0,10 Hebelabweichung);
            ``"rel_leverage"``/``"vol_band"`` relative Abweichung (``10`` = 10 %). Bei ``type = "combined"``
            ignoriert (Schwellen je Sub-Trigger). Standard: ``10``.
        lev_col: Character. Name der Ziel-Hebel-Spalte in ``df``. Wird von ``"abs_leverage"`` und
            ``"rel_leverage"`` verwendet. Standard: ``"target_leverage"``.
        vol_col: Character. Name der Volatilitätsspalte in ``df``. Wird von ``"vol_band"`` verwendet. Standard:
            ``"sigma_ewma"``.
        triggers: Liste von Sub-Trigger-Specs (nur bei ``type = "combined"``). Jeder Eintrag ist eine Liste mit
            ``type`` und ggf. ``threshold`` (in Prozent, fehlt er: ``10``), ``lev_col``, ``vol_col``. Die
            Ergebnisse werden OR-verknüpft (zu ``combine = "and"`` siehe dort); seit 1.7.0 schreiben nach jedem
            Auslöser alle Sub-Trigger ihren Referenzwert fort (der gemeinsam gehaltene Stand; bis 1.6.6 führte jeder
            Sub-Trigger seinen eigenen und löste nach einer Umschichtung zu oft aus). Ohne eigenes ``lev_col`` bzw.
            ``vol_col`` gelten seit 1.7.0 die Angaben des äußeren Aufrufs (bis 1.6.6 der Standard). ``combine`` ist
            seit 1.6.5 als Feld erlaubt. Standard: ``None``.
        out_col: Character. Name der zu erzeugenden logischen Spalte in ``df``. Standard: ``"rebal_trigger"``.
            Seit 1.6.4 darf die Spalte in ``df`` noch nicht vorhanden sein (vorher still überschrieben).
        combine: Character, nur bei ``type = "combined"`` (seit 1.6.5). ``"or"`` (Standard): ausgelöst, wenn ein
            Sub-Trigger auslöst; seit 1.7.0 mit gemeinsamen Referenzwerten, die an jedem Auslösetag für alle
            Sub-Trigger fortgeschrieben werden (bis 1.6.6 führte jeder seinen eigenen). ``"and"``: ausgelöst, wenn alle
            Sub-Trigger am selben Tag ihre Schwelle überschreiten, gemessen gegen gemeinsame Referenzwerte, die an
            jedem Auslösetag für alle Sub-Trigger fortgeschrieben werden; ein ``NA`` in einem Sub-Trigger verhindert
            die Auslösung. Mit ``"and"`` sind nur die Typen ``"abs_leverage"``, ``"rel_leverage"`` und
            ``"vol_band"`` als Sub-Trigger erlaubt (kein verschachteltes ``"combined"``).

    Seit 1.6.4 geprüft: ``df`` nur als ``pandas.DataFrame``; ``threshold`` eine einzelne endliche Zahl ``>= 0``;
    Spaltennamen einzeln und nicht leer; die genutzte Spalte nur Zahlen oder NA (kein ``inf``, keine Kategorie);
    Teil-Trigger nur mit den Feldern ``type``, ``threshold``, ``lev_col``, ``vol_col``, ``triggers`` und ``df`` (gleiche
    Zeilenzahl).

    Returns:
        ``df`` mit einer zusätzlichen logischen Spalte ``out_col``. ``True`` bedeutet: an diesem Tag wird
        Rebalancing ausgelöst. Tag 1 ist immer ``False`` (kein Rebalancing am Einstiegstag).

    Hinweise (Python):
        ``threshold`` **in Prozent** (intern /100): bei ``"abs_leverage"`` Prozentpunkte des Hebels,
        bei ``"rel_leverage"``/``"vol_band"`` relative Abweichung. Die Referenz ist der erste nicht
        fehlende Wert und springt nur an Trigger-Tagen; NA löst nicht aus. ``"combined"`` verknüpft
        die Sub-Trigger aus ``triggers`` per ODER. Gibt eine Kopie von ``df`` (``pandas.DataFrame``)
        mit der Spalte ``out_col`` zurück; Tag 1 ist immer ``False``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 500
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["ETF"] = 100 * np.cumprod(1 + rng.normal(4e-4, 0.012, n))
        d["target_leverage"] = 2 + 0.5 * np.sin(np.linspace(0, 4 * np.pi, n))
        d["sigma_ewma"] = 0.01 + 0.005 * np.abs(rng.normal(size=n))
        d = simlev.rebalance_trigger(d, "abs_leverage", threshold=10)
        print(d["rebal_trigger"].sum())     # Anzahl der Rebalancing-Tage
    """
    # seit 1.7.0: Prüfen und Zerlegen in _trig_spec, die Rechnung im gemeinsamen Kern (core/slc_sim_chk.cpp, sl_trig_run;
    # bis 1.6.6 je Sprache eine Schleife)
    sp = _trig_spec(df, type, threshold=threshold, lev_col=lev_col, vol_col=vol_col, triggers=triggers,
                    out_col=out_col, combine=combine)
    n = sp["n"]
    V = np.ascontiguousarray(np.concatenate(sp["v"]) if sp["v"] else np.zeros(0), dtype=np.float64)
    trig = np.zeros(n, dtype=np.uint8)
    _ext.slc_trig_run(V, np.asarray(sp["abs"], dtype=np.uint8), np.asarray(sp["thr"], dtype=np.float64),
                      np.asarray(sp["grp"], dtype=np.int32), 0, 1, None, trig)   # seit 1.7.0 Regel 1
    out = df.copy()
    out[out_col] = trig.astype(bool)
    return out


def _trig_spec(df, type, *, threshold=10, lev_col="target_leverage", vol_col="sigma_ewma", triggers=None,
               out_col="rebal_trigger", combine="or"):
    """Prüfungen von ``rebalance_trigger`` in der bisherigen Reihenfolge (auch für die Teil-Trigger von "combined", die
    hierüber statt über den öffentlichen Aufruf gehen) und Zerlegung in Teile: v (Werte je Teil), abs, thr (Prozent),
    grp (0 = eigener Auslöser, g >= 1 = UND-Gruppe). Ein verschachteltes "or" wird eingeebnet, ein "and" bleibt eine
    Gruppe."""
    # seit 1.6.4 Eingabeprüfung vor der Rechnung: df nur als pandas.DataFrame, type
    # aus der Liste, threshold eine einzelne endliche Zahl >= 0, Spaltennamen einzeln und nicht leer, die genutzte
    # Spalte numerisch und ohne ±Inf, Teil-Trigger von "combined" mit den Feldern type, threshold, lev_col, vol_col,
    # triggers und df (eigenes df mit gleicher Zeilenzahl; out_col dort nicht; bis 1.6.3 verwarf Python einen Teil-Trigger
    # mit eigenem out_col still)
    chk_df(df, _FN, "df")
    n = len(df)
    if n < 1:
        chk_stop("zeilen_keine", _FN, "df")   # aus der Tabelle
    type = chk_choice(type, _FN, "type", _TYPES)
    threshold = chk_num1(threshold, _FN, "threshold", lo=0)
    lev_col = chk_name1(lev_col, _FN, "lev_col")
    vol_col = chk_name1(vol_col, _FN, "vol_col")
    out_col = chk_name1(out_col, _FN, "out_col")
    combine = chk_choice(combine, _FN, "combine", ("or", "and"))   # seit 1.6.5
    if out_col in df.columns:   # seit 1.6.4: vorhandene Spalte nicht still überschreiben
        chk_stop("spalte_vorhanden", _FN, out_col, "df", "out_col")
    # Referenz = erster nicht fehlender Wert, NA löst nicht aus; seit 1.6.5 Vergleich mit kleiner Toleranz und Ersatz
    # einer Referenz 0 bei rel_leverage/vol_band durch den ersten Wert != 0 – im Kern
    if type != "combined":
        v = (_trig_series(df, vol_col, "vol_col") if type == "vol_band" else _trig_series(df, lev_col, "lev_col"))
        return {"n": n, "v": [v], "abs": [type == "abs_leverage"], "thr": [float(threshold)], "grp": [0]}
    # aus der Tabelle (bis dahin "type='combined' benötigt eine nicht-leere Liste 'triggers'.")
    if triggers is None:
        chk_stop("fehlt", _FN, "triggers")
    if isinstance(triggers, (list, tuple, Mapping, np.ndarray)) and len(triggers) == 0:
        chk_stop("ut1.liste_leer", _FN, "triggers")
    if isinstance(triggers, (str, Mapping)) or not isinstance(triggers, (list, tuple)):
        chk_stop("liste", _FN, "triggers")
    subs = []
    for i, sub in enumerate(triggers, start=1):
        if not isinstance(sub, Mapping):
            chk_stop("liste", _FN, "triggers[[%d]]" % i)
        bad = [str(k) for k in sub.keys() if k not in _SUB_FIELDS]
        if bad:
            chk_stop("e1.trigger_feld", _FN, bad[0], i)
        if sub.get("type") is None:
            chk_stop("fehlt", _FN, "triggers[[%d]]$type" % i)
        subs.append({k: v for k, v in sub.items() if v is not None})   # R modifyList: NULL entfernt das Feld
    out = {"n": n, "v": [], "abs": [], "thr": [], "grp": []}
    g = 0
    for i, sub in enumerate(subs, start=1):
        # seit 1.7.0: lev_col und vol_col des äußeren Aufrufs gelten für Teil-Trigger ohne eigene Angabe
        args = {"df": df, "out_col": "..__sub__..", "lev_col": lev_col, "vol_col": vol_col}
        args.update(sub)
        s = _trig_spec(**args)
        if s["n"] != n:   # eigenes df eines Teil-Triggers: gleiche Zeilenzahl
            chk_stop("e1.trigger_df", _FN, n)
        # "and" (seit 1.6.5): nur einfache Teil-Trigger; Spalte und Schwelle im Teilaufruf geprüft
        if combine == "and" and args["type"] == "combined":
            chk_stop("a.trigger_und", _FN, i)
        gs = [1] * len(s["grp"]) if combine == "and" else [x + g if x > 0 else 0 for x in s["grp"]]
        out["v"] += s["v"]; out["abs"] += s["abs"]; out["thr"] += s["thr"]; out["grp"] += gs
        if combine == "or" and gs:
            g = max(g, max(gs))
    return out
