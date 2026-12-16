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

_e4_isna(@nospecialize(v)) = v === missing || v === nothing || (v isa AbstractFloat && isnan(v))

"""Bedingung als Wahrheitswerte wie R `as.logical` (Text "TRUE"/"FALSE" usw., Zahlen ungleich 0 = wahr, anderer Text
NA), NA = false (mildere Regel); Faktor, Datum, Matrix und andere Objekte sind ein
Fehler (R `.e4_cond`). Ergebnis: `Vector{Bool}`."""
function _e4_cond(@nospecialize(cond), fn)
    _e4_isfactor(cond) && chk_stop("e4.bedingung", fn)
    cv = cond isa RVector ? cond.values : cond
    cv isa AbstractMatrix && chk_stop("e4.bedingung", fn)
    cv = cv isa AbstractVector ? cv : Any[cv]
    out = falses(length(cv))
    for (i, v) in enumerate(cv)
        _e4_isna(v) && continue
        if v isa Bool
            out[i] = v
        elseif _e4_numscalar(v)
            out[i] = Float64(v) != 0.0
        elseif v isa AbstractString
            v in ("T", "TRUE", "true", "True", "F", "FALSE", "false", "False") ||
                chk_stop("e4.bedingung_text", fn)              # nicht lesbarer Text ist ein Fehler
            out[i] = v in ("T", "TRUE", "true", "True")
        else
            chk_stop("e4.bedingung", fn)
        end
    end
    return Vector{Bool}(out)
end

_to_date(x, what) = SimLev.DataPrep._to_date(x, String(what))

"R `max()` (seit 1.7.0 im Kern, op 58 Art 13)."
_rmax(xs...) = _dep_rv(13, Float64[v for x in xs for v in _fvec_r(x)], [1], 1)[1]

"`cut(x, k, labels = FALSE)` mit einer Intervallanzahl `k` (Codes 1..k, 0 = NA; seit 1.7.0 C-Kern `sl_r_cut_n` über
`RStats.cut`)."
function _cut_n(x, k::Integer)
    code = SimLev.RStats.cut(collect(Float64, _fvec_r(x)), Int(k); labels = false)
    Int[c === missing ? 0 : Int(c) for c in (code isa AbstractVector ? code : [code])]
end

"Datenrahmen aus RFrame, NamedTuple oder Dict."
_as_frame(data::RFrame) = data
_as_frame(data::NamedTuple) = RFrame((String(k) => v for (k, v) in pairs(data))...)
_as_frame(data::AbstractDict) = RFrame((String(k) => v for (k, v) in data)...)
_as_frame(data::AbstractVector{<:Pair}) = (f = SimLev.as_rframe(data); f isa RFrame ? f : chk_stop("c.m_dep_returns"))
_as_frame(data) = chk_stop("c.m_dep_returns")

"""
    regime_subset(data, condition; min_run = 1, env = Main)

Zeilen eines Regimes für Stress-Bootstraps.

Wählt die Zeilen aus, in denen `condition` gilt (z. B. hohe Inflation), und verwirft zu kurze Episoden. Mit
Rendite-Eingabe (`bootstrap_config(input = "returns")`) lässt sich das Ergebnis direkt an `bootstrap()` oder
`bootstrap_study()` übergeben: Die Pfade bestehen dann nur aus Blöcken dieses Regimes (inklusive der
mitgezogenen Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung aneinandergehängt; Bootstrap-Blöcke
können daher über Episodengrenzen hinwegreichen. Seit 1.7.0 werten Funktionen mit Kurs-Eingabe das Attribut `episodes`
aus: Renditen über eine Nahtstelle zwischen zwei Episoden (aus zwei weit auseinanderliegenden Kursen) entfallen, mit
Hinweis (`bootstrap()` und `bootstrap_study()` mit `bootstrap_config(input = "prices")`, `dependence_analysis()`,
`tail_regression()`, `tail_covar()`, `regime_hmm()`, die Szenario- und Optimierungsfunktionen auf Kursen,
`portfolio_returns()`, `bootstrap_pooled()`). Das Attribut gilt nur, solange es zur Tabelle passt (Summe der Längen =
Zeilen).

# Argumente
- `data`: Tabelle (RFrame), eine Zeile je Beobachtung (für `bootstrap()` typischerweise Tage mit
  Brutto-Renditen wie 1.002 und Zusatzreihen). Eine Spalte `date` ist optional.
- `condition`: Logischer Vektor der Länge `nrow(data)` (NA = false) oder Ausdruck als Zeichenkette, der in
  `data` ausgewertet wird, z. B. `"inflation >= 4"`.
  Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE); nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis des Ausdrucks.
  Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der Regeltexte von
  `tactical_rules()` (in Julia nur die eigenen Namen von `env`, bis 1.6.3 auch `Base` und Paketfunktionen);
  `condition` kann auch eine Funktion von `data` sein (Ergebnis wie oben).
- `min_run`: Mindestlänge einer Episode in Zeilen (ganze Zahl, Standard 1); kürzere zusammenhängende
  Abschnitte werden verworfen.
  Hinweis: `min_run` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
- `env`: Modul, in dem freie Variablen und Funktionen der Bedingungen gesucht werden (Standard `Main`).

# Rückgabe
Teilmenge von `data` (Zeilen der behaltenen Episoden in ursprünglicher Reihenfolge) mit Attribut `episodes`:
Tabelle (RFrame) mit `start`, `end` (Zeilennummern in `data`), `length` (Zeilen) und, falls `data` eine Spalte
`date` hat, `start_date`, `end_date`. Fehler, wenn keine Episode die Bedingung erfüllt.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 0.01 .* randn(MersenneTwister(1), 100), "infl" => [fill(1.0, 40); fill(5.0, 30); fill(1.0, 30)])
s = regime_subset(d, "infl >= 4"; min_run = 10)
println(SimLev.attrs(s)["episodes"])
```
"""
function regime_subset(data, condition; min_run = 1, env = Main)
    fn = "regime_subset"                                       # seit 1.6.4
    chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    data = _as_frame(data)
    # seit 1.6.5: Textvektor auch mit fehlenden Werten (alle übrigen Elemente Text) wie in R
    if condition isa Union{AbstractVector,Tuple} && any(v -> v isa AbstractString, condition) &&
       all(v -> v isa AbstractString || v === missing || v === nothing, condition)
        length(condition) == 1 || chk_stop("e4.bedingung", fn)
        condition = String(first(condition))
    end
    min_run = _e4_count(min_run, fn, "min_run")
    condition isa AbstractString && isempty(strip(condition)) && chk_stop("e4.bedingung", fn)   # leer: in R NULL
    cond = condition isa AbstractString ? _eval_condition(condition, data; env = env, fn = fn) :
           condition isa Function ? _eval_condition(condition, data; env = env) : condition
    c = _e4_cond(cond, fn)
    length(c) != SimLev.nrow(data) && chk_stop("c.m_regime_subset")
    # Läufe von TRUE mit mindestens min_run Zeilen im Kern (seit 1.7.0, op 58 Art 7; bis 1.6.6 hier)
    nc = length(c)
    ro = _dep_rv(7, Float64[v ? 1.0 : 0.0 for v in c], [min_run], 1 + 3 * nc)
    m = Int(ro[1])
    m == 0 && chk_stop("c.m_regime_subset_2")
    starts = Int[Int(v) for v in ro[2:m+1]]; ends = Int[Int(v) for v in ro[nc+2:nc+m+1]]
    lens = Int[Int(v) for v in ro[2*nc+2:2*nc+m+1]]
    idx = reduce(vcat, [collect(s:e) for (s, e) in zip(starts, ends)])
    out = SimLev.rows(data, idx)
    ep = RFrame("start" => starts, "end" => ends, "length" => lens)
    if haskey(data, "date")
        d = collect(_to_date(data["date"], "regime_subset: data\$date"))
        ep["start_date"] = d[ep["start"]]
        ep["end_date"] = d[ep["end"]]
    end
    SimLev.attrs(out)["episodes"] = ep
    out
end
