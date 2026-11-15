# Indikatorbibliothek (seit 1.6.6): Persistenz (Hurst, DFA), Varianzquotient, Turbulenz (Kern
# core/indicator_persist.h); Gegenstück zu r/R/indicators_persistence.R und python/simlev/indicators_persistence.py.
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

`"hurst"` (Standard; R/S nach Hurst mit der Korrektur von Anis & Lloyd und dem Faktor von Peters in Werons Form,
Formelblatt §1.19, D8): von den `n` Renditen zählen die letzten `L*`; `L*` ist die kleinste Länge in
`[min(floor(0.99 n), n - 1), n]` mit den meisten Teilern `d`, `scales <= d <= L* / 2`. Je `d`: `L*/d` Blöcke, je
Block `R/S` = Spanne der kumulierten Abweichungen vom Blockmittel durch die Stichproben-SD, `(R/S)_d` = Mittel der
Blöcke; `E(R/S)_d = ((d - 1/2)/d) Gamma((d - 1)/2) / (sqrt(pi) Gamma(d/2)) sum_{i=1}^{d-1} sqrt((d - i)/i)`; `H` =
Steigung (kleinste Quadrate) von `log10((R/S)_d - E(R/S)_d + sqrt(pi d / 2))` gegen `log10 d`. Wie R
`pracma::hurstexp(...)\$Hal`, aber auf den letzten statt den ersten Renditen und mit `E(R/S)` für alle `d` über
`lgamma` (pracma nähert ab `d > 340`, Sprung um 0.22 %).

`"peng"` (DFA nach Pengs Programm `dfa.c`, Formelblatt §1.20, D9): Profil `y_k = sum_{i<=k} (r_i - mean(r))`;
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

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_persistence -->
| method | n | scales | order | Quelle |
|---|---|---|---|---|
| "hurst" | 504 (eigene Festlegung) | 50 (eigene Festlegung) | – | Hurst 1951 (R/S mit Korrektur nach Anis-Lloyd-Peters in Werons Code, D8) |
| "peng" | 504 (eigene Festlegung) | nothing | 1 (Erfinder) | Peng 1994 (DFA nach dfa.c, D9) |

Bereiche: n: ganze Zahl ≥ 8; scales: ganze Zahl ≥ 2 (hurst); ganze Zahl ≥ 3 (peng); order: ganze Zahl ≥ 1.
<!-- indikatoren.tsv: Ende indicator_persistence -->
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
Log-Renditen `e_k` (`n + 1` Kurse > 0, `X = log C`, `N = n`), überlappend und bias-korrigiert (Formelblatt §1.21,
D10): `mu = mean(e)`, `s_a = sum (e - mu)^2 / (N - 1)`, `s_c = sum_{k=q}^{N} (X_k - X_{k-q} - q mu)^2 / m` mit
`m = q (N - q + 1)(1 - q/N)`. `output`: `"ratio"` (Standard) `s_c / s_a` (um 1 zufällig; `ratio(2) - 1` etwa die
Autokorrelation erster Ordnung), `"z"` robuster Testwert `z* = sqrt(N) (ratio - 1) / sqrt(theta)` mit
`theta = sum_{j=1}^{q-1} 4 (1 - j/q)^2 delta(j)`, `delta(j) = N sum_{k>j} d_k d_{k-j} / (sum_k d_k)^2`,
`d_k = (e_k - mu)^2` (Heteroskedastie), `"z_homo"` `sqrt(N) (ratio - 1) / sqrt(2 (2q - 1)(q - 1) / (3q))`. Formeln
wie Python `arch` `VarianceRatio(log C, lags = q, debiased = True, overlap = True)`; R `vrtest::Lo.Mac` rechnet ohne
Bias-Korrektur. Bedingung `q < n`.

Ohne Schwankung (`sqrt(s_a)` im Rundungsrauschen, auch 0) NA mit einem Hinweis und der Zahl dieser Zeilen
(Sonderfallliste 30.1; wie `indicator_sharpe`), `theta = 0`: `"z"` NA. NA vorn
`n`. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei `indicator_ma`. Der Aufwand wächst mit Zeilen mal
Fenster (Laufzeit bei `indicator_ma`).

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_variance_ratio -->
| output | n | q | Quelle |
|---|---|---|---|
| "ratio" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (überlappend, bias-korrigiert, D10) |
| "z" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (z*, heteroskedastie-robust, D10) |
| "z_homo" | 252 (eigene Festlegung) | 2 (eigene Festlegung) | Lo & MacKinlay 1988 (z, homoskedastisch, D10) |

Bereiche: n: ganze Zahl ≥ 3; q: ganze Zahl ≥ 2.
<!-- indikatoren.tsv: Ende indicator_variance_ratio -->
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
`d_t = (r_t - mu)' Sigma^-1 (r_t - mu)` (Kritzman & Li 2010, Gl. 2; Formelblatt §1.22, D11): `r_t` die Log-Renditen
der `k` Kursspalten am Tag `t`, `mu` und `Sigma` (Stichprobe, Divisor `n - 1`) aus den `n` Renditen davor, ohne den
Tag selbst. `per_asset = true`: `d_t / k` (Kinlaw & Turkington 2014). Die Mahalanobis-Distanz
ist `sqrt(d_t)`; bei normalverteilten Renditen liegt `d_t` im Mittel etwa bei `k`. Rechnung über die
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

Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster: eigene Festlegung):

<!-- indikatoren.tsv: Beginn indicator_turbulence -->
| Methode | n | per_asset | Quelle |
|---|---|---|---|
| "kritzman" | 2520 (eigene Festlegung) | false (eigene Festlegung) | Kritzman & Li 2010 |

Bereiche: n: ganze Zahl ≥ 2; per_asset: true oder false.
<!-- indikatoren.tsv: Ende indicator_turbulence -->
"""
function indicator_turbulence(x = nothing; n = nothing, per_asset = nothing, trading = nothing, data = nothing,
                              columns = nothing, trading_days = ("auto", "filled", "all"))
    return _ind_call("indicator_turbulence", x, nothing, Dict{String,Any}("n" => n, "per_asset" => per_asset);
                     trading = trading, data = data, columns = columns, trading_days = trading_days)
end
