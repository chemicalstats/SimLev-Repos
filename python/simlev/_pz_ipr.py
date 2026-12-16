"""Prüfzugang IPR: Funktionen, die nur die Tests rufen (aus _ipr_pruefen)."""

from ._ipr_pruefen import _EXPERIMENTELL

__all__ = ["_experimentell_neu"]


def _experimentell_neu() -> None:
    """Hinweise "experimentell" wieder zeigen wie in einer neuen Sitzung (Prüffälle: jeder Fall zeigt den Hinweis)."""
    _EXPERIMENTELL.clear()
