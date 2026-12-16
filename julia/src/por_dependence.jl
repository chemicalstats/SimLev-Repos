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

"""
Gemeinsame Handelstage mehrerer Kursspalten (R `.dep_trading`; seit 1.6.6): eine Zeile zählt,
wenn sie für jede Anlage ein Handelstag ist (Kern `trading_mask`, Modus "auto") und jede Anlage einen Kurs hat (seit
1.7.0 beides im Kern, Mehrspaltenmaske mit Regel "wert").
"""
function _dep_trading(data, assets, day::Vector{Float64})
    IN = SimLev.Indicators
    return IN._mask_gemeinsam(length(day), [Vector{Float64}(_num(data[a])) for a in assets],
                              Any[IN._filled(data, a, day) for a in assets], day, IN._MASK["auto"], IN._HANDEL["wert"])
end

"""
Eingaben der Periodenrenditen (R `.dep_inputs`; seit 1.7.0 eine Stelle für `_dep_returns` und `Optimize._opt_returns`):
Tabelle nach Datum sortiert, Daten und Tage, bei "day" die gemeinsamen Handelstage, Kurse je Anlage geprüft (Meldung)
als Matrix, Zustandsspalten.
"""
function _dep_inputs(data, assets, conditions, frequency)
    data, grenze = _dep_sort_naht(data)   # seit 1.7.0 mit den Nahtstellen der Episoden
    d = collect(data["date"])
    nr = length(d)
    dd = SimLev.Indicators._tage(d)
    # seit 1.6.6: bei "day" nur gemeinsame Handelstage (bis 1.6.5 jede Zeile)
    hd = frequency == "day" ? Vector{Bool}(_dep_trading(data, assets, dd)) : nothing
    X = zeros(nr, length(assets))
    for (j, a) in enumerate(assets)
        X[:, j] = _dep_check_prices(_num(data[a]), a, d)
    end
    # seit 1.7.0 (Lückenregel): aufgefüllte Tage (Attribut filled) zählen nicht als eigener Kurs
    fm = data isa SimLev.RFrame ? get(SimLev.attrs(data), "filled", nothing) : nothing
    if fm isa SimLev.RFrame && SimLev.nrow(fm) == nr
        for (j, a) in enumerate(assets)
            a in names(fm) || continue
            fv = fm[a]
            for i in 1:nr
                fv[i] === true && (X[i, j] = NaN)
            end
        end
    end
    Z = zeros(nr, length(conditions))
    for (j, cn) in enumerate(conditions)
        Z[:, j] = _num(data[cn])
    end
    d, dd, hd, X, Z, grenze
end

"""Nach Datum sortieren mit den Nahtstellen der Episoden (R `.dep_sort_naht`; seit 1.7.0): (data, grenze)."""
function _dep_sort_naht(data, what::AbstractString = "data")
    ab = _sl_abschnitt(data)
    if ab !== nothing
        data = copy(data)
        data[".sl_episode"] = Float64.(ab)
    end
    data = _dep_sort_dates(data, what)
    g = nothing
    if ab !== nothing
        g = _sl_grenze(data[".sl_episode"])
        k = findall(!=(".sl_episode"), names(data))
        data = SimLev.RFrame(names(data)[k], AbstractVector[getfield(data, :cols)[i] for i in k], SimLev.nrow(data),
                             getfield(data, :rownames), getfield(data, :attrs), getfield(data, :class))
    end
    return data, g
end
