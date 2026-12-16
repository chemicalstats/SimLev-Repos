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

_fill_na(x, method; keep_leading = false) =
    _fvec(SimLev.Backcast._fill_na(x, method; keep_leading = keep_leading))

"`A %m% B` (slc-Matrixprodukt); Vektor B als Spalte."
_matprod(A, B) = _fmat_r(SimLev.SLib.matmul(_fmat_r(A), B isa AbstractVector ? reshape(_fvec_r(B), :, 1) : _fmat_r(B)))
_matvec(A, b) = vec(_matprod(A, reshape(_fvec_r(b), :, 1)))

# ═════════════════════════════════════════════════════════════════════════════
# Renditen und Pseudo-Beobachtungen
# ═════════════════════════════════════════════════════════════════════════════

"""
    _dep_sort_dates(data, what = "data")

Zeilen nach Datum ordnen (`.dep_sort_dates`): fehlende oder doppelte Daten sind
ein Fehler, unsortierte Zeilen werden mit Hinweis aufsteigend sortiert; `date`
wird per `DataPrep._to_date` in `Date` gewandelt.
"""
function _dep_sort_dates(data, what::AbstractString = "data")
    data = copy(_as_frame(data))
    d = _to_date(data["date"], "$what: Spalte 'date'")
    d = collect(d)
    data["date"] = d
    na = findall(v -> v === missing, d)
    if !isempty(na)
        chk_stop("c.m_dep_sort_dates", what, join(string.(first(na, 5)), ", "))
    end
    days = _days(d)
    if length(unique(days)) < length(days)
        seen = Set{Float64}(); dset = Set{Float64}(); dup = Float64[]
        for v in days
            if v in seen && !(v in dset)
                push!(dup, v); push!(dset, v)
            end
            push!(seen, v)
        end
        txt = join([_date_str(SimLev.from_days(Int(v))) for v in first(dup, 5)], ", ")
        more = length(dup) > 5 ? " und $(length(dup) - 5) weitere" : ""
        chk_stop("c.m_dep_sort_dates_2", what, txt, more)
    end
    if any(i -> days[i+1] < days[i], 1:(length(days)-1))
        message(SimLev.chk_msg("bs.sortiert", what))
        o = sortperm(days)
        f = get(SimLev.attrs(data), "filled", nothing)
        data = SimLev.rows(data, o)
        # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin ließ Julia es weg, R las es falsch)
        (f isa SimLev.RFrame && SimLev.nrow(f) == length(o)) && (SimLev.attrs(data)["filled"] = SimLev.rows(f, o))
    end
    data
end
