# MsGarch – Gegenstück zu r/R/boo_ms_garch.R und python/simlev/_gmo_ms_garch.py: Prüfung von Varianzmodell und
# Regimezahl der MS-GARCH-Schätzung (Teil des Moduls MsGarch, eingebunden in boo_ms_garch.jl).

"Varianzmodell und Regimezahl der MS-GARCH-Schätzung prüfen (`.ms_garch_check`)."
function _ms_garch_check(K, model)
    mv = model isa AbstractVector || model isa Tuple ? collect(model) : [model]
    ok_m = length(mv) == 1 && mv[1] isa AbstractString && mv[1] in ("sGARCH", "gjrGARCH")
    ok_m || SimLev.chk_stop("b1.m_ms_garch_check")   # seit 1.6.4 ohne Wert
    kv = K isa AbstractVector || K isa Tuple ? collect(K) : [K]
    ok_k = length(kv) == 1 && kv[1] isa Real && !(kv[1] isa Bool)
    if ok_k
        k0 = Float64(kv[1])
        ok_k = isfinite(k0) && k0 == Float64(SimLev.RFmt.r_round(k0)) && 2 <= k0 <= 64   # seit 1.6.4 bis 64
    end
    ok_k || SimLev.chk_stop("b1.m_ms_garch_check_2")   # seit 1.6.4 ohne Wert
    return true
end
