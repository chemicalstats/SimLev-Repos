# julia/src/abh_vine.jl – Vine-Copulas (seit 1.6.6; Kern core/slc_abh_vine.cpp), Gegenstück zu r/R/abh_vine.R
#
# copula_vine_fit() passt eine R-, C- oder D-Vine an d >= 2 Reihen an; Klasse SimLevVine mit print/summary. Die
# Hilfen _vine_* nutzt auch scenario_copula() (neuer Weg mit families, structure, copula; abh_scenarios.jl).

module Vine

import ..SimLev
using ..SimLev: chk_msg, chk_stop

export copula_vine_fit

const RFrame = SimLev.RFrame
const RList = SimLev.RList
const NamedMat = SimLev.NamedMat
const _NA = SimLev.NA
_D() = SimLev.Dependence

const _VINE_STRUCT = ("rvine", "cvine", "dvine")
const _VINE_ROT_AUTO = -1
const _LAB = Dict("rvine" => "R-Vine", "cvine" => "C-Vine", "dvine" => "D-Vine")

"Familien der Vine wie R `.vine_families`: (fam, rot) für den Kern."
function _vine_families(families, fn)
    D = _D()
    b = ["gaussian", "t", "clayton", "gumbel", "frank", "joe"]   # seit 1.7.1 die sechs Familien der Vergleichspakete
    if families === nothing || (families isa AbstractString && families == "all") ||
       (families isa Union{AbstractVector,Tuple} && length(families) == 1 && families[1] == "all")
        return [D._COP_FAM[x] for x in b], fill(_VINE_ROT_AUTO, length(b))
    end
    fams = D._e4_names(families, fn, "families"; no_date = false)
    "all" in fams && chk_stop("co2.vine_all", fn)
    bad = String[]; fam = Int[]; rot = Int[]
    for f in fams
        sp = split(f, "_"; limit = 2)
        base = String(sp[1]); r = length(sp) == 2 ? String(sp[2]) : ""
        ok = haskey(D._COP_FAM, base) && base != "independence" && r in ("", "0", "90", "180", "270") &&
             !(base in ("gaussian", "t", "frank") && r != "")
        if !ok
            push!(bad, f)
            continue
        end
        push!(fam, D._COP_FAM[base]); push!(rot, r == "" ? _VINE_ROT_AUTO : parse(Int, r))
    end
    isempty(bad) || error(chk_msg("co2.vine_familie", fn, join(["'$x'" for x in bad], ", ")))
    return fam, rot
end

function _vine_famname(fam::Integer, rot::Integer)
    nm = first(k for (k, v) in _D()._COP_FAM if v == fam)
    rot == 0 ? nm : "$(nm)_$(rot)"
end

function _vine_structure(structure, fn)
    (structure === nothing || (structure isa Tuple && structure == _VINE_STRUCT)) && return "rvine"
    SimLev.chk_choice(structure, fn, "structure", collect(_VINE_STRUCT))
    String(structure)
end

function _vine_trunc(truncation, d, fn)
    truncation === nothing && return 0
    t = truncation
    (SimLev._isnum(t) && isfinite(Float64(t)) && Float64(t) == round(Float64(t)) && 1 <= t <= d - 1) ||
        chk_stop("co2.vine_truncation", fn, d - 1)
    Int(t)
end

function _vine_level(independence, fn)
    independence === nothing && return 0.0
    v = independence
    (SimLev._isnum(v) && isfinite(Float64(v)) && 0 < v < 1) || chk_stop("co2.vine_independence", fn)
    Float64(v)
end

function _vine_order(order, structure, assets, fn)
    order === nothing && return nothing
    structure == "rvine" && chk_stop("co2.vine_order_r", fn)
    o = order isa AbstractString ? Any[order] : order isa Union{AbstractVector,Tuple} ? collect(order) : nothing
    (o === nothing || length(o) != length(assets) || !all(z -> z isa AbstractString, o) || length(unique(o)) < length(o) ||
     !all(z -> z in assets, o)) && chk_stop("co2.vine_order", fn, length(assets), join(assets, ", "))
    [findfirst(==(String(z)), assets) for z in o]
end

_vine_label(v1, v2, g) = g == "" ? "$v1, $v2" : "$v1, $v2 | $g"

"Anpassung auf der Renditetabelle X (Spalten = assets) wie R `.vine_fit_X`."
function _vine_fit_X(X::Matrix{Float64}, assets::Vector{String}, families, structure, truncation, criterion, independence,
                     order, fn)
    D = _D()
    d = length(assets); n = size(X, 1)
    d < 2 && chk_stop("co2.vine_reihen", fn)
    cf, cr = _vine_families(families, fn)
    structure = _vine_structure(structure, fn)
    std = D._cop_std(families)
    crit = D._cop_criterion(criterion, fn, std ? "bic_aic" : "aic")    # seit 1.7.1 Standard "bic_aic"
    trunc = _vine_trunc(truncation, d, fn)
    level = _vine_level(independence, fn)
    ordv = _vine_order(order, structure, assets, fn)
    n < 20 && chk_stop("co2.vine_wenige", fn, n)
    for j in 1:d
        length(unique(X[:, j])) < 2 && chk_stop("co2.vine_konstant", fn, assets[j])
    end
    std || D._cop_experimentell(D._e4_names(families, fn, "families"; no_date = false), fn)   # seit 1.7.1
    U = zeros(n, d)
    for j in 1:d
        U[:, j] = D._pobs(X[:, j])
    end
    M, EI, EG, ED, TM, info = SimLev.SLib.vine_fit(U, cf, cr, findfirst(==(structure), _VINE_STRUCT) - 1, trunc,
                                                   D._cop_crit_code(crit), level, ordv)
    ED = map(z -> isnan(z) ? _NA : z, ED)
    ne = size(EI, 1)
    given = [join([assets[g] for g in EG[i, :] if g > 0], ", ") for i in 1:ne]
    fam = [_vine_famname(EI[i, 4], EI[i, 5]) for i in 1:ne]
    pairs = RFrame("tree" => EI[:, 1], "var1" => assets[EI[:, 2]], "var2" => assets[EI[:, 3]], "given" => given,
                   "family" => fam, "par1" => ED[:, 1], "par2" => ED[:, 2], "tau" => ED[:, 3], "loglik" => ED[:, 4],
                   "aic" => ED[:, 5], "bic" => ED[:, 6], "lambda_lower" => ED[:, 7], "lambda_upper" => ED[:, 8])
    info[1] != 0 && D.message(chk_msg("co2.vine_dpfad", fn, d))
    for i in 1:ne
        lab = _vine_label(assets[EI[i, 2]], assets[EI[i, 3]], given[i])
        EI[i, 7] & 1 != 0 && D.message(chk_msg("co2.vine_rand", fn, fam[i], lab, SimLev.RFmt.format(ED[i, 1]; digits = 6)))
        EI[i, 7] & 2 != 0 &&                                           # seit 1.7.0 zweiter Parameter am Rand
            D.message(chk_msg("co2.vine_rand2", fn, fam[i], lab, SimLev.RFmt.format(ED[i, 2]; digits = 6),
                              split(fam[i], "_"; limit = 2)[1] == "t" ? "2" : "0.05"))
    end
    info[2] != 0 && D.message(chk_msg("co2.vine_umkehr", fn))
    # Log-Likelihood, Parameterzahl, AIC und BIC im Kern (seit 1.7.0, abh_vine_ic)
    xk = Float64[Float64(v) for v in vcat(ED[:, 4], Float64.(EI[:, 6]))]; ks = Vector{Float64}(undef, 4)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_abh_vine_ic(xk, length(xk), Float64(ne), Float64(n), ks, length(ks)))
    ll = ks[1]; np = Int(ks[2])
    out = RList(; class = ["SimLevVine"])
    out["assets"] = copy(assets)
    out["n"] = n
    out["structure"] = structure
    out["truncation"] = trunc > 0 ? trunc : nothing
    out["criterion"] = crit
    out["independence"] = level > 0 ? level : nothing
    out["matrix"] = M
    out["order"] = [assets[M[i, i]] for i in d:-1:1]
    out["pairs"] = pairs
    out["loglik"] = ll
    out["aic"] = ks[3]
    out["bic"] = ks[4]
    out["npar"] = np
    out["tau"] = NamedMat(TM; rownames = assets, colnames = assets)
    out
end

"Matrix und Kanten eines Modells für den Kern (wie R `.vine_edges`)."
function _vine_edges(fit)
    p = fit["pairs"]; a = fit["assets"]
    fams = collect(p["family"])
    base = [String(split(f, "_"; limit = 2)[1]) for f in fams]
    rot = [occursin("_", f) ? parse(Int, split(f, "_"; limit = 2)[2]) : 0 for f in fams]
    par = hcat(Float64.(collect(p["par1"])), Float64.(collect(p["par2"])))
    par = map(z -> isnan(z) ? 0.0 : z, par)
    (M = Matrix{Int}(fit["matrix"]), var1 = [findfirst(==(v), a) for v in p["var1"]],
     var2 = [findfirst(==(v), a) for v in p["var2"]], fam = [_D()._COP_FAM[b] for b in base], rot = rot, par = par)
end

function _vine_counts(fam)
    u = sort(unique(fam))
    k = [count(==(x), fam) for x in u]
    o = sortperm(-k; alg = MergeSort)
    join(["$(k[i]) $(u[i])" for i in o], ", ")
end

_vine_num(fmt, v) = [isnan(z) ? "NA" : _D()._sprintf(fmt, Float64(z)) for z in v]

function _vine_tree_table(p, idx)
    v1 = collect(p["var1"])[idx]; v2 = collect(p["var2"])[idx]; g = collect(p["given"])[idx]
    RFrame("Paar" => [_vine_label(v1[i], v2[i], g[i]) for i in eachindex(v1)], "Familie" => collect(p["family"])[idx],
           "par1" => _vine_num("%.4f", collect(p["par1"])[idx]), "par2" => _vine_num("%.4f", collect(p["par2"])[idx]),
           "tau" => _vine_num("%.3f", collect(p["tau"])[idx]),
           "loglik" => [_D()._sprintf("%.3f", Float64(z)) for z in collect(p["loglik"])[idx]])
end

function _vine_head(x)
    D = _D()
    extra = (x["truncation"] !== nothing ? D._sprintf(", gekürzt nach Baum %d", x["truncation"]) : "") *
            (x["independence"] !== nothing ? D._sprintf(", Unabhängigkeitstest auf Niveau %g", x["independence"]) : "")
    [D._sprintf("SimLev-Vine-Copula: %s, %d Reihen, %d Beobachtungen, Kriterium %s%s", _LAB[x["structure"]],
                length(x["assets"]), x["n"], _D()._cop_crit_text(x["criterion"]), extra),
     "Paare: " * _vine_counts(collect(x["pairs"]["family"])),
     D._sprintf("Log-Likelihood %.3f, AIC %.3f, BIC %.3f, %d Parameter", Float64(x["loglik"]), Float64(x["aic"]),
                Float64(x["bic"]), x["npar"]),
     "Ziehreihenfolge: " * join(x["order"], ", ")]
end

function _vine_tree(io, x, t)
    tr = collect(x["pairs"]["tree"])
    print(io, "\nBaum $t\n")
    _D()._ln(io, _D()._print_df(_vine_tree_table(x["pairs"], findall(==(t), tr))))
end

function _print_vine(io::IO, x)
    for l in _vine_head(x)
        print(io, l, "\n")
    end
    _vine_tree(io, x, 1)
    nothing
end

"`summary.SimLevVine`: druckt alle Bäume und gibt das Modell zurück."
function _summary_vine(x; io::IO = stdout)
    for l in _vine_head(x)
        print(io, l, "\n")
    end
    for t in sort(unique(collect(x["pairs"]["tree"])))
        _vine_tree(io, x, t)
    end
    x
end

"""
    copula_vine_fit(x; assets = nothing, families = nothing, structure = "rvine", truncation = nothing,
                    criterion = "bic_aic", independence = nothing, order = nothing, frequency = "week")

Vine-Copula an mehrere Reihen anpassen.

Passt eine reguläre Vine-Copula (Paar-Copula-Konstruktion; Aas et al. 2009, Czado 2019) an d >= 2 Reihen an: Die
gemeinsame Abhängigkeit wird in d (d - 1) / 2 bivariate Copulas zerlegt, angeordnet in d - 1 Bäumen; jedes Paar im
Baum t ist auf t - 1 andere Reihen bedingt (vereinfachende Annahme: die Paar-Copula hängt nicht vom Wert der
Bedingung ab). Die Ränder gehen nicht ein (Pseudo-Beobachtungen Rang / (n + 1) wie `copula_fit()`).

Baumwahl: `structure = "rvine"` (Standard) nach Dißmann et al. (2013): je Baum der maximale Spannbaum über |Kendalls
Tau| der Paare unter der Nähebedingung (Kruskal; gleich große Gewichte in fester Paarnummerierung). `"cvine"`: je Baum
ein Stern um den Knoten mit der größten Summe |Tau| zu den übrigen (Czado, Schepsmeier & Min 2012) oder um die
Wurzelfolge `order`; `"dvine"`: Pfad mit der größten Summe |Tau| im ersten Baum (bis 15 Reihen exakt nach Held &
Karp 1962, darüber genähert mit Hinweis) oder der Pfad `order`.

Schätzung sequentiell Baum für Baum (Aas et al. 2009): je Paar Auswahl der Familie nach `criterion` unter den Kandidaten
(Anpassung wie `copula_fit()` im gemeinsamen C++-Kern); die Unabhängigkeits-Copula ist immer Kandidat (Kriterium 0,
gewinnt ohne echt kleineres AIC bzw. BIC einer Familie; mit `"bic_aic"` gewinnt sie, wenn keine Familie ein BIC unter 0
hat, sonst die Familie mit dem kleinsten AIC). Danach werden die bedingten Werte u_{a|D,b} = h(u_{a|D} | u_{b|D}) für
den nächsten Baum gebildet. Mit `truncation = K` sind alle Paare ab Baum K + 1 unabhängig (Brechmann, Czado & Aas 2012);
mit `independence = alpha` wird je Paar vorab der Unabhängigkeitstest nach Genest & Favre (2007) gerechnet und bei p >
alpha ohne Anpassung die Unabhängigkeit gesetzt. Gleichstände werden in fester Reihenfolge entschieden (Familien
gaussian, t, clayton, gumbel, frank, joe, galambos, tawn1, tawn2, Rotationen 0, 180, 90, 270); das Ergebnis hängt nicht
von der Zahl der Threads ab. Liegt der Parameter der gewählten Familie eines Paars am Rand des Suchbereichs, gibt die
Funktion einen Hinweis, seit 1.7.0 auch für den zweiten Parameter (ν der t-Copula an 2, ψ der Tawn-Copula an 0.05;
Suchbereiche wie copula_fit()). Seit 1.7.0 gelten loglik, aic und bic eines Paars an den gezeigten Parametern: eine
t-Copula mit gefundenem ν > 500 steht mit ν = 500 in der Tabelle und wird dort bewertet (wie in copula_fit(); bis 1.6.6
galten die Gütewerte für das gefundene ν, z. B. ν = ∞, und lagen um 0,006 bis 0,07 höher).

Standard seit 1.7.1: sechs Familien und `"bic_aic"`, je Paar wie `copula_fit()` (Grund und Studie dort; nur simulierte
Daten, echte Märkte sind nicht geprüft). Bei unabhängigen Reihen wählt dieser Standard in der Studie für ein Paar bei 1
000 und 2 500 Werten in 2 % der Fälle eine Familie statt der Unabhängigkeit, bei 250 Werten in 8,3 %. Das AIC allein
(bis 1.7.0 Standard) wählte in einem Abgleich mit simulierten unabhängigen Reihen (zwei und fünf Reihen, 250 bis 2 500
Werte) in 40 bis 44 % der Paare eine schwach abhängige Familie, mit den sechs Familien in rund 34 bis 37 % (im ersten
Baum mehr, 61 bis 76 %, weil dort die Paare mit dem größten |τ| gewählt werden), weil eine Familie mit freiem Parameter
auf zufälligen Daten fast immer eine etwas höhere Likelihood erreicht und die Strafe von 2 je Parameter das nicht immer
ausgleicht. Mit ihrem eigenen Standard (andere Familienmengen) wählten rvinecopulib dort in 34 bis 36 % und VineCopula
in 51 bis 54 % der Paare eine Familie, mit derselben Familienmenge in jedem Datensatz wie SimLev. Abweichung von den
Vergleichspaketen: rvinecopulib und VineCopula wählen mit denselben sechs Familien und der Unabhängigkeit als Kandidat
nach dem AIC; diese Wahl gibt
`criterion = "aic"` (in einem Abgleich mit simulierten Daten gleiche Struktur und Familie je Kante wie beide Pakete in
allen Fällen). Die Wahl bis 1.7.0 gibt `criterion = "aic"` mit `families = ["gaussian", "t", "clayton", "gumbel",
"frank", "joe", "galambos", "tawn1", "tawn2"]`. Weitere Wege, schwache Paare als unabhängig zu setzen: `independence =
0.05` (Test vorab) oder `criterion = "bic"` (höhere Strafe).

Mindestens 20 vollständige Zeilen (Perioden ohne fehlenden Wert); darunter bricht die Funktion mit einer Meldung
ab. Mit weniger Zeilen sind Kendalls Tau und die Familienwahl je Paar nicht belastbar (dieselbe Grenze wie bei
`copula_fit()`); VineCopula und rvinecopulib rechnen auch dann.

Laufzeit: Die Paare eines Baums laufen parallel auf den Kern-Threads (Umgebungsvariable `SIMLEV_THREADS`, sonst alle
Prozessoren). Gemessen für 10 Reihen mit den Standardfamilien bis 1.7.0 (neun Familien, AIC), Median aus drei Läufen auf
einem sonst unbelasteten Rechner mit zwei Kernen: 500 Zeilen 3,8 s mit einem Thread und 2,0 s mit zwei; 2 500 Zeilen
17,4 s bzw. 8,6 s; nur Gauß, t, Clayton, Gumbel und Frank (`families`) 12,0 s bzw. 6,6 s.

Experimentell: Die Copula-Familien `galambos`, `tawn1` und `tawn2` sind seit 1.7.1 experimentell (Grund bei
`copula_fit()`, Abschnitt „Experimentell“): nur mit Namen in `families`, nicht in der Standardliste und nicht in
`"all"`. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt einen Hinweis; die Umgebungsvariable
`SIMLEV_EXPERIMENTAL=0` schaltet ihn ab.

# Argumente
- `x`: Tabelle mit Spalte `date` (Date) und Kursspalten (Kursniveaus; Renditen wie `scenario_copula()`) oder fertige
  Tabelle bzw. Matrix von Periodenrenditen ohne `date`.
- `assets`: Spalten (mindestens zwei); `nothing` (Standard) = alle Spalten außer `date`.
- `families`: Kandidaten je Paar: `nothing` oder `"all"` (Standard: seit 1.7.1 die sechs Familien der Vergleichspakete
  gaussian, t, clayton, gumbel, frank, joe; bis 1.7.0 dazu galambos, tawn1, tawn2, die seit 1.7.1 experimentell sind,
  Abschnitt „Experimentell“) oder Namen wie in `copula_fit()`. Anders als dort steht ein Name ohne Rotation für alle zum
  Vorzeichen von Kendalls Tau des Paars passenden Drehungen (0 und 180 bei Tau >= 0, sonst 90 und 270); mit `"_0"`,
  `"_90"`, `"_180"`, `"_270"` genau diese Drehung.
- `structure`: `"rvine"` (Standard), `"cvine"` oder `"dvine"`.
- `truncation`: `nothing` (Standard, keine Kürzung) oder letzter angepasster Baum 1 ... d - 1.
- `criterion`: `"bic_aic"` (seit 1.7.1: Unabhängigkeit nach dem BIC, sonst Familie nach dem AIC), `"aic"` oder `"bic"`.
  Ohne Angabe `"bic_aic"` mit der Standardliste (`families = nothing` oder `"all"`) und `"aic"` mit einer eigenen
  Familienliste (wie bis 1.7.0; solche Aufrufe rechnen unverändert). Bis 1.7.0 war der Standard immer `"aic"`.
- `independence`: `nothing` (Standard, kein Test) oder Niveau in (0, 1).
- `order`: `nothing` oder alle Reihennamen: Pfad des D-Vine bzw. Wurzelfolge des C-Vine; bei der R-Vine nicht zulässig.
- `frequency`: Renditefrequenz bei Kursdaten: `"week"` (Standard), `"day"` oder `"month"`.

# Rückgabe
Objekt der Klasse `SimLevVine`: `assets`, `n`, `structure`, `truncation`, `criterion`, `independence`, `matrix`
(R-Vine-Matrix, untere Dreiecksmatrix mit Positionen in `assets`; Spalte i, Zeile k > i: Paar (M[i,i], M[k,i] |
M[k+1,i], ..., M[d,i]) im Baum d - k + 1), `order` (Ziehreihenfolge M[d,d], ..., M[1,1]), `pairs` (Tabelle je Paar:
`tree`, `var1`, `var2`, `given`, `family`, `par1`, `par2`, `tau` (empirisches Kendall-Tau der (bedingten) Pseudo-Beobachtungen des Paars, nicht das Tau der angepassten Copula),
`loglik`, `aic`, `bic`, `lambda_lower`,
`lambda_upper`; Copula C(u_var1, u_var2)), `loglik`, `aic`, `bic`, `npar`, `tau` (Kendalls Tau der Reihen). Methoden
`print` und `summary`; weiter mit `scenario_copula()` (`copula = `).

Literatur: Aas, K., Czado, C., Frigessi, A. & Bakken, H. (2009), Insurance: Mathematics and Economics 44(2), 182-198;
Dißmann, J., Brechmann, E. C., Czado, C. & Kurowicka, D. (2013), Computational Statistics & Data Analysis 59, 52-69;
Czado, C. (2019), Analyzing Dependent Data with Vine Copulas, Springer.

# Beispiel
```julia
using SimLev, Random
Random.seed!(1); f = randn(500)
d = SimLev.RFrame("a" => f .+ randn(500), "b" => f .+ randn(500), "c" => randn(500))
v = copula_vine_fit(d)
SimLev.summary(v)
```
"""
function copula_vine_fit(x; assets = nothing, families = nothing, structure = ("rvine", "cvine", "dvine"),
                         truncation = nothing, criterion = ("bic_aic", "aic", "bic"), independence = nothing, order = nothing,
                         frequency = ("week", "day", "month"))
    D = _D()
    frequency = D._match_arg(frequency, ("week", "day", "month"); fn = "copula_vine_fit", arg = "frequency")
    fn = "copula_vine_fit"
    if assets === nothing
        cols = D._is_frame(x) ? names(D._as_frame(x)) : x isa NamedMat && x.colnames !== nothing ? x.colnames :
               x isa AbstractMatrix ? ["V$j" for j in 1:size(x, 2)] : String[]
        assets = [String(c) for c in cols if String(c) != "date"]
    end
    S = SimLev.Scenarios._scen_frame(x, assets, nothing, frequency, fn)
    assets = D._as_names(assets)
    X = reshape(reduce(hcat, [D._fvec(S[a]) for a in assets]), SimLev.nrow(S), length(assets))
    _vine_fit_X(Matrix{Float64}(X), assets, families, structure, truncation, criterion, independence, order, fn)
end

function _stress_args(fit, stress)
    stress === nothing && return Int[], Float64[], Float64[]
    st = SimLev.Scenarios._named_list(stress)
    a = fit["assets"]
    ([findfirst(==(p.first), a) for p in st], [Float64(_D()._fvec(p.second)[1]) for p in st],
     [Float64(_D()._fvec(p.second)[2]) for p in st])
end

"Für Tests (wie R `.vine_order_core`): Ziehreihenfolge als Namen."
function _vine_order_core(fit, stress = nothing)
    st, lo, hi = _stress_args(fit, stress)
    fit["assets"][SimLev.SLib.vine_order(Matrix{Int}(fit["matrix"]), st, lo, hi)]
end

function __init__()
    SimLev.register_print!("SimLevVine", _print_vine)
    SimLev.register_summary!("SimLevVine", (x, args...; kw...) -> _summary_vine(x; kw...))
end

include("pz_abh_vine.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
