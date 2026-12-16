# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"`unique` mit erster Reihenfolge (Vergleich mit `in`)."
_unique(v) = (out = similar(v, 0); for s in v; s in out || push!(out, s); end; out)
