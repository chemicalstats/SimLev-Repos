# Planning – Gegenstück zu r/R/pla_planning.R und python/simlev/_pla_planning.py
#
#   series_shift_return()  verschiebt historische Renditen auf eine eigene
#                          Renditeannahme (Streuung, Abhängigkeiten und
#                          Verlaufsmuster bleiben erhalten)
#   bootstrap_pooled()     stationärer Block-Bootstrap über mehrere Länder
#                          (Anarkulova, Cederburg & O'Doherty 2022)
#   portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#   planning_goal()        dynamische Programmierung für Zielwahrscheinlich-
#                          keiten (Das, Ostrov, Radhakrishnan & Srivastav 2020)

const DA = SimLev.DeepAnalysis
const W = SimLev.Withdrawal      # Eingabeprüfung Entnahme und Planung (_e3_*; seit 1.6.4)
const _NA = SimLev.NA

_cols(columns) = columns isa AbstractString ? [String(columns)] : String[String(c) for c in columns]

# ═══════════════════════════════════════════════════════════════════════════
# Periodenrenditen
# ═══════════════════════════════════════════════════════════════════════════

"Periodenrenditen (brutto) aus Kursreihen (`.period_gross`): NamedMat Perioden x Spalten."
function _period_gross(df, columns, frequency, fn = nothing, land = nothing)
    fn === nothing || (df = SimLev.DataPrep._sl_sort_date(df, fn))   # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert
    df = DA._as_frame(df)
    columns = _cols(columns)
    d = DA._to_date_days(df["date"], "data\$date")
    fn === nothing || W._e3_dates_sorted(d, fn, land)   # seit 1.6.4: aufsteigend, ohne NA
    X = zeros(length(d), length(columns))
    for (j, k) in enumerate(columns)
        X[:, j] = DA._f64(DA._as_numeric_col(df[k]))
    end
    # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_period_gross): letzte Zeile je Kalenderperiode, Fortschreiben
    # (führende Lücken bleiben), Prüfung der Periodenkurse, Quotienten, Perioden über eine Lücke, vollständige Zeilen
    # fehlendes Datum als NA wie in R und Python (NA ist mit keinem Tag vergleichbar)
    # seit 1.7.0 keine Rendite über eine Nahtstelle der Episoden von regime_subset() (Hinweis)
    grenze = SimLev.Dependence._sl_grenze(SimLev.Dependence._sl_abschnitt(df))
    e, G, code, bc, br, gn, gf, lk = SimLev.SLib.ret_period_gross(Float64[isnan(x) ? _NA : x for x in d],
                                                              findfirst(==(frequency), ("month", "quarter", "year")) + 1, X;
                                                              grenze = grenze)
    de = d[e]
    fnm = fn === nothing ? "portfolio_returns" : fn
    # seit 1.6.5: verwendete Periodenkurse endlich und > 0, sonst Fehler mit Spalte und Datum
    code == 1 && SimLev.chk_stop("b1.niveau", fnm, columns[bc], SimLev.fmt_date(Int(de[br])))
    # seit 1.6.5: Rendite über eine fehlende Periode entfällt, mit Hinweis
    if gf > 0
        SimLev.Bootstrap._message(SimLev.chk_msg("b1.periode_luecke", fnm, gn, land === nothing ? "" : " im Datensatz '$land'",
                                SimLev.fmt_date(Int(de[gf])), SimLev.fmt_date(Int(de[gf + 1]))))
    end
    # seit 1.7.0 Lückenregel: Renditen in und aus Perioden ohne eigenen Kurs entfallen (Hinweis je Spalte); angebrochene
    # Randperioden wie bisher mit Hinweis (R .period_gross)
    wo = land === nothing ? "" : " im Datensatz '$land'"
    for j in 1:length(columns)
        lk[j] > 0 && SimLev.Bootstrap._message(SimLev.chk_msg("kal.luecke_periode", fnm, columns[j], wo, lk[j]))
    end
    de0 = Float64.(de)
    if length(de0) >= 3 && all(isfinite, de0) && isfinite(Float64(d[1]))
        sp = diff(de0); h = sum(sp) / length(sp) / 2
        de0[1] - Float64(d[1]) >= h && SimLev.Bootstrap._message(SimLev.chk_msg("kal.rand_erste", fnm, SimLev.fmt_date(Int(de0[1])), wo))
        sp[end] < h && SimLev.Bootstrap._message(SimLev.chk_msg("kal.rand_letzte", fnm, SimLev.fmt_date(Int(de0[end])), wo))
    end
    SimLev.NamedMat(G; colnames = columns)
end

"""Julia `Dict` hat keine feste Reihenfolge: Hinweis, wo die Reihenfolge das Ergebnis bestimmt (seit 1.6.5;
später ein Fehler)."""
_dict_warn(x, fn, arg) = (x isa AbstractDict && !(x isa SimLev.RList) && length(x) > 1 && @warn SimLev.chk_msg("b1.dict_reihenfolge", fn, arg); nothing)
