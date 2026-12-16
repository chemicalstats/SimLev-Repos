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
