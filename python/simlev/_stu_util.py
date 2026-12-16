"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _cond_msg()
  _lauf_sammeln()
  _laeufe_ausgeben()
  _hinweise_ausgeben()
"""
from __future__ import annotations


def _cond_msg(e: BaseException) -> str:
    """``conditionMessage(e)`` (seit 1.6.4 eine Fassung für die damaligen Dateien wrapper, param_search und sensitivity)."""
    if isinstance(e, KeyError) and e.args:
        return str(e.args[0])
    return str(e)


def _lauf_sammeln(fn, *args):
    """Einheit einer Studie über ``simulation()`` mit gesammelten Hinweisen und Warnungen (seit 1.7.0; R
    ``.lauf_sammeln``): ``{"v": fn(*args), "hinweise": [...], "warnungen": [...]}``."""
    return _hinweise_sammeln(lambda: {"v": fn(*args)}, warnungen=True)


def _laeufe_ausgeben(out):
    """Hinweise und Warnungen der Einheiten nach der Studie ausgeben (R ``.laeufe_ausgeben``); Ergebnis die Tabelle für
    das Attribut ``warnings`` (Spalten ``warning``, ``count``) oder ``None``."""
    _hinweise_ausgeben([o.get("hinweise") for o in out])
    return _warnungen_ausgeben([o.get("warnungen") for o in out])


def _hinweise_ausgeben(hs) -> None:
    """Gesammelte Hinweise der Einheiten ausgeben (R ``.hinweise_ausgeben``): jeder Text einmal in der Reihenfolge des
    ersten Auftretens, bei mehr als einem Auftreten mit der Anzahl."""
    from ._ipr_pruefen import chk_msg
    zahl = {}
    for h in hs:
        for t in h or ():
            zahl[t] = zahl.get(t, 0) + 1
    for t, k in zahl.items():
        _message(chk_msg("bs.mehrfach", t, k) if k > 1 else t)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import _message, _hinweise_sammeln  # noqa: E402
from ._ueb_util import _warnungen_ausgeben  # noqa: E402
