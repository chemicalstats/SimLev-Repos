# SignalsCore – research_vec: Verteiler der Hilfskerne (research_vec in core/slk_iba_verteiler.h, eingebunden über
# core/slk_por_research.h) über die C-ABI-Hülle (CAbi, simlev_c_research_vec in core/cabi_iba.cpp).
# Gegenstück zu python/simlev/_dsh_signals_core.py.

"""
    research_vec(op, x, par, nout)

Hilfskerne seit 1.6.5 (`core/slk_por_research.h`, `research_vec`): 1 erwartetes Maximum von N
Standardnormalen, 2 harmonische Summe wie R, 3 Risikozustand der Zielvolatilität, 4 expandierender Median,
5 Drawdown-Polster; seit 1.7.0 die Statistik-Helfer (ops 11–22 und 39, Liste im Kommentar über `research_vec` im
Kern) mit den Warnungen der Verteilungsbausteine. Gegenstück zu R `.research_vec` und Python `_signals_core.research_vec`.
"""
function research_vec(op::Integer, x::AbstractVector, par::AbstractVector, nout::Integer)
    xv = Vector{Float64}(x); pv = Vector{Float64}(par)
    out = Vector{Float64}(undef, nout)
    cx = SimLev.SLib._ctx()          # seit 1.7.0: Warnungen der Verteilungsbausteine
    st = try
        SimLev.SLib.simlev_c_research_vec(
              Cint(op), xv, length(xv), pv, length(pv), out, nout, cx)
    catch
        SimLev.SLib.sl_ctx_free(cx); rethrow()
    end
    st == 0 || SimLev.SLib.sl_ctx_free(cx)
    CAbi.check(st)
    SimLev.SLib._finish(cx, Cint(0))
    return out
end
