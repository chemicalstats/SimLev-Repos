"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  _with_state()
"""
from __future__ import annotations


def _with_state(stream, fn, *args):
    from . import _gzu_lib  # _lib lädt Module mit diesen Hüllen (Zirkelimport), daher im Aufruf
    _gzu_lib._with_state(stream, fn, *args)
