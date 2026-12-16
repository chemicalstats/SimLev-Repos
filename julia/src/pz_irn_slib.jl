# julia/src/pz_irn_slib.jl – Prüfzugang IRN im Modul SLib: Einheiten, die nur die Tests erreichen (aus irn_slib_prep.jl).

# Brent fmin als Frage/Antwort (Arbeitsfeld mit SL_FMIN_WS = 24 Werten; seit 1.6.4 geprüft)
_fmin_ws(ws) = length(ws) >= 24 || error("interner Fehler: Arbeitsfeld von fmin muss mindestens 24 Werte haben")
