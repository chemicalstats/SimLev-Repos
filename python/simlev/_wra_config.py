"""Asset-Konfiguration und Strategie-Objekte, Teilmodul.

Diese Datei enthält:
  _wrapper_assets_text()  ``.wrapper_assets_text``: ``"A 60 %, B 40 %"``.
"""
from __future__ import annotations

from typing import Any, Mapping


def _wrapper_assets_text(strategy: Mapping[str, Any]) -> str:
    """``.wrapper_assets_text``: ``"A 60 %, B 40 %"``."""
    return ", ".join("%s %s %%" % (nm, _fmt15(100 * a["share"])) for nm, a in strategy.items())


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sim_config import _fmt15  # noqa: E402
