# Dependence – Gegenstück zu r/R/abh_dependence.R und python/simlev/_abh_dependence.py
#
#   dependence_analysis()   Korrelationen (Pearson, Spearman, Kendall), empirische
#                           Tail-Abhängigkeit, Exceedance-Korrelationen, Copula-Fits,
#                           rollierende Korrelation, DCC(1,1), bedingte Analyse nach
#                           Regimen von Drittvariablen mit Block-Bootstrap
#   copula_fit()            Gauss, t, Clayton, Gumbel, Frank inkl. Rotationen
#   tail_dependence()       empirische Tail-Koeffizienten und Exceedance-Korrelationen
#   dependence_dcc()               DCC(1,1) nach Engle (2002)
#   quantile_regression()          lineare Quantilsregression (exakt, mit Optimalitätsnachweis)
#   tail_regression()       Renditequantile in Abhängigkeit von Drittvariablen
#   tail_covar()        CoVaR / Delta-CoVaR (Adrian & Brunnermeier 2016)
#   dependence_validate()   erhalten Bootstrap-Pfade die Abhängigkeitsstruktur?
#   regime_subset()         Zeilen eines Regimes für Stress-Bootstraps
#
# Drittvariablen gehen immer verzögert ein: Die Rendite der Periode t wird dem
# Zustand zugeordnet, der am Ende der Periode t - 1 bekannt war.
#
# Bedingungen als Text (`regime_subset(condition = "infl >= 4 & us > 1")`,
# `view_prob(expr)` in Scenarios) werden wie in R über den Spalten ausgewertet,
# siehe `_eval_condition`.

_e4_numscalar(@nospecialize(v)) = v isa Real && !(v isa Bool)
_e4_col(@nospecialize(data), nm) = data isa RFrame ? data[nm] : error("data")

"""Zahlenspalte (kein Faktor, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als Zahlenspalte
(R `.e4_numcol`)."""
function _e4_numcol(@nospecialize(data), col, fn)
    v = _e4_col(data, col)
    v isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
    k, a = SimLev._column(v)
    k == :factor && chk_stop("spalte_faktor", fn, col)
    (k == :numeric || all(_e4_isna, a)) || chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data
end

"Anzahl: ganze Zahl ≥ lo, höchstens hi (R `.e4_count`). Ergebnis: Einzelwert."
function _e4_count(@nospecialize(x), fn, arg; lo = 1, hi = SimLev.SL_MAX_N, null_ok::Bool = false)
    x = chk_scalar(x)
    x === nothing && null_ok && return x
    chk_int1(x, fn, arg; lo = lo)
    chk_max(x, hi, fn, arg)
    return x
end

# seit 1.6.4: wie _fvec/_fmat, aber ohne Kopie, wenn die Eingabe schon ein Vector{Float64} bzw. Matrix{Float64}
# ist. Nur, wo das Ergebnis sicher nur gelesen wird (nicht verändert, nicht zurückgegeben oder gespeichert) oder ein
# frisch berechnetes Feld ist, auf das sonst niemand verweist; sonst _fvec/_fmat (Kopie). Gleiche Werte.
_fvec_r(x::Vector{Float64}) = x
_fvec_r(x) = _fvec(x)

"""Rechnungen von dependence, regimes und vine im Kern (seit 1.7.0; `research_vec` op 58, Arten in
`core/slk_iba_verteiler.h`)."""
_dep_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(58, Float64[Float64(v) for v in x],
                                                             Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

_e4_isna(@nospecialize(v)) = v === missing || v === nothing || (v isa AbstractFloat && isnan(v))

"`cut(x, k, labels = FALSE)` mit einer Intervallanzahl `k` (Codes 1..k, 0 = NA; seit 1.7.0 C-Kern `sl_r_cut_n` über
`RStats.cut`)."
function _cut_n(x, k::Integer)
    code = SimLev.RStats.cut(collect(Float64, _fvec_r(x)), Int(k); labels = false)
    Int[c === missing ? 0 : Int(c) for c in (code isa AbstractVector ? code : [code])]
end
