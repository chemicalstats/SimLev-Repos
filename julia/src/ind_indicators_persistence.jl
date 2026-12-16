# Indikatorbibliothek (seit 1.6.6): Persistenz (Hurst, DFA), Varianzquotient, Turbulenz (Kern
# core/slk_ind_persist.h); Gegenstück zu r/R/ind_indicators_persistence.R und python/simlev/_ind_indicators_persistence.py.
# Eingebunden am Ende des Moduls Indicators (indicators.jl). Hüllen über _ind_call; hier nur die Regeln zwischen
# Argumenten (_regeln_i3c; die Zahl der Skalen von indicator_persistence kommt aus dem Kern, Aufruf ohne Zeilen) und der
# Weg mehrerer Spalten für indicator_turbulence (_multi: alle Spalten in einem Aufruf, gemeinsame Handelstage = Schnitt
# der Masken).

export indicator_persistence, indicator_turbulence, indicator_variance_ratio

const _I3C = ("indicator_persistence", "indicator_variance_ratio", "indicator_turbulence")

"Regeln zwischen Argumenten (Reihenfolge wie R `.ind_regeln_i3c`): q < n; peng: scales >= order + 2; mindestens zwei
Skalen (Kern); Turbulenz mit Tabelle: n > Zahl der Spalten."
function _regeln_i3c(fn, sp, j, wahl, par, tab, columns)
    fn in _I3C || return nothing
    w(a) = _wert(sp, par, a, j)
    (fn == "indicator_variance_ratio" && !(w("q") < w("n"))) && chk_stop("i3c.q_n", fn)
    if fn == "indicator_persistence"
        (wahl == "peng" && _gesetzt(sp, par, "scales") && w("scales") < w("order") + 2) &&
            chk_stop("i3c.scales_order", fn)
        _, info = _run(sp.fam, sp.ids[j], Float64[], nothing, nothing, par, 1)
        info[1] == 0 && chk_stop("i3c.skalen", fn)
    end
    (fn == "indicator_turbulence" && tab && !(w("n") > length(columns))) &&
        chk_stop("i3c.n_spalten", fn, length(columns))
    return nothing
end

"Mehrere Spalten in einem Aufruf (Eingabe multi): je Spalte Maske mit Hinweisen und Kurse > 0, ein Kernaufruf;
Ergebnis RFrame mit date und einer Spalte (z. B. turbulence), attrs(df)[\"filled\"] = keine gemeinsamen Handelstage
(R `.ind_multi`)."
function _multi(fn, sp, j, par, data, columns, trading_days)
    nr = nrow(data)
    day = nr > 0 ? _tage(DP._e5_data_dates(data, fn, fn * ": data\$date")) : Float64[]
    xs = Vector{Float64}[]
    ms = Vector{Cint}[]
    for col in columns
        xv = DP._as_numeric(data[col])
        mask, _, _ = _spalte_maske(fn, col, xv, data, day, trading_days)
        xs_ = _stufe_x(data, col, xv)      # seit 1.7.0 Rolle "stufe": Vorwert in Lücken, alle Zeilen mit Wert
        xs_ === nothing || (xv = xs_)
        _kurs(xv, fn, "positiv", col)
        push!(xs, xv)
        push!(ms, mask)
    end
    out, info = _run(sp.fam, sp.ids[j], reduce(vcat, xs), reduce(vcat, ms), day, par, 1, length(columns))
    (nr > 0 && info[2] < info[1] && all(isnan, out)) &&
        message(chk_msg("i1a.hinweis_na", fn, Int(info[1]), Int(info[2])))
    info[4] > 0 && message(chk_msg(_flach_msg(fn, nothing, false), fn, Int(info[4])))
    hd = fill(true, nr)
    for m in ms
        hd .&= m .!= 0
    end
    nm = fn[length("indicator_")+1:end]
    df = RFrame(["date", nm], AbstractVector[data["date"], vec(out)]; nrow = nr)
    attrs(df)["filled"] = RFrame([nm], AbstractVector[.!hd]; nrow = nr)
    return df
end

"""
    indicator_persistence(x = nothing; n = nothing, method = ("hurst", "peng"), scales = nothing, order = nothing,
                          trading = nothing, data = nothing, columns = nothing, trading_days = ("auto", "filled", "all"))

Persistenz: Hurst-Exponent (R/S) und DFA (Indikatorbibliothek; R `indicator_persistence`). Skalenexponent über die
letzten `n` Log-Renditen `r = log(C_t / C_{t-1})` (`n + 1` Kurse > 0, Handelstage): um 0.5 zufällig, darüber
anhaltend (Trends setzen sich fort), darunter umkehrend.

`"hurst"` (Standard; R/S nach Hurst mit der Korrektur von Anis & Lloyd und dem Faktor von Peters in Werons Form):
von den `n` Renditen zählen die letzten `L*`; `L*` ist die kleinste Länge in
`[min(floor(0.99 n), n - 1), n]` mit den meisten Teilern `d`, `scales <= d <= L* / 2`. Je `d`: `L*/d` Blöcke, je
Block `R/S` = Spanne der kumulierten Abweichungen vom Blockmittel durch die Stichproben-SD, `(R/S)_d` = Mittel der
Blöcke; `E(R/S)_d = ((d - 1/2)/d) Gamma((d - 1)/2) / (sqrt(pi) Gamma(d/2)) sum_{i=1}^{d-1} sqrt((d - i)/i)`; `H` =
Steigung (kleinste Quadrate) von `log10((R/S)_d - E(R/S)_d + sqrt(pi d / 2))` gegen `log10 d`. Wie R
`pracma::hurstexp(...)\$Hal`, aber auf den letzten statt den ersten Renditen und mit `E(R/S)` für alle `d` über
`lgamma` (pracma nähert ab `d > 340`, Sprung um 0.22 %).

Streuung: Mit den Standards (`n = 504`, `scales = 50`) gehen nur sieben Skalen in die Steigung ein; bei unabhängigen
Renditen streut H mit einer Standardabweichung von etwa 0.09 (5 bis 95 %: etwa 0.34 bis 0.65, rund 60 % der Werte
außerhalb 0.45 bis 0.55), ein AR(1) mit phi = 0.2 ist davon nicht zu unterscheiden (etwa 0.53 gegen 0.49). Mit n = 1008
sinkt die Standardabweichung auf etwa 0.06, mit n = 2520 auf etwa 0.04; die ersten 4 bzw. 10 Jahre bleiben dann leer.
Werte nahe 0.5 sind mit den Standards keine Aussage über Trend oder Umkehr; Weron (2002) gibt empirische
Konfidenzbereiche des R/S-Schätzers je Fensterlänge an.

`"peng"` (DFA nach Pengs Programm `dfa.c`): Profil `y_k = sum_{i<=k} (r_i - mean(r))`;
Boxgrößen `s_1 = scales` (ohne Angabe `2 order + 2`), `s_j = floor(s_1 2^((j-1)/8) + 1/2)`, nur wenn größer als die
vorige, bis `floor(n / 4)`; je `s` Boxen vom Fensteranfang (der Rest am Ende entfällt), je Box ein Polynom der Ordnung
`order` nach kleinsten Quadraten, `F(s) = sqrt(Summe der Restquadrate / (floor(n/s) s))`; `alpha` = Steigung von
`log10 F(s)` gegen `log10 s`. `scales >= order + 2`.

Ohne Schwankung (ein Block mit Standardabweichung bzw. ein `F(s)` im Rundungsrauschen, `<= 16 sqrt(c) eps
(1 + max|v|)` über `c` Werte, auch 0) NA mit einem Hinweis und der Zahl dieser Zeilen (Sonderfallliste 29.1, 29.2;
wie `indicator_sharpe`). Fehler, wenn `n` und `scales` weniger als zwei
Skalen ergeben (29.4). NA vorn `n`. Je Zeile rechnet der Kern nur die Blöcke bzw. Boxen, die dort enden (jeder gilt
für alle Fenster, die ihn enthalten); gemessen etwa 4 s (`"hurst"`) bzw. 9 s (`"peng"`) für 10^6 Zeilen mit `n = 504`.
Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei `indicator_ma`.

<!-- indikatoren.tsv: Beginn Argumente indicator_persistence -->
# Argumente
- `x`: Numerischer Vektor oder eine Tabelle (dann wie `data`); Kurse > 0.
- `n`: Zahl der Log-Renditen im Fenster (ganze Zahl ≥ 8; n + 1 Kurse, Handelstage); Standard 504.
- `method`: `"hurst"` (Standard) oder `"peng"`.
- `scales`: Kleinste Skala: bei `"hurst"` die kleinste Teilfensterlänge d (Standard 50, eigene Festlegung nach Weron
  2002), bei `"peng"` die kleinste Box (ohne Angabe 2 order + 2 wie `dfa.c`; mindestens order + 2).
- `order`: Nur `"peng"`: Ordnung des Trendpolynoms je Box (ganze Zahl ≥ 1, Standard 1).
- `trading`, `data`, `columns`, `trading_days`: Eingabeform und Handelstage wie bei `indicator_ma`.
<!-- indikatoren.tsv: Ende Argumente indicator_persistence -->

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_persistence -->
| method | n | scales | order | Quelle |
|---|---|---|---|---|
| "hurst" | 504 (eigene Festlegung) | 50 (eigene Festlegung) | – | Hurst 1951 (R/S mit Korrektur nach Anis-Lloyd-Peters in Werons Code) |
| "peng" | 504 (eigene Festlegung) | nothing | 1 (Erfinder) | Peng 1994 (DFA nach dfa.c) |

Bereiche: n: ganze Zahl ≥ 8; scales: ganze Zahl ≥ 2 (hurst); ganze Zahl ≥ 3 (peng); order: ganze Zahl ≥ 1.
<!-- indikatoren.tsv: Ende indicator_persistence -->

<!-- indikatoren.tsv: Beginn Beispiel indicator_persistence -->
# Beispiel
```julia
using SimLev, Random, Dates
rng = MersenneTwister(1)
x = 100 .* exp.(cumsum((0 .+ 0.01 .* randn(rng, 300))))
println(indicator_persistence(x; n = 200, scales = 10))
println(indicator_persistence(x; n = 200, method = "peng"))
```
<!-- indikatoren.tsv: Ende Beispiel indicator_persistence -->
"""
function indicator_persistence(x = nothing; n = nothing, method = ("hurst", "peng"), scales = nothing, order = nothing,
                               trading = nothing, data = nothing, columns = nothing,
                               trading_days = ("auto", "filled", "all"))
    return _ind_call("indicator_persistence", x, method,
                     Dict{String,Any}("n" => n, "scales" => scales, "order" => order);
                     trading = trading, data = data, columns = columns, trading_days = trading_days)
end

"""
    indicator_variance_ratio(x = nothing; n = nothing, output = ("ratio", "z", "z_homo"), q = nothing,
                             trading = nothing, data = nothing, columns = nothing,
                             trading_days = ("auto", "filled", "all"))

Varianzquotient nach Lo und MacKinlay (Indikatorbibliothek; R `indicator_variance_ratio`). Über die letzten `n`
Log-Renditen `e_k` (`n + 1` Kurse > 0, `X = log C`, `N = n`), überlappend und bias-korrigiert):
`mu = mean(e)`, `s_a = sum (e - mu)^2 / (N - 1)`, `s_c = sum_{k=q}^{N} (X_k - X_{k-q} - q mu)^2 / m` mit
`m = q (N - q + 1)(1 - q/N)`. `output`: `"ratio"` (Standard) `s_c / s_a` (um 1 zufällig; `ratio(2) - 1` etwa die
Autokorrelation erster Ordnung), `"z"` robuster Testwert `z* = sqrt(N) (ratio - 1) / sqrt(theta)` mit
`theta = sum_{j=1}^{q-1} 4 (1 - j/q)^2 delta(j)`, `delta(j) = N sum_{k>j} d_k d_{k-j} / (sum_k d_k)^2`,
`d_k = (e_k - mu)^2` (Heteroskedastie), `"z_homo"` `sqrt(N) (ratio - 1) / sqrt(2 (2q - 1)(q - 1) / (3q))`. Formeln
wie Python `arch` `VarianceRatio(log C, lags = q, debiased = True, overlap = True)`; R `vrtest::Lo.Mac` rechnet ohne
Bias-Korrektur. Bedingung `q < n`. Die Testwerte `"z"` und `"z_homo"` sind nur für q klein gegen n annähernd standardnormal (Lo & MacKinlay 1988, asymptotisch für festes q und wachsendes n); bei großem q / n ist die Normalnäherung schlecht, dann den Wert nicht als p-Wert lesen. Zahl dazu aus Lo & MacKinlay (1989, Abschnitt 4.1): Weil der Quotient nicht unter 0 fällt, ist der Testwert unter Homoskedastie nach unten beschränkt (Schranke der Quelle `-sqrt(3 n / (2 q))`, gilt ab q = 3; aus der Formel oben genau `-sqrt(3 q n / (2 (2q - 1)(q - 1)))`); bei `q = n/2` sind das nach der Quelle −1,73, am linken Rand wird dann zum 5-%-Niveau nie verworfen. Die Autoren rechnen deshalb nur mit q bis zur halben Stichprobe (Faustregel: `q <= n/2`); nach ihren Simulationen (Abschnitt 3.1) kommen bei großem q / n fast alle Ablehnungen vom oberen Rand.

Ohne Schwankung (`sqrt(s_a)` im Rundungsrauschen, auch 0) NA mit einem Hinweis und der Zahl dieser Zeilen
(Sonderfallliste 30.1; wie `indicator_sharpe`), `theta = 0`: `"z"` NA. NA vorn
`n`. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei `indicator_ma`. Der Aufwand wächst mit Zeilen mal
Fenster (Laufzeit bei `indicator_ma`).

<!-- indikatoren.tsv: Beginn Argumente indicator_variance_ratio -->
# Argumente
- `x`: Numerischer Vektor oder eine Tabelle (dann wie `data`); Kurse > 0.
- `n`: Zahl der Renditen im Fenster (ganze Zahl ≥ 3; n + 1 Kurse, Handelstage); Standard 252.
- `output`: `"ratio"` (Standard), `"z"` (heteroskedastie-robuster Testwert z^*) oder `"z_homo"` (Testwert unter
  Homoskedastie).
- `q`: Länge der Mehrperiodenrenditen (ganze Zahl ≥ 2, kleiner als `n`); Standard 2.
- `trading`, `data`, `columns`, `trading_days`: Eingabeform und Handelstage wie bei `indicator_ma`.
<!-- indikatoren.tsv: Ende Argumente indicator_variance_ratio -->

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_variance_ratio -->
| output | n | q | Quelle |
|---|---|---|---|
| "ratio" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (überlappend, bias-korrigiert) |
| "z" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (z*, heteroskedastie-robust) |
| "z_homo" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (z, homoskedastisch) |

Bereiche: n: ganze Zahl ≥ 3; q: ganze Zahl ≥ 2.
<!-- indikatoren.tsv: Ende indicator_variance_ratio -->

<!-- indikatoren.tsv: Beginn Beispiel indicator_variance_ratio -->
# Beispiel
```julia
using SimLev, Random, Dates
rng = MersenneTwister(1)
x = 100 .* exp.(cumsum((0 .+ 0.01 .* randn(rng, 300))))
println(indicator_variance_ratio(x; n = 100))
println(indicator_variance_ratio(x; n = 100, q = 4, output = "z"))
```
<!-- indikatoren.tsv: Ende Beispiel indicator_variance_ratio -->
"""
function indicator_variance_ratio(x = nothing; n = nothing, output = ("ratio", "z", "z_homo"), q = nothing,
                                  trading = nothing, data = nothing, columns = nothing,
                                  trading_days = ("auto", "filled", "all"))
    return _ind_call("indicator_variance_ratio", x, output, Dict{String,Any}("n" => n, "q" => q);
                     trading = trading, data = data, columns = columns, trading_days = trading_days)
end

"""
    indicator_turbulence(x = nothing; n = nothing, per_asset = nothing, trading = nothing, data = nothing,
                         columns = nothing, trading_days = ("auto", "filled", "all"))

Finanzielle Turbulenz nach Kritzman und Li (Indikatorbibliothek; R `indicator_turbulence`).
`d_t = (r_t - mu)' Sigma^-1 (r_t - mu)` (Kritzman & Li 2010, Gl. 2): `r_t` die Log-Renditen
der `k` Kursspalten am Tag `t`, `mu` und `Sigma` (Stichprobe, Divisor `n - 1`) aus den `n` Renditen davor, ohne den
Tag selbst. `per_asset = true`: `d_t / k` (Kinlaw & Turkington 2014). Die Mahalanobis-Distanz
ist `sqrt(d_t)`; bei normalverteilten Renditen und `n` groß gegenüber `k` liegt `d_t` im Mittel etwa bei `k`
(bei kleinerem `n` darüber). Rechnung über die
Cholesky-Zerlegung der Korrelationsmatrix (keine Inverse).

Eingabe: Tabelle (`x` oder `data`, `RFrame` mit `date`) mit den Kursspalten `columns` (Kurse > 0); gerechnet wird auf
den gemeinsamen Handelstagen aller Spalten (Tag zählt, wenn er für jede Spalte Handelstag ist), ein
nicht endlicher Wert in einer Spalte beendet den Abschnitt für alle. Ergebnis: `RFrame` mit `date` und `turbulence`,
`attrs(df)["filled"]` = keine gemeinsamen Handelstage. Ein Vektor `x` gilt als eine Spalte (Ergebnis Vektor).
Bedingung `n` größer als die Zahl der Spalten (Sonderfallliste 31.2).

Spalte ohne Schwankung im Fenster (Standardabweichung im Rundungsrauschen, auch 0) oder Kovarianz numerisch singulär
(kleinstes Pivot der Zerlegung, `1 - R^2` einer Spalte gegen die vorigen, unter `(k + 1) 2^-47`) NA mit einem
Hinweis und der Zahl dieser Zeilen (31.1, 31.3; wie `indicator_sharpe`). NA
vorn `n + 1`. Fehler bei `n <= k`. Mittel und Kovarianz laufen als kompensierte gleitende Summen mit Neuaufbau alle
4096 Schritte (je Zeile `O(k^2 + k^3)`); verliert die Differenz Stellen (Mittel einer Spalte über 9,9
Standardabweichungen, praktisch nur bei fast konstanter Rendite), rechnet die Zeile mit zwei Durchgängen; gegen 200 Bit
höchstens 3e-13 relativ (fast gleichlaufende Spalten), sonst unter 1e-14. Handelstage, fehlende Werte und Hinweise wie
bei `indicator_ma`.

<!-- indikatoren.tsv: Beginn Argumente indicator_turbulence -->
# Argumente
- `x`: Tabelle (dann wie `data`) oder numerischer Vektor (eine Anlage); Kurse > 0.
- `n`: Zahl der Renditen vor dem Tag, aus denen Mittel und Kovarianz kommen (ganze Zahl ≥ 2, größer als die Zahl der
  Spalten; Handelstage); Standard 2520.
- `per_asset`: `true`: geteilt durch die Zahl der Anlagen (Kinlaw und Turkington 2014); Standard `false`.
- `trading`, `data`, `columns`, `trading_days`: Eingabeform und Handelstage wie bei `indicator_ma`; bei einer
  Tabelle zählen alle Spalten in `columns` zusammen.
<!-- indikatoren.tsv: Ende Argumente indicator_turbulence -->

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_turbulence -->
| Methode | n | per_asset | Quelle |
|---|---|---|---|
| "kritzman" | 2520 (eigene Festlegung) | false (eigene Festlegung) | Kritzman & Li 2010 |

Bereiche: n: ganze Zahl ≥ 2; per_asset: true oder false.
<!-- indikatoren.tsv: Ende indicator_turbulence -->

<!-- indikatoren.tsv: Beginn Beispiel indicator_turbulence -->
# Beispiel
```julia
using SimLev, Random, Dates
rng = MersenneTwister(1)
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:299), "a" => 100 .* exp.(cumsum((0 .+ 0.01 .* randn(rng, 300)))), "b" => 50 .* exp.(cumsum((0 .+ 0.02 .* randn(rng, 300)))))
println(indicator_turbulence(d; n = 100, columns = ["a", "b"]))
```
<!-- indikatoren.tsv: Ende Beispiel indicator_turbulence -->
"""
function indicator_turbulence(x = nothing; n = nothing, per_asset = nothing, trading = nothing, data = nothing,
                              columns = nothing, trading_days = ("auto", "filled", "all"))
    return _ind_call("indicator_turbulence", x, nothing, Dict{String,Any}("n" => n, "per_asset" => per_asset);
                     trading = trading, data = data, columns = columns, trading_days = trading_days)
end
