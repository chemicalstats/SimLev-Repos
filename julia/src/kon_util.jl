# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""Element `k` (Text) eines Dict, NamedTuple oder Objekts (Ergebnis einer Hülle). Seit 1.6.4 eine Fassung für Backcast
und Optimize (bis 1.6.3 `_getel` bzw. `_getf`)."""
_getel(r, k) = r isa AbstractDict ? r[k] : r isa NamedTuple ? getfield(r, Symbol(k)) : getproperty(r, Symbol(k))
