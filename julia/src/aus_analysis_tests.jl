# AnalysisTests – Gegenstück zu r/R/ind_analysis_tests.R und python/simlev/_ind_analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer

# ═══════════════════════════════════════════════════════════════════════════
# result_heatmap
# ═══════════════════════════════════════════════════════════════════════════

"""
    result_heatmap(x; inflation = nothing, max_years = 30)

Renditen je Startjahr und Haltedauer (annualisiert, wahlweise real).

Annualisierte Renditen für jede Kombination aus Startjahr und Haltedauer (wie die Heatmaps von Portfolio
Charts), wahlweise real. Zeigt auf einen Blick, wie stark das Ergebnis vom Einstiegszeitpunkt abhängt.

# Argumente
- `x`: Eine Reihe: `SimLevResult` aus `simulation()` (verwendet wird der um Ein- und Auszahlungen bereinigte
  Wertindex aus `result_index()`) oder `data.frame` mit Spalte `date` und einer Wertspalte (`value`, sonst die
  erste numerische Spalte; Niveaus, keine Renditen; fehlende Werte werden fortgeschrieben). Eine Liste
  mehrerer Reihen wird nicht angenommen; dafür die Funktion je Element aufrufen, z. B. `lapply(liste,
  result_heatmap)`. Bei `print()`/`plot()`: Objekt der Klasse `SimLevHeatmap`.
- `inflation`: Optional für reale Renditen: `nothing` (Standard) = nominal; eine Zahl = Inflationsrate in
  Prozent p. a. (2 = 2 %), tageweise aufgezinst mit (1 + i/100)^Tage/365.25; oder ein Preisindex als
  `data.frame(date, Wert)` (Niveaus, z. B. VPI; jeder Wert gilt ab seinem Datum) bzw. benannter numerischer
  Vektor mit Datumsnamen. Die Werte werden durch den Index relativ zum Startdatum geteilt.
- `max_years`: Längste Haltedauer in Jahren (ganze Zahl, Standard 30); höchstens die Zahl der verfügbaren
  Jahre.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
  Seit 1.6.4 höchstens 100.

# Rückgabe
Objekt der Klasse `SimLevHeatmap`, eine Liste mit `matrix` (Zeilen = Startjahr, Spalten = Haltedauer 1, 2, ...
Jahre; annualisierte Rendite als Anteil, `NA` wenn der Zeitraum über das Datenende hinausgeht), `summary`
(Tabelle (RFrame) je Haltedauer: `years`, `min`, `median`, `max` (Anteil p. a.), `share_negative` (Anteil
negativer Zeiträume), `n` (Anzahl Zeiträume)) und `real` (logisch, `true` mit `inflation`). `print()` zeigt
die Zusammenfassung für 1, 3, 5, 10, 15, 20, 25 und 30 Jahre in Prozent; `plot()` zeichnet die Heatmap
(Farbskala bei +/- 25 % begrenzt).

# Details
Grundlage sind die Werte am letzten verfügbaren Tag jedes Kalenderjahrs. Beginnt die Reihe am 1. Januar, ist
der erste Wert der Startwert des ersten Jahres; sonst beginnt die Tabelle mit dem ersten vollen Jahr (bei
Handelstagsdaten ohne Wert vom 01.01. also mit dem zweiten). Ein unvollständiges letztes Kalenderjahr entfällt
(früher wurde es wie ein volles Jahr annualisiert); als vollständig gilt es, wenn das Datenende um weniger
als die größte Zeilenlücke der Reihe (höchstens 7 Tage) vor dem 31.12. liegt, bei Handelstagen also z. B. der
30.12., bei täglichen Kalenderdaten nur der 31.12. Die Daten werden nach Datum sortiert, doppelte Daten wie in `result_analysis()` behandelt.
Seit 1.6.5 zählt die Haltedauer in Kalenderjahren: fehlt ein Kalenderjahr in den Daten, bleiben die Zellen,
die es als Start- oder Endjahr brauchen, leer (bis 1.6.4 zählten die Zeilen der Jahresend-Tabelle). Bei groben
Daten (mittlerer Zeilenabstand über 7 Tage, z. B. Monatsdaten am Monatsersten) ist das Jahresende der letzte Wert
im Dezember und das erste, unvollständige Jahr entfällt; bei Jahresdaten (eine Zeile je Jahr) entfällt das erste
Jahr. Fallen alle Zeilen auf den 1.1. (Jahresdaten zum Jahresanfang), gilt jeder Wert als Jahresende des Vorjahres:
die Rendite vom 1.1.2010 zum 1.1.2011 steht in der Zeile 2010 (bis 1.6.4 und bei anderen Daten das Jahr des Datums).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 4380
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["value"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
hm = result_heatmap(d; inflation = 2, max_years = 10)
println(size(hm["matrix"]))
```
"""
function result_heatmap(x; inflation = nothing, max_years = 30)
    max_years = SimLev.chk_int1(max_years, "result_heatmap", "max_years")   # seit 1.6.4
    SimLev.chk_max(max_years, SimLev.SL_MAX_JAHRE, "result_heatmap", "max_years")
    _no_list(x, "x")   # Tabellen nur als RFrame
    s = DA._da_series(x, "x")
    inflation === nothing || (s = DA._da_deflate(s, inflation))
    # seit 1.7.0 im Kern (aus_heatmap_ends, aus_heatmap_matrix): Jahresenden (alle Zeilen am 1.1. → Wert gilt als
    # Jahresende des Vorjahres; Rumpfjahr nach der größten Zeilenlücke; grobe Daten mit Dezemberwert) und Matrix
    m = length(s.date)
    xo = Float64[Float64(v) for v in vcat(Float64[DA._day1(t) for t in s.date], Float64.(s.filled), Float64.(s.value))]
    o = Vector{Float64}(undef, 2 * m + 6)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_aus_heatmap_ends(xo, length(xo), Float64(m), Float64(max_years), o, length(o)))
    o[1] == 1 && @warn "no non-missing arguments to max; returning -Inf"   # ohne Lücken: Warnung von max wie bisher
    ny = Int(o[2])
    ny < 1 && DA._stop(SimLev.chk_msg("b2b.m_result_heatmap"))
    H = Int(o[3]); k = Int(o[4])
    xh = Float64[Float64(v) for v in vcat(o[5:(4 + k)], o[(6 + m):(5 + m + k)])]
    h = Vector{Float64}(undef, ny * H + 5 * H + ny + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_aus_heatmap_matrix(xh, length(xh), Float64(k), Float64(ny), Float64(H), h,
                                                              length(h)))
    for _ in 1:Int(h[end])                                     # Spalte ohne Wert: Warnungen von min und max wie bisher
        @warn "no non-missing arguments to min; returning Inf"
        @warn "no non-missing arguments to max; returning -Inf"
    end
    M = reshape(h[1:(ny * H)], ny, H)
    Mn = SimLev.NamedMat(M; rownames = string.(Int.(h[(ny * H + 5 * H + 1):(ny * H + 5 * H + ny)])), colnames = string.(1:H))
    sv(j) = h[(ny * H + (j - 1) * H + 1):(ny * H + j * H)]
    summ = SimLev.RFrame("years" => collect(1:H), "min" => sv(1), "median" => sv(2), "max" => sv(3),
                         "share_negative" => sv(4), "n" => sv(5); rownames = string.(1:H))
    SimLev.RList("matrix" => Mn, "summary" => summ, "real" => inflation !== nothing; class = ["SimLevHeatmap"])
end

"`print.SimLevHeatmap`."
function _print_heatmap(io::IO, x)
    print(io, "Renditen je Startjahr und Haltedauer (", x["real"] ? "real" : "nominal", ", annualisiert)\n\n")
    s = x["summary"]
    sel = findall(y -> y in (1, 3, 5, 10, 15, 20, 25, 30), s["years"])
    tab = SimLev.RFrame("Jahre" => collect(Int, s["years"][sel]), "Minimum" => _pct("%.1f %%", s["min"][sel]),
                        "Median" => _pct("%.1f %%", s["median"][sel]), "Maximum" => _pct("%.1f %%", s["max"][sel]),
                        "negativ" => _pct("%.0f %%", s["share_negative"][sel]), "Zeitraeume" => DA._f64(s["n"][sel]))
    DA._print_df(io, tab; row_names = false)
    nothing
end

"""
`plot.SimLevHeatmap` (SVG): Heatmap Startjahr x Haltedauer (Farbskala bei ± 25 % begrenzt).

Liefert `(svg, data)`; `data`: `heatmap` (`start_year`, `years`, `value`: gezeichnete Zellen,
annualisierte Rendite als Anteil wie in `matrix`).
"""
function _plot_heatmap(x)
    Mm = x["matrix"]; M = 100 .* Mm.data
    fin = filter(isfinite, M); lim = min(isempty(fin) ? 1.0 : maximum(abs.(fin)), 25.0)
    pal = _ana_ramp(["#B5562B", "#F2E9DC", "#2C6E9B"], 51)
    yrs = parse.(Int, Mm.rownames); H = size(M, 2)
    s = _AnaSvg(900, 520)
    p = _ana_panel(s, 0, 0, 820, 520, (yrs[1] - 0.5, yrs[end] + 0.5), (0.5, H + 0.5);
                   title = "Annualisierte $(x["real"] ? "reale" : "nominale") Rendite", xlab = "Startjahr",
                   ylab = "Haltedauer (Jahre)", xticks = Float64.(yrs[1:max(1, cld(length(yrs), 12)):end]),
                   xlabels = string.(yrs[1:max(1, cld(length(yrs), 12)):end]))
    sy = Int[]; hy = Int[]; vv = Float64[]
    for i in eachindex(yrs), h in 1:H
        v = M[i, h]; isfinite(v) || continue
        v = clamp(v, -lim, lim)
        # seit 1.6.5: ohne Wertänderung (lim = 0) die mittlere Farbstufe
        c = lim == 0 ? pal[26] : pal[clamp(round(Int, (v + lim) / (2 * lim) * 50) + 1, 1, 51)]
        _ana_rect(s, p, yrs[i] - 0.5, h - 0.5, yrs[i] + 0.5, h + 0.5; fill = c)
        push!(sy, yrs[i]); push!(hy, h); push!(vv, Mm.data[i, h])
    end
    for (k, t) in enumerate((-lim, 0.0, lim))
        _ana_legend(s, p, [DA._sp("%+.0f %%", t)], [pal[[1, 26, 51][k]]]; x = 830.0, y = 60.0 + 20 * (k - 1), box = true)
    end
    return (_ana_svg_done(s),
            SimLev.RList("heatmap" => SimLev.RFrame("start_year" => sy, "years" => hy, "value" => vv)))
end

"""Tabellen nur als RFrame (seit 1.6.4): NamedTuple, Dict und Paare sind in R Listen; Meldung wie R
`.da_series` für eine Liste."""
_no_list(x, name) = (x isa Union{NamedTuple,AbstractVector{<:Pair}} ||
                     (x isa AbstractDict && !(x isa SimLev.SimLevResult) &&
                      !(x isa SimLev.RList && SimLev.inherits(x, "SimLevResult")))) &&
    DA._stop(SimLev.chk_msg("c.m_da_series_6", name))
