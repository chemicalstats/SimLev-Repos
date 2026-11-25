# AnalysisTests – Gegenstück zu r/R/analysis_tests.R und python/simlev/analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer
module AnalysisTests

import ..SimLev
using ..SimLev: _AnaSvg, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_points, _ana_ramp, _ana_rect,
                _ana_svg_done
using Dates

export signal_analysis, sharpe_test, overfit_reality_check, sharpe_min_track_record, result_heatmap

const DA = SimLev.DeepAnalysis
const _NA = SimLev.NA

"`is.numeric(x) && is.null(dim(x))`."
# seit 1.6.7 nur Vektoren mit Zahlentyp (auch mit missing): ein Vector{Any} ist wie eine Liste in R und ein
# Objektfeld in Python keine Renditereihe (Meldung wie dort; 1.6.5 bis 1.6.6 als Zahlen gelesen)
_is_num_vector(x) = DA._isnum_el(x) ||
                    (x isa AbstractVector && nonmissingtype(eltype(x)) <: Real && !(nonmissingtype(eltype(x)) <: Bool))

"Periodenrenditen aus Ergebnis, data.frame oder Vektor (`.ret_from`): `RList(r, date)`."
function _ret_from(x, frequency, inflation = nothing)
    x = SimLev.as_rframe(x)
    _is_num_vector(x) && return SimLev.RList("r" => DA._f64(x isa AbstractVector ? x : [x]), "date" => nothing)
    s = DA._da_series(x, "x")
    inflation === nothing || (s = DA._da_deflate(s, inflation))
    if frequency == "day"
        keep = vcat(true, .!s.filled[2:end])
        d = s.date[keep]; v = s.value[keep]
    else
        e = SimLev.SLib.kal_period_last(Vector{Float64}(s.date), frequency)   # seit 1.6.7 im Kern
        d = s.date[e]; v = s.value[e]
    end
    SimLev.RList("r" => DA._ratio_m1(v), "date" => DA._dates(d[2:end]), "lvl" => v, "ldate" => DA._dates(d))
end

# ═══════════════════════════════════════════════════════════════════════════
# signal_analysis
# ═══════════════════════════════════════════════════════════════════════════

"`as.integer(x)` (Abschneiden; nothing/NA → nothing je Element)."
function _as_int(x)
    x === nothing && return nothing
    a = x isa Union{AbstractVector,Tuple} ? collect(x) : Any[x]
    Union{Nothing,Int}[(e isa Real && !(e isa Float64 && isnan(e))) ? Int(trunc(Float64(e))) : nothing for e in a]
end

"Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.6.7, research_vec op 60; Arten in core/research_core_impl.h)."
_oa_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(60, Float64[Float64(v) for v in x],
                                                            Float64[art; Float64[Float64(p) for p in par]], nout)

"""Bereiche wie `cutb()` in `signal_analysis` (seit 1.6.7 im Kern, research_vec op 60 Art 1: Grenzen aus wenigen Werten
bzw. Quantilen, erste -Inf, letzte Inf, Bereiche wie `cut(include.lowest = TRUE, right = FALSE)`) → (Codes 1-basiert,
0 = NA; Level wie `cut`)."""
function _cut_bins(v, k, br)
    vv = Float64[Float64(e) for e in v]
    bb = br === nothing ? Float64[] : Float64[Float64(e) for e in br]
    n = length(vv); nb = length(bb)
    o = _oa_rv(1, vcat(vv, bb), Float64[n, k, nb], 3 + 2 * n + nb)
    bk = o[3:(2 + Int(o[2]))]
    o[1] == 1 && SimLev.RStats.cut(vv, bk; include_lowest = true, right = false)   # Fehler von cut wie bisher
    _, lv = _factor_codes(SimLev.RStats.cut(Float64[], bk; include_lowest = true, right = false))   # Beschriftungen
    Int[Int(c) for c in o[(4 + n + nb):(3 + 2 * n + nb)]], lv
end
"Codes und Level eines Faktors aus `RStats.cut`."
function _factor_codes(res)
    if res isa Tuple && length(res) == 2
        return Int[c === missing || c === nothing ? 0 : Int(c) for c in res[1]], String.(res[2])
    elseif res isa SimLev.RVector
        lv = String.(get(res.attrs, "levels", String[]))
        return Int[c === missing || (c isa Float64 && isnan(c)) ? 0 : Int(c) for c in res.values], lv
    elseif res isa AbstractDict
        lv = String.(DA._rget(res, "levels"))
        return Int[c === missing ? 0 : Int(c) for c in DA._rget(res, "codes")], lv
    elseif hasproperty(res, :codes) && hasproperty(res, :levels)
        return Int[c === missing || c === nothing ? 0 : Int(c) for c in res.codes], String.(res.levels)
    end
    error(SimLev.chk_msg("m.factor_codes", typeof(res)))
end
"`cut(x, k, labels = FALSE)` → Codes 1..k."
_cut_n(x, k) = Float64.(SimLev.Dependence._cut_n(x, Int(k)))   # Hülle um sl_r_cut_n (wie dependence.jl)

# Langfristige Kovarianz mit Bartlett-Gewichten (R .sa_lrv, seit 1.6.5; seit 1.6.7 im Kern, research_vec op 11)
_sa_lrv(a, b, L) = SimLev.SignalsCore.research_vec(11, vcat(Float64.(vec(a)), Float64.(vec(b))), Float64[length(a), L], 1)[1]

const _ST_NAMES = ["n", "mean", "median", "win_rate", "sd", "t"]
# Verfahren des Spread-Tests (Code des Kerns sl_ana_bins) und Beschriftung im Druck (seit 1.6.7)
const _SA_TEST = Dict(0 => "keiner", 1 => "welch", 2 => "newey_west", 3 => "hansen_hodrick")
const _SA_TEST_TEXT = Dict("keiner" => "t", "welch" => "Welch-t", "newey_west" => "t nach Newey-West",
                           "hansen_hodrick" => "t nach Hansen-Hodrick")

"""Polynom-Kleinstquadrate wie `.sl_poly_fit` (R): Basis 1, z, ..., z^d mit
z = (x - mean(x)) / sd(x); r² = 1 - RSS/TSS (seit 1.6.7 im Kern, `sl_ana_polyfit`) → (Modell, R²)."""
function _poly_lm(df, degree)
    x = DA._f64(df["signal"]); y = DA._f64(df["forward"]); degree = Int(degree)
    coef, fitted, basis, r2, _, grad = SimLev.SLib.ana_polyfit(x, y, degree)
    nms = vcat(["(Intercept)"], degree >= 1 ? ["z"] : String[], ["z^$k" for k in 2:degree])
    # seit 1.6.7 degree = tatsächlicher Grad (höchste Potenz mit geschätztem Koeffizienten; bis 1.6.6 der verlangte)
    model = SimLev.RList("coefficients" => SimLev.RVector(coef; names = nms),
                         "fitted" => fitted, "degree" => grad,
                         "basis" => SimLev.RVector([basis[1], basis[2]]; names = ["center", "scale"]))
    model, r2
end

"""
    signal_analysis(data, signal, target; horizon = 21, step = nothing, bins = 5, breaks = nothing,
                    signal2 = nothing, bins2 = 3, splits = 1, degree = 2)

Signal-Analyse: Vorwärtsrenditen je Signalbereich.

Beantwortet die Frage "Wenn das Signal auf diesem Niveau steht, was passiert danach typischerweise?" -
unabhängig von einer konkreten Handelsregel. Für jeden Stichtag (Zeile 1, dann alle `step` Zeilen) wird die
Rendite der Zielreihe über die folgenden `horizon` Zeilen gemessen (P_t+h / P_t - 1, als Anteil) und nach dem
Signalwert am Stichtag in Bereiche eingeteilt (Regressogramm). Splits prüfen, ob der Zusammenhang über die
Zeit stabil ist. Das ist eine Beschreibung vergangener Muster, kein Nachweis einer handelbaren Überrendite.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date oder umwandelbar) und der Kursspalte `target`;
  optional Signalspalten. Die Zeilen werden nach Datum sortiert (Signalvektoren mit), bei doppeltem Datum gilt
  die letzte Zeile (mit Hinweis).
- `signal`: Spaltenname in `data` oder numerischer Vektor der Länge `nrow(data)`. Der Wert in Zeile t muss nur
  mit Daten bis einschließlich Zeile t berechnet sein (sonst Zukunftsinformation).
  Seit 1.6.4 keine Faktoren (Spalte oder Vektor).
- `target`: Name der Kursspalte (Niveaus, keine Renditen). Fehlende Kurse werden mit dem letzten bekannten
  Wert fortgeschrieben.
- `horizon`: Vorwärtshorizont in Zeilen der Daten (ganze Zahl von 1 bis `nrow(data) - 1`, Standard 21), z. B.
  21 Handelstage oder 30 Kalendertage.
  Seit 1.6.6: `horizon` und `step` zählen Handelstage der Zielreihe (Attribut `filled` von `data`,
  ohne `filled` die Regel der Indikatoren; Tage ohne Kurs zählen nicht), die Annualisierung kommt aus diesen Tagen;
  bis 1.6.5 Zeilen.
- `step`: Abstand der Stichtage in Zeilen. `nothing` (Standard) = `horizon`, die Vorwärtsrenditen überlappen
  dann nicht. Bei `step < horizon` überlappen sie: t-Werte, Standardfehler (`se`) und der Spread-Test rechnen dann
  seit 1.7.0 mit Hansen-Hodrick-Gewichten (alle Kreuzprodukte von Stichtagen im Abstand bis
  `ceiling(horizon / step) - 1` mit Gewicht 1; ist eine Varianz nicht positiv, mit Bartlett-Gewichten nach
  Newey-West) und p aus der Normalverteilung. Bis 1.6.6 immer Bartlett-Gewichte, die die Streuung überlappender
  Renditen unterschätzen (Fehlalarm in 12 bis 16 statt 5 % der Läufe).
- `bins`: Anzahl Bereiche nach Quantilen des Signals (ganze Zahl >= 2, Standard 5). Gleiche Quantilsgrenzen
  werden zusammengefasst (dann weniger Bereiche). Hat das Signal höchstens `bins` verschiedene Werte (z. B.
  0/1), erhält jeder Wert einen eigenen Bereich. Wird ignoriert, wenn `breaks` angegeben ist.
- `breaks`: Numerischer Vektor (mindestens 3) streng aufsteigender Bereichsgrenzen in der Einheit des Signals;
  `nothing` (Standard) = Quantile (`bins`). Die erste und letzte Grenze werden durch `-Inf` und `Inf` ersetzt;
  Bereiche sind links geschlossen, `[a, b)`.
- `signal2`, `bins2`: Optional zweites Signal (Spaltenname oder Vektor wie `signal`) und die Anzahl seiner
  Quantilsbereiche (Standard 3) für eine 2D-Tabelle. `nothing` (Standard) = keine 2D-Tabelle.
- `splits`: Anzahl gleich großer Gruppen aufeinanderfolgender Stichtage für die Stabilitätsprüfung (ganze
  Zahl, Standard 1 = keine Aufteilung).
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `degree`: Grad der Polynom-Regression `forward ~ poly(signal, degree)` (ganze Zahl, Standard 2; 0 = keine).
  Wird nur geschätzt, wenn es mehr als `degree + 1` verschiedene Signalwerte gibt.
  Seit 1.6.4 eine ganze Zahl ≥ 0.

# Rückgabe
Objekt der Klasse `SimLevSignalAnalysis`, eine Liste mit

- `bins`: Tabelle (RFrame) je (nicht leerem) Bereich: `bin` (Intervall als Text), `from`, `to` (kleinster und
  größter Signalwert im Bereich), `n`, `mean`, `median` (Vorwärtsrendite als Anteil), `win_rate` (Anteil
  positiver Renditen), `sd`, `t` (`mean / (sd / sqrt(n))`, bei `step < horizon` `mean / se`), `annualized`
  ((1 + mean)^ppy / horizon - 1, Anteil p. a.; `ppy` = Zeilen je Jahr, geschätzt als `(nrow(data) - 1)` /
  Zeitspanne in Jahren zu 365.25 Tagen) und seit 1.7.0 `se` (Standardfehler des Mittels zum Verfahren von `t`;
  Fehlerbalken von `plot()`).
- `overall`: benannter Vektor `n`, `mean`, `median`, `win_rate`, `sd`, `t` über alle Stichtage.
- `spread`: benannter Vektor `difference` (Mittel oberster minus unterster Bereich, Anteil), `t` und `p`
  (bei `step >= horizon` Welch-t-Test mit Freiheitsgraden nach Welch-Satterthwaite, bei `step < horizon` t mit
  Hansen-Hodrick-Varianz der Differenz und p aus der Normalverteilung, siehe `step`; `NA`, wenn einer der beiden
  Bereiche höchstens 2 Werte hat oder beide konstant sind).
- `test`: gerechnetes Verfahren des Spread-Tests (seit 1.7.0): `"welch"`, `"hansen_hodrick"`, `"newey_west"`
  (Rückfall) oder `"keiner"`; `print()` nennt es.
- `splits`: Matrix Bereiche x Zeitabschnitte mit der mittleren Vorwärtsrendite (Anteil), Spaltennamen
  "Jahr-Jahr"; `nothing` bei `splits = 1`.
- `table2d`: Liste mit `mean` (Matrix Bereich `signal` x Bereich `signal2`, mittlere Vorwärtsrendite als
  Anteil) und `n` (Häufigkeiten); `nothing` ohne `signal2`.
- `fit`: Liste mit `model` und `r_squared` (R^2 = 1 - RSS/TSS); `nothing` ohne Polynom-Glättung. `model` ist
  eine Liste mit `coefficients` (Basis 1, z, z^2, ... mit z = (signal - Mittel) / Standardabweichung),
  `fitted` (angepasste Werte), `degree` (seit 1.7.0 der tatsächliche Grad: fallen Terme wegen linearer
  Abhängigkeit aus, kommt eine Warnung, und `degree` und `r_squared` gehören zum kleineren Modell) und `basis`
  (`center`, `scale`); bis 0.10.0 war es ein `lm`-Objekt mit
  orthogonalen Polynomen (angepasste Werte und R^2 sind gleich).
- `data`: Tabelle (RFrame) der Stichtage mit `date`, `signal`, `forward` (Anteil), ggf. `signal2`, `bin`, ggf.
  `bin2`.
- `horizon`, `step`, `target`, `signal_name`: Einstellungen.

`print()` zeigt die Bereichstabelle in Prozent, `plot()` Balken je Bereich (mit +/- 2 Standardfehlern) und ein
Streudiagramm Signal gegen Vorwärtsrendite.

# Details
Eingabe ist ein Tabelle (RFrame) mit Datum, Kursspalte und Signal (Spalte oder Vektor). Stichtage mit
fehlendem Signal (bzw. fehlendem zweiten Signal) oder fehlender Vorwärtsrendite entfallen; es müssen
mindestens 20 Stichtage bleiben.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
p = d["aktien"]
d["mom"] = [i > 60 ? p[i] / p[i-60] - 1 : NaN for i in 1:n]   # 60-Tage-Rendite
sa = signal_analysis(d, "mom", "aktien"; horizon = 21, bins = 4, splits = 2)
println(sa["bins"])
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Zielreihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
"""
function signal_analysis(data, signal, target; horizon = 21, step = nothing, bins = 5, breaks = nothing,
                         signal2 = nothing, bins2 = 3, splits = 1, degree = 2)
    # seit 1.6.4 nur RFrame wie R data.frame (vorher NamedTuple/Dict umgewandelt)
    (data isa SimLev.RFrame && "date" in names(data)) ||
        DA._stop(SimLev.chk_msg("b2b.m_signal_analysis"))
    data["date"] isa SimLev.RFmt.RFactor && SimLev.chk_stop("spalte_faktor", "signal_analysis", "date")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    data = DA._as_frame(data)
    n = SimLev.nrow(data)
    d = DA._to_date_days(data["date"], "signal_analysis: data\$date")
    nms = names(data)
    function getcol(v, what, type = "logisch_oder_numerisch")
        if v isa AbstractString || (v isa AbstractVector && !isempty(v) && first(v) isa AbstractString)
            vl = v isa AbstractString ? [String(v)] : String.(v)
            (length(vl) != 1 || !(vl[1] in nms)) &&
                DA._stop(SimLev.chk_msg("b2b.m_getcol", what, vl[1], join(nms, ", ")))
            SimLev.chk_col_type(data, vl[1], "signal_analysis", type)   # seit 1.6.4 (vorher Text MethodError)
            return DA._as_numeric_col(data[vl[1]])
        end
        # seit 1.6.4: Vektoren nur numerisch oder logisch (keine Tabelle, Matrix oder Liste)
        numel(e) = e === missing || e isa Real
        ((v isa AbstractVector && all(numel, v)) || v isa Real) ||
            SimLev.chk_stop("e2.spalte_oder_vektor", "signal_analysis", what)
        a = v isa AbstractVector ? v : [v]
        length(a) != n && DA._stop(SimLev.chk_msg("m.getcol", what, length(a), n))
        DA._as_numeric_col(a)
    end
    sig = getcol(signal, "signal")
    target = SimLev.chk_scalar(target)
    target isa AbstractString || DA._stop(SimLev.chk_msg("b2b.m_getcol_2"))
    px = getcol(target, "target", "numerisch")
    s2all = signal2 !== nothing ? getcol(signal2, "signal2") : nothing
    fl = SimLev.Indicators._filled(data, String(target), d)   # vor dem Sortieren (Zeilen von data)
    ok = findall(!isnan, d); nn = findall(isnan, d)
    o = vcat(ok[sortperm(d[ok]; alg = MergeSort)], nn)
    o = o[.!isnan.(d[o])]
    dup = SimLev.DataPrep._duplicated(d[o]; from_last = true)   # duplicated(d, fromLast = TRUE) (seit 1.6.4 eine Fassung)
    any(dup) && DA._message(DA._sp("Hinweis: signal_analysis: %d doppelte Daten; der letzte Wert je Datum wird verwendet.", count(dup)))
    o = o[.!dup]
    d = d[o]; sig = sig[o]; px = px[o]
    s2all === nothing || (s2all = s2all[o])
    n = length(o)
    SimLev.flach_stop("signal_analysis", Vector{Float64}(px), [String(target)]; kurse = true)   # seit 1.6.7: Abbruch
    # seit 1.6.6: nur Handelstage der Zielreihe (Kern trading_mask, Modus "auto") mit Kurs;
    # horizon und step zählen Handelstage, ppy aus den Handelstagen (R signal_analysis)
    IN = SimLev.Indicators
    fl === nothing || (fl = fl[o])
    if n > 0
        mk, _, _ = IN._mask(Vector{Float64}(px), fl, Vector{Float64}(d), IN._MASK["auto"], IN._HANDEL["wert"])
        td = Bool[v != 0 for v in mk]
        d = d[td]; sig = sig[td]; px = px[td]
        s2all === nothing || (s2all = s2all[td])
        n = length(d)
    end
    px = DA._f64(SimLev.Backcast._fill_na(px, "locf"; keep_leading = true))
    # seit 1.6.4: ganze Zahlen (vorher z. B. 2.5 InexactError), Meldung ohne Eingabewert
    horizon, step, bins = SimLev.chk_scalar(horizon), SimLev.chk_scalar(step), SimLev.chk_scalar(bins)
    int1(v) = v isa Real && !(v isa Bool) && isfinite(Float64(v)) && Float64(v) == trunc(Float64(v))
    int1(horizon) || SimLev.chk_stop("ganz", "signal_analysis", "horizon", "1")
    step === nothing || (int1(step) && step >= 1) || DA._stop(SimLev.chk_msg("b2b.m_int1"))
    (int1(bins) && bins >= 2) || DA._stop(SimLev.chk_msg("b2b.m_int1_2"))
    bins2 = SimLev.chk_int1(bins2, "signal_analysis", "bins2"; lo = 2)
    splits = SimLev.chk_int1(splits, "signal_analysis", "splits")
    degree = SimLev.chk_int1(degree, "signal_analysis", "degree"; lo = 0)
    hz = _as_int(horizon); stp = _as_int(step === nothing ? horizon : step)
    if length(hz) != 1 || hz[1] === nothing || hz[1] < 1 || hz[1] >= n
        DA._stop(SimLev.chk_msg("m.int1", n - 1))
    end
    (length(stp) != 1 || stp[1] === nothing || stp[1] < 1) && DA._stop(SimLev.chk_msg("b2b.m_int1"))
    horizon = hz[1]; step = stp[1]
    if breaks !== nothing
        ba = breaks isa Union{AbstractVector,Tuple} ? collect(breaks) : Any[breaks]
        okb = all(DA._isnum_el, ba) && length(ba) >= 3
        if okb
            bf = DA._f64(ba)
            okb = !any(isnan, bf) && all(i -> bf[i] > bf[i-1], 2:length(bf))
        end
        okb || DA._stop(SimLev.chk_msg("b2b.m_int1_3"))
        breaks = bf
    end
    if breaks === nothing
        bl = bins isa AbstractVector ? DA._f64(bins) : [Float64(bins)]
        (length(bl) != 1 || isnan(bl[1]) || bl[1] < 2) && DA._stop(SimLev.chk_msg("b2b.m_int1_2"))
    end
    t0i, fwd, _ = SimLev.SLib.ana_forward(Vector{Float64}(px), horizon, step)   # seit 1.6.7 im Kern
    t0 = Int.(t0i)
    s2 = s2all !== nothing ? s2all[t0] : nothing
    cc = [!isnan(sig[t]) && !isnan(fwd[i]) && (s2 === nothing || !isnan(s2[i])) for (i, t) in enumerate(t0)]
    rn = string.(findall(cc))
    dd = d[t0][cc]; sv = sig[t0][cc]; fw = fwd[cc]; s2v = s2 === nothing ? nothing : s2[cc]
    length(sv) < 20 && DA._stop(SimLev.chk_msg("m.int1_2", length(sv)))
    # seit 1.6.5: -0.0 und 0.0 sind ein Wert (wie R und Python); nur für unique (Bereichsgrenzen seit 1.6.7 im Kern)
    svu = sv .+ 0.0
    length(unique(svu)) < 2 && DA._stop(SimLev.chk_msg("b2b.m_int1_4"))
    codes, lv = _cut_bins(sv, breaks === nothing ? Float64(DA._first(bins)) : 0.0, breaks)
    # seit 1.6.7 im Kern (sl_ana_bins): Kennzahlen je Bereich, aller Stichtage und Spread (Welch bzw. bei
    # step < horizon seit 1.6.7 Hansen-Hodrick-Gewichte, Regel 1 des Kerns, Rückfall Bartlett bei nicht positiver
    # Varianz; Lag ceiling(horizon / step) - 1), ppy aus den Handelstagen
    bt, used, ov, sp, verf, _ = SimLev.SLib.ana_bins(Vector{Float64}(sv), Vector{Float64}(fw), Int32.(codes), length(lv),
                                                     horizon, step, Vector{Float64}(d); regel = 1)
    bcols = ["bin", "from", "to", _ST_NAMES..., "annualized", "se"]   # se seit 1.6.7
    tab = SimLev.RFrame("bin" => String[lv[j] for j in eachindex(lv) if used[j]],
                        (c => bt[used, i] for (i, c) in enumerate(bcols[2:end]))...)
    spread = SimLev.RVector(sp; names = ["difference", "t", "p"])
    test = _SA_TEST[verf]                           # seit 1.6.7: gerechnetes Verfahren des Spreads
    fit = nothing
    if degree > 0 && length(unique(svu)) > degree + 1
        dfl = SimLev.RFrame("signal" => sv, "forward" => fw; rownames = rn)
        model, r2 = _poly_lm(dfl, Int(degree))
        # seit 1.6.7: ausfallende Terme mit Warnung und tatsächlichem Grad (bis 1.6.6 still, degree nannte weiter d)
        model["degree"] < Int(degree) &&
            @warn SimLev.chk_msg("c.sa_polygrad", "signal_analysis", Int(degree), model["degree"])
        fit = SimLev.RList("model" => model, "r_squared" => r2)
    end
    spl = nothing
    if splits > 1
        seg = _cut_n(collect(1.0:length(sv)), splits)
        M, _ = SimLev.SLib.ana_group_mean(Vector{Float64}(fw), Int32.(codes), length(lv), Int32.(seg), Int(splits))
        cn = String[]
        for k in 1:Int(splits)
            dk = dd[seg .== k]
            push!(cn, join(string.(DA._key_year([DA._rmin(dk), DA._rmax(dk)])), "-"))
        end
        spl = SimLev.NamedMat(M; rownames = lv, colnames = cn)
    end
    t2 = nothing; bin2 = nothing
    if s2v !== nothing
        codes2, lv2 = _cut_bins(s2v, Float64(bins2), nothing)
        Mm, Mn = SimLev.SLib.ana_group_mean(Vector{Float64}(fw), Int32.(codes), length(lv), Int32.(codes2), length(lv2))
        t2 = SimLev.RList("mean" => SimLev.NamedMat(Mm; rownames = lv, colnames = lv2),
                          "n" => SimLev.NamedMat(Matrix{Int}(Mn); rownames = lv, colnames = lv2))
        bin2 = SimLev.RFmt.RFactor(codes2, lv2)
    end
    out = SimLev.RFrame("date" => DA._dates(dd), "signal" => sv, "forward" => fw; rownames = rn)
    s2v === nothing || (out["signal2"] = s2v)
    out["bin"] = SimLev.RFmt.RFactor(codes, lv)
    bin2 === nothing || (out["bin2"] = bin2)
    SimLev.RList("bins" => tab, "overall" => SimLev.RVector(ov; names = _ST_NAMES), "spread" => spread,
                 "test" => test, "splits" => spl, "table2d" => t2, "fit" => fit, "data" => out, "horizon" => horizon, "step" => step,
                 "target" => String(target), "signal_name" => signal isa AbstractString ? String(signal) : "signal";
                 class = ["SimLevSignalAnalysis"])
end

_pct(f, v) = String[DA._sp(f, 100 * Float64(e)) for e in v]

"`print.SimLevSignalAnalysis`."
function _print_signal(io::IO, x)
    print(io, DA._sp("Signal-Analyse: %s -> Rendite von '%s' über %d Zeilen (%d Stichtage, Abstand %d)\n\n",
                     x["signal_name"], x["target"], Int(x["horizon"]), SimLev.nrow(x["data"]), Int(x["step"])))
    b = x["bins"]
    tab = SimLev.RFrame("Bereich" => String.(b["bin"]), "n" => DA._f64(b["n"]),
                        "Mittel" => _pct("%.2f %%", b["mean"]), "Median" => _pct("%.2f %%", b["median"]),
                        "Treffer" => _pct("%.0f %%", b["win_rate"]), "t" => String[DA._sp("%.2f", Float64(v)) for v in b["t"]],
                        "p. a." => _pct("%.1f %%", b["annualized"]))
    DA._print_df(io, tab; row_names = false)
    o = x["overall"]
    print(io, DA._sp("\nAlle Stichtage: Mittel %.2f %%, Trefferquote %.0f %%\n", 100 * o["mean"], 100 * o["win_rate"]))
    sp = x["spread"]
    # seit 1.6.7 mit dem Namen des gerechneten Tests (bis 1.6.6 immer "Welch-t")
    lab = _SA_TEST_TEXT[haskey(x, "test") ? x["test"] : "welch"]
    print(io, DA._sp("Oberster minus unterster Bereich: %+.2f %% (%s %.2f, p = %.3f)\n", 100 * sp["difference"], lab,
                     sp["t"], sp["p"]))
    get(x, "fit", nothing) === nothing || print(io, DA._sp("Polynom-Glättung: R^2 = %.3f\n", x["fit"]["r_squared"]))
    if get(x, "splits", nothing) !== nothing
        print(io, "\nMittelwerte je Zeitabschnitt (Stabilität)\n")
        DA._print_matrix(io, DA._rround(SimLev.NamedMat(100 .* x["splits"].data; rownames = x["splits"].rownames,
                                                        colnames = x["splits"].colnames), 2))
    end
    if get(x, "table2d", nothing) !== nothing
        M = x["table2d"]["mean"]
        print(io, "\nMittelwerte je Bereich beider Signale\n")
        DA._print_matrix(io, DA._rround(SimLev.NamedMat(100 .* M.data; rownames = M.rownames, colnames = M.colnames), 2))
    end
    nothing
end

"""
`plot.SimLevSignalAnalysis` (SVG): Balken je Bereich (± 2 Standardfehler) und Streudiagramm.

Liefert `(svg, data)`; `data`: `bins` (`bin`, `mean`, `lower`, `upper`: Mittel und Mittel ± 2
Standardfehler als Anteil) und `scatter` (`signal`, `forward` und mit Polynom-Glättung `fitted`).
"""
function _plot_signal(x)
    b = x["bins"]; nb = SimLev.nrow(b)
    m = 100 .* DA._f64(b["mean"])
    # seit 1.6.7 Standardfehler des gerechneten Verfahrens (Spalte se)
    se = 100 .* (haskey(b, "se") ? DA._f64(b["se"]) : DA._f64(b["sd"]) ./ sqrt.(DA._f64(b["n"])))
    lo = m .- 2 .* se; hi = m .+ 2 .* se
    fin = filter(isfinite, vcat(lo, hi, 0.0))
    s = _AnaSvg(1000, 460)
    p = _ana_panel(s, 0, 0, 500, 460, (0.5, nb + 0.5), (minimum(fin), maximum(fin)); title = "Je Signalbereich",
                   xlab = "Signalbereich (niedrig -> hoch)", ylab = "Mittlere Vorwärtsrendite (%)", xticks = collect(1:nb))
    for i in 1:nb
        _ana_rect(s, p, i - 0.35, 0.0, i + 0.35, m[i]; fill = "#2C6E9B")
        _ana_lines(s, p, [i, i], [lo[i], hi[i]]; col = "#000", lwd = 1)
    end
    _ana_hline(s, p, 100 * x["overall"]["mean"]; col = "#B5562B", dash = "5,4")
    dd = x["data"]; sv = DA._f64(dd["signal"]); fv = 100 .* DA._f64(dd["forward"])
    q = _ana_panel(s, 500, 0, 500, 460, (DA._rmin(sv), DA._rmax(sv)), (DA._rmin(fv), DA._rmax(fv)); title = "Streudiagramm",
                   xlab = x["signal_name"], ylab = "Vorwärtsrendite (%)")
    _ana_points(s, q, sv, fv)
    sc = SimLev.RFrame("signal" => copy(sv), "forward" => DA._f64(dd["forward"]))
    if get(x, "fit", nothing) !== nothing
        fitted = DA._vecf(DA._rget(x["fit"]["model"], "fitted"))
        o = sortperm(sv; alg = MergeSort)
        _ana_lines(s, q, sv[o], 100 .* fitted[o]; col = "#B5562B", lwd = 2)
        sc["fitted"] = copy(fitted)
    end
    _ana_hline(s, q, 0.0)
    m0 = DA._f64(b["mean"]); se1 = DA._f64(b["sd"]) ./ sqrt.(DA._f64(b["n"]))
    data = SimLev.RList("bins" => SimLev.RFrame("bin" => String[string(v) for v in b["bin"]], "mean" => m0,
                                                "lower" => m0 .- 2 .* se1, "upper" => m0 .+ 2 .* se1),
                        "scatter" => sc)
    return (_ana_svg_done(s), data)
end

# ═══════════════════════════════════════════════════════════════════════════
# sharpe_test
# ═══════════════════════════════════════════════════════════════════════════

_mat(r) = Matrix{Float64}(r isa SimLev.NamedMat ? r.data : r)

"Newey-West-Kovarianz mit Bartlett-Kern (`.hac_cov`)."
function _hac_cov(Y, lag = nothing)
    Y = Matrix{Float64}(Y isa SimLev.NamedMat ? Y.data : Y)   # seit 1.6.7 im Kern (research_vec op 12)
    Tn, k = size(Y)
    o = SimLev.SignalsCore.research_vec(12, vec(Y), Float64[Tn, k, lag === nothing ? NaN : lag], k * k + 1)
    o[k * k + 1] == 1 && error("subscript out of bounds")      # R: Yc[(l + 1):Tn, ] ab trunc(lag) >= T
    reshape(o[1:k*k], k, k)
end

"Hauptstrom."
_main_stream(seed, fn) = SimLev.SLib.main_stream(seed, fn)

"""Tabellen nur als RFrame (seit 1.6.4): NamedTuple, Dict und Paare sind in R Listen; Meldung wie R
`.da_series` für eine Liste."""
_no_list(x, name) = (x isa Union{NamedTuple,AbstractVector{<:Pair}} ||
                     (x isa AbstractDict && !(x isa SimLev.SimLevResult) &&
                      !(x isa SimLev.RList && SimLev.inherits(x, "SimLevResult")))) &&
    DA._stop(SimLev.chk_msg("c.m_da_series_6", name))

"benchmark: Zahl, Zahlenvektor oder ein einzelner Name (R: numerisch oder Text der Länge 1, kein Faktor)."
function _bench_ok(b)
    b isa AbstractString && return true
    v = b isa SimLev.RVector ? b.values : b isa Union{AbstractVector,Tuple} ? collect(Any, b) : Any[b]
    b isa AbstractMatrix && return false
    isempty(v) && return false
    length(v) == 1 && v[1] isa AbstractString && return true
    return all(e -> e isa Real && !(e isa Bool), v)
end
_ppy_default(frequency) = Dict("day" => 252.0, "week" => 52.0, "month" => 12.0)[frequency]

const _SHARPE_NAMES = ["sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high", "n"]

"""
    sharpe_test(x, y; frequency = ["week", "day", "month"], method = ["hac", "bootstrap"],
                B = 2000, block = nothing, ppy = nothing, seed = nothing, studentize = true, kernel = nothing,
                prewhiten = nothing)

Test auf gleiche Sharpe Ratios (Ledoit & Wolf 2008).

Prüft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, robust gegen Autokorrelation,
Heteroskedastie und dicke Ränder (Ledoit & Wolf 2008): mit der Delta-Methode und Newey-West-Kovarianz
(`"hac"`) oder einem Block-Bootstrap der Renditepaare (`"bootstrap"`, seit 1.6.5 studentisiert und zirkulär). Der klassische
Jobson-Korkie-Test unterstellt Normalverteilung und unabhängige Renditen und ist für Finanzdaten zu
optimistisch.

# Argumente
- `x`, `y`: Zwei Renditequellen derselben Art (nicht mischen, sonst Fehler):

  - numerische Vektoren einfacher Periodenrenditen als Anteil (0.01 = 1 %), gleich lang und zeitgleich; Paare
    mit einem nicht endlichen Wert werden entfernt;
  - `SimLevResult` aus `simulation()` (verwendet wird der um Ein- und Auszahlungen bereinigte Wertindex aus
    `result_index()`; bei `"day"` ohne aufgefüllte Tage) oder `data.frame` mit Spalte `date` und einer
    Wertspalte (`value`, sonst die erste numerische Spalte; Niveaus, keine Renditen). Daraus werden Renditen
    von Periodenende zu Periodenende der `frequency` gebildet und nur gemeinsame Perioden-Enddaten verwendet.
- `frequency`: Periodenlänge: `"week"` (Standard, ISO-Wochen), `"day"` oder `"month"`. Bei Vektor-Eingabe
  bestimmt sie nur den Standardwert von `ppy`.
- `method`: "hac" (Standard): Delta-Methode mit HAC-Kovarianz (Standard Newey-West, Bartlett-Kern, Lag ⌊4
  (T/100)^(2/9)⌋; siehe kernel, prewhiten); "bootstrap": seit 1.6.5 studentisierter zirkulärer Block-Bootstrap der
  Renditepaare nach Ledoit & Wolf (2008, Abschnitt 3.2.2, siehe studentize und Details); mit studentize = `false`
  stationärer Block-Bootstrap wie bis 1.6.4 (Standardfehler = Standardabweichung der Bootstrap-Differenzen, p-Wert =
  Anteil der Wiederholungen mit |d^* - d| ≥ |d|, Intervall = 2.5- und 97.5-%-Quantil der Bootstrap-Differenzen).
- `B`: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 2000); nur bei `method = "bootstrap"`.
  Seit 1.6.4 höchstens 10^8.
- `block`: Blocklänge in Perioden: mit studentize = `true` die feste Länge b der Blöcke des zirkulären
  Block-Bootstraps (ganze Zahl), sonst die mittlere Blocklänge des stationären Bootstraps (geometrisch verteilte
  Blocklängen, Blöcke laufen zyklisch über das Ende); `nothing` (Standard) = max(2, round(T^(1/3))) mit T = Anzahl
  Renditepaare. Nur bei method = "bootstrap".
  Seit 1.6.4 eine Zahl ≥ 1. Mit studentize = `true` seit 1.6.5 höchstens T/4: die Block-Kovarianz Ψ* braucht
  mindestens 4 Blöcke (l = floor(T/b) ≥ 4, sonst Fehler; bei weniger Blöcken ist sie singulär und p-Wert und
  Intervall sind unbrauchbar). Die Güte des Tests sinkt schon vorher mit wachsender Blocklänge; T/4 ist nur die
  Mindestbedingung.
- `ppy`: Perioden je Jahr für die Annualisierung. `nothing` (Standard) = bei Vektoren 252 (`"day"`), 52
  (`"week"`) bzw. 12 (`"month"`); bei Ergebnissen und Tabelle (RFrame) aus den gemeinsamen Daten geschätzt:
  (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25).
  Seit 1.6.4 eine Zahl > 0.
- `seed`: Startwert für den Bootstrap (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
  Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau
  einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe
  liefern dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.
- `studentize`: Logisch (seit 1.6.5, Standard `true`): bei method = "bootstrap" der studentisierte zirkuläre
  Block-Bootstrap nach Ledoit & Wolf (2008); `false` = der nicht studentisierte stationäre Block-Bootstrap bis 1.6.4
  (bitgleich).
- `kernel`: Kern der HAC-Kovarianz (seit 1.6.5): "bartlett" (Lag ⌊4 (T/100)^(2/9)⌋) oder "qs" (Quadratic Spectral mit
  automatischer Bandbreite S_T = 1.3221 (α(2) T)^(1/5) nach Andrews 1991 aus AR(1)-Näherungen je Moment). `nothing`
  (Standard) = "bartlett" bei method = "hac" (bitgleich zu 1.6.4 außer 142), "qs" beim studentisierten Bootstrap
  (Standardfehler der Ausgangsstichprobe wie bei Ledoit & Wolf 2008).
- `prewhiten`: Logisch (seit 1.6.5): Prewhitening mit einem VAR(1) nach Andrews & Monahan (1992). `nothing` (Standard)
  = `false` bei method = "hac", `true` beim studentisierten Bootstrap. Außer bei Bartlett ohne Prewhitening
  (Newey-West wie bisher) rechnet SimLev den Schätzer von Ledoit & Wolf (2008, Abschnitt 3.1) mit dem Faktor T/(T -
  4).

# Rückgabe
Benannter numerischer Vektor: `sharpe_x`, `sharpe_y` (Sharpe Ratios p. a.), `difference` (`sharpe_x -
sharpe_y`, p. a.), `se` (Standardfehler der Differenz, p. a.), `z` (`difference / se`), `p_value` (zweiseitig,
Anteil), `ci_low`, `ci_high` (95-%-Intervall der Differenz, p. a.) und `n` (Anzahl verwendeter Renditepaare).

# Details
Fertige Simulationen lassen sich direkt vergleichen: `x` und `y` dürfen Ergebnisse von `simulation()` sein.
Die Sharpe Ratio ist hier Mittelwert / Standardabweichung der Periodenrenditen, ohne Abzug eines risikolosen
Zinses, annualisiert mit √(ppy).

Mindestens 10 gemeinsame Renditepaare sind nötig, und keine der beiden Reihen darf die Varianz 0 haben (sonst
Fehler). Identische Reihen ergeben `difference = 0`, `se = 0`, `z = 0` und `p_value = 1`.

Studentisierter Bootstrap (Standard bei method = "bootstrap" seit 1.6.5, Ledoit & Wolf 2008, Abschnitt 3.2.2 und
Bemerkung 3.2): Δ = μ_x/σ_x - μ_y/σ_y; Standardfehler s(Δ) = √(∇f' Ψ ∇f / T) (Gl. 5) mit der HAC-Kovarianz der Momente
(r_x, r_y, r_x^2, r_y^2); Teststatistik d = |Δ| / s(Δ). Je Wiederholung m werden Blöcke der festen Länge b mit
gleichverteiltem Start zyklisch gezogen; der Standardfehler der Stichprobe ist s(Δ^*_m) aus Ψ^* = l^-1 Σ_j ζ_j ζ_j',
ζ_j = b^(-1/2) Σ_{t=1..b} y^*_{(j-1)b+t}, l = ⌊T/b⌋ (Gl. 8), d^*_m = |Δ^*_m - Δ| / s(Δ^*_m). p-Wert (#{d^*_m ≥ d} +
1)/(B + 1) (Gl. 9), Intervall Δ ± z^*_0.95 s(Δ) mit dem 95-%-Quantil der d^*_m (Gl. 7); se ist s(Δ), z = difference /
se. Die Blocklänge wählt SimLev nicht datenabhängig (die Kalibrierung von Ledoit & Wolf, Algorithmus 3.1, ist nicht
umgesetzt).

# Literatur
Ledoit, O. & Wolf, M. (2008), Robust performance hypothesis testing with the Sharpe ratio, Journal of
Empirical Finance 15(5), 850-859.
Andrews, D. W. K. (1991), Heteroskedasticity and autocorrelation consistent covariance matrix estimation, Econometrica
59(3), 817-858. Andrews, D. W. K. & Monahan, J. C. (1992), An improved heteroskedasticity and autocorrelation
consistent covariance matrix estimator, Econometrica 60(4), 953-966.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["a"] = 100 .* cumprod(1 .+ 4e-4 .+ 0.01 .* randn(rng, n))
d["b"] = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(rng, n))
println(sharpe_test(RFrame("date" => d["date"], "a" => d["a"]), RFrame("date" => d["date"], "b" => d["b"])))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als ohne
Schwankung; die Sharpe Ratio ist dann nicht definiert (Abbruch; bis 1.6.6 nur bei Varianz genau 0).

# Wahl des Verfahrens und entartete Fälle (seit 1.7.0)
Der Standard `method = "hac"` (Delta-Methode mit Newey-West) lehnt bei unruhigen Renditen (Volatilitätscluster,
schwere Ränder) die Nullhypothese gleicher Sharpe Ratios zu oft ab: in Proben mit GARCH-t-Renditen und 120 bis 260
Perioden in 10 bis 11,5 Prozent der Läufe bei nominal 5 Prozent. Der studentisierte Bootstrap (`method = "bootstrap"`,
Ledoit & Wolf 2008) lag dort bei 5,7 bis 8 Prozent; er ist etwa zehnmal langsamer und nur mit `seed` wiederholbar. Für
solche Daten empfiehlt sich der Bootstrap. Identische Reihen und proportionale Reihen (`y = c * x` mit `c > 0`, bis
auf die Rundung; relativ höchstens 1e-12 je Wert) haben dieselbe Sharpe Ratio; der Test ist dann entartet und liefert
Differenz 0, `se = 0`, `z = 0` und `p_value = 1` (proportionale Reihen mit Hinweis; bis 1.6.6 NaN, in Python ein
Abbruch).
"""
function sharpe_test(x, y; frequency = ["week", "day", "month"], method = ["hac", "bootstrap"], B = 2000,
                     block = nothing, ppy = nothing, seed = nothing, studentize = true, kernel = nothing,
                     prewhiten = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "sharpe_test", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    SimLev.DataPrep._e5_match_arg(method, ("hac", "bootstrap"), "sharpe_test", "method")
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    method = DA._match_arg(method, ["hac", "bootstrap"])
    # seit 1.6.4: B, block, ppy und seed vor der Rechnung; Tabellen nur als RFrame
    B = SimLev.chk_int1(B, "sharpe_test", "B")
    SimLev.chk_max(B, SimLev.SL_MAX_N, "sharpe_test", "B")   # seit 1.6.4 (wie n)
    block = SimLev.chk_num1(block, "sharpe_test", "block"; lo = 1, null_ok = true)
    ppy = SimLev.chk_num1(ppy, "sharpe_test", "ppy"; lo = 0, lo_open = true, null_ok = true)
    seed = SimLev.chk_scalar(seed)
    seed === nothing || SimLev.SLib.check_seed(seed, "sharpe_test")
    # seit 1.6.5: studentisierter zirkulärer Block-Bootstrap (Standard), Kern und Prewhitening
    studentize = SimLev.chk_bool1(studentize, "sharpe_test", "studentize")
    kernel = SimLev.chk_scalar(kernel)
    kernel === nothing || SimLev.DataPrep._e5_match_arg(kernel, ("bartlett", "qs"), "sharpe_test", "kernel")
    prewhiten = SimLev.chk_scalar(prewhiten)
    prewhiten === nothing || (prewhiten = SimLev.chk_bool1(prewhiten, "sharpe_test", "prewhiten"))
    stud = method == "bootstrap" && studentize
    kernel = kernel === nothing ? (stud ? "qs" : "bartlett") : String(kernel)
    prewhiten = prewhiten === nothing ? stud : prewhiten
    stud && block !== nothing && block != trunc(block) && SimLev.chk_stop("b2b.st_block_ganz", "sharpe_test")
    _no_list(x, "x"); _no_list(y, "y")
    a = _ret_from(x, frequency); b = _ret_from(y, frequency)
    (a["date"] === nothing) != (b["date"] === nothing) &&
        DA._stop(SimLev.chk_msg("b2b.m_sharpe_test"))
    if a["date"] !== nothing
        # seit 1.6.5: erst die gemeinsamen Perioden-Enddaten, dann die Renditen zwischen ihnen
        la = DA._days(a["ldate"]); lb = DA._days(b["ldate"])
        sb = Set(lb)
        cl = unique([v for v in la if v in sb])
        sc = Set(cl)
        nskip = length(setdiff(Set(la), sc)) + length(setdiff(Set(lb), sc))
        nskip > 0 && DA._message(SimLev.chk_msg("b2.st_luecke", "sharpe_test", nskip))
        va = Float64.(a["lvl"])[DA._match(cl, la)]; vb = Float64.(b["lvl"])[DA._match(cl, lb)]
        m = length(cl)
        ra = DA._ratio_m1(va)                                           # seit 1.6.7 im Kern (op 59 Art 9)
        rb = DA._ratio_m1(vb)
        common = cl[2:end]
        # seit 1.6.7: ppy aus den gemeinsamen Enddaten im Kern (sl_kal_ppy, Regel 0); ohne gemeinsame Enddaten die
        # Rohwarnungen von R's range() (bis 1.6.6 hier Abbruch „reducing over an empty collection“)
        if ppy === nothing && isempty(common)
            @warn "no non-missing arguments to min; returning Inf"
            @warn "no non-missing arguments to max; returning -Inf"
        end
        day = Vector{Float64}(common)
    else
        length(a["r"]) != length(b["r"]) &&
            DA._stop(SimLev.chk_msg("m.sharpe_test", length(a["r"]), length(b["r"])))
        ra = a["r"]; rb = b["r"]
        ppy === nothing && (ppy = _ppy_default(frequency))
        day = Float64[]
    end
    ok = isfinite.(ra) .& isfinite.(rb)
    ra = Vector{Float64}(ra[ok]); rb = Vector{Float64}(rb[ok]); Tn = length(ra)
    Tn < 10 && DA._stop(SimLev.chk_msg("m.sharpe_test_2", Tn))
    # seit 1.6.7 im Kern (sharpe_delta, sharpe_boot in core/research_core_impl.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R
    par = Float64[ppy === nothing ? SimLev.NA : Float64(ppy), method == "bootstrap" ? 1 : 0, stud ? 1 : 0,
                  kernel == "qs" ? 2 : 1, prewhiten ? 1 : 0, block === nothing ? SimLev.NA : Float64(block), 1, 1]
    out, aux, info = SimLev.DependenceCore.sharpe_delta(ra, rb, day, par)
    code = Int(info[3]); flags = Int(info[4])
    (code == 1 || code == 2) && DA._stop(SimLev.chk_msg("b2b.m_sharpe_test_2", code == 1 ? "x" : "y"))
    code == 3 && SimLev.chk_stop("b2b.st_prewhiten", "sharpe_test")
    code == 4 && SimLev.chk_stop("b2b.st_bandbreite", "sharpe_test")
    flags & 2 != 0 && @warn "NaNs produced"
    code == 5 && SimLev.chk_stop("b2.st_block", "sharpe_test", Tn)
    code == 6 && SimLev.chk_stop("pf2.st_bloecke", "sharpe_test", Tn ÷ 4, Tn)
    flags & 4 != 0 && DA._message(SimLev.chk_msg("k.sharpe_prop"))   # seit 1.6.7: proportionale Reihen (p = 1)
    info[2] != 0 && return SimLev.RVector(out; names = _SHARPE_NAMES)
    S = _main_stream(seed, "sharpe_test")
    bo = SimLev.DependenceCore.sharpe_boot(ra, rb, vcat(Float64[stud ? 1 : 0, info[1], B, 1], aux), S)
    bo[10] > 0 && SimLev.chk_stop("b2.st_var0", "sharpe_test", Int(bo[10]), Int(B))
    SimLev.RVector(bo[1:9]; names = _SHARPE_NAMES)
end

# ═══════════════════════════════════════════════════════════════════════════
# overfit_reality_check
# ═══════════════════════════════════════════════════════════════════════════

"""
    overfit_reality_check(x; benchmark = nothing, B = 999, block = nothing,
                  frequency = ["week", "day", "month"], dates = nothing, seed = nothing)

White Reality Check und Hansen-SPA-Test.

Prüft, ob die beste von K Strategien (z. B. alle Punkte einer Parametersuche) eine Benchmark mehr als zufällig
schlägt, unter Berücksichtigung, dass die beste aus vielen gewählt wurde. Der SPA-Test (Hansen 2005) ist
weniger empfindlich gegen schlechte, irrelevante Strategien als der Reality Check (White 2000). Beide mit
stationärem Block-Bootstrap der Ueberrenditen d_t,k = r_t,k - b_t.

Die SPA-Statistik ist mit ω_k studentisiert, der Streuung von √T d̄_k. Seit 1.6.6 wird ω_k fest aus den Daten
geschätzt, mit dem Kernschätzer, der zum stationären Bootstrap passt (Autokovarianz zum Lag i mit Gewicht (1 - i/T)
ρ^i + (i/T) ρ^(T-i), ρ = 1 - 1/block; Politis & Romano 1994), und gilt für die Statistik der Daten und alle
Wiederholungen gleich (Hansen 2005; Kernschätzer wie in Python arch; arch ab 9.0 studentisiert zusätzlich
jede Wiederholung, p-Werte daher nicht gleich). Bis 1.6.5 kam ω_k aus der Standardabweichung derselben B
Bootstrap-Mittel, aus denen auch der p-Wert gezählt wird; die SPA-p-Werte schwankten dadurch mit seed etwa doppelt
so stark wie bei arch und ändern sich (der Reality Check nicht).

# Argumente
- `x`: Renditequelle:

  - `SimLevParamSearch` aus `param_search()` mit gespeicherten Renditen (`keep_returns = "day"`); verwendet
    werden `x["returns"]` (tägliche Renditen je Punkt, Spalten `p<id>`) und `x["dates"]`;
  - numerische Matrix oder Tabelle (RFrame) nur aus numerischen Spalten (ohne Datumsspalte): Zeilen =
    Perioden, Spalten = Strategien, einfache Renditen als Anteil (0.01 = 1 %); ohne Spaltennamen heißen die
    Spalten `p1`, `p2`, ...

  Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit einem fehlenden Wert. Bei `print()`:
  Objekt der Klasse `SimLevRealityCheck`.
- `benchmark`: Vergleich: `nothing` (Standard) = Rendite 0; eine einzelne Zahl oder Zeichenkette =
  Spaltennummer bzw. -name in `x` (nach dem Verwerfen leerer Spalten), diese Spalte wird aus den Kandidaten
  entfernt; ein numerischer Vektor (Länge > 1) = Benchmark-Renditen als Anteil mit genau einem Wert je Periode
  nach Aggregation und Entfernen unvollständiger Zeilen.
  Seit 1.6.4 eine Spaltennummer als ganze Zahl, kein Faktor.
- `B`: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 999).
  Seit 1.6.4 höchstens 10^8.
- `block`: Mittlere Blocklänge des stationären Bootstraps in Perioden (geometrisch verteilte Blocklängen,
  zyklisch); `nothing` (Standard) = `max(2, round(T^(1/3)))` mit T = Anzahl Perioden.
  Seit 1.6.4 eine Zahl ≥ 1.
- `frequency`: Periodenlänge: `"week"` (Standard), `"day"` oder `"month"`. Mit Datum (bei `SimLevParamSearch`
  immer, bei Matrizen über `dates`) werden die Renditen geometrisch zu ISO-Wochen bzw. Kalendermonaten
  verkettet; ohne Datum wird nicht aggregiert, die Zeilen gelten dann als Perioden.
- `dates`: Datum je Zeile von `x` (Date oder umwandelbar), nur bei Matrix-Eingabe für die Aggregation;
  `nothing` (Standard) = keine Aggregation. Bei `SimLevParamSearch` wird `x["dates"]` verwendet.
- `seed`: Startwert (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
  reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern
  dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevRealityCheck`, eine Liste mit `p_rc` (p-Wert Reality Check), `p_spa` (p-Wert SPA,
konsistente Variante), `p_spa_lower`, `p_spa_upper` (untere und obere SPA-Variante), `best` (Name der Spalte
mit der höchsten mittleren Überrendite), `mean_excess` (benannter Vektor: mittlere Überrendite je Periode
gegenüber `benchmark`, Anteil, nicht annualisiert), `n` (Anzahl Perioden), `k` (Anzahl Kandidaten) und `B`.
Kleiner p-Wert = die beste Strategie schlägt die Benchmark auch nach Berücksichtigung der Auswahl.

# Details
Eingabe ist eine Parametersuche oder eine Renditematrix mit einer Spalte je Strategie. Mehrere fertige
Simulationen (Liste von `SimLevResult`) werden vorher zu einer Matrix zusammengefasst, z. B. mit
`sapply(liste, function(r) { v <- result_index(r)\$value; v[-1] / v[-length(v)] - 1 })` (gleicher Kalender
aller Läufe vorausgesetzt; Datum dazu `result_index(liste[[1]])\$date[-1]`), siehe Beispiel.

# Literatur
White, H. (2000), A reality check for data snooping, Econometrica 68(5); Hansen, P. R. (2005), A test for
superior predictive ability, Journal of Business & Economic Statistics 23(4).

# Beispiel
```julia
using SimLev, Random
R = 0.01 .* randn(MersenneTwister(4), 800, 10); R[:, 2] .+= 0.003   # eine Strategie mit echter Überrendite
println(overfit_reality_check(R; B = 200, frequency = "day", seed = 1))
```
"""
function overfit_reality_check(x; benchmark = nothing, B = 999, block = nothing, frequency = ["week", "day", "month"],
                       dates = nothing, seed = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "overfit_reality_check", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    # seit 1.6.4: benchmark nur Zahl(en) oder ein Name, Spaltennummer ganz; B, block, seed vorab; x nicht als
    # NamedTuple/Dict (R: Liste)
    benchmark === nothing || _bench_ok(benchmark) || SimLev.chk_stop("e2.benchmark", "overfit_reality_check")
    B = SimLev.chk_int1(B, "overfit_reality_check", "B")
    SimLev.chk_max(B, SimLev.SL_MAX_N, "overfit_reality_check", "B")   # seit 1.6.4 (wie n)
    block = SimLev.chk_num1(block, "overfit_reality_check", "block"; lo = 1, null_ok = true)
    seed = SimLev.chk_scalar(seed)
    seed === nothing || SimLev.SLib.check_seed(seed, "overfit_reality_check")
    (x isa Union{NamedTuple,AbstractVector{<:Pair}} ||
     (x isa AbstractDict && !(x isa SimLev.RList && SimLev.inherits(x, "SimLevParamSearch")))) &&
        SimLev.chk_stop("ut2.of_x", "overfit_reality_check")
    rr = SimLev.Overfitting._of_returns(x, frequency, dates)
    Rf = DA._rget(rr, "R")
    R = _mat(Rf)
    cn = Rf isa SimLev.NamedMat && Rf.colnames !== nothing ? copy(Rf.colnames) :
         Rf isa SimLev.RFrame ? names(Rf) : ["p$j" for j in 1:size(R, 2)]
    if benchmark === nothing
        b = zeros(size(R, 1))
    else
        barr = benchmark isa SimLev.RVector ? benchmark.values : benchmark isa Union{AbstractVector,Tuple} ? collect(benchmark) : Any[benchmark]
        if length(barr) == 1
            e = barr[1]
            # seit 1.6.5: Nummer = Spalte der Eingabe (bei einer Suche die id); leere Spalte: Fehler
            j = if e isa AbstractString
                e in cn ? findfirst(==(e), cn) : nothing
            else
                j0 = (e isa Real && !(e isa Bool) && isfinite(Float64(e)) && Float64(e) == trunc(Float64(e))) ? Float64(e) : nothing
                cols = Float64[Float64(c) for c in (DA._rget(rr, "cols") isa SimLev.RVector ? DA._rget(rr, "cols").values : DA._rget(rr, "cols"))]
                jj = j0 === nothing ? nothing : findfirst(==(j0), cols)
                jj === nothing && j0 !== nothing && 1 <= j0 <= maximum(cols) &&
                    SimLev.chk_stop("b2.bench_leer", "overfit_reality_check")
                jj
            end
            j === nothing && SimLev.chk_stop("b2.bench_spalte", "overfit_reality_check")
            b = R[:, j]
            keepc = [i for i in 1:size(R, 2) if i != j]
            R = R[:, keepc]; cn = cn[keepc]
        else
            b = DA._f64(barr)
        end
    end
    length(b) != size(R, 1) && SimLev.chk_stop("rs.benchmark_laenge", "overfit_reality_check")
    # seit 1.6.5: Inf in der Vergleichsreihe Fehler, Perioden mit NA/NaN entfallen für alle
    any(isinf, b) && SimLev.chk_stop("b2.bench_inf", "overfit_reality_check")
    if any(isnan, b)
        okb = .!isnan.(b); R = R[okb, :]; b = b[okb]
    end
    size(R, 1) < 3 && SimLev.chk_stop("b2.rc_perioden", "overfit_reality_check")   # seit 1.6.5
    Tn, K = size(R)
    S = _main_stream(seed, "overfit_reality_check")
    if K == 0                 # kein Kandidat: wie R (Rohwarnung von max, Rohfehler von pmax; bis 1.6.6 BoundsError)
        @warn "no non-missing arguments to max; returning -Inf"
        error("no arguments")
    end
    # seit 1.6.7 im Kern (reality_check in core/research_core_impl.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R
    fbar, out = SimLev.DependenceCore.reality_check(Matrix{Float64}(R), Vector{Float64}(b),
                                                    block === nothing ? SimLev.NA : Float64(block), Int(B), S)
    jbest = Int(out[5])
    SimLev.RList("p_rc" => out[1], "p_spa" => out[2], "p_spa_lower" => out[3],
                 "p_spa_upper" => out[4], "best" => cn[jbest], "mean_excess" => SimLev.RVector(fbar; names = cn),
                 "n" => Tn, "k" => K, "B" => B; class = ["SimLevRealityCheck"])
end

"`print.SimLevRealityCheck`."
function _print_rc(io::IO, x)
    print(io, DA._sp("Reality Check und SPA: %d %s, %d Perioden, B = %d\n", Int(x["k"]),
                     Int(x["k"]) == 1 ? "Strategie" : "Strategien", Int(x["n"]), Int(x["B"])))
    print(io, DA._sp("  Beste Strategie: %s (mittlere Überrendite %.4f je Periode)\n", string(x["best"]), DA._rmax(DA._f64(x["mean_excess"]))))
    print(io, DA._sp("  p-Wert Reality Check (White):   %.3f\n  p-Wert SPA (Hansen, konsistent): %.3f  [untere %.3f, obere %.3f]\n",
                     x["p_rc"], x["p_spa"], x["p_spa_lower"], x["p_spa_upper"]))
    print(io, "  Lesart: kleiner p-Wert = die beste Strategie schlägt die Benchmark auch nach Berücksichtigung der Auswahl.\n")
    nothing
end

# ═══════════════════════════════════════════════════════════════════════════
# sharpe_min_track_record
# ═══════════════════════════════════════════════════════════════════════════

"""
    sharpe_min_track_record(x; target = 0, prob = 0.95, frequency = ["week", "day", "month"], ppy = nothing)

Mindestlänge einer Historie (Minimum Track Record Length, Bailey & López de Prado 2012).

Wie viele Perioden braucht es, um mit Wahrscheinlichkeit `prob` sagen zu können, dass die wahre Sharpe Ratio
über `target` liegt? MinTRL = 1 + (1 - γ_3 SR + (γ_4 - 1)/(4)SR^2) ((z_prob)/(SR - SR^*))^2 Dabei sind SR und
SR^* Sharpe Ratios je Periode (Mittelwert / Standardabweichung, ohne Abzug eines risikolosen Zinses), γ_3 die
Schiefe und γ_4 die Wölbung (nicht Exzess) der Renditen, geschätzt als Mittel von z^3 bzw. z^4 mit
z = (r - Mittelwert)/s und der Standardabweichung s mit Teiler T - 1 (weder Populations- noch bereinigte
Momente; der Unterschied zu den Populationsmomenten ist gering). Eingabe ist ein Renditevektor oder eine
fertige Simulation bzw. Kursreihe.

# Argumente
- `x`: Renditequelle: numerischer Vektor einfacher Periodenrenditen als Anteil (0.01 = 1 %; nicht endliche
  Werte werden entfernt), `SimLevResult` aus `simulation()` (bereinigter Wertindex aus `result_index()`) oder
  `data.frame` mit `date` und einer Wertspalte (`value`, sonst erste numerische Spalte; Niveaus). Die beiden
  letzten werden in Renditen der `frequency` umgerechnet.
  Seit 1.6.4 mindestens zwei endliche Renditen, die nicht alle gleich sind (sonst Fehler, in allen Sprachen wie
  bisher in R).
- `target`: Vergleichs-Sharpe-Ratio SR^* p. a. (Standard 0); intern durch √(ppy) geteilt.
- `prob`: Geforderte Sicherheit als Anteil (Standard 0.95 = 95 %).
  Seit 1.6.4 eine Zahl > 0 und < 1.
- `frequency`: Periodenlänge `"week"` (Standard, ISO-Wochen), `"day"` oder `"month"`: bei `SimLevResult` und
  Tabelle (RFrame) die Aggregation (Wert am Periodenende); bei Vektoren nur für den Standardwert von `ppy`.
- `ppy`: Perioden je Jahr. `nothing` (Standard) = bei Vektoren 252 (`"day"`), 52 (`"week"`) bzw. 12
  (`"month"`); sonst geschätzt als (Anzahl Renditen - 1) / (Zeitspanne in Tagen / 365.25).
  Seit 1.6.4 eine Zahl > 0.

# Rückgabe
Benannter numerischer Vektor: `sharpe` (Sharpe Ratio p. a.), `periods` (vorhandene Perioden), `needed_periods`
(MinTRL in Perioden; `Inf`, wenn die Sharpe Ratio nicht über `target` liegt), `needed_years` (`needed_periods
/ ppy`), `available_years` (`periods / ppy`) und `sufficient` (1 = `periods >= needed_periods`, sonst 0).

# Literatur
Bailey, D. H. & Lopez de Prado, M. (2012), The Sharpe ratio efficient frontier, Journal of Risk 15(2).

# Beispiel
```julia
using SimLev, Random
r = 0.002 .+ 0.02 .* randn(MersenneTwister(1), 520)   # 10 Jahre Wochenrenditen
println(sharpe_min_track_record(r; target = 0, ppy = 52))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als ohne
Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).
"""
function sharpe_min_track_record(x; target = 0, prob = 0.95, frequency = ["week", "day", "month"], ppy = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "sharpe_min_track_record", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    # seit 1.6.4: target endlich, prob in (0, 1), ppy > 0; Tabellen nur als RFrame
    target = SimLev.chk_num1(target, "sharpe_min_track_record", "target")
    prob = SimLev.chk_num1(prob, "sharpe_min_track_record", "prob"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    ppy = SimLev.chk_num1(ppy, "sharpe_min_track_record", "ppy"; lo = 0, lo_open = true, null_ok = true)
    _no_list(x, "x")
    a = _ret_from(x, frequency)
    r = filter(isfinite, a["r"])
    # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler wie in R (seit 1.6.7 prüft der Kern
    # die Schwankung)
    length(r) < 2 && SimLev.chk_stop("renditen_entartet", "sharpe_min_track_record")
    if ppy === nothing
        if a["date"] !== nothing
            # (length(r) - 1) / Spanne der Daten in Jahren seit 1.6.7 im Kern (research_vec op 60 Art 2)
            ppy = _oa_rv(2, DA._days(a["date"]), Float64[length(r)], 1)[1]
        else
            ppy = _ppy_default(frequency)
        end
    end
    ppy = Float64(ppy)
    # seit 1.6.7 im Kern (research_vec op 15): Momente, Mindestlänge 1 + (1 - g3 sr + (g4 - 1)/4 sr^2) (z / (sr - sr0))^2
    o = SimLev.SignalsCore.research_vec(15, Float64.(r), Float64[target, prob, ppy, 1], 7)   # Schwelle 1e-10
    o[1] == 1 && SimLev.chk_stop("renditen_entartet", "sharpe_min_track_record")
    SimLev.RVector(o[2:7];
                   names = ["sharpe", "periods", "needed_periods", "needed_years", "available_years", "sufficient"])
end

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
(früher wurde es wie ein volles Jahr annualisiert); als vollständig gilt es, wenn das Datenende höchstens um
die größte Zeilenlücke der Reihe (höchstens 7 Tage) vor dem 31.12. liegt, bei Handelstagen also z. B. der
30.12. Die Daten werden nach Datum sortiert, doppelte Daten wie in `result_analysis()` behandelt.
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
    # seit 1.6.7 im Kern (research_vec op 60 Art 3 und 4): Jahresenden (alle Zeilen am 1.1. → Wert gilt als
    # Jahresende des Vorjahres; Rumpfjahr nach der größten Zeilenlücke; grobe Daten mit Dezemberwert) und Matrix
    m = length(s.date)
    o = _oa_rv(3, vcat(Float64[DA._day1(t) for t in s.date], Float64.(s.filled), Float64.(s.value)), Float64[m, max_years], 2 * m + 6)
    o[1] == 1 && @warn "no non-missing arguments to max; returning -Inf"   # ohne Lücken: Warnung von max wie bisher
    ny = Int(o[2])
    ny < 1 && DA._stop(SimLev.chk_msg("b2b.m_result_heatmap"))
    H = Int(o[3]); k = Int(o[4])
    h = _oa_rv(4, vcat(o[5:(4 + k)], o[(6 + m):(5 + m + k)]), Float64[k, ny, H], ny * H + 5 * H + ny + 1)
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

function __init__()
    SimLev.register_print!("SimLevSignalAnalysis", _print_signal)
    SimLev.register_plot!("SimLevSignalAnalysis", SimLev._plot_method(_plot_signal, "SimLevSignalAnalysis"))
    SimLev.register_print!("SimLevRealityCheck", _print_rc)
    SimLev.register_print!("SimLevHeatmap", _print_heatmap)
    SimLev.register_plot!("SimLevHeatmap", SimLev._plot_method(_plot_heatmap, "SimLevHeatmap"))
end

end # module
