# ─────────────────────────────────────────────────────────────────────────────
# Statisches Dashboard (Gegenstück zu dsh_plot_dashboard.R) als abhängigkeitsfreies SVG
#
# Prüfungen, Meldungen, Beschriftungen und alle berechneten Werte (Tagesrenditen
# wie `.dashboard_returns`, Kennzahlentexte, Monatsrenditen, rollierende
# Renditen und Korrelationen, Vergleichstabelle mit Farben) entsprechen SimLev
# 0.5.0. Nur das Zeichnen (Basisgrafik in R) ist als SVG nachgebaut;
# Schriftgrößen und Ränder sind angenähert.
#
# Hier stehen die Datenfunktionen und Panels; `SimLevPlot`, die plot-API und
# die Zeichenhilfen (`_Canvas`, `_text!`, `_frame!`, `r_pretty`, Farben, …)
# kommen aus iau_svg.jl (Abschnitt „Stil Dashboard“).
# ─────────────────────────────────────────────────────────────────────────────

const DEFAULT_COLORS = ["primary" => "#2E86AB", "secondary" => "#A23B72", "positive" => "#06A77D",
                        "negative" => "#D62246", "neutral" => "#6C757D", "background" => "#F8F9FA",
                        "grid" => "#E9ECEF"]
const _ALL_PANELS = ("performance", "drawdown", "distribution", "rolling", "monthly", "stats", "correlation", "comparison")
const _DEFAULT_PANELS = ("performance", "drawdown", "distribution", "rolling", "monthly", "stats")

_xget(x, name::AbstractString) = (x isa AbstractDict || x isa RList) ? get(x, name, nothing) : nothing

"compare über dieselben Tage (seit 1.7.0; R `.pruef_compare_tage`): erster Tag mit anderem Datum als Fehler."
function _pruef_compare_tage(compare, x)
    a = Int[to_days(d) for d in _xget(compare, "dates")]
    b = Int[to_days(d) for d in _xget(x, "dates")]
    k = findfirst(i -> a[i] != b[i], eachindex(a, b))
    k === nothing || chk_stop("b9.compare_tage", k, SimLev.fmt_date(a[k]), SimLev.fmt_date(b[k]))
    return nothing
end
_xlen(v) = v === nothing ? 0 : v isa AbstractVector ? length(v) : 1

"""
Tagesrenditen fürs Dashboard wie in `simulation()` (R: `.dashboard_returns`):
einzahlungsbereinigt (aus `twr_index`), aufgefüllte Tage ausgeschlossen,
Beobachtungen je Jahr, Sparplan-Kennung, Einzahlungssumme und zeitgewichteter
Index (ältere Ergebnisse: aus `report\$flows`).
"""
function _dashboard_returns(x)
    w = collect(Float64, _xget(x, "worth"))
    n = length(w)
    report = _xget(x, "report")
    # Zahlungen je Tag als Summe über die Anlagen (andere Länge als n: keine) und Sparplan-Kennung älterer Ergebnisse
    # seit 1.7.0 im Kern (dsh_flows_tag); unpassende Längen: Meldung c.dash_flows (_chk_flows)
    fl = Vector{Float64}[]
    if report !== nothing && length(report) > 0
        for (_, a) in report
            push!(fl, collect(Float64, a["flows"]))
        end
    end
    _chk_flows(Int[length(f) for f in fl])
    x_oz = collect(Float64, reduce(vcat, fl; init = Float64[])); l_oz = Float64[length(f) for f in fl]
    oz = Vector{Float64}(undef, n + 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_flows_tag(x_oz, length(x_oz), Float64(n), Float64(length(fl)), l_oz,
                                                     length(l_oz), oz, length(oz)))
    flows = oz[1:n]
    twr_x = _xget(x, "twr_index")
    has_twr = _xlen(twr_x) == n
    # seit 1.7.0 im Kern (aus_twr): Tagesrenditen aus twr_index bzw. alter Form, Einzahlungssumme, Index
    tw = has_twr ? collect(Float64, twr_x) : Float64[]
    nr = max(n - 1, 0)
    xtw = Vector{Float64}(vcat(w, flows, tw))
    o = Vector{Float64}(undef, nr + 2n)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_aus_twr(xtw, length(xtw), Float64(n), 1.0, Float64(length(tw)), 1.0, 1.0, o,
                                                   length(o)))
    all_r = o[1:nr]
    fx = _xget(x, "filled")
    filled = _xlen(fx) == n ? Vector{Bool}(fx) : falses(n)
    r = n >= 1 ? all_r[.!filled[2:end]] : all_r
    dates = _xget(x, "dates")
    # Perioden je Jahr (seit 1.7.0 sl_kal_ppy, Regel 1: Renditen ohne aufgefüllte Tage je Jahr der Spanne)
    ppy = 365.25
    if dates !== nothing && n >= 2 && !isempty(r)
        p = SimLev.SLib.kal_ppy(Float64[Dates.value(d) for d in dates], Cint[0; Cint.(.!filled[2:end])], 1)
        (p > 0 && p != Inf) && (ppy = p)
    end
    ef = _xget(x, "external_flows")
    ext = ef !== nothing ? _is_true(ef) : oz[n+1] == 1
    inv = _xget(x, "invested")
    invested = _xlen(inv) == n ? collect(Float64, inv) : o[nr+1:nr+n]
    twr = has_twr ? collect(Float64, twr_x) : o[nr+n+1:nr+2n]
    return (all_returns = all_r, returns = r, ppy = ppy, external_flows = ext, invested = invested, twr_index = twr)
end

"""
Längen der Zahlungen je Anlage: zusammenfassbar wie bisher (der Reihe nach gleich oder 1; Prüfung im Kern,
dsh_flows_ok), sonst seit 1.7.0 die Meldung c.dash_flows wie R und Python (bis 1.6.6 Fehler des Broadcasting).
"""
function _chk_flows(sizes::Vector{Int})
    l_fo = Float64[Float64(k) for k in sizes]; o_fo = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_flows_ok(l_fo, length(l_fo), o_fo, length(o_fo)))
    ok = o_fo[1]
    ok == 1 || chk_stop("c.dash_flows", join(string.(sizes), ", "))
    return nothing
end

"`max(v)` wie R (Kern, dsh_max_r)."
function _dash_max(v)
    x_mx = collect(Float64, v); o_mx = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_max_r(x_mx, length(x_mx), o_mx, length(o_mx)))
    return o_mx[1]
end

"`.dash_custom_layout`: 1–2 Panels in einer Zeile, sonst 2 Spalten mit bis zu 4 Zeilen."
function _dash_custom_layout(n::Int)
    nr = (1, 1, 2, 2, 3, 3, 4, 4)[n]
    nc = cld(n, nr)
    v = [collect(1:n); zeros(Int, nr * nc - n)]
    return permutedims(reshape(v, nc, nr))
end

function _check_colors(colors)
    colors === nothing && return Dict{String,Any}(DEFAULT_COLORS)
    defnames = [p.first for p in DEFAULT_COLORS]
    items = colors isa RVector ? (colors.names === nothing ? nothing : [n => v for (n, v) in zip(colors.names, colors.values)]) :
            _is_mapping(colors) ? _kvpairs(colors) : nothing
    if items === nothing || isempty(items) || any(p -> isempty(p.first), items)   # seit 1.6.4 leer wie R ein Fehler
        chk_stop("c.m_plot_simlevresult_4", join(defnames, ", "))
    end
    unk = unique([p.first for p in items if !(p.first in defnames)])
    isempty(unk) || error(chk_msg("c.m_plot_simlevresult_5", join(("'$u'" for u in unk), ", "), join(defnames, ", ")))
    function ok(v)
        if v isa Union{AbstractVector,Tuple}
            length(v) == 1 || return false
            v = first(v)
        end
        (v === nothing || v === missing || v isa Bool) && return false
        v isa AbstractFloat && isnan(v) && return false
        v isa Union{AbstractString,Real} || return false
        try
            _col2rgba(v); return true
        catch
            return false
        end
    end
    bad = [p for p in items if !ok(p.second)]
    if !isempty(bad)
        # seit 1.6.4 nur die Namen
        chk_stop("c.m_plot_simlevresult_6", join(("'$(p.first)'" for p in bad), ", "))
    end
    out = Dict{String,Any}(DEFAULT_COLORS)
    for (k, v) in items
        out[k] = v isa Union{AbstractVector,Tuple} ? first(v) : v
    end
    return out
end

# ── Berechnete Daten (wie in R) ─────────────────────────────────────────────

"""
`format_amount`: Beträge in Tsd. bzw. Mio. (Achsenwerte exakt, Endwert mit 3 Stellen; seit 1.6.5 erreicht der
gerundete Betrag 1000, die nächste Einheit). Einheit und Stellen seit 1.7.0 aus dem Kern (dsh_amount);
seit 1.7.0 erscheint ein fehlender Betrag als „NA“, ein unendlicher als „Inf Mio.“ (bis 1.6.6 Abbruch).
"""
function _format_amount(x; signif3::Bool = false)
    z = Float64[Float64(v) for v in (x isa AbstractVector ? x : [x])]
    n = length(z)
    x_fa = collect(Float64, z); o = Vector{Float64}(undef, 4n)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_amount(x_fa, length(x_fa), Float64(signif3 ? 1 : 0), o, length(o)))
    out = String[]
    for i in 1:n
        if o[3n+i] == 1
            push!(out, "NA")
            continue
        end
        u = o[2n+i]
        push!(out, r_sprintf("%.*f", Int(o[n+i]), o[i]) * (u == 2 ? " Mio." : u == 1 ? " Tsd." : ""))
    end
    return out
end

"Gesamtrendite (mit Sparplan aus dem zeitgewichteten Index); seit 1.7.0 im Kern (dsh_total_return)."
function _tot_ret(r)
    f = _dashboard_returns(r)
    w = r["worth"]
    o_tr = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_total_return(Float64(f.external_flows ? 1 : 0), Float64(f.twr_index[end]),
                                                        Float64(w[1]), Float64(w[end]), o_tr, length(o_tr)))
    return o_tr[1]
end
"Volatilität p. a. (sd mal Wurzel der Perioden je Jahr); seit 1.7.0 im Kern (dsh_ann_vol)."
function _ann_vol(r)
    sd = r["statistics"]["sd"]
    _isna(sd) && return NA
    o_av = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_ann_vol(Float64(sd), Float64(_dashboard_returns(r).ppy), o_av,
                                                   length(o_av)))
    return o_av[1]
end

"Texte des Kennzahlen-Panels (Abschnitt → Zeilen) wie in R."
function _stats_sections(x, compare = nothing)
    dash = _dashboard_returns(x)
    ext = dash.external_flows
    st = x["statistics"]
    worth = x["worth"]
    n_days = length(worth)
    dd = x["drawdowns"]
    inv = _xget(x, "invested")
    start = if _xlen(inv) == n_days
        # Startkapital: invested[1] ohne die Zahlungen des Starttags (seit 1.7.0 im Kern, dsh_start_capital)
        f0 = Float64[length(a["flows"]) == n_days ? a["flows"][1] : 0.0 for (_, a) in x["report"]]
        x_sc = collect(Float64, f0); o_sc = Vector{Float64}(undef, 1)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_start_capital(x_sc, length(x_sc), Float64(inv[1]), o_sc,
                                                             length(o_sc)))
        r_sprintf("Startkapital: %.2f EUR", o_sc[1])
    else
        r_sprintf("Depotwert Starttag: %.2f EUR", worth[1])
    end
    depot = [start, r_sprintf("Endwert: %.2f EUR", worth[end])]
    ext && push!(depot, r_sprintf("Eingezahlt: %.2f EUR", dash.invested[end]))
    push!(depot, "Dauer: $n_days Tage")
    secs = Pair{String,Vector{String}}[
        "Rendite" => [r_sprintf(ext ? "CAGR (geldgew.): %+.2f%%" : "CAGR: %+.2f%%", x["cagr"] * 100),
                      r_sprintf("TTWROR: %+.2f%%", x["ttwror"] * 100),
                      r_sprintf(ext ? "Gesamtrendite (TWR): %+.2f%%" : "Gesamtrendite: %+.2f%%", _tot_ret(x) * 100)],
        "Risiko" => [r_sprintf(ext ? "Max. Drawdown (TWR): %.2f%%" : "Max. Drawdown: %.2f%%", _dash_max(dd) * 100),
                     r_sprintf("Volatilität je Tag: %.2f%%", st["sd"] * 100),
                     r_sprintf("Volatilität p. a.: %.2f%%", _ann_vol(x) * 100)],
        "Renditeprofil" => [r_sprintf("Sharpe Ratio: %.2f", st["sharpe"]), r_sprintf("Schiefe: %.2f", st["skewness"]),
                            r_sprintf("Wölbung: %.2f", st["kurtosis"])],
        "Depot" => depot]
    if compare !== nothing
        push!(secs, "Vergleich" => [r_sprintf("Diff. CAGR: %+.2f%%", (x["cagr"] - compare["cagr"]) * 100),
                                    r_sprintf("Diff. Gesamtrendite: %+.2f%%", (_tot_ret(x) - _tot_ret(compare)) * 100),
                                    r_sprintf("Diff. Volatilität: %+.2f%%", (_ann_vol(x) - _ann_vol(compare)) * 100)])
    end
    return secs
end

"Zeilen des Panels „Strategievergleich“: Kennzahl, Werte, Differenz und deren Farbe."
function _comparison_rows(x, compare, col = Dict{String,Any}(DEFAULT_COLORS))
    ext_any = _dashboard_returns(x).external_flows || _dashboard_returns(compare).external_flows
    metrics = [ext_any ? "CAGR (MWR)" : "CAGR", ext_any ? "Max. DD (TWR)" : "Max. DD", "Volatilität", "Sharpe"]
    # Werte (Prozent außer Sharpe), Differenz und Wertung seit 1.7.0 im Kern (dsh_compare): Max. DD und
    # Volatilität kleiner ist besser; 0 neutral (Differenz 0 auf zwei Stellen oder nicht endlich), 1 besser, 2 schlechter
    vals(r) = Float64[r["cagr"], _dash_max(r["drawdowns"]), _ann_vol(r), r["statistics"]["sharpe"]]
    x_cv = collect(Float64, [vals(x); vals(compare)]); cv = Vector{Float64}(undef, 16)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_compare(x_cv, length(x_cv), cv, length(cv)))
    rows = []
    for (i, m) in enumerate(metrics)
        code = cv[12+i]
        dc = code == 0 ? col["neutral"] : (code == 1 ? col["positive"] : col["negative"])
        push!(rows, (metric = m, v1 = r_sprintf("%.2f", cv[i]), v2 = r_sprintf("%.2f", cv[4+i]), diff = r_sprintf("%+.2f", cv[8+i]), diff_col = dc))
    end
    return rows
end

"""
Rollierende Renditen über `rolling_window` Jahre (kalendergenau annualisiert): `window` in Kalendertagen, `values`,
`idx`; `values = nothing` bei zu wenigen Daten.
"""
function _rolling_returns(x, rolling_window = 1)
    worth = x["worth"]
    n_days = length(worth)
    dates = Int[to_days(d) for d in _xget(x, "dates")]
    # seit 1.7.0 im Kern (dsh_rolling): Fenster in Kalendertagen, erste Zeile, Zahl der Werte, Werte
    # (bis 1.6.6 fest bis zu 30 Zeilen)
    x_ro = collect(Float64, [_dashboard_returns(x).all_returns; Float64.(dates)])
    ro = Vector{Float64}(undef, n_days + 5)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_rolling(x_ro, length(x_ro), Float64(n_days), Float64(rolling_window),
                                                   ro, length(ro)))
    window = Int(ro[1]); cnt = Int(ro[3]); titel = _roll_title(ro[4], ro[5])
    cnt == 0 && return (window = window, values = nothing, idx = Int[], title = titel)
    i0 = Int(ro[2])
    return (window = window, values = ro[6:5+cnt], idx = collect(i0:i0+cnt-1), title = titel)
end

"""
Titel des Felds rollierende Renditen (seit 1.7.0): Zahl und Einheit aus dem Kern (dsh_rolling:
0 Kalendertage, 1 ganze Monate, 2 ganze Jahre).
"""
_roll_title(zahl, einheit) =
    r_sprintf("Rollierende %.0f-%s-Renditen (annualisiert)", Float64(zahl), ("Tage", "Monats", "Jahres")[Int(einheit)+1])

"""
Linien je Vorzeichen (seit 1.7.0, dsh_sign_lines): x, Werte >= 0, Werte < 0 mit NaN-Lücken, am
Vorzeichenwechsel ein Punkt auf der Nulllinie in beiden.
"""
function _sign_lines(xs, vals)
    n = length(vals); n_platz = n > 0 ? 2n - 1 : 0
    x_sl = collect(Float64, [Float64.(xs); Float64.(vals)]); o = Vector{Float64}(undef, 1 + 3n_platz)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_sign_lines(x_sl, length(x_sl), Float64(n), o, length(o)))
    k = Int(o[1])
    return o[2:1+k], o[2+n_platz:1+n_platz+k], o[2+2n_platz:1+2n_platz+k]
end

"Monatsrenditen in Prozent (Jahre × 12), verkettete einzahlungsbereinigte Tagesrenditen."
function _monthly_matrix(x)
    dts = _xget(x, "dates")
    yy = Float64[Dates.year(d) for d in dts]
    ny = length(unique(yy))
    # seit 1.7.0 im Kern (dsh_monthly): Jahre und Matrix (fehlende Monate NA)
    x_mo = collect(Float64, [0.0; _dashboard_returns(x).all_returns; yy; Float64[Dates.month(d) for d in dts]])
    mo = Vector{Float64}(undef, 13ny)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_monthly(x_mo, length(x_mo), Float64(length(dts)), Float64(ny), mo,
                                                   length(mo)))
    return String[string(Int(y)) for y in mo[1:ny]], permutedims(reshape(mo[ny+1:end], 12, ny))
end

"Rollierende Korrelation der bereinigten Tagesrenditen; `nothing` bei zu wenigen Daten."
function _correlation(x, compare)
    n_days = length(x["worth"])
    rc_x = _dashboard_returns(x).all_returns
    rc_c = _dashboard_returns(compare).all_returns
    fill_of(r) = (f = _xget(r, "filled"); _xlen(f) == n_days ? Vector{Bool}(f)[2:end] : falses(max(0, n_days - 1)))
    ok = .!(fill_of(x) .| fill_of(compare))
    rx, ry = rc_x[ok], rc_c[ok]
    m = length(rx)
    # seit 1.7.0 im Kern (dsh_rolling_cor): Fenster, zeichenbar, Gesamtkorrelation und Werte
    x_co = collect(Float64, [rx; ry]); co = Vector{Float64}(undef, m + 3)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_rolling_cor(x_co, length(x_co), Float64(m), co, length(co)))
    k = Int(co[1])
    co[2] == 1 || return nothing
    dts = _xget(x, "dates")
    return (k = k, rho = co[4:3+m-k+1], dates = dts[2:end][ok][k:m], rho_all = co[3])
end

# ── Panels ──────────────────────────────────────────────────────────────────

function _panel_performance(c, cell, x, compare, dash)
    col = c.col
    worth = x["worth"]; ext = dash.external_flows
    xs = Float64[to_days(d) for d in x["dates"]]
    allv = Float64[worth; compare === nothing ? Float64[] : compare["worth"]; ext ? dash.invested : Float64[]]
    allv = filter(isfinite, allv)
    y_rng = (minimum(allv), maximum(allv))
    lo, hi = _r_range(y_rng...)
    p = _Panel(cell..., xs[1], xs[end], lo, hi)
    ticks = [t for t in r_pretty(y_rng...) if lo <= t <= hi]
    _frame!(c, p; title = "Wertentwicklung des Depots", ylabel = "Depotwert (EUR)", yticks = ticks,
            ylabels = _format_amount(ticks), xticks = _date_ticks(xs[1], xs[end]))
    dx, dy = _decimate(xs, worth)
    _area!(c, p, dx, dy, minimum(worth), _alpha(col["primary"], 0x30))
    _polyline!(c, p, dx, dy; color = _col(col["primary"]), width = 2.5)
    ext && _polyline!(c, p, _decimate(xs, dash.invested)...; color = _col(col["neutral"]), width = 1.5, dash = "2,3", step = true)
    legend = Tuple{String,String,String}[]
    if compare !== nothing
        _polyline!(c, p, _decimate(xs, compare["worth"])...; color = _col(col["secondary"]), width = 2.5, dash = "8,5")
        legend = [("Strategie 1", _col(col["primary"]), ""), ("Strategie 2", _col(col["secondary"]), "8,5")]
        ext && push!(legend, ("Einzahlungen", _col(col["neutral"]), "2,3"))
    elseif ext
        legend = [("Depotwert", _col(col["primary"]), ""), ("Einzahlungen", _col(col["neutral"]), "2,3")]
    end
    if !isempty(legend)
        _rect!(c, p.x0 + 6, p.y0 + 6, 130, 8 + 16 * length(legend); fill = "white", stroke = _col(col["grid"]))
        for (i, (lab, lc, ld)) in enumerate(legend)
            yy = p.y0 + 14 + 16 * (i - 1)
            _line!(c, p.x0 + 12, yy, p.x0 + 36, yy; color = lc, width = 2, dash = ld)
            _text!(c, p.x0 + 42, yy, lab; size = 10)
        end
    end
    _text!(c, p.x0 + p.w + 4, _py(p, worth[end]), _format_amount(worth[end]; signif3 = true)[1]; size = 9,
           color = _col(col["primary"]), weight = "bold", bg = _alpha(col["background"], 0xD9))
    cols = Pair{String,Any}["date" => collect(Date, x["dates"]), "strategy" => collect(Float64, worth)]
    compare === nothing || push!(cols, "compare" => collect(Float64, compare["worth"]))
    ext && push!(cols, "invested" => collect(Float64, dash.invested))
    return RFrame(cols...)
end

function _panel_drawdown(c, cell, x, dash)
    col = c.col
    xs = Float64[to_days(d) for d in x["dates"]]
    dd = x["drawdowns"] .* 100
    lo, hi = _r_range(minimum(-dd) * 1.1, 0.0)
    p = _Panel(cell..., xs[1], xs[end], lo, hi)
    yt, yl = _yaxis(lo, hi)
    _frame!(c, p; title = dash.external_flows ? "Drawdown-Analyse (zeitgewichtet)" : "Drawdown-Analyse",
            ylabel = "Drawdown (%)", yticks = yt, ylabels = yl, xticks = _date_ticks(xs[1], xs[end]))
    dx, dy = _decimate(xs, -dd)
    _area!(c, p, dx, dy, 0.0, _alpha(col["negative"], 0x40))
    _polyline!(c, p, dx, dy; color = _col(col["negative"]), width = 2)
    max_dd = _dash_max(dd)
    _line!(c, p.x0, _py(p, -max_dd), p.x0 + p.w, _py(p, -max_dd); color = _col(col["negative"]), width = 1.5, dash = "6,4")
    _text!(c, p.x0 + 4, _py(p, -max_dd) - 9, r_sprintf("Max.: %.1f%%", max_dd); color = _col(col["negative"]), weight = "bold",
           bg = _alpha(col["background"], 0xD9))
    return RFrame("date" => collect(Date, x["dates"]), "drawdown" => collect(Float64, x["drawdowns"]))
end

function _panel_distribution(c, cell, x, dash)
    col = c.col
    if length(dash.returns) < 3
        p = _Panel(cell..., 0, 1, 0, 1)
        _empty_panel!(c, p, "Verteilung der Tagesrenditen")
        return RFrame("return" => Float64[])
    end
    # seit 1.7.0 im Kern (dsh_daily_pct, dsh_distribution): Renditen in Prozent, Klassen wie hist() (rechts
    # geschlossen, seit 1.6.4 mit der Toleranz von hist.default), Mittel, Standardabweichung, Normaldichte über
    # 100 Stützstellen wie seq() mit der Klassenbreite der Balken (bis 1.6.3 (hi - lo) / 50)
    n = length(dash.returns)
    x_o8 = collect(Float64, dash.returns); o8 = Vector{Float64}(undef, n + 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_daily_pct(x_o8, length(x_o8), Float64(n), o8, length(o8)))
    rets = o8[1:n]
    br = collect(Float64, r_pretty(o8[n+1], o8[n+2], 50; min_n = 1))
    nb = length(br)
    nbe = max(nb, 2)
    x_o9 = collect(Float64, [rets; br]); o9 = Vector{Float64}(undef, 2nbe + 203)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_distribution(x_o9, length(x_o9), Float64(n), Float64(nb), o9,
                                                        length(o9)))
    br = o9[5:4+nbe]
    counts = Int[Int(v) for v in o9[5+nbe:3+2nbe]]
    ymax = maximum(counts) * 1.04
    p = _Panel(cell..., br[1], br[end], 0.0, ymax)
    yt, yl = _yaxis(0.0, maximum(counts))
    xt = r_pretty(br[1], br[end])
    _frame!(c, p; title = "Verteilung der Tagesrenditen", xlabel = "Tagesrendite (%)", ylabel = "Häufigkeit",
            yticks = yt, ylabels = yl, xticks = [(t, r_format1(t)) for t in xt if br[1] <= t <= br[end]], grid = false)
    f = _alpha(col["primary"], 0x80)
    for j in eachindex(counts)
        counts[j] == 0 && continue
        x0 = _px(p, br[j]); x1 = _px(p, br[j+1])
        _svg!(c, "<rect x=\"$(_c(x0))\" y=\"$(_c(_py(p, counts[j])))\" width=\"$(_c(x1 - x0))\" height=\"$(_c(_py(p, 0) - _py(p, counts[j])))\" " *
                 "fill=\"$(_svgcol(f))\" fill-opacity=\"$(_svgop(f))\" stroke=\"$(_col(col["primary"]))\" stroke-width=\"0.6\"/>")
    end
    mu, sd = o9[1], o9[2]
    o9[3] == 1 && _polyline!(c, p, o9[2nbe+4:2nbe+103], o9[2nbe+104:2nbe+203]; color = _col(col["secondary"]), width = 2, dash = "6,4")
    _line!(c, _px(p, mu), p.y0, _px(p, mu), p.y0 + p.h; color = _col(col["positive"]), width = 2, dash = "6,4")
    st = x["statistics"]
    lines_ = [r_sprintf("Mittel: %.2f%%", mu), r_sprintf("Std.-Abw.: %.2f%%", sd), r_sprintf("Schiefe: %.2f", st["skewness"]),
              r_sprintf("Wölbung: %.2f", st["kurtosis"])]
    for (i, t) in enumerate(lines_)
        _text!(c, p.x0 + p.w - 6, p.y0 + 12 + 14 * (i - 1), t; size = 10, color = _col(col["primary"]), anchor = "end",
               bg = _alpha(col["background"], 0xD9))
    end
    return RFrame("return" => collect(Float64, dash.returns))
end

function _panel_rolling(c, cell, x, dash, rolling_window = 1)
    col = c.col
    rr = _rolling_returns(x, rolling_window)
    if rr.values === nothing
        _empty_panel!(c, _Panel(cell..., 0, 1, 0, 1), "Rollierende Renditen (annualisiert)")
        return RFrame("date" => Date[], "return_pct" => Float64[])
    end
    xs = Float64[to_days(d) for d in x["dates"]]
    rd = xs[rr.idx]; vals = rr.values
    ext = dash.external_flows
    cagr_pct = (ext ? x["ttwror"] : x["cagr"]) * 100
    fv = filter(isfinite, [vals; isfinite(cagr_pct) ? cagr_pct : Float64[]; 0.0])
    lo, hi = _r_range(minimum(fv), maximum(fv))
    p = _Panel(cell..., xs[1], xs[end], lo, hi)
    yt, yl = _yaxis(lo, hi)
    _frame!(c, p; title = rr.title, ylabel = "Rendite p. a. (%)",
            yticks = yt, ylabels = yl, xticks = _date_ticks(xs[1], xs[end]))
    _line!(c, p.x0, _py(p, 0), p.x0 + p.w, _py(p, 0); color = _col(col["neutral"]), dash = "6,4")
    lx, pos, neg = _sign_lines(rd, vals)
    _polyline!(c, p, _decimate(lx, pos)...; color = _col(col["positive"]), width = 1.5)
    _polyline!(c, p, _decimate(lx, neg)...; color = _col(col["negative"]), width = 1.5)
    if isfinite(cagr_pct)
        _line!(c, p.x0, _py(p, cagr_pct), p.x0 + p.w, _py(p, cagr_pct); color = _col(col["primary"]), width = 1.5, dash = "6,4")
        _text!(c, p.x0 + 4, _py(p, cagr_pct) - 9, r_sprintf(ext ? "TTWROR: %.1f%%" : "CAGR: %.1f%%", cagr_pct); size = 10,
               color = _col(col["primary"]), weight = "bold", bg = _alpha(col["background"], 0xD9))
    end
    return RFrame("date" => collect(Date, x["dates"][rr.idx]), "return_pct" => collect(Float64, vals))
end

function _panel_monthly(c, cell, x)
    col = c.col
    years, mat = _monthly_matrix(x)
    ny = length(years)
    p = _Panel(cell..., 0.5, 12.5, 0.5, ny + 0.5)
    _title!(c, p, "Monatsrenditen (%)")
    # seit 1.6.4 wie R's image(breaks = seq(-10, 10, length.out = 21)) mit colorRampPalette(c(negative, "white",
    # positive))(20): Klassen rechts geschlossen (.bincode), Farben abgeschnitten
    # (bis 1.6.3 floor-Klassen und gerundete Farben, jede ganze Zahl eine Stufe höher)
    pal = _r_ramp_rgb([_col2rgba(col["negative"]), (1.0, 1.0, 1.0), _col2rgba(col["positive"])], 20)
    hbr = collect(-10.0:1.0:10.0)
    heat(v) = pal[clamp(searchsortedfirst(hbr, clamp(v, -10.0, 10.0)) - 1, 1, 20)]
    cw = p.w / 12; ch = p.h / max(ny, 1)
    ry = Int[]; rm = Int[]; rv = Float64[]
    for i in 1:ny, j in 1:12
        v = mat[i, j]
        isnan(v) && continue
        push!(ry, parse(Int, years[i])); push!(rm, j); push!(rv, v)
        x0 = p.x0 + (j - 1) * cw; y0 = p.y0 + p.h - i * ch
        _rect!(c, x0, y0, cw, ch; fill = heat(v))
        ch >= 9 && _text!(c, x0 + cw / 2, y0 + ch / 2, r_sprintf("%.1f", v); size = min(9, ch * 0.7), anchor = "middle",
                          color = abs(v) > 5 ? "white" : "black")
    end
    _rect!(c, p.x0, p.y0, p.w, p.h; stroke = "#CED4DA", sw = 0.8)
    for j in 1:12
        _text!(c, p.x0 + (j - 0.5) * cw, p.y0 + p.h + 8, _MONATE_KURZ[j]; size = 9, color = "#495057", anchor = "end", rot = -90)
    end
    step = max(1, cld(ny, 12))
    for i in 1:step:ny
        _text!(c, p.x0 - 6, p.y0 + p.h - (i - 0.5) * ch, years[i]; size = 9, color = "#495057", anchor = "end")
    end
    _text!(c, p.x0 + p.w / 2, p.y0 + p.h + 40, "Monat"; size = 11, color = "#495057", anchor = "middle")
    _text!(c, p.x0 - 44, p.y0 + p.h / 2, "Jahr"; size = 11, color = "#495057", anchor = "middle", rot = -90)
    return RFrame("year" => ry, "month" => rm, "return_pct" => rv)
end

function _panel_stats(c, cell, x, compare)
    col = c.col
    p = _Panel(cell..., 0, 1, 0, 1)
    _title!(c, p, "Kennzahlen")
    secs = _stats_sections(x, compare)
    nl(g) = sum(1 + 0.85 * length(last(s)) + 0.5 for s in g)
    two = nl(secs) > 16
    groups = two ? [secs[1:cld(length(secs), 2)], secs[cld(length(secs), 2)+1:end]] : [secs]
    lh = min(0.88 / maximum(nl(g) for g in groups), 0.07) * p.h
    for (k, g) in enumerate(groups)
        x0 = p.x0 + (0.05 + (k - 1) * 0.46) * p.w; yy = p.y0 + 0.05 * p.h
        for (s, ls) in g
            _text!(c, x0, yy + 0.5 * lh, s; size = 12, color = _col(col["primary"]), weight = "bold")
            yy += lh
            for v in ls
                _text!(c, x0 + 0.03 * p.w, yy + 0.425 * lh, v; size = 10.5, color = _col(col["neutral"]))
                yy += 0.85 * lh
            end
            yy += 0.5 * lh
        end
    end
    _rect!(c, p.x0 + 0.02 * p.w, p.y0 + 0.02 * p.h, 0.96 * p.w, 0.96 * p.h; stroke = _col(col["grid"]), sw = 2)
    sec = String[]; lab = String[]; val = String[]
    for (s, ls) in secs, v in ls
        k = findfirst(": ", v)
        push!(sec, s)
        push!(lab, k === nothing ? v : v[1:prevind(v, first(k))])
        push!(val, k === nothing ? "" : v[nextind(v, last(k)):end])
    end
    return RFrame("section" => sec, "label" => lab, "value" => val)
end

function _panel_correlation(c, cell, x, compare)
    col = c.col
    r = _correlation(x, compare)
    if r === nothing
        _empty_panel!(c, _Panel(cell..., 0, 1, 0, 1), "Rollierende Korrelation")
        return RFrame("date" => Date[], "correlation" => Float64[])
    end
    xs = Float64[to_days(d) for d in x["dates"]]
    lo, hi = _r_range(-1.0, 1.0)
    p = _Panel(cell..., xs[1], xs[end], lo, hi)
    yt, yl = _yaxis(-1.0, 1.0)
    _frame!(c, p; title = "Rollierende Korrelation ($(r.k) Tage)", ylabel = "Korrelation", yticks = yt, ylabels = yl,
            xticks = _date_ticks(xs[1], xs[end]))
    _line!(c, p.x0, _py(p, 0), p.x0 + p.w, _py(p, 0); color = _col(col["neutral"]), dash = "6,4")
    _polyline!(c, p, _decimate(Float64[to_days(d) for d in r.dates], r.rho)...; color = _col(col["primary"]), width = 1.5)
    ra = r.rho_all
    if isfinite(ra)
        _line!(c, p.x0, _py(p, ra), p.x0 + p.w, _py(p, ra); color = _col(col["secondary"]), width = 1.5, dash = "6,4")
        _text!(c, p.x0 + 4, _py(p, ra) + (ra > 0.8 ? 9 : -9), r_sprintf("Gesamt: %.2f", ra); size = 10,
               color = _col(col["secondary"]), weight = "bold", bg = _alpha(col["background"], 0xD9))
    end
    return RFrame("date" => collect(Date, r.dates), "correlation" => collect(Float64, r.rho))
end

function _panel_comparison(c, cell, x, compare)
    col = c.col
    p = _Panel(cell..., 0, 1, 0, 1)
    _title!(c, p, "Strategievergleich")
    rows = _comparison_rows(x, compare, col)
    X(f) = p.x0 + f * p.w; Y(f) = p.y0 + (1 - f) * p.h
    _text!(c, X(0.35), Y(0.88), "Strategie 1"; color = _col(col["primary"]), weight = "bold", anchor = "end")
    _text!(c, X(0.65), Y(0.88), "Strategie 2"; color = _col(col["secondary"]), weight = "bold", anchor = "end")
    _text!(c, X(0.95), Y(0.88), "Differenz"; color = _col(col["neutral"]), weight = "bold", anchor = "end")
    for (i, r) in enumerate(rows)
        yy = 0.70 - (0.70 - 0.16) * (i - 1) / max(length(rows) - 1, 1)
        _text!(c, X(0.05), Y(yy), r.metric; weight = "bold")
        _text!(c, X(0.35), Y(yy), r.v1; color = _col(col["primary"]), anchor = "end")
        _text!(c, X(0.65), Y(yy), r.v2; color = _col(col["secondary"]), anchor = "end")
        _text!(c, X(0.95), Y(yy), r.diff; color = _col(r.diff_col), weight = "bold", anchor = "end")
    end
    _rect!(c, X(0.02), Y(0.98), 0.96 * p.w, 0.96 * p.h; stroke = _col(col["grid"]), sw = 2)
    return RFrame("label" => String[r.metric for r in rows], "value" => String[r.v1 for r in rows],
                  "compare" => String[r.v2 for r in rows], "diff" => String[r.diff for r in rows])
end

"""
    plot_dashboard(x; style = ("full", "compact", "custom"), panels = nothing, compare = nothing,
                   colors = nothing, width = 1400, height = nothing, file = nothing, rolling_window = 1)

Mehrteiliges Dashboard wie R's `plot.SimLevResult` als SVG ([`SimLevPlot`](@ref)). Unbekannte Schlüsselwörter
sind seit 1.6.4 ein Fehler (wie in R; bis 1.6.3 eine Warnung). Auch über `r_plot(x; ...)`.

# Argumente
- `x`: Ergebnis von `simulation()`.
- `style`: `"full"` (alle Panels), `"compact"` (4 Kern-Panels) oder `"custom"` (Panels aus `panels`).
- `panels`: Namen der Panels (eindeutige Abkürzungen erlaubt); nur mit `style = "custom"`.
- `compare`: zweites Ergebnis von `simulation()` über dieselben Tage (`nothing` = kein Vergleich).
- `colors`: benannte Liste eigener Farben (R-Farbname oder Hex-Code; Farbnummer als Text nur aus ASCII-Ziffern,
  z. B. `"3"`, seit 1.6.4 nicht `"3.0"`/`"0x1"`); nicht genannte aus dem Standard.
- `width`, `height`: Größe in Pixeln, je 300 bis 10000 (Standard 1400 und 10/14 bzw. 8/12 der Breite).
- `file`: zusätzlich als SVG-Datei speichern (nur Endung `.svg`); ohne `file` wird nichts geschrieben.
- `rolling_window`: Fenster der rollierenden Renditen in Jahren (Zahl > 0, Standard 1; seit 1.7.0, bis 1.6.6 fest
  bis zu 30 Zeilen): `round(365.25 * rolling_window)` Kalendertage, der Wert einer Zeile ist die Rendite seit der
  letzten Zeile, die so viele Tage oder mehr zurückliegt; ist der Zeitraum kürzer, zeigt das Feld „Zu wenige Daten“.

`data` des Ergebnisses enthält je gezeichnetem Panel (Zeichenreihenfolge) ein `RFrame`:
`performance` (`date`, `strategy`, ggf. `compare`, `invested`), `drawdown` (`date`,
`drawdown`), `distribution` (`return`), `rolling` (`date`, `return_pct`), `monthly`
(`year`, `month`, `return_pct`), `stats` (`section`, `label`, `value`), `correlation`
(`date`, `correlation`), `comparison` (`label`, `value`, `compare`, `diff`).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:729), "etf" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, 730)))
r = simulation(d, create_strategy(etf = asset_config("etf")))
p = plot_dashboard(r; style = "compact")
println(p)                       # SimLevPlot mit SVG; mit file = "….svg" speichern
```
"""
function plot_dashboard(x; style = ("full", "compact", "custom"), panels = nothing, compare = nothing,
                        colors = nothing, width = 1400, height = nothing, file = nothing, rolling_window = 1, kwargs...)
    SimLev.chk_dots(collect(keys(kwargs)), String[], "plot.SimLevResult")   # seit 1.6.4 (bis 1.6.3 Warnung)
    # seit 1.6.4: x Ergebnis von simulation(), Größe 300 bis 10000 Pixel = 3 bis 100 Zoll
    x isa SimLevResult || SimLev.chk_stop("klasse", "plot_dashboard", "x", "simulation()")
    width = SimLev.chk_num1(width, "plot_dashboard", "width"; lo = 300, hi = 10000)
    height = SimLev.chk_num1(height, "plot_dashboard", "height"; lo = 300, hi = 10000, null_ok = true)
    rolling_window = SimLev.chk_num1(rolling_window, "plot.SimLevResult", "rolling_window"; lo = 0, lo_open = true)   # seit 1.7.0
    file === nothing || _check_svg_file(file, "plot_dashboard")
    style = try                                                # seit 1.6.5: Paketmeldung
        _match_arg(style, ("full", "compact", "custom"))
    catch e
        e isa InterruptException && rethrow()
        SimLev.chk_stop("auswahl", "plot.SimLevResult", "style", "\"full\", \"compact\", \"custom\"")
    end
    panels_given = panels !== nothing
    pv = panels === nothing ? collect(_DEFAULT_PANELS) : panels isa AbstractString ? [panels] : panels
    if !(pv isa Union{AbstractVector,Tuple}) || isempty(pv) || !all(p -> p isa AbstractString, pv)
        chk_stop("c.m_plot_simlevresult", join(("\"$p\"" for p in _ALL_PANELS), ", "))   # seit 1.6.4 ohne Wert
    end
    pm = [_pmatch(String(p), _ALL_PANELS) for p in pv]
    if any(isnothing, pm)
        error(chk_msg("c.m_plot_simlevresult_2", join(("\"$p\"" for (p, i) in zip(pv, pm) if i === nothing), ", "), join(("\"$p\"" for p in _ALL_PANELS), ", ")))
    end
    panels = unique([_ALL_PANELS[i] for i in pm])
    panels_given && style != "custom" && @warn chk_msg("c.m_plot_simlevresult_3", style)
    col = _check_colors(colors)
    if compare !== nothing && (!inherits(compare, "SimLevResult") || length(compare["worth"]) != length(x["worth"]))
        # seit 1.6.4 ohne Klasse der Eingabe
        inherits(compare, "SimLevResult") || chk_stop("c.m_plot_dashboard")
        chk_stop("m.plot_dashboard", length(compare["worth"]), length(x["worth"]))
    end
    compare === nothing || _pruef_compare_tage(compare, x)   # seit 1.7.0: auch dieselben Daten (bis 1.6.6 nur die Zahl)
    skipped = String[]
    if style == "custom" && compare === nothing && any(p -> p in ("correlation", "comparison"), panels)
        skipped = [p for p in panels if p in ("correlation", "comparison")]
        @warn chk_msg("c.m_alpha_col", join(("\"$p\"" for p in skipped), ", "), length(skipped) > 1 ? "benötigen" : "benötigt")
        panels = [p for p in panels if !(p in skipped)]
    end
    local selected, layout
    if style == "full"
        selected = compare !== nothing ? ["performance", "drawdown", "distribution", "rolling", "monthly", "correlation", "stats", "comparison"] :
                   collect(_DEFAULT_PANELS)
        layout = permutedims(reshape(collect(1:length(selected)), 2, :))
    elseif style == "compact"
        selected = ["performance", "drawdown", "distribution", "stats"]
        layout = [1 2; 3 4]
    else
        selected = panels
        layout = isempty(panels) ? fill(1, 1, 1) : _dash_custom_layout(length(panels))
    end
    nr, nc = size(layout)
    W = Float64(width)
    H = height === nothing ? (nr >= 3 ? W * 10 / 14 : W * 8 / 12) : Float64(height)
    io = IOBuffer()
    c = _Canvas(io, col)
    bg = _col2rgba(col["background"])
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$(round(Int, W))\" height=\"$(round(Int, H))\" ",
          "viewBox=\"0 0 $(round(Int, W)) $(round(Int, H))\" font-family=\"Helvetica, Arial, sans-serif\">\n")
    _rect!(c, 0, 0, W, H; fill = _svgcol(bg))
    cw = W / nc; chh = H / nr
    function cell_of(slot)
        idx = findall(==(slot), layout)
        r0 = minimum(i[1] for i in idx); r1 = maximum(i[1] for i in idx)
        c0 = minimum(i[2] for i in idx); c1 = maximum(i[2] for i in idx)
        return ((c0 - 1) * cw + 80, (r0 - 1) * chh + 40, (c1 - c0 + 1) * cw - 130, (r1 - r0 + 1) * chh - 95)
    end
    data = RList()
    if isempty(selected)
        _text!(c, W / 2, H / 2 - 8, "Keine zeichenbaren Panels:"; size = 13, color = _col(col["neutral"]), anchor = "middle")
        _text!(c, W / 2, H / 2 + 10, "$(join(skipped, ", ")) ohne Vergleichsergebnis (compare)"; size = 13,
               color = _col(col["neutral"]), anchor = "middle")
    else
        dash = _dashboard_returns(x)
        order = [p for p in _ALL_PANELS if p in selected]
        for (slot, pn) in enumerate(order)
            cell = cell_of(slot)
            pn == "performance" && (data[pn] = _panel_performance(c, cell, x, compare, dash))
            pn == "drawdown" && (data[pn] = _panel_drawdown(c, cell, x, dash))
            pn == "distribution" && (data[pn] = _panel_distribution(c, cell, x, dash))
            pn == "rolling" && (data[pn] = _panel_rolling(c, cell, x, dash, rolling_window))
            pn == "monthly" && (data[pn] = _panel_monthly(c, cell, x))
            pn == "stats" && (data[pn] = _panel_stats(c, cell, x, compare))
            pn == "correlation" && (data[pn] = _panel_correlation(c, cell, x, compare))   # nur mit compare ausgewählt
            pn == "comparison" && (data[pn] = _panel_comparison(c, cell, x, compare))
        end
    end
    print(io, "</svg>\n")
    d = SimLevPlot(String(take!(io)), data, x, "SimLevResult")
    file === nothing || _write_svg(file, d, "plot_dashboard")
    return d
end

"""
    export_dashboard(x, filename = "dashboard.svg"; width = 14, height = 10, kwargs...)

Speichert das Dashboard als SVG-Datei (Größe in Zoll, 100 px je Zoll; nur Endung `.svg`).

Methoden und Export-Funktionen für `"SimLevResult"`-Objekte, die von `simulation` zurückgegeben werden.

`plot` erstellt ein mehrteiliges Dashboard-Layout mit wählbaren Panels (Wertentwicklung, Drawdown,
Renditeverteilung, rollierende Renditen, Monatsrenditen-Heatmap, Kennzahlen, Korrelation, Strategievergleich).
Korrelation und Strategievergleich gibt es nur mit `compare`.

`export_dashboard` speichert das Dashboard als SVG-Datei (in R als PDF).

`print` gibt die wichtigsten Kennzahlen und ggf. die Steuerzusammenfassung auf der Konsole aus. `summary`
liefert eine Liste der Klasse `"summary.SimLevResult"` und druckt nicht selbst; ihre Methode `print` zeigt die
kompakte Kennzahlentabelle (in der Konsole erscheint sie bei `summary(x)` wie bisher, bei `s <- summary(x)`
erst mit `print(s)` bzw. `s`).

# Argumente
- `x`: Ein `"SimLevResult"`-Objekt (bei `print.summary.SimLevResult`: das Ergebnis von `summary`).
- `filename`: Character. Pfad der Ausgabedatei (Endung `.svg`). Standard: `"dashboard.svg"`.
- `width`: Numerisch. Breite in Zoll. Standard: `14`.
- `height`: Numerisch. Höhe in Zoll. Standard: `10`.
- `kwargs...`: Für `plot`, `print`, `summary`: wird ignoriert. Für `export_dashboard`: wird an
  `plot.SimLevResult` weitergeleitet.

# Rückgabe
- `plot.SimLevResult`: Unsichtbar `nothing` (Seiteneffekt: Plot).

- `print.SimLevResult`: Unsichtbar `x`.

- `summary.SimLevResult`: Sichtbar eine Liste der Klasse `"summary.SimLevResult"` mit `n_days`, `n_years`,
  `start_value` (Depotwert am Starttag in EUR, nach Kaufkosten und mit der Sparrate des Starttags; Ausgabe
  „Depotwert Starttag“), `start_capital` (Startkapital in EUR: Argument `start_value` von `simulation`,
  berechnet als `invested[1]` minus Einzahlungen des Starttags; `NA` ohne `invested`), `end_value`, `invested`
  (EUR; Startwert plus Einzahlungen, brutto), `total_return_twr` (zeitgewichtete Gesamtrendite: mit Sparplan
  letzter Wert von `twr_index` minus 1, sonst Endwert / `invested[1]` - 1, also Bezug Startkapital plus Rate des
  Starttags brutto; seit 1.6.5 zählen die Kaufkosten am Starttag mit), `return_on_invested`
  ((Endwert - Eingezahlt) / Eingezahlt), `total_return` (gleichwertiger Alias für `total_return_twr`), `cagr`,
  `ttwror` (Anteile; mit Sparplan ist `cagr` geldgewichtet), den Kennzahlen aus `statistics` (`sharpe`,
  `sortino`, `calmar`, `omega`, `gain_to_pain`, `serenity`, `martin_ratio`, `max_drawdown`,
  `average_drawdown`, `ulcer_index`, `longest_drawdown`, `avg_recovery_time`) sowie `statistics`, `tax_report`
  (einschließlich `open_tax_debt`, mit `tax = tax_profile()` `next_year`, mit
  `income_tariff(taxable_income)` `tariff_years`), `undefined_metrics` (Ursachen nicht definierter Kennzahlen, siehe `simulation`) und
  `external_flows`.

- `print.summary.SimLevResult`: Unsichtbar `x`; gibt die kompakte Zusammenfassung aus (nicht definierte
  Kennzahlen als „nicht definiert (Ursache)“).

- `export_dashboard`: Unsichtbar `nothing` (die SVG-Datei wird geschrieben; seit 1.6.4 werden `x`, `filename`,
  `width` und `height` (Zahlen von 3 bis 100 Zoll) und die weiteren Argumente vor dem Zeichnen geprüft).

# Details
Die Kennzahlen des Dashboards entsprechen `x["statistics"]`: Die Sharpe Ratio ist `statistics["sharpe"]` (mit
dem in `simulation` gewählten `risk_free`), die annualisierte Volatilität `statistics["sd"]` mal Wurzel der
tatsächlichen Beobachtungen je Jahr (ohne aufgefüllte Tage, also rund 252 bei Handelstagsdaten und 365 bei
Kalenderdaten). Alle Renditen sind um Einzahlungen (Sparplan) bereinigt: Die Verteilungsgrafik zeigt einfache
Tagesrenditen in Prozent ohne aufgefüllte (LOCF-)Tage, die rollierenden Renditen werden kalendergenau
annualisiert (Exponent 365,25 / Kalendertage des Fensters), die Monats-Heatmap zeigt Monatsrenditen von
Monatsende zu Monatsende (erster Monat ab dem Starttag) in Prozent; die Farbskala reicht von -10 bis +10
Prozent, stärkere Monate erhalten die Randfarbe (der Wert steht im Feld). Beträge werden in EUR beschriftet
(Wertachse in Tsd. bzw. Mio., Einheit im Achsentitel; Endwert-Label mit drei gültigen Stellen,
Kennzahlentabelle mit vollen Beträgen auf zwei Nachkommastellen). Die Ränder richten sich nach der Breite der
Beschriftungen; Kennzahlentabelle und Strategievergleich verkleinern bei wenig Platz die Schrift (die
Kennzahlen ggf. in zwei Spalten). Im Strategievergleich ist die Differenz Strategie 1 minus Strategie 2 grün,
wenn Strategie 1 besser ist (bei Max. DD und Volatilität also kleiner), rot, wenn sie schlechter ist, und grau
bei Gleichstand (auf zwei Nachkommastellen). Bei sehr kurzen Ergebnissen zeigen Panels ohne ausreichende Daten
den Hinweis „Zu wenige Daten".

**Sparplan (Einzahlungen, `x["external_flows"] = true`).** Die Wertgrafik zeigt weiterhin den Depotwert
`x["worth"]` und zusätzlich die Summe der Einzahlungen (Startwert plus Sparraten, `x["invested"]`) als
gepunktete Linie. Drawdown-Grafik und Drawdown-Kennzahlen beruhen auf `x["drawdowns"]`, also nach
`dca_plan(drawdown)` im Standard auf dem zeitgewichteten Wertindex `x["twr_index"]`, mit `"worth"` auf dem
Depotwert `x["worth"]`, die CAGR ist geldgewichtet (interner Zinsfuß) und so beschriftet; die
Gesamtrendite im Kennzahlen-Panel und im Vergleich ist zeitgewichtet, die Referenzlinie der rollierenden
Renditen zeigt die TTWROR. `print` und `summary` kennzeichnen die CAGR als geldgewichtet, TTWROR,
Gesamtrendite und Drawdowns als zeitgewichtet, nennen die eingezahlte Summe und weisen darauf hin, dass
Calmar, Serenity und Martin Ratio dann mit der TTWROR rechnen. Ohne Einzahlungen bleiben Grafik und Ausgabe
unverändert.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 500
d = RFrame("date" => Date(2021, 1, 1) .+ Day.(0:n-1))
d["ETF"] = 100 .* cumprod(1 .+ 4e-4 .+ 0.012 .* randn(rng, n))
res = simulation(d, create_strategy(ETF = asset_config("etf")))
export_dashboard(res, joinpath(mktempdir(), "bericht.svg"))
```
"""
function export_dashboard(x, filename_pos = "dashboard.svg"; filename = filename_pos, width = 14, height = 10, kwargs...)
    # seit 1.6.4: Prüfung vor dem Zeichnen; kwargs nur Argumente von plot.SimLevResult
    fn = "export_dashboard"
    x isa SimLevResult || SimLev.chk_stop("klasse", fn, "x", "simulation()")
    filename = SimLev.chk_name1(filename, fn, "filename")
    width = SimLev.chk_num1(width, fn, "width"; lo = 3, hi = 100)
    height = SimLev.chk_num1(height, fn, "height"; lo = 3, hi = 100)
    SimLev.chk_dots(collect(keys(kwargs)), ["style", "panels", "compare", "colors", "rolling_window"], fn)
    dn = dirname(filename)                                     # seit 1.6.5: Ordner vorab prüfen
    isdir(isempty(dn) ? "." : dn) || SimLev.chk_stop("c.dash_ordner", fn, isempty(dn) ? "." : dn)
    _check_svg_file(filename, "export_dashboard")
    d = plot_dashboard(x; width = width * 100, height = height * 100, kwargs...)
    _write_svg(filename, d, "export_dashboard")
    _message("export_dashboard: Dashboard gespeichert in $filename")
    return nothing
end
