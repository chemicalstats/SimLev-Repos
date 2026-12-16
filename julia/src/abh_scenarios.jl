# Scenarios – Gegenstück zu r/R/por_scenarios.R und python/simlev/_por_scenarios.py
#
#   scenario_entropy_pooling()   gewichtet Szenarien so um, dass sie eigene Annahmen
#                       ("Views") erfüllen, bei minimaler relativer Entropie
#                       (Meucci 2008, Fully Flexible Probabilities)
#   view_mean(), view_prob(), view_vol()   Bausteine für Annahmen
#   scenario_copula()  Szenarien aus t- bzw. Gauss-Copula mit empirischen
#                       Rändern, optional unter Stress
#   scenario_risk()     Portfolio-Kennzahlen auf (gewichteten) Szenarien
#   scenario_crisis()     ein Portfolio durch historische Krisenfenster
#
# `view_prob(expr, …)`: `expr` ist ein Ausdruck als Text in R-Syntax über den
# Spalten der Szenarien (z. B. "aktien < -2 & inflation > 2"), ausgewertet wie
# `Dependence._eval_condition` mit dem gemeinsamen Auswerter `SimLev.RExpr`
# (R-Syntax, Vorrang und NA-Logik wie R; freie Variablen aus `env`).

"Szenario-Tabelle aus Daten (Renditen in Prozent je Periode, Zustände verzögert) oder `as.data.frame(x)`."
function _scen_frame(x, assets, states, frequency, fn)
    D = _D()
    # seit 1.6.4 vor der Rechnung (R `.scen_frame`): Namen ohne NA, doppelte und "date", keine gemeinsame
    # Spalte; Kursdaten wie `_e4_data`, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten
    assets = D._e4_names(assets, fn, "assets")
    states = D._e4_names(states, fn, "states"; null_ok = true)
    D._e4_disjoint(assets, states, fn, "assets", "states")
    cols = states === nothing ? assets : vcat(assets, states)
    if x isa RFrame && haskey(x, "date")
        D._e4_data(x, cols, fn)
    elseif x isa RFrame
        SimLev.chk_cols(x, cols, fn)
        for k in cols
            D._e4_numcol(x, k, fn)
        end
    elseif x isa NamedMat && x.colnames !== nothing
        SimLev.chk_cols([c => nothing for c in x.colnames], cols, fn)   # seit 1.6.4 wie R (bis 1.6.3 KeyError)
    elseif !(x isa NamedMat || (x isa AbstractMatrix && all(D._e4_numscalar, x)))
        SimLev.chk_stop("e4.szenarien", fn)
    else                                                       # seit 1.6.5: Matrix ohne Namen hat V1, V2, ... (wie R)
        SimLev.chk_cols(["V$j" => nothing for j in 1:size(x, 2)], cols, fn)
    end
    if D._is_frame(x) && haskey(D._as_frame(x), "date")
        SimLev.nrow(D._as_frame(x)) < 2 && SimLev.chk_stop("e4.wenige", fn)   # seit 1.6.4 (0 oder 1 Zeile)
        rd = D._dep_returns(x, assets, states, frequency)
        for a in D._as_names(assets)
            xa = Float64[Float64(v) for v in _fvec(rd[a])]; pa = Vector{Float64}(undef, length(xa))
            SimLev.CAbi.check(SimLev.SLib.simlev_c_abh_pct_returns(xa, length(xa), pa, length(pa)))
            rd[a] = pa                         # Renditen in Prozent (seit 1.7.0 im Kern)
        end
        ok = D._complete_rows((rd[c] for c in names(rd))...)
        count(ok) < 2 && SimLev.chk_stop("e4.wenige", fn)
        return SimLev.rows(rd, findall(ok))
    end
    S = if D._is_frame(x)
        D._as_frame(x)
    elseif x isa NamedMat && x.colnames !== nothing
        M = _fmat(x)
        RFrame((x.colnames[j] => M[:, j] for j in 1:size(M, 2))...)
    else
        M = _fmat(x)
        RFrame(("V$j" => M[:, j] for j in 1:size(M, 2))...)
    end
    for k in cols                                              # seit 1.6.5: nur endliche Werte
        all(isfinite, _fvec(S[k])) || SimLev.chk_stop("e3.werte", fn, "Spalte '$k'")
    end
    S
end

"Benannte Liste (Stress-Bänder): Paare Name => Wert in Reihenfolge; `nothing`, wenn unbenannt."
function _named_list(x)
    x isa NamedTuple && return [String(k) => v for (k, v) in pairs(x)]
    x isa AbstractDict && return [String(k) => v for (k, v) in x]
    x isa AbstractVector{<:Pair} && return [String(p.first) => p.second for p in x]
    nothing
end

"""
    scenario_copula(x, assets; n = 10000, family = "t", stress = nothing, frequency = "week", seed = nothing,
                    families = nothing, structure = nothing, truncation = nothing, criterion = "bic_aic",
                    independence = nothing, copula = nothing)

Szenarien aus einer Copula mit empirischen Rändern.

Passt eine t-Copula (oder Gauß-Copula) an die Periodenrenditen an: Korrelationsmatrix aus Kendalls Tau (ρ =
sin(πτ/2); liegt ihr kleinster Eigenwert unter 1e-6, werden Eigenwerte unter 1e-6 auf 1e-6 angehoben und die
Matrix wieder auf Korrelationen normiert), Freiheitsgrade per Profil-Likelihood auf den Rängen, Ränder empirisch. Mit `stress` wird bedingt
simuliert: Die genannten Anlagen werden in ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 %
der Wochen), die übrigen folgen der bedingten Copula-Verteilung - so zeigt sich, was die Abhängigkeitsstruktur
für die anderen Anlagen in solchen Phasen erwarten lässt (einschließlich gemeinsamer Abstürze bei der
t-Copula).

Experimentell: Die Copula-Familien `galambos`, `tawn1` und `tawn2` sind seit 1.7.1 experimentell (Grund bei
`copula_fit()`, Abschnitt „Experimentell“): nur mit Namen in `families`, nicht in der Standardliste und nicht in
`"all"`. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
`SIMLEV_EXPERIMENTAL=0` schaltet ihn ab.

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus) oder fertige Tabelle von
  Periodenrenditen ohne `date`.
- `assets`: Zeichenvektor der Kurs- bzw. Renditespalten.
- `n`: Anzahl Szenarien (ganze Zahl, Standard 10000).
  Seit 1.6.4 höchstens 10^8.
- `family`: Copula: `"t"` (Standard) oder `"gaussian"` (eine elliptische Copula für alle Reihen; nicht zusammen mit
  `families`, `structure` oder `copula`).
- `stress`: Optional benannte Liste von Quantilbändern je Anlage als Anteile `[von, bis]` mit 0 <= von < bis
  <= 1, z. B. `(aktien = [0, 0.05],)` (schlechteste 5 % der Perioden). Unbenannte Einträge, unbekannte Anlagen
  und ungültige Bänder sind ein Fehler. `nothing` (Standard) = unbedingte Simulation. Die Randverteilungen sind empirisch und enden am historischen Minimum bzw. Maximum: Stress-Szenarien
  werden je Anlage nie schlechter als deren schlechteste beobachtete Periode (ein Portfolio kann darunter
  liegen), und ein Band unter 1/T häuft sich auf diesem Wert.
  Reicht ein Band unter 1/T bzw. über 1 - 1/T (T = Anzahl Perioden), kommt seit 1.6.5 ein Hinweis.
- `frequency`: Renditefrequenz bei Kursdaten: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`.
- `seed`: Startwert der Ziehung. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und
  der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein Startwert aus dem
  Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern dann verschiedene
  Ergebnisse. `Random.seed!()` wirkt nicht.
- `families`: Seit 1.6.6: Kandidaten je Paar wie in `copula_vine_fit()` (`"all"` oder Namen; ein Name ohne Rotation
  steht für alle zum Vorzeichen von Kendalls Tau passenden Drehungen). Mit `families`, `structure` oder `copula`
  rechnet die Funktion mit einer Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) statt der einen
  elliptischen Copula. `nothing` (Standard) = bisheriger Weg.
- `structure`: Seit 1.6.6: `"rvine"`, `"cvine"` oder `"dvine"` (ab drei Reihen; ohne Angabe bei gesetztem
  `families` `"rvine"`). `nothing` (Standard) = bisheriger Weg, sofern `families` und `copula` fehlen.
- `truncation`, `criterion`, `independence`: Seit 1.6.6: wie in `copula_vine_fit()` (Kürzung, `"bic_aic"`, `"aic"` oder
  `"bic"`, Unabhängigkeitstest); nur zusammen mit `families` oder `structure`. Seit 1.7.1 gilt ohne `criterion` mit
  `families = "all"` oder ohne `families` der neue Standard von `copula_vine_fit()` (sechs Familien, Unabhängigkeit nach
  dem BIC, sonst Familie nach dem AIC; bei zwei Reihen simuliert die Funktion dann unabhängig, wenn das Paar unabhängig
  ist), mit einer eigenen Familienliste wie bis 1.7.0 `"aic"`; `criterion = "aic"` gibt die Wahl der Vergleichspakete.
- `copula`: Seit 1.6.6: fertige Anpassung aus `copula_vine_fit()` an dieselben `assets` (wiederverwendbar für
  mehrere Stress-Fälle; die Ränder kommen aus `x`). Dann sind `families`, `structure`, `truncation`, `criterion`
  und `independence` nicht anzugeben.

# Rückgabe
Objekt der Klasse `SimLevScenarios` mit `scenarios` (Tabelle (RFrame) mit `n` Zeilen, eine Spalte je Anlage,
in der Einheit der Eingangsrenditen, bei Kursdaten Prozent je Periode), `prob` und `prior` (je 1 / n),
`effective_n` (= n), `copula` (Liste: `family`, `correlation`, `df`; `Inf` bei `"gaussian"`; seit 1.6.6 im neuen
Weg `family` = Struktur `"rvine"`/`"cvine"`/`"dvine"` bzw. Name der Paar-Copula, `correlation` = sin(πτ/2) (nur
beschreibend), `df` = NA und `vine` (Ergebnis von `copula_vine_fit()`) bzw. bei zwei Reihen `pair` (Tabelle der
Paar-Copula) und `criterion`), `stress`,
`summary` (`var`, `mean_prior`, `sd_prior` der Historie, `mean_post`, `sd_post` der Szenarien), `correlation`
(Pearson-Korrelation der Szenarien), `assets`, `frequency`, `kind` (`"copula"`). Methode `print`; weiter mit
`scenario_risk()`.

# Details
Die Periodenrenditen werden wie bei `scenario_entropy_pooling()` gebildet (einfache Renditen in Prozent je
Periode aus Kursdaten; eine fertige Tabelle ohne `date` wird unverändert verwendet). Die Ränder sind die
empirischen Quantilfunktionen mit linearer Interpolation zwischen den Stützstellen (i - 0.5)/T für den i-kleinsten
von T historischen Werten (außerhalb konstant); simulierte Werte liegen daher nie außerhalb der
historischen Spannweite. Die Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der Obergrenze 100,
gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind dann von der Gauß-Copula kaum zu unterscheiden). Bei einer
Anlage in
`stress` wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren werden deren Werte gemeinsam aus der
Copula gezogen und nur Ziehungen behalten, die in allen Bändern liegen (Verwerfungsverfahren, exakt bedingt;
bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine `n` Treffer liefert, bricht die Funktion ab; seit
1.7.0 schon früher, sobald die bisherige Trefferquote auch mit einem Zuschlag von rund fünf Standardabweichungen keine
`n` Treffer bis 5e7 Ziehungen erwarten lässt).

Seit 1.6.6 (neuer Weg mit `families`, `structure` oder `copula`): Paar- bzw. Vine-Copula aus `copula_vine_fit()`,
Simulation über die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte Zahlen in der Ziehreihenfolge
der Vine). Mit `stress` steht die Stress-Anlage mit dem schmalsten Band (Gleichstand: die zuerst genannte) vorn in
der Ziehreihenfolge und wird gleichverteilt im Band gezogen; jede Vine erlaubt jede Reihe als erste, das Modell
bleibt dasselbe wie ohne `stress`. Weitere Stress-Anlagen stehen so früh wie möglich; eine Ziehung wird verworfen,
sobald eine ihr Band verfehlt (exakt bedingt; Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen
je Szenario). Ohne die neuen Angaben rechnet die Funktion Bit für Bit wie bis 1.6.5.

# Literatur
Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009), Insurance: Mathematics and Economics 44(2), 182-198; Dissmann,
J., Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational Statistics & Data Analysis 59, 52-69; Czado, C.
(2019), Analyzing Dependent Data with Vine Copulas, Springer (Paar- und Vine-Copula wie bei `copula_vine_fit`).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
e = randn(rng, n)
d["aktien"] = 100 .* cumprod(1 .+ 0.01 .* e)
d["anleihen"] = 100 .* cumprod(1 .+ 0.004 .* (0.3 .* e .+ randn(rng, n)))
cs = scenario_copula(d, ["aktien", "anleihen"]; n = 2000, stress = (aktien = [0, 0.05],), seed = 1)
println(scenario_risk(cs, (aktien = 0.6, anleihen = 0.4)))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Anlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
"""
function scenario_copula(x, assets; n = 10000, family = ("t", "gaussian"), stress = nothing,
                          frequency = ("week", "day", "month"), seed = nothing, families = nothing, structure = nothing,
                          truncation = nothing, criterion = ("bic_aic", "aic", "bic"), independence = nothing, copula = nothing)
    D = _D()
    # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula; ohne
    # diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
    if families !== nothing || structure !== nothing || copula !== nothing
        return _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                                 independence, copula)
    end
    (truncation !== nothing || !(criterion isa Tuple && criterion == ("bic_aic", "aic", "bic")) || independence !== nothing) &&
        chk_stop("co2.copula_alt")
    family = D._match_arg(family, ("t", "gaussian"); fn = "scenario_copula", arg = "family")
    frequency = D._match_arg(frequency, ("week", "day", "month"); fn = "scenario_copula", arg = "frequency")
    fn = "scenario_copula"
    n = D._e4_count(n, fn, "n")
    S = _scen_frame(x, assets, nothing, frequency, fn)
    assets = D._as_names(assets)
    X = reshape(reduce(hcat, [_fvec(S[a]) for a in assets]), SimLev.nrow(S), length(assets))
    Tn, k = size(X)
    X = Matrix{Float64}(X)
    SimLev.flach_stop(fn, X, assets)              # seit 1.7.0: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    # seit 1.7.0 im Kern (core/slc_abh_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
    # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
    th = family == "t" ? SimLev.SLib.nthreads() : 1
    R, nu, korr, rand, sdk, _ = SimLev.SLib.scen_cop_fit(X, family == "t" ? 0 : 1, th)
    sdk && @warn "the standard deviation is zero"
    # seit 1.6.6: Hinweis bei nu an der Obergrenze 100 (Szenarien unverändert)
    rand & 1 != 0 &&
        SimLev.Dependence.message(SimLev.chk_msg("bi.copula_nu_rand", fn, SimLev.RFmt.format(nu; digits = 6)))
    st_list = stress === nothing ? nothing : _scen_stress_check(stress, assets, Tn, fn)
    n = Int(n)
    rs = SimLev.SLib.main_stream(seed, "scenario_copula")                    # Hauptstrom
    st = st_list === nothing ? Int32[] : Int32[findfirst(==(p.first), assets) for p in st_list]
    lo = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[1]) for p in st_list]
    hi = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[2]) for p in st_list]
    # seit 1.7.0 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
    # 5e7 Zeilen), übrige Anlagen bedingt
    Z, hits, drawn = SimLev.SLib.scen_cop_draw(R, nu, n, st, lo, hi, th; stream = rs)
    hits < n && error(chk_msg("c.m_draw", D._sprintf("%.1e", hits / drawn), D._sprintf("%.0e", drawn)))
    cop = RList("family" => family, "correlation" => korr ? R : NamedMat(R; rownames = assets, colnames = assets),
                "df" => nu)
    stress_out = stress === nothing ? nothing : RList((p.first => p.second for p in st_list)...)
    _scen_cop_out(X, Z, n, isfinite(nu) ? 0 : 1, nu, th, assets, frequency, stress_out, cop)
end

"""Ränder, Zusammenfassung und Ergebnis beider Wege (seit 1.7.0 im Kern, `sl_scen_cop_margins`):
`Y[:, j] = approx((1:T - 0.5) / T, sort(X[:, j]), V[:, j], rule = 2)` mit V = pt bzw. pnorm der Ziehung (art 0, 1)
oder der gleichverteilten Ziehung der Vine (art 2)."""
function _scen_cop_out(X, Z, n, art, nu, th, assets, frequency, stress_out, cop)
    Y, summ, C, sd0 = SimLev.SLib.scen_cop_margins(Matrix{Float64}(X), Matrix{Float64}(Z), art, Float64(nu), th)
    k = length(assets)
    out = RList(; class = ["SimLevScenarios"])
    out["scenarios"] = RFrame((assets[j] => Y[:, j] for j in 1:k)...)
    ew = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_abh_equal_w(Float64(n), ew, length(ew)))
    w1 = ew[1]                                                  # gleiche Gewichte (seit 1.7.0 im Kern)
    out["prob"] = fill(w1, n)
    out["prior"] = fill(w1, n)
    out["assets"] = assets
    out["states"] = nothing
    out["effective_n"] = n
    out["copula"] = cop
    out["stress"] = stress_out
    out["summary"] = RFrame("var" => assets, "mean_prior" => summ[:, 1], "mean_post" => summ[:, 2],
                            "sd_prior" => summ[:, 3], "sd_post" => summ[:, 4])
    sd0 && @warn "the standard deviation is zero"
    out["correlation"] = NamedMat(C; rownames = assets, colnames = assets)
    out["frequency"] = frequency
    out["kind"] = "copula"
    out
end

"Stress-Angabe prüfen wie der bisherige Weg (R `.scen_stress_check`); Ergebnis Paare Name => Band."
function _scen_stress_check(stress, assets, Tn, fn)
    st_list = _named_list(stress)
    if st_list === nothing || isempty(st_list) || any(p -> p.first == "", st_list) ||
       length(unique(first.(st_list))) < length(st_list)
        chk_stop("c.m_ll_t")
    end
    unk = [p.first for p in st_list if !(p.first in assets)]
    isempty(unk) || error(chk_msg("m.ll_t", join(["'$u'" for u in unique(unk)], ", "), join(assets, ", ")))
    for (a, b) in st_list
        ba = b isa AbstractVector || b isa Tuple ? collect(b) : Any[b]
        good = length(ba) == 2 && all(_is_num_scalar, ba) && all(v -> isfinite(Float64(v)), ba) &&
               ba[1] >= 0 && ba[2] <= 1 && ba[1] < ba[2]
        good || chk_stop("c.m_ll_t_2", a)
    end
    for (a, b) in st_list
        ba = b isa AbstractVector || b isa Tuple ? collect(b) : Any[b]
        (Float64(ba[1]) < 1 / Tn || Float64(ba[2]) > 1 - 1 / Tn) &&
            SimLev.Dependence.message(SimLev.chk_msg("c.copula_rand", fn, a, Tn))
    end
    st_list
end

"Neuer Weg (seit 1.6.6) wie R `.scen_copula_vine`: Paar- bzw. Vine-Copula, Simulation im Kern."
_cop_feld(x, k) = haskey(x, k) ? x[k] : nothing
_cop_zahl(v) = v isa Real && !(v isa Bool)
_cop_text(v) = v isa AbstractString

"""Form eines Felds für `co2.copula_veraendert` wie R `.scen_cop_form`: "fehlt" (nicht vorhanden oder `nothing`), sonst
die Abmessungen "r x c" (Matrix, Tabelle) bzw. die Länge; passt die Art nicht (`:zahl` Zahlen ohne logische Werte,
`:text` Zeichenketten, `:tabelle` Tabelle oder Abbildung), folgt ", keine Zahlen", ", kein Text" bzw. ", keine
Tabelle"."""
function _scen_cop_form(x, art::Symbol)
    x === nothing && return "fehlt"
    f = x isa AbstractArray ? (ndims(x) == 1 ? string(length(x)) : join(size(x), " x ")) :
        x isa RFrame ? join(size(x), " x ") : x isa Union{AbstractDict,Tuple} ? string(length(x)) : "1"
    ok = art === :tabelle ? (x isa RFrame || x isa AbstractDict) :
         x isa Union{AbstractArray,Tuple} ? all(art === :zahl ? _cop_zahl : _cop_text, x) :
         x isa RFrame || x isa AbstractDict ? false : (art === :zahl ? _cop_zahl(x) : _cop_text(x))
    ok && return f
    return string(f, art === :zahl ? ", keine Zahlen" : art === :text ? ", kein Text" : ", keine Tabelle")
end

"""Übergebenes Objekt (`copula` aus `copula_vine_fit()`) gegen die Formen seiner Felder prüfen, bevor es in den Kern
geht (wie R `.scen_cop_unveraendert`, gleiche Folge: assets, matrix, pairs, pairs.var1, pairs.var2, pairs.family,
pairs.par1, pairs.par2, tau; das erste abweichende Feld wird gemeldet)."""
function _scen_cop_unveraendert(copula)
    bad(name, ist, soll) = chk_stop("co2.copula_veraendert", name, ist, soll)
    chk(name, x, art, soll) = (f = _scen_cop_form(x, art); f == soll || bad(name, f, soll))
    a = _cop_feld(copula, "assets")
    fa = _scen_cop_form(a, :text)
    (a isa Union{AbstractVector,Tuple} && all(_cop_text, a) && length(a) >= 2) || bad("assets", fa, "mindestens 2")
    d = length(a); ne = SimLev.SLib.vine_paare(d); dd = "$d x $d"   # Zahl der Paare aus dem Kern
    chk("matrix", _cop_feld(copula, "matrix"), :zahl, dd)
    p = _cop_feld(copula, "pairs")
    fp = _scen_cop_form(p, :tabelle)
    (p isa RFrame || p isa AbstractDict) || bad("pairs", fp, "Tabelle")
    for s in ("var1", "var2", "family")
        chk("pairs." * s, _cop_feld(p, s), :text, string(ne))
    end
    for s in ("par1", "par2")
        chk("pairs." * s, _cop_feld(p, s), :zahl, string(ne))
    end
    chk("tau", _cop_feld(copula, "tau"), :zahl, dd)
    return nothing
end

function _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                           independence, copula)
    D = _D(); VN = SimLev.Vine
    fn = "scenario_copula"
    (family isa Tuple && family == ("t", "gaussian")) || chk_stop("co2.copula_family")
    frequency = D._match_arg(frequency, ("week", "day", "month"))
    n = D._e4_count(n, fn, "n")
    if copula !== nothing
        SimLev.inherits(copula, "SimLevVine") || chk_stop("co2.copula_copula")
        (families !== nothing || structure !== nothing || truncation !== nothing || independence !== nothing ||
         !(criterion isa Tuple && criterion == ("bic_aic", "aic", "bic"))) && chk_stop("co2.copula_fest")
        _scen_cop_unveraendert(copula)                 # Felder und Formen vor jedem Kernaufruf
    end
    S = _scen_frame(x, assets, nothing, frequency, fn)
    assets = D._as_names(assets)
    X = Matrix{Float64}(reshape(reduce(hcat, [_fvec(S[a]) for a in assets]), SimLev.nrow(S), length(assets)))
    Tn, k = size(X)
    copula !== nothing && collect(String, copula["assets"]) != assets &&
        chk_stop("co2.copula_assets", join(copula["assets"], ", "))
    st_list = stress === nothing ? nothing : _scen_stress_check(stress, assets, Tn, fn)
    fit = copula === nothing ? VN._vine_fit_X(X, assets, families, structure, truncation, criterion, independence, nothing, fn) :
          copula
    ed = VN._vine_edges(fit)
    st = st_list === nothing ? Int[] : [findfirst(==(p.first), assets) for p in st_list]
    lo = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[1]) for p in st_list]
    hi = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[2]) for p in st_list]
    n = Int(n)
    rs = SimLev.SLib.main_stream(seed, fn)                                   # Hauptstrom
    V, hits, drawn, flag = SimLev.SLib.vine_sim(ed.M, ed.var1, ed.var2, ed.fam, ed.rot, ed.par, n, st, lo, hi; stream = rs)
    hits < n && error(chk_msg("c.m_draw", D._sprintf("%.1e", hits / drawn), D._sprintf("%.0e", drawn)))
    length(st) > 1 && drawn > 100 * n &&
        D.message(chk_msg("co2.copula_treffer", D._sprintf("%.1e", n / drawn), D._sprintf("%.0e", drawn), n))
    flag && D.message(chk_msg("co2.vine_umkehr", fn))
    tauM = _fmat(fit["tau"])
    xt = Float64[Float64(v) for v in tauM]; tc = Vector{Float64}(undef, length(tauM))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_abh_tau_cor(xt, length(xt), tc, length(tc)))
    R = NamedMat(reshape(tc, size(tauM)); rownames = assets, colnames = assets)   # seit 1.7.0 im Kern
    cop = k == 2 ? RList("family" => collect(fit["pairs"]["family"])[1], "correlation" => R, "df" => _NA,
                         "pair" => fit["pairs"], "criterion" => fit["criterion"]) :
          RList("family" => fit["structure"], "correlation" => R, "df" => _NA, "vine" => fit)
    stress_out = stress === nothing ? nothing : RList((p.first => p.second for p in st_list)...)
    _scen_cop_out(X, V, n, 2, _NA, 1, assets, frequency, stress_out, cop)
end
