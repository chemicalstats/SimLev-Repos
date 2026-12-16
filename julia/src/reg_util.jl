# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""R's `which.max`: erster Index des größten Werts, NaN (und NA) übergangen; `nothing`, wenn es keinen gibt (R: `integer(0)`).
Seit 1.7.0 im Kern (op 59 Art 8)."""
function _which_max(v)
    k = Int(_da_rv(8, Float64[Float64(v[i]) for i in eachindex(v)], [1], 1)[1])
    k == 0 ? nothing : k
end
