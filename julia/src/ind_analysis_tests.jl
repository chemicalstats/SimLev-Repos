# AnalysisTests – Gegenstück zu r/R/ind_analysis_tests.R und python/simlev/_ind_analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer

# ═══════════════════════════════════════════════════════════════════════════
# signal_analysis
# ═══════════════════════════════════════════════════════════════════════════

"`as.integer(x)` (Abschneiden; nothing/NA → nothing je Element)."
function _as_int(x)
    x === nothing && return nothing
    a = x isa Union{AbstractVector,Tuple} ? collect(x) : Any[x]
    Union{Nothing,Int}[(e isa Real && !(e isa Float64 && isnan(e))) ? Int(trunc(Float64(e))) : nothing for e in a]
end

"""Bereiche wie `cutb()` in `signal_analysis` (seit 1.7.0 im Kern, research_vec op 60 Art 1: Grenzen aus wenigen Werten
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
_cut_n(x, k) = Float64.(SimLev.Dependence._cut_n(x, Int(k)))   # Hülle um sl_r_cut_n (wie kon_dependence.jl)

const _ST_NAMES = ["n", "mean", "median", "win_rate", "sd", "t"]
# Verfahren des Spread-Tests (Code des Kerns sl_ana_bins) und Beschriftung im Druck (seit 1.7.0)
const _SA_TEST = Dict(0 => "keiner", 1 => "welch", 2 => "newey_west", 3 => "hansen_hodrick")
const _SA_TEST_TEXT = Dict("keiner" => "t", "welch" => "Welch-t", "newey_west" => "t nach Newey-West",
                           "hansen_hodrick" => "t nach Hansen-Hodrick")

"""Polynom-Kleinstquadrate wie `.sl_poly_fit` (R): Basis 1, z, ..., z^d mit
z = (x - mean(x)) / sd(x); r² = 1 - RSS/TSS (seit 1.7.0 im Kern, `sl_ana_polyfit`) → (Modell, R²)."""
function _poly_lm(df, degree)
    x = DA._f64(df["signal"]); y = DA._f64(df["forward"]); degree = Int(degree)
    coef, fitted, basis, r2, _, grad = SimLev.SLib.ana_polyfit(x, y, degree)
    nms = vcat(["(Intercept)"], degree >= 1 ? ["z"] : String[], ["z^$k" for k in 2:degree])
    # seit 1.7.0 degree = tatsächlicher Grad (höchste Potenz mit geschätztem Koeffizienten; bis 1.6.6 der verlangte)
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
- `step`: Abstand der Stichtage in Zeilen. `nothing` (Standard) = `horizon`, die Vorwärtsrenditen überlappen dann nicht.
  Bei `step < horizon` überlappen sie: t-Werte und Standardfehler (`se`) je Bereich und über alle Stichtage rechnen dann
  seit 1.7.0 mit Hansen-Hodrick-Gewichten (alle Kreuzprodukte von Stichtagen im Abstand bis
  `ceiling(horizon / step) - 1` mit Gewicht 1; ist eine Varianz nicht positiv, mit Bartlett-Gewichten nach Newey-West).
  Liegen alle Stichtage eines Bereichs innerhalb dieses Abstands, ist die Varianz des Mittels 0; `se` und `t` sind dann
  seit 1.7.1 `NA` (mit Warnung). Der Spread-Test rechnet seit 1.7.1 mit der Varianz der Differenz aus den Tagesrenditen
  der Zielreihe (Abschnitt „Spread-Test bei Überlappung“) und p aus der Normalverteilung. Bis 1.6.6 immer
  Bartlett-Gewichte, die die Streuung überlappender Renditen unterschätzen (Fehlalarm in 12 bis 16 statt 5 % der Läufe).
- `bins`: Anzahl Bereiche nach Quantilen des Signals (ganze Zahl >= 2, Standard 5). Gleiche Quantilsgrenzen werden
  zusammengefasst (dann weniger Bereiche). Hat das Signal höchstens `bins` verschiedene Werte (z. B. 0/1), erhält jeder
  Wert einen eigenen Bereich. Wird ignoriert, wenn `breaks` angegeben ist. Die Grenzen sind seit 1.7.1 die Quantile (Typ
  7) zu den Wahrscheinlichkeiten i / bins, i = 0, ..., bins (bis 1.7.0 `seq(0, 1, length.out = bins + 1)`, das z. B.
  0.6000000000000001 statt 0.6 ergab, sodass ein umgerechnetes Signal wie `3 * x + 7` mitunter anders eingeteilt wurde
  als `x`).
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
- `spread`: benannter Vektor `difference` (Mittel oberster minus unterster Bereich, Anteil), `t` und `p` (bei
  `step >= horizon` Welch-t-Test mit Freiheitsgraden nach Welch-Satterthwaite, bei `step < horizon` t mit der Varianz
  der Differenz aus den Tagesrenditen (seit 1.7.1) und p aus der Normalverteilung, siehe Abschnitt „Spread-Test bei
  Überlappung“; `NA`, wenn einer der beiden Bereiche höchstens 2 Werte hat oder beide konstant sind).
- `test`: gerechnetes Verfahren des Spread-Tests (seit 1.7.0): `"welch"`, `"hansen_hodrick"` (bei `step < horizon`; seit
  1.7.1 Varianz der Differenz aus den Tagesrenditen), `"newey_west"` (Rückfall) oder `"keiner"`; `print()` nennt es.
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
Eingabe ist ein Tabelle (RFrame) mit Datum, Kursspalte und Signal (Spalte oder Vektor). Stichtage mit fehlendem Signal
(bzw. fehlendem zweiten Signal) oder fehlender Vorwärtsrendite entfallen; es müssen mindestens 20 Stichtage bleiben.
Bleiben weniger, bricht die Funktion ab („zu wenige Stichtage“), z. B. bei `horizon = step = 63` und 1250 Tagen (19
Stichtage).

# Literatur
Newey, W. K. & West, K. D. (1987), A simple, positive semi-definite, heteroskedasticity and autocorrelation consistent
covariance matrix, Econometrica 55(3), 703-708 (Bartlett-Gewichte); Welch, B. L. (1947), The generalization of
„Student's“ problem when several different population variances are involved, Biometrika 34(1-2), 28-35 (Welch-Test);
Satterthwaite, F. E. (1946), An approximate distribution of estimates of variance components, Biometrics Bulletin
2(6), 110-114 (Freiheitsgrade). Hansen, L. P. & Hodrick, R. J. (1980), Forward exchange rates as optimal predictors of
future spot rates: An econometric analysis, Journal of Political Economy 88(5), 829-853 (Hansen-Hodrick-Gewichte);
Hodrick, R. J. (1992), Dividend yields and expected stock returns: Alternative procedures for inference and
measurement, Review of Financial Studies 5(3), 357-386 (Standardfehler 1B; die Übertragung auf die Differenz zweier
Bereichsmittel ist eigene Herleitung).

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

# Spread-Test bei Überlappung (seit 1.7.1)
Bei `step < horizon` ist die Differenz der Bereichsmittel mit einfachen Renditen bis auf den Zinseszins eine gewichtete
Summe der Tagesrenditen r_j der Zielreihe: `Differenz = sum_j W_j * r_j`, W_j = Summe der Gewichte `1 / n_oben`
(oberster Bereich) bzw. `-1 / n_unten` (unterster Bereich) aller Stichtage, deren Horizont den Tag j enthält. Ohne
Zusammenhang zwischen Signal und Rendite (Nullhypothese) und bei Tagesrenditen ohne Autokorrelation ist ihre Varianz die
Summe von W_j^2 * Var(r_j); geschätzt wird sie mit `sum_j W_j^2 * (r_j - rq)^2` (rq: Mittel der Tagesrenditen der Tage,
die in einem Horizont liegen). Das ist der Standardfehler 1B von Hodrick (1992), übertragen auf die Differenz zweier
Bereichsmittel; er stützt sich auf die Tagesrenditen statt auf die wenigen unabhängigen Horizonte der Daten (bis 1.7.0
Hansen-Hodrick-Varianz der überlappenden Vorwärtsrenditen: Fehlalarm 6,3 bis 11,5 % bei 1250 Tagen). Ist die Varianz
nicht positiv oder nicht endlich, rechnet der Test mit Bartlett-Gewichten (`test = "newey_west"`). Gemessen mit
simulierten Daten (1250 Tage, `horizon = 21`, `step` 5 und 1, 4000 Läufe je Fall, ohne Zusammenhang): Fehlalarm bei 5 %
mit Signalen unabhängig von den Renditen 4,8 bis 5,9 % (normale Renditen) bzw. 4,7 bis 6,3 % (GARCH), mit Signalen aus
vergangenen Renditen (Bewertungssignal, 60-Tage-Momentum, Kurs über dem 200-Tage-Mittel) 5,7 bis 7,1 % (Welch-Test bei
`step = horizon` auf denselben Daten 4,7 bis 5,9 %), bei `horizon = 63` 4,0 bis 8,4 % (500 Läufe). Mit Zusammenhang:
Überdeckung der wahren Differenz durch das 95-%-Intervall 93,3 bis 97,0 %, Trennschärfe 0,3 Punkte unter bis 3,3 Punkte
über einem Test mit genau 5 % Fehlalarm. Annahme sind Tagesrenditen ohne Autokorrelation: Mit einer Autokorrelation von
+0,1 steigt der Fehlalarm auf 7,2 bis 8,0 %, mit -0,1 sinkt er auf 2,2 bis 3,1 % (2000 Läufe). Nur simulierte Daten,
keine echten Märkte.

# Grenzen der Differenz (seit 1.7.1)
Bei Signalen, die unabhängig von den Renditen entstehen, trifft die Differenz im Mittel die wahre. Entsteht das Signal
aus vergangenen Renditen (Bewertungs- oder Momentum-Signal, Kurs über einem gleitenden Mittel), ist die Differenz auch
ohne jeden Zusammenhang verschoben (in der Studie mit 1250 Tagen um 0,2 bis 0,4 Streuungen, bei einem sehr trägen
Bewertungssignal um 1,0 bis 1,3); das trifft jeden Test, auch den Welch-Test (dort Fehlalarm bis 12 %). Bei
Vorzeichenwechsel des Signals (`-x` statt `x`) ist die Einteilung nicht spiegelbildlich, wenn eine Quantilsgrenze genau
auf einen Signalwert fällt (der Wert liegt im oberen, links geschlossenen Bereich); Differenz und p sind dann nicht
genau das -1-Fache bzw. gleich.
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
    SimLev.flach_stop("signal_analysis", Vector{Float64}(px), [String(target)]; kurse = true)   # seit 1.7.0: Abbruch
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
    t0i, fwd, _ = SimLev.SLib.ana_forward(Vector{Float64}(px), horizon, step)   # seit 1.7.0 im Kern
    t0 = Int.(t0i)
    s2 = s2all !== nothing ? s2all[t0] : nothing
    cc = [!isnan(sig[t]) && !isnan(fwd[i]) && (s2 === nothing || !isnan(s2[i])) for (i, t) in enumerate(t0)]
    rn = string.(findall(cc))
    dd = d[t0][cc]; sv = sig[t0][cc]; fw = fwd[cc]; s2v = s2 === nothing ? nothing : s2[cc]
    length(sv) < 20 && DA._stop(SimLev.chk_msg("m.int1_2", length(sv)))
    # seit 1.6.5: -0.0 und 0.0 sind ein Wert (wie R und Python); nur für unique (Bereichsgrenzen seit 1.7.0 im Kern)
    svu = sv .+ 0.0
    length(unique(svu)) < 2 && DA._stop(SimLev.chk_msg("b2b.m_int1_4"))
    codes, lv = _cut_bins(sv, breaks === nothing ? Float64(DA._first(bins)) : 0.0, breaks)
    # seit 1.7.0 im Kern (sl_ana_bins): Kennzahlen je Bereich, aller Stichtage und Spread (Welch bzw. bei
    # step < horizon seit 1.7.0 Hansen-Hodrick-Gewichte, Regel 1 des Kerns, Rückfall Bartlett bei nicht positiver
    # Varianz; Lag ceiling(horizon / step) - 1), ppy aus den Handelstagen; seit 1.7.1 (Regeln 4 und 8)
    # Spread-Varianz aus den Tagesrenditen (Kurse px, Stichtage t0i der Zeilen) und Varianz eines Mittels relativ 0 ->
    # se und t NA mit Warnung
    bt, used, ov, sp, verf, nn = SimLev.SLib.ana_bins(Vector{Float64}(sv), Vector{Float64}(fw), Int32.(codes), length(lv),
                                                      horizon, step, Vector{Float64}(d), Vector{Float64}(px),
                                                      Vector{Int32}(t0i[cc]); regel = 13)
    nn[4] > 0 && @warn(SimLev.chk_msg("c.sa_se_null", "signal_analysis", Int(nn[4])))
    bcols = ["bin", "from", "to", _ST_NAMES..., "annualized", "se"]   # se seit 1.7.0
    tab = SimLev.RFrame("bin" => String[lv[j] for j in eachindex(lv) if used[j]],
                        (c => bt[used, i] for (i, c) in enumerate(bcols[2:end]))...)
    spread = SimLev.RVector(sp; names = ["difference", "t", "p"])
    test = _SA_TEST[verf]                           # seit 1.7.0: gerechnetes Verfahren des Spreads
    fit = nothing
    if degree > 0 && length(unique(svu)) > degree + 1
        dfl = SimLev.RFrame("signal" => sv, "forward" => fw; rownames = rn)
        model, r2 = _poly_lm(dfl, Int(degree))
        # seit 1.7.0: ausfallende Terme mit Warnung und tatsächlichem Grad (bis 1.6.6 still, degree nannte weiter d)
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
    # seit 1.7.0 mit dem Namen des gerechneten Tests (bis 1.6.6 immer "Welch-t")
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
    # seit 1.7.0 Standardfehler des gerechneten Verfahrens (Spalte se)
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

"""Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in
core/slk_iba_verteiler.h)."""
_oa_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(60, Float64[Float64(v) for v in x],
                                                            Float64[art; Float64[Float64(p) for p in par]], nout)
