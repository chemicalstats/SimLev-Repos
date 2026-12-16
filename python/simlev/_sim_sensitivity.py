"""Parameterstudien um ``simulation()``.

Diese Datei enthält:
  _simulation()
"""
from __future__ import annotations


def _simulation():
    """``simulation(data, strategy, **args)`` mit aufgelösten sim_args (R: ``.sim_call``; seit 1.6.5 über den
    Studienkern ``_sim_prepared.py``)."""
    from ._sim_blocks import _sim_call
    return lambda data, strategy, **args: _sim_call(data, strategy, args)
