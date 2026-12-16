"""Parametersuche über Strategie- und Simulationsräume.

Diese Datei enthält:
  _seq_by()
"""
from __future__ import annotations


def _seq_by(frm, to, by):
    """``seq(from, to, by = by)`` für Doubles (seq.default; seit 1.7.0 C-Kern ``sl_r_seq_by`` über ``stats.seq_by``)."""
    from ._r.stats import seq_by
    return seq_by(frm, to, by)
