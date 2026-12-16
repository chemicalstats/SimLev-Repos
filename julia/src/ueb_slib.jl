# julia/src/ueb_slib.jl – Prüfung eines Startwerts (check_seed)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: check_seed prüft den Startwert der zufälligen Exporte (nothing oder ganze Zahl). Gegenstücke:
# r/R/ueb_slc.R, python/simlev/_ueb_lib.py.

# ── Seed, Ströme ───────────────────────────────────────────────

"""Seed prüfen: ganze Zahl mit |seed| < 2^53 wie R (`Integer` oder ganzzahlige Gleitkommazahl, kein `Bool`; Länge 1
wie Einzelwert). Seit 1.6.4 ohne Eingabewert in der Meldung und wie R auch `42.0` (bis
1.6.3 nur `Integer`); mit dem Namen `fn` der Funktion (Baustein `ut1.seed`; bis dahin "seed: ganze
Zahl erwartet")."""
function check_seed(seed, fn::AbstractString = "simlev_seed")
    (seed isa Union{AbstractArray,Tuple} && length(seed) == 1) && (seed = first(seed))
    ok = seed isa Real && !(seed isa Bool) && (seed isa Integer ? abs(big(seed)) < big(2)^53 :
         (isfinite(Float64(seed)) && Float64(seed) == trunc(Float64(seed)) && abs(Float64(seed)) < 2.0^53))
    ok || SimLev.chk_stop("ut1.seed", fn)
    Int64(seed)
end
