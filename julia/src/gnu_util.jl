# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""
    _regel_fang(f, fn, txt, i = nothing)

`f()`; ein Fehler beim Zerlegen oder Auswerten eines Ausdrucks als Text wird zur Paketmeldung mit Funktion,
Regelnummer (`regel_text`) bzw. ohne (`ausdruck_text`), dem Ausdruck und der Ursache (seit 1.7.0; R `.regel_fang`).
"""
function _regel_fang(f, fn, txt, i = nothing)
    try
        return f()
    catch e
        e isa InterruptException && rethrow()
        u = e isa ErrorException ? e.msg : sprint(showerror, e)
        i === nothing ? chk_stop("ausdruck_text", fn, txt, u) : chk_stop("regel_text", fn, Int(i), txt, u)
    end
end
