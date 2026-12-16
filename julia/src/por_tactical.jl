# Tactical – taktische Allokation über zeitvariable Zielgewichte (r/R/tak_tactical.R)
#
# Gewichts-Erzeuger (liefern ein `SimLevWeights`: `RFrame` mit `date` und je
# Anlage einer Spalte Zielgewicht, Klasse `["SimLevWeights", "data.frame"]`,
# Attribute in `attrs(w)`):
#   tactical_rules()          geordnete Bedingungen → Zielportfolio, Rückfall
#   tactical_rotation()       Momentum-Rotation: Top-N, Dual Momentum, Canary-Schutz
#   tactical_target_volatility()       Zielvolatilität (Moreira & Muir 2017)
#   tactical_conditional_volatility()  nur in extremen Volatilitätsphasen skalieren
#   tactical_glidepath()               Gewichte zeitlich zwischen zwei Allokationen
#   tactical_blend()           Kern-Satellit: Mischung mehrerer Gewichtsreihen
#   signal_state()            Kauf-/Verkaufssignale → dauerhafter Zustand
#   momentum_score()          Momentum-Score je Anlage
# Ausführung:
#   tactical_simulation()     übersetzt die Gewichte in event_col/event_weight
#                             von simulation()
#
# Bedingungen als Text in tactical_rules(): Ausdruck in R-Syntax, ausgewertet
# vom gemeinsamen Auswerter `SimLev.RExpr` (R's Vorrang einschließlich des
# schwach bindenden einstelligen `!`, dreiwertige NA-Logik, `%in%`, `%%`,
# Funktionen wie abs, sqrt, exp, log, round, is.na, ifelse, pmin, pmax …).
# Variablen: Spalten von `data`, danach `env` (Standard `Main`); unbekannte
# Funktionen werden in `env` gesucht.

"Gewichtsmatrix einer SimLevWeights (ohne `date`)."
_wmat(w::RFrame, cols = names(w)[2:end]) =
    isempty(cols) ? zeros(SimLev.nrow(w), 0) : reduce(hcat, [_num(w[c]) for c in cols])

"""
    _period_last(dates, every)

`.period_last`: Zeilennummern (1-basiert) der letzten Zeile jeder Periode
(`"day"`, `"week"` = ISO-Woche, `"month"`, `"quarter"`, `"year"`).
"""
function _period_last(dates, every)
    every in ("day", "week", "month", "quarter", "year") || chk_stop("b2b.m_period_last")
    d = dates isa AbstractVector{Date} ? dates : _to_date(dates, "date")
    # seit 1.7.0 im Kern (sl_kal_period_last, core/slc_gka_kal.cpp)
    SimLev.SLib.kal_period_last(Float64[Dates.value(z) - 719163 for z in d], every)
end

"`.hold_rows` auf einer Matrix: Werte an Entscheidungszeilen bis zur nächsten halten (davor NA; seit 1.7.0 im Kern)."
_hold_rows_m(n::Integer, rows, M::AbstractMatrix) =
    SimLev.SLib.kal_hold(Int(n), Float64[Float64(r) for r in rows], Matrix{Float64}(M))

# ═══════════════════════════════════════════════════════════════════════════
# print / plot
# ═══════════════════════════════════════════════════════════════════════════


"`print.SimLevWeights`: Mittel, Minimum, Maximum und letztes Gewicht in Prozent, Zahl der Wechsel."
function print_SimLevWeights(io::IO, x)
    cols = names(x)[2:end]
    W = _wmat(x, cols)
    nr = size(W, 1)
    ch = nr > 1 ? _rowsums(abs.(W[2:end, :] .- W[1:end-1, :])) .> 1e-9 : falses(0)
    src = get(SimLev.attrs(x), "source", nothing)
    dts = _to_date(x["date"], "date")
    fd(z) = z === missing ? "NA" : Dates.format(z, "yyyy-mm-dd")
    print(io, "SimLev-Zielgewichte ($(src === nothing ? "" : src)): $nr Tage, $(fd(dts[1])) bis $(fd(dts[nr])), $(count(ch)) Wechsel\n")
    cmin(c) = (v = W[:, c]; any(isnan, v) ? v[findfirst(isnan, v)] : minimum(v))
    cmax(c) = (v = W[:, c]; any(isnan, v) ? v[findfirst(isnan, v)] : maximum(v))
    m = vcat(reshape(_colmeans(W), 1, :), reshape([cmin(c) for c in 1:size(W, 2)], 1, :),
             reshape([cmax(c) for c in 1:size(W, 2)], 1, :), reshape(W[nr, :], 1, :))
    mr = reshape(Float64[Float64(v) for v in SimLev.RFmt.r_round(100 .* m, 1)], size(m))
    pm = SimLev.RFmt.print_matrix(NamedMat(mr; rownames = ["Mittel", "Min", "Max", "Zuletzt"], colnames = cols))
    print(io, _strip_nl(String(pm)), "\n")
    st = get(SimLev.attrs(x), "state", nothing)
    if st !== nothing
        print(io, _sprintf("\nVolatilitätsphasen (Anteil der Tage): niedrig %.0f %%, normal %.0f %%, hoch %.0f %%\n",
                           100 * _mean_lgl(st .== -1), 100 * _mean_lgl(st .== 0), 100 * _mean_lgl(st .== 1)))
    end
    nothing
end
print_SimLevWeights(x) = print_SimLevWeights(stdout, x)

# Grafik: Bausteine `_alloc_*` (Stil Allokationsgrafiken) in iau_svg.jl.

"""
    plot_SimLevWeights(x; file = nothing, width = 900, height = 420, main = "Zielgewichte")

`plot.SimLevWeights`: Zielgewichte als gestapelte Flächen über der Zeit (SVG).
Liefert `(svg, data)` mit `data["weights"]` (`date` und je Anlage eine Spalte);
über `r_plot` entsteht daraus ein `SimLevPlot`.
"""
function plot_SimLevWeights(x; file = nothing, width = 900, height = 420, main = "Zielgewichte")
    cols = names(x)[2:end]
    W = _wmat(x, cols)
    d = _to_date(x["date"], "date")
    t = Float64[_dnum(z) for z in d]
    L, R, T, B = 60.0, 140.0, 40.0, 40.0
    pw = width - L - R; ph = height - T - B
    t0, t1 = minimum(t), maximum(t)
    t1 == t0 && (t1 = t0 + 1)
    px(v) = L + pw * (v - t0) / (t1 - t0)
    py(v) = T + ph * (1 - v)
    cl = _alloc_ramp(length(cols))
    io = IOBuffer()
    println(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\">")
    println(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>")
    println(io, "<text x=\"$(L+pw/2)\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">$(_esc(main))</text>")
    cum = zeros(length(t))
    # seit 1.6.4 die Koordinatentexte zwischengespeichert: x einmal je Tag, y einmal je Höhe
    # (gleicher Text: dieselbe Rechnung)
    xs = [_alloc_c(px(t[i])) for i in eachindex(t)]
    yc = Dict{Float64,String}()
    ys(v) = get!(() -> _alloc_c(py(v)), yc, v)
    for j in eachindex(cols)
        lo = copy(cum)
        cum .+= Float64[isfinite(v) ? v : 0.0 for v in W[:, j]]
        up = join(("$(xs[i]),$(ys(cum[i]))" for i in eachindex(t)), " ")
        dn = join(("$(xs[i]),$(ys(lo[i]))" for i in reverse(eachindex(t))), " ")
        println(io, "<polygon points=\"$up $dn\" fill=\"$(cl[j])\" stroke=\"none\"/>")
    end
    for v in 0:0.25:1
        println(io, "<text x=\"$(L-6)\" y=\"$(_alloc_c(py(v)+4))\" text-anchor=\"end\" font-size=\"11\">$v</text>")
    end
    years = unique(Dates.year.(d))
    for y in years
        z = _dnum(Date(y, 1, 1))
        (z < t0 || z > t1) && continue
        println(io, "<text x=\"$(_alloc_c(px(z)))\" y=\"$(T+ph+16)\" text-anchor=\"middle\" font-size=\"11\">$y</text>")
    end
    println(io, "<text x=\"16\" y=\"$(T+ph/2)\" font-size=\"12\" transform=\"rotate(-90 16 $(T+ph/2))\" text-anchor=\"middle\">Gewicht</text>")
    for (j, c) in enumerate(cols)
        yy = T + (j - 1) * 18
        println(io, "<rect x=\"$(L+pw+12)\" y=\"$yy\" width=\"12\" height=\"12\" fill=\"$(cl[j])\"/>")
        println(io, "<text x=\"$(L+pw+30)\" y=\"$(yy+10)\" font-size=\"11\">$(_esc(c))</text>")
    end
    println(io, "</svg>")
    svg = String(take!(io))
    file === nothing || write(String(file), svg)
    # dargestellte Werte: Zielgewichte je Anlage (vor dem Stapeln, NA unverändert)
    data = SimLev.RList("weights" => SimLev.RFrame("date" => collect(Date, d),
                                                   (String(c) => W[:, j] for (j, c) in enumerate(cols))...))
    return (svg, data)
end
