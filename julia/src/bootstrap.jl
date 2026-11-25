# Bootstrap – Gegenstück zu r/R/bootstrap.R und python/simlev/bootstrap.py
#
# Bootstrap-Pfade für Indizes, Hebelprodukte und Signale:
#   bootstrap_config  Spezifikation (Indizes, Hebelprodukte, Zusatzreihen)
#   bootstrap                         Preis-Pfade im Speicher (Klasse bootstrap_result)
#   bootstrap_validate, bootstrap_data, bootstrap_study_metrics, bootstrap_study,
#   bootstrap_probability, block_length
#
# Datenstrukturen wie in R: Pfade sind Matrizen mit Spaltennamen (NamedMat),
# die Niveau-Variante der Zusatzreihen steht im Attribut `aux_level`
# (`attrs(P)["aux_level"]`). Konfigurationen und Ergebnisse sind RList mit
# S3-Klasse; Ausgabe über register_print!/register_summary!.
#
# Bedingungen in bootstrap_probability(): Zeichenketten in R-Syntax (z. B.
# "cagr > 0 & max_drawdown <= 0.3"), ausgewertet vom gemeinsamen Auswerter
# `SimLev.RExpr` (Vorrang, NA-Logik und Funktionen wie in R). Spaltennamen der
# Ergebnistabelle sind Variablen; freie Variablen kommen aus `env` (Modul,
# NamedTuple oder Dict, Voreinstellung `Main`). Alternativ eine Julia-Funktion
# `RFrame -> Vektor`.
module Bootstrap

import ..SimLev
using ..SimLev: _match_arg   # util.jl (seit 1.6.1 eine Fassung)
using ..SimLev: chk_bool1, chk_date1, chk_int1, chk_name1, chk_num1, chk_scalar, chk_stop   # pruefen.jl (seit 1.6.4)
using Dates
using Printf

export bootstrap_config, bootstrap_block_length, bootstrap, bootstrap_validate, bootstrap_data,
       bootstrap_study_metrics, bootstrap_study, bootstrap_probability

const RList = SimLev.RList
const RFrame = SimLev.RFrame
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat
const NA = SimLev.NA

# ═══════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen
# ═══════════════════════════════════════════════════════════════════════════

"Platzhalter für ein nicht angegebenes Argument (R's `missing()`)."
struct _Missing end
const _MISSING = _Missing()

_stop(msg) = error(msg)
# Hilfsrechnungen im Kern (core/research_core_impl.h, research_vec ops 31–34, 42; seit 1.6.7)
_rv(op, x, par, nout) = SimLev.SignalsCore.research_vec(op, x, Float64.(par), nout)
_warn(msg) = (@warn String(msg); nothing)
function _message(msg)
    println(SimLev.RParallel.r_stderr(), msg)
    nothing
end

_sp(fmt::AbstractString, args...) = SimLev.RFmt.sprintf(fmt, args...)
function _fmtstrs(x; kw...)
    r = SimLev.RFmt.format(x; kw...)
    r isa AbstractString && return [String(r)]
    return String[string(s) for s in r]
end
"R-`format(x)` als ein Text (bei Vektoren `paste(format(x), collapse = \", \")`)."
_fmt1(x; kw...) = join(_fmtstrs(x; kw...), ", ")
"`as.character` einer Zahl (15 signifikante Stellen)."
function _as_char(x)
    r = SimLev.RFmt.as_character(x)
    r isa AbstractString ? String(r) : String(first(r))
end
_round0(x::Real) = Float64(SimLev.RFmt.r_round(Float64(x), 0))

_isnum(x) = x isa Real && !(x isa Bool)
function _numvec(x)
    x === nothing && return nothing
    x isa Bool && return nothing
    x isa Real && return [Float64(x)]
    x isa RVector && return _numvec(x.values)
    x isa NamedMat && return _numvec(vec(x.data))
    if x isa AbstractArray
        T = Base.nonmissingtype(eltype(x))
        if T <: Real && !(T <: Bool)
            return Float64[v === missing ? NA : Float64(v) for v in vec(x)]
        end
        isempty(x) && return (eltype(x) <: Union{Real,Missing} && !(Base.nonmissingtype(eltype(x)) <: Bool)) ? Float64[] : nothing
        all(v -> (v isa Real && !(v isa Bool)) || v === missing, x) || return nothing
        return Float64[v === missing ? NA : Float64(v) for v in vec(x)]
    end
    return nothing
end
"`is.numeric(v) && length(v) == 1L && is.finite(v)`."
function _num1(v)
    a = _numvec(v)
    a !== nothing && length(a) == 1 && isfinite(a[1])
end
_f1(v) = _numvec(v)[1]

"Gleitkommavektor aus beliebigen numerischen Eingaben (immer eine neue Kopie)."
_dvec(x::Vector{Float64}) = copy(x)   # seit 1.6.3 eine Kopie (bis 1.6.2 collect und Umwandlung je Wert, gleiche Bits)
_dvec(x) = x === nothing ? Float64[] : x isa Real ? [Float64(x)] : x isa RVector ? Float64.(x.values) :
           x isa NamedMat ? Float64.(vec(x.data)) : Float64[v === missing ? NA : Float64(v) for v in vec(collect(x))]
_ivec(x) = x === nothing ? Int[] : x isa Real ? [Int(x)] : Int[Int(v) for v in vec(collect(x))]

"Matrix (Float64) aus Matrix/NamedMat/Vektor."
function _mat(x)
    x isa NamedMat && return _mat(x.data)
    # seit 1.6.5: missing als NA (bis 1.6.4 MethodError)
    x isa AbstractMatrix && Missing <: eltype(x) && return Float64[v === missing ? NA : Float64(v) for v in x]
    x isa AbstractMatrix && return Matrix{Float64}(x)
    v = _dvec(x)
    return reshape(v, length(v), 1)
end
_colnames(x) = x isa NamedMat ? x.colnames : x isa RFrame ? names(x) : nothing
"Wie `_mat`, aber ohne Kopie bei `Matrix{Float64}` (nur lesende Aufrufer; seit 1.6.5)."
_matro(x::Matrix{Float64}) = x
_matro(x::NamedMat) = x.data isa Matrix{Float64} ? x.data : _mat(x)
_matro(x) = _mat(x)

"Zahlen wie R-Literale als Double (Int → Float64), sonst unverändert."
_rval(v::Integer) = v isa Bool ? v : Float64(v)
_rval(v::AbstractVector{<:Integer}) = eltype(v) <: Bool ? v : Float64.(v)
_rval(v) = v

# ── benannte Vektoren / Listen ────────────────────────────────────────────

"`names(x)` für benannte Vektoren und Listen (oder `nothing`)."
function _names(x)
    x === nothing && return nothing
    x isa RVector && return x.names
    x isa RList && return keys(x)
    x isa NamedTuple && return String[string(k) for k in keys(x)]
    x isa AbstractDict && return String[string(k) for k in keys(x)]
    x isa Pair && return [string(x.first)]
    if x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)
        return String[string(p.first) for p in x]
    end
    x isa RFrame && return names(x)
    return nothing
end
function _values(x)
    x === nothing && return Any[]
    x isa RVector && return Any[v for v in x.values]
    x isa RList && return values(x)
    x isa NamedTuple && return Any[v for v in values(x)]
    x isa AbstractDict && return Any[v for v in values(x)]
    x isa Pair && return Any[x.second]
    if x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)
        return Any[p.second for p in x]
    end
    x isa AbstractVector && return Any[v for v in x]
    x isa Tuple && return Any[v for v in x]
    return Any[x]
end
_len(x) = x === nothing ? 0 : x isa AbstractString ? 1 : x isa Union{AbstractArray,Tuple,NamedTuple,AbstractDict} ? length(x) : 1

"`x\$name` für Listen, NamedTuple, Dict, Strukturen (fehlend/NULL → default)."
function _get(x, name::AbstractString, default = nothing)
    x === nothing && return default
    v = if x isa RList || x isa AbstractDict
        haskey(x, name) ? x[name] : (x isa AbstractDict && haskey(x, Symbol(name)) ? x[Symbol(name)] : nothing)
    elseif x isa NamedTuple
        haskey(x, Symbol(name)) ? getfield(x, Symbol(name)) : nothing
    elseif x isa RFrame
        haskey(x, name) ? x[name] : nothing
    elseif x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)
        i = findfirst(p -> string(p.first) == name, x)
        i === nothing ? nothing : x[i].second
    elseif x isa Union{AbstractArray,Number,AbstractString,Function}
        nothing
    else
        s = Symbol(name)
        try
            hasproperty(x, s) ? getproperty(x, s) : nothing
        catch
            nothing
        end
    end
    return v === nothing ? default : v
end

"Geordnete Liste (RList) aus NamedTuple/Dict/Pairs/RList/nothing."
function _as_rlist(x)
    x === nothing && return RList()
    x isa RList && return copy(x)
    out = RList()
    nms = _names(x)
    nms === nothing && (x isa AbstractVector && isempty(x)) && return out
    nms === nothing && _stop(SimLev.chk_msg("m.as_rlist"))
    for (k, v) in zip(nms, _values(x))
        v === nothing || (out[k] = _rval(v))
    end
    return out
end
"`utils::modifyList(base, val)` (flach)."
function _modify_list(base::RList, val)
    out = copy(base)
    val === nothing && return out
    for (k, v) in zip(_names(val), _values(val))
        if v === nothing
            delete!(out, k)
        else
            out[k] = v
        end
    end
    return out
end

function _duplicated(seq)
    seen = Set{Any}()
    out = Bool[]
    for s in seq
        push!(out, s in seen)
        push!(seen, s)
    end
    return out
end
function _setdiff(a, b)
    out = String[]
    for v in a
        (v in b || v in out) || push!(out, v)
    end
    return out
end
function _uniq(seq)
    out = eltype(seq)[]
    for s in seq
        s in out || push!(out, s)
    end
    return out
end

function _todate(x, what)
    d = SimLev.DataPrep._to_date(x, what)
    d isa Date && return [d]
    return d isa AbstractVector ? collect(d) : [d]
end
"""
Tage der Pfadzeilen ohne dates (seit 1.6.7 eine Pfadzeile = ein Handelstag; Kern sl_kal_pfadtage): Abstände der
Handelstage der Daten `cal` ab start (erster Tag mit dem Wochentag des ersten Datentags), ohne Kalender Montag bis
Freitag; Hinweis mit dem ersten Pfadtag (bis 1.6.6 still Kalendertage ab start; R `.pfad_tage`).
"""
function _seq_dates(start::Date, n::Integer, cal, who)
    out = Date[Date(1970, 1, 1) + Day(Int(d)) for d in SimLev.SLib.kal_pfadtage(n, _days(start), cal)]
    _message(SimLev.chk_msg(cal === nothing ? "kal.pfad_mofr" : "kal.pfad_daten", who, string(out[1])))
    return out
end

"""
Kalender der Daten (seit 1.6.7): Spalte date ohne NA und streng steigend (sonst, auch bei einer nicht lesbaren
Datumsspalte, `nothing`: Pfadtage dann Montag bis Freitag, Hebelprodukte 7/5 Tage je Zeile). cal = Tage der
Renditezeilen (Pfadtage ohne dates), tage = Kalendertage je Renditezeile seit der Vorzeile der Daten (Hebelprodukte ohne
days; die erste Zeile ohne Vorzeile mit dem Abstand zur zweiten); R `.boot_kalender`.
"""
function _boot_kalender(data, ex)
    (data isa RFrame && "date" in names(data) && SimLev.nrow(data) >= 2) || return nothing
    d = try
        Float64[x === missing ? NaN : Float64(x) for x in SimLev.DeepAnalysis._to_date_days(data["date"], "data\$date")]
    catch e
        e isa InterruptException && rethrow()
        return nothing
    end
    length(d) == SimLev.nrow(data) || return nothing
    d = floor.(d)
    (any(isnan, d) || any(<=(0), diff(d))) && return nothing
    r = Int[Int(x) for x in ex["src_rows"]]
    tage = Float64[d[x] - d[max(x - 1, 1)] + (x == 1 ? d[2] - d[1] : 0.0) for x in r]
    return (cal = length(r) >= 2 ? d[r] : nothing, tage = tage)
end

"""
Pfadtabelle für simulation(): jede Pfadzeile ist ein Handelstag (seit 1.6.7 Attribut filled, alle false; ein Knock-out
eines Hebelprodukts ändert den Kalender nicht; R `.pfad_filled`).
"""
function _pfad_filled(df)
    cn = String[c for c in names(df) if c != "date"]
    n = SimLev.nrow(df)
    SimLev.attrs(df)["filled"] = RFrame(cn, Any[fill(false, n) for _ in cn]; nrow = n)
    return df
end
_days(d::Date) = Dates.value(d - Date(1970, 1, 1))

# ── numerische R-Bausteine ────────────────────────────────────────────────

_rsum(x) = SimLev.r_sum(x)
_rprod(x) = SimLev.r_prod(x)
_rpow(x, y) = SimLev.r_pow(Float64(x), Float64(y))

"`cumprod(x)` wie in R (long double)."
function _cumprod(x)
    return SimLev._rb_cumprod(Float64[Float64(v) for v in x])   # C-Kern
end

"`stats::median(x)` (Doubles, NA → NA; R's Teilsortierung über `RStats.median`)."
_median(x) = Float64(SimLev.RStats.median(_dvec(x)))

"`stats::quantile(x, probs, names = FALSE, type = 7)`."
function _quantile7(x, probs)
    r = SimLev.RStats.quantile(_dvec(x), _dvec(probs); names = false, type = 7)
    return _dvec(r)
end

using ..SimLev: _pmax, _pmin   # util.jl (seit 1.6.3 eine Fassung)


"`stats::weighted.mean(x, w, na.rm)` (Standardmethode)."
function _weighted_mean(x, w; na_rm = false)
    x = _dvec(x); w = _dvec(w)
    length(w) != length(x) && _stop("'x' and 'w' must have the same length")
    return _rv(34, vcat(x, w), [length(x), na_rm ? 1 : 0], 1)[1]   # seit 1.6.7 im Kern (research_vec op 34)
end

# ── Warnungen sammeln / unterdrücken ──────────────────────────────────────

"Logger, der Warnungen sammelt (wie `withCallingHandlers(..., warning = ...)`)."
struct _CollectLogger <: Base.CoreLogging.AbstractLogger
    msgs::Vector{String}
end
Base.CoreLogging.min_enabled_level(::_CollectLogger) = Base.CoreLogging.Warn
Base.CoreLogging.shouldlog(::_CollectLogger, args...) = true
Base.CoreLogging.catch_exceptions(::_CollectLogger) = false
function Base.CoreLogging.handle_message(l::_CollectLogger, level, message, args...; kw...)
    level >= Base.CoreLogging.Warn && level < Base.CoreLogging.Error && push!(l.msgs, string(message))
    nothing
end
"`f()` mit gesammelten Warnungen (an `msgs` angehängt)."
_collect_warnings(f, msgs::Vector{String}) = Base.CoreLogging.with_logger(f, _CollectLogger(msgs))
"`suppressWarnings(f())`."
_quiet(f) = Base.CoreLogging.with_logger(f, Base.CoreLogging.NullLogger())
"`suppressMessages(f())`: Meldungen verwerfen (nur die laufende Aufgabe, siehe `RParallel`)."
_no_messages(f) = SimLev.RParallel.suppress_messages(f)

_errmsg(e) = e isa ErrorException ? e.msg : e isa ArgumentError ? e.msg :
             (hasproperty(e, :msg) ? string(getproperty(e, :msg)) : sprint(showerror, e))

# ═══════════════════════════════════════════════════════════════════════════
# Zufall: Ströme aus SimLev.SLib; .par_lapply in RParallel
# ═══════════════════════════════════════════════════════════════════════════

_SL() = SimLev.SLib

"`.par_lapply(X, FUN, cores)`: steht in Schicht 0 (`SimLev.RParallel.par_lapply`)."
_par_lapply(X, FUN, cores = 1) = SimLev.RParallel.par_lapply(X, FUN, cores)

# ═══════════════════════════════════════════════════════════════════════════
# Konfiguration
# ═══════════════════════════════════════════════════════════════════════════

_is_config(x) = x isa RList && SimLev.inherits(x, "bootstrap_config")

"aux_type[[nm]] (oder nothing)."
function _aux_type_of(at, nm)
    at === nothing && return nothing
    if at isa RVector
        (at.names === nothing || !(nm in at.names)) && return nothing
        return at.values[findfirst(==(nm), at.names)]
    end
    return _get(at, nm)
end

# Dict ohne feste Reihenfolge mit mehr als einem Eintrag (seit 1.6.5; RList ist geordnet)
_ungeordnet(x) = x isa AbstractDict && !(x isa SimLev.RList) && length(x) > 1

const _LETF_FELDER = ("base", "leverage", "finance", "expense", "spread", "days", "rate_basis", "ter_basis", "name")

"""
    bootstrap_config(indices; letfs = [], regime_index = nothing, aux = nothing,
                     aux_type = nothing, cross = "joint", input = "returns")

Bootstrap-Konfiguration erstellen.

Beschreibt, welche Spalten eines Datensatzes gebootstrappt werden, welche Hebelprodukte (LETFs) daraus je Pfad
abgeleitet werden und welche Zusatzreihen (Zinsen, Inflation, Kalendertage, ...) jeweils aus derselben
historischen Zeile mitgezogen werden. Das Ergebnis ist die Eingabe `config` von `bootstrap()` und
`bootstrap_study()`.

# Argumente
- `indices`: Benannter Zeichenvektor oder benannte Liste: Pfadname -> Spaltenname in `data`, z. B. `(us =
  "us_index_l1_return", eu = "eu_index_l1_return")`. Die Pfadnamen werden zu Spaltennamen der erzeugten Pfade.
- `letfs`: Liste von Hebelprodukten (Standard: keine). Jedes Element ist eine Liste mit

  - base: Name des Basisindex (Pfadname aus `indices`), Pflicht.
  - leverage: Hebel L als Zahl ungleich 0 (Standard 2; negativ für Short-Produkte).
  - finance: Finanzierungszins in Prozent p. a. (3.5 = 3,5 Prozent) als Skalar oder Name einer Zusatzreihe aus
    `aux`, deren Werte ebenfalls in Prozent p. a. vorliegen (Standard 3.5).
  - expense: TER in Prozent p. a. (Standard 0.5; muss >= 0 sein).
  - spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
  - days: Kalendertage je Zeile: Skalar oder Name einer Zusatzreihe. Seit 1.7.0 ohne Angabe die Kalendertage der
    gezogenen Zeile in den Daten (Abstand zur Vorzeile in `data\$date`; bis 1.6.6 Standard 1), ohne Datumsspalte 7/5
    (eine Pfadzeile = ein Handelstag Montag bis Freitag).
  - rate_basis, ter_basis: Tagesbasis für Zins und Spread bzw. TER (Standard 360 bzw. 365).
  - name: Spaltenname im Pfad (Standard `<base>_l<L>`, z. B. "eu_l2", bei negativem Hebel `<base>_inv<|L|>`,
    z. B. "us_inv1").

  Zahlen sind einzelne endliche Zahlen, `base` und `name` ein einzelner Text, `finance` und `days` eine Zahl oder
  ein Name aus `aux`; andere Werte (Vektoren, `Bool`, `missing`, NaN) ergeben einen Fehler (seit 1.6.3).

  Tagesrendite (MSCI Daily Leveraged/Short, plus Fondskosten): r = 1 + L (R - 1) + (1 - L) i · d / 360 - TER ·
  d / 365
  - s · m(L) · d / 360 mit Brutto-Indexrendite R, Tagen je Zeile d, i, TER und s als Anteil (Prozentangabe /
    100) und m(L) = max(L-1,0) + max(-L,0); 360 und 365 stehen für `rate_basis` und `ter_basis`. Fällt r auf 0
    oder darunter, bleibt das Produkt ab diesem Tag bei 0 (Totalverlust). Für L = 2 und konstantem Zins
    entspricht das dem Original (Finanzierung auf L - 1); für Short-Produkte wird - anders als im Original -
    der Zinsertrag auf Kapital und Leerverkaufserlös gutgeschrieben (MSCI-Methodik: -R + 2i).
- `regime_index`: Pfadname des Referenzindex für die Verfahren "regime", "evt", "tails" und die GARCH-Familie
  (Standard `nothing` = erster Index).
- `aux`: Optional (Standard `nothing` = keine) benannter Zeichenvektor Zusatzreihen: Pfadname -> Spaltenname,
  z. B. `(rate = "eu_rate", cpi = "eu_cpi")`. Zusatzreihen werden nicht simuliert, sondern aus denselben
  historischen Zeilen gezogen wie die Renditen; wie sie in den Pfad und in die Weiterverarbeitung eingehen,
  legt `aux_type` fest.
- `aux_type`: Optional (Standard `nothing` = keine Angabe) benannter Zeichenvektor: Art je Zusatzreihe, Name
  aus `aux` -> `"level"` oder `"rate"`. Ein leerer Vektor (`character(0)`) gilt wie `nothing`. Nicht genannte
  Reihen stehen wie `"rate"` mit ihren Originalwerten im Pfad, behalten aber in der Weiterverarbeitung das
  bisherige Verhalten (siehe unten).

  - "level": Niveau, z. B. ein Preisindex (CPI). Die Reihe wird in Zeilenverhältnisse zerlegt (Wert je Zeile /
    Wert der Vorzeile); der Pfad enthält das Niveau, das sich durch Kumulieren der Verhältnisse der gezogenen
    Zeilen ergibt. Startwert (Pfadzeile 1) ist der Wert der ersten verwendeten Historienzeile, bei `input =
    "prices"` der Wert der Zeile davor (Startzeile der Kurse). So entstehen keine Sprünge an Blockgrenzen. Bei
    `input = "returns"` hat die erste Historienzeile mangels Vorzeile das Verhältnis 1. Die Werte müssen
    positiv und endlich sein.
  - "rate": Rate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil wie 0.02), z. B. ein
    Zins oder eine Inflationsrate: Werte der gezogenen Zeilen unverändert (keine Normierung auf 100; Pfadzeile
    1 wiederholt den Wert der ersten gezogenen Zeile). Als Inflation wird die Rate je Pfadzeile über die
    Kalendertage seit der Vorzeile aufgezinst, Π (1 + r/100)^Tage/365.25; eine konstante Rate 2 ergibt damit
    je Jahr 1.02^Tage/365.25 (1,02 bei 365,25 Tagen), bei Kalender- wie Handelstagsdaten.

  Eine ausdrückliche Angabe gilt einheitlich in allen Funktionen, die die Reihe weiterverarbeiten: `keep_aux`
  in `bootstrap_study()`, `inflation` in `withdrawal_paths()` und `withdrawal_simulation()` (`"level"` =
  Preisindex, `"rate"` = Inflationsrate in Prozent p. a.; `inflation_type` muss nicht erneut angegeben werden)
  und `withdrawal_cohorts()` mit einer Tabelle aus `bootstrap_data()`. Widersprechende Angaben dort (z. B.
  `inflation_type = "level"` bei `"rate"`) sind ein Fehler. Ohne Angabe gilt das bisherige Verhalten:
  Originalwerte im Pfad; als Inflation (`keep_aux`, `withdrawal_paths()` mit `inflation_type = "level"`) dient
  die Niveau-Variante (Attribut `aux_level`, siehe `bootstrap()`), also die kumulierten Zeilenverhältnisse,
  als wäre die Reihe ein Preisindex; eine Rate in Prozent p. a. muss dann mit `inflation_type = "rate_pa"` in
  `withdrawal_paths()` angegeben werden. Der Finanzierungszins von Hebelprodukten (`finance`) ist ebenfalls in
  Prozent p. a. (einfache Verzinsung je Zeile über `rate_basis`) und darf nicht `"level"` sein; ebenso die
  Tage je Zeile (`days`, Werte unverändert verwendet, am besten ohne Angabe).
- `cross`: Kopplung der Nicht-Referenzindizes bei den Verfahren "garch", "gjr_garch", "ms_garch", "ms_ar_garch_m",
  "tvtp_ms_garch" und (seit 1.7.0) "evt": `"joint"` (Standard seit 1.7.0; eigene GARCH(1,1)-Dynamik je Reihe, Kopplung
  nur über das gemeinsame Residuendatum; bei "evt" die übrigen Reihen unverändert aus dem historischen Randtag) oder
  `"ratio"` (bis 1.6.6 der Standard, bei "evt" immer: GARCH(1,1) auf das Verhältnis zur Referenz bzw. bei "evt" die
  gezogene Referenzrendite mal dem historischen Verhältnis). "ratio" passt für abgeleitete Reihen (derselbe Index in
  anderer Währung, z. B. EUR-Index = USD-Index x Wechselkurs); bei eigenständigen Anlagen verzerrt es Schwankung und
  Zusammenhang (in Proben Volatilität +18 bis 20 %, eine gegenläufige Anleihe fiel bei evt in Krisentagen mit den
  Aktien). Bei den übrigen Verfahren ohne Wirkung.
- `input`: `"returns"` (Standard; Brutto-Renditen > 0 je Zeile, wie im Original) oder `"prices"` (Kursniveaus;
  Renditen werden intern als Verhältnis aufeinanderfolgender Zeilen gebildet, die erste Zeile entfällt).

# Rückgabe
Objekt der Klasse `bootstrap_config` (Liste mit `indices`, `letfs` (mit allen Standardwerten ergänzt),
`regime_index`, `aux`, `aux_type` (Art je Zusatzreihe, vollständig), `aux_type_set` (Namen der ausdrücklich
angegebenen Arten), `cross`, `input`, `n_indices`, `n_letfs`, `n_aux`, `index_names`, `letf_names`,
`aux_names`).

# Details
Eingabedaten (`data` in `bootstrap()`): ein Tabelle (RFrame) oder eine Matrix mit einer Zeile je Beobachtung
(z. B. Kalendertage oder Handelstage) und den hier genannten Spalten. Mit `input = "returns"` enthalten die
Index-Spalten Brutto-Renditen je Zeile (z. B. 1.002 für +0,2 Prozent), mit `input = "prices"` Kursniveaus.
Eine Datumsspalte wird nicht benötigt und nicht ausgewertet; Zeilen mit fehlenden Werten in den verwendeten
Spalten werden entfernt.

# Beispiel
```julia
using SimLev
cfg = bootstrap_config((us = "us_ret", eu = "eu_ret"); regime_index = "us",
                       letfs = [(base = "eu", leverage = 2, finance = "rate", expense = 0.5)], aux = (rate = "eu_rate",))
println(cfg["letf_names"])
```
"""
function bootstrap_config(indices; letfs = Any[], regime_index = nothing, aux = nothing, aux_type = nothing,
                          cross = nothing, input = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    # seit 1.6.7 Standard "joint" (bis 1.6.6 "ratio")
    SimLev.DataPrep._e5_match_arg(cross, ("joint", "ratio"), "bootstrap_config", "cross")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    SimLev.DataPrep._e5_match_arg(input, ("returns", "prices"), "bootstrap_config", "input")
    cross = _match_arg(cross, ("joint", "ratio"))
    input = _match_arg(input, ("returns", "prices"))
    # seit 1.6.5: Dict hat keine feste Reihenfolge (Spaltenreihenfolge der Pfade)
    _ungeordnet(indices) && @warn SimLev.chk_msg("b1.dict_reihenfolge", "bootstrap_config", "indices")
    _ungeordnet(aux) && @warn SimLev.chk_msg("b1.dict_reihenfolge", "bootstrap_config", "aux")
    inames = _names(indices)
    (inames === nothing || isempty(inames) || any(==(""), inames)) && chk_stop("ut2.indices", "bootstrap_config")
    index_names = collect(String, inames)
    ivals = Any[chk_scalar(v) for v in _values(indices)]   # seit 1.6.4 Länge 1 wie Einzelwert
    icols = String[string(v) for v in ivals]
    dup = _duplicated(index_names)
    any(dup) && chk_stop("rs.index_doppelt", "bootstrap_config", join(index_names[dup], ", "))
    if aux !== nothing && (_names(aux) === nothing || any(==(""), _names(aux)))
        chk_stop("ut2.aux", "bootstrap_config")
    end
    aux_names = aux === nothing ? String[] : collect(String, _names(aux))
    # seit 1.6.4: Spaltenangaben je ein Name (Text); bis 1.6.3 wurde jeder Wert mit string() umgewandelt
    for (nm, v) in zip(index_names, ivals)
        chk_name1(v, "bootstrap_config", "indices['$nm']")
    end
    if aux !== nothing
        for (nm, v) in zip(aux_names, _values(aux))
            chk_name1(v, "bootstrap_config", "aux['$nm']")
        end
    end
    letfs === nothing || letfs isa Union{Tuple,RList,NamedTuple,AbstractDict} ||
        (letfs isa AbstractVector && !(eltype(letfs) <: Union{Number,AbstractString,Missing})) ||
        chk_stop("liste", "bootstrap_config", "letfs")
    for (i, lt0) in enumerate(collect(letfs === nothing ? Any[] : letfs))
        lt0 isa Union{RList,NamedTuple,AbstractDict} || chk_stop("liste", "bootstrap_config", "letfs[[$i]]")
    end
    regime_index = chk_name1(regime_index, "bootstrap_config", "regime_index"; null_ok = true)
    if aux_type !== nothing && _len(aux_type) == 0
        aux_type = nothing
    end
    at_names = String[]
    at_vals = String[]
    if aux_type !== nothing
        nm = _names(aux_type)
        vals = _values(aux_type)
        if nm === nothing || any(==(""), nm) || !all(v -> v isa AbstractString, vals)
            chk_stop("ut2.aux_type", "bootstrap_config")
        end
        at_names = collect(String, nm); at_vals = String[String(v) for v in vals]
        bad = _setdiff(at_names, aux_names)
        if !isempty(bad)
            _stop(SimLev.chk_msg("b1.m_bootstrap_config", join(bad, "', '"), isempty(aux_names) ? "keine" : join(aux_names, ", ")))
        end
        d = _duplicated(at_names)
        any(d) && _stop(SimLev.chk_msg("m.bootstrap_config", at_names[d][1]))
        badi = findall(v -> !(v in ("level", "rate")), at_vals)
        if !isempty(badi)
            chk_stop("rs.aux_type_wert", "bootstrap_config", at_names[badi[1]])   # seit 1.6.4 ohne Eingabewert
        end
    end
    full = Dict{String,String}(nm => "rate" for nm in aux_names)
    for (k, v) in zip(at_names, at_vals)
        full[k] = v
    end
    aux_type_full = RVector(String[full[n] for n in aux_names]; names = aux_names)
    is_level(nm) = nm isa AbstractString && get(full, nm, "") == "level"

    # LETF-Felder (seit 1.6.3 mit Typ und Länge wie in R): Zahlen einzeln und endlich, base und name einzelner Text,
    # finance und days Zahl oder Name einer Zusatzreihe
    num1(v) = _isnum(v) && isfinite(v)
    chk_num(i, v, nm) = num1(v) || chk_stop("zahl", "bootstrap_config", "letfs[[$i]]\$$nm")
    chk_col(i, v, nm) = num1(v) || v isa AbstractString ||
        chk_stop("ut2.zahl_oder_aux", "bootstrap_config", "letfs[[$i]]\$$nm")
    letf_list = Any[]
    for (i, lt0) in enumerate(collect(letfs === nothing ? Any[] : letfs))
        lt = lt0 isa Union{RList,NamedTuple,AbstractDict} ? lt0 : RList()
        # seit 1.6.5: nur die neun Felder (bis 1.6.4 unbekannte still übergangen)
        ln = something(_names(lt), String[])
        any(k -> !(k isa AbstractString) || isempty(k), ln) && chk_stop("e2.benannt", "bootstrap_config", "letfs[[$i]]")
        for k in ln
            k in _LETF_FELDER || chk_stop("b1.letf_feld", "bootstrap_config", k, i)
        end
        # seit 1.6.4 Felder als Vektor der Länge 1 wie Einzelwerte
        _get(lt, "base") isa SimLev.RFmt.RFactor && chk_stop("text", "bootstrap_config", "letfs[[$i]]\$base")   # Faktor wie in R kein Text (seit 1.6.4)
        base = chk_scalar(_get(lt, "base"))
        base === nothing && chk_stop("fehlt", "bootstrap_config", "letfs[[$i]]\$base")
        base isa AbstractString || chk_stop("text", "bootstrap_config", "letfs[[$i]]\$base")
        base in index_names || chk_stop("rs.letf_base", "bootstrap_config", "letfs[[$i]]\$base", base, join(index_names, ", "))
        lev = _rval(chk_scalar(_get(lt, "leverage", 2.0)))
        chk_num(i, lev, "leverage")
        lev == 0 && chk_stop("rs.letf_null", "bootstrap_config", "letfs[[$i]]\$leverage")
        fin = _rval(chk_scalar(_get(lt, "finance", 3.5)))
        chk_col(i, fin, "finance")
        fin isa AbstractString && !(fin in aux_names) && chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[$i]]\$finance", fin)
        is_level(fin) && chk_stop("ut2.finance_level", "bootstrap_config", "letfs[[$i]]\$finance", fin)
        _isnum(fin) && fin < 0 && _warn(SimLev.chk_msg("m.chk_col", i))
        exp_ = _rval(chk_scalar(_get(lt, "expense", 0.5)))
        chk_num(i, exp_, "expense")
        exp_ < 0 && chk_stop("ut2.expense", "bootstrap_config", "letfs[[$i]]\$expense")
        # seit 1.6.7 ohne Angabe nothing: Kalendertage der gezogenen Zeile aus data$date, ohne Datum 7/5 je Zeile
        # (Montag bis Freitag; bis 1.6.6 Standard 1)
        days = _get(lt, "days") === nothing ? nothing : _rval(chk_scalar(_get(lt, "days")))
        if days !== nothing
            chk_col(i, days, "days")
            days isa AbstractString && !(days in aux_names) && chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[$i]]\$days", days)
            is_level(days) && chk_stop("rs.letf_days_level", "bootstrap_config", "letfs[[$i]]\$days", days)
        end
        sp = _rval(chk_scalar(_get(lt, "spread", 0.0))); rb = _rval(chk_scalar(_get(lt, "rate_basis", 360.0)))
        tb = _rval(chk_scalar(_get(lt, "ter_basis", 365.0)))
        chk_num(i, sp, "spread"); chk_num(i, rb, "rate_basis"); chk_num(i, tb, "ter_basis")
        # seit 1.6.4 Tagesbasis > 0, Tage je Zeile > 0, Spread >= 0
        lw = "LETF $i"
        chk_num1(rb, lw, "rate_basis"; lo = 0, lo_open = true); chk_num1(tb, lw, "ter_basis"; lo = 0, lo_open = true)
        _isnum(days) && chk_num1(days, lw, "days"; lo = 0, lo_open = true)
        chk_num1(sp, lw, "spread"; lo = 0)
        name = chk_scalar(_get(lt, "name"))
        name === nothing || name isa AbstractString || chk_stop("text", "bootstrap_config", "letfs[[$i]]\$name")
        if name === nothing
            name = lev > 0 ? string(base, "_l", _as_char(lev)) : string(base, "_inv", _as_char(abs(lev)))
        end
        push!(letf_list, RList("name" => String(name), "base" => String(base), "leverage" => lev, "finance" => fin,
                               "expense" => exp_, "spread" => sp, "days" => days, "rate_basis" => rb, "ter_basis" => tb))
    end
    letf_names = String[l["name"] for l in letf_list]
    any(_duplicated(vcat(index_names, letf_names, aux_names))) && chk_stop("rs.namen_eindeutig", "bootstrap_config")
    if regime_index === nothing
        regime_index = index_names[1]
    elseif !(regime_index in index_names)
        chk_stop("rs.regime_index", "bootstrap_config", regime_index)
    end
    aux_out = aux === nothing ? nothing : RVector(String[string(chk_scalar(v)) for v in _values(aux)]; names = aux_names)
    return RList("indices" => Any[RList("name" => nm, "col" => c) for (nm, c) in zip(index_names, icols)],
                 "letfs" => letf_list, "regime_index" => String(regime_index), "aux" => aux_out,
                 "aux_type" => aux_type_full, "aux_type_set" => at_names, "cross" => cross, "input" => input,
                 "n_indices" => length(index_names), "n_letfs" => length(letf_list), "n_aux" => length(aux_names),
                 "index_names" => index_names, "letf_names" => letf_names, "aux_names" => aux_names;
                 class = "bootstrap_config")
end

_cfg_list(x, k) = (v = _get(x, k); v === nothing ? String[] : v isa AbstractString ? [String(v)] : collect(String, _values(v)))

function _print_config(io::IO, x)
    print(io, "SimLev Bootstrap-Konfiguration\n------------------------------\n")
    inames = _cfg_list(x, "index_names")
    cols = String[string(ix["col"]) for ix in x["indices"]]
    print(io, _sp("  Indizes:      %s\n", join([string(n, "=", c) for (n, c) in zip(inames, cols)], ", ")))
    print(io, _sp("  Referenz:     %s (Kopplung: %s, Eingabe: %s)\n", x["regime_index"], x["cross"], x["input"]))
    if _get(x, "n_aux", 0) != 0
        sets = _cfg_list(x, "aux_type_set")
        at = _get(x, "aux_type")
        anames = _cfg_list(x, "aux_names")
        parts = String[]
        for (nm, col) in zip(anames, _values(x["aux"]))
            typ = nm in sets ? string(" (", _aux_type_of(at, nm), ")") : ""
            push!(parts, string(nm, "=", col, typ))
        end
        print(io, _sp("  Zusatzreihen: %s\n", join(parts, ", ")))
    end
    for lt in x["letfs"]
        fin = lt["finance"]
        print(io, _sp("  Produkt %-8s Basis %s, L = %g, Zins = %s, TER = %g %%, Spread = %g %%\n",
                      lt["name"], lt["base"], lt["leverage"], fin isa AbstractString ? fin : _fmt1(fin),
                      lt["expense"], lt["spread"]))
    end
    nothing
end

# ═══════════════════════════════════════════════════════════════════════════
# Interne Daten- und Parameterhelfer
# ═══════════════════════════════════════════════════════════════════════════

const _BOOT_METHODS = ("raw", "block", "circular", "stationary", "wild", "regime", "evt",
                       "tails", "reset", "garch", "gjr_garch", "ms_garch",
                       "ms_ar_garch_m", "tvtp_ms_garch")

function _as_numeric_col(v)
    v isa RVector && (v = v.values)
    T = Base.nonmissingtype(eltype(v))
    if T <: Real
        return Float64[x === missing ? NA : Float64(x) for x in v]
    end
    return Float64[x === missing || x === nothing ? NA : x isa Real ? Float64(x) :
                   (x isa AbstractString ? something(tryparse(Float64, strip(x)), NA) : NA) for x in v]
end

_complete_rows(m::Matrix{Float64}) = Bool[!any(isnan, view(m, i, :)) for i in 1:size(m, 1)]

"Renditematrix und Zusatzreihen extrahieren (R: `.extract_returns`)."
function _extract_returns(data, config, who = "bootstrap")   # who seit 1.6.4 wie R (Meldungen mit Funktionsnamen)
    _boot_data_check(data, who)
    is_df = data isa RFrame
    is_mat = data isa AbstractMatrix
    nr = is_df ? SimLev.nrow(data) : size(data, 1)
    nms = is_df ? names(data) : (data isa NamedMat && data.colnames !== nothing ? data.colnames : String[])
    function get_col(col)
        col in nms || chk_stop("rs.spalte_fehlt", who, col, join(nms, ", "))
        is_df && return _as_numeric_col(data[col])
        j = findfirst(==(col), nms)
        return _as_numeric_col(data[:, j])
    end
    inames = _cfg_list(config, "index_names")
    ret = isempty(config["indices"]) ? zeros(nr, 0) : reduce(hcat, [get_col(string(ix["col"])) for ix in config["indices"]])
    ret = reshape(ret, nr, length(config["indices"]))
    aux = aux0 = aux_ratio = aux_start = nothing
    anames = _cfg_list(config, "aux_names")
    aux_cols = config["n_aux"] != 0 ? String[string(v) for v in _values(config["aux"])] : String[]
    if config["n_aux"] != 0
        aux = reshape(reduce(hcat, [get_col(c) for c in aux_cols]), nr, length(aux_cols))
        aux0 = aux
    end
    prices = config["input"] == "prices"
    naht = Bool[]
    if prices
        # Bruttorenditen aus Kursen (seit 1.6.7 im Kern); seit 1.6.7 keine Rendite über eine Nahtstelle der Episoden von
        # regime_subset() (Zeile entfällt, eigener Hinweis)
        gr = SimLev.Dependence._sl_grenze(SimLev.Dependence._sl_abschnitt(data))
        gr !== nothing && (naht = gr[2:end])
        ret = SimLev.SLib.ret_paar(ret[2:end, :], ret[1:end-1, :], 1; bruch = gr === nothing ? nothing : naht)
        aux !== nothing && (aux = aux[2:end, :])
    end
    ok = _complete_rows(ret)
    aux !== nothing && (ok = ok .& _complete_rows(aux))
    if !all(ok)
        nn = length(naht) == length(ok) ? count(i -> !ok[i] && !naht[i], eachindex(ok)) : count(!, ok)
        nn > 0 && _message(@sprintf("Hinweis: %d unvollständige Zeilen entfernt.", nn))
        ret = ret[ok, :]
        aux !== nothing && (aux = aux[ok, :])
    end
    size(ret, 1) == 0 && chk_stop("rs.keine_zeile", who)
    bad = findfirst(!isfinite, vec(ret))
    if bad !== nothing
        r0 = (bad - 1) % size(ret, 1) + 1; c0 = (bad - 1) ÷ size(ret, 1) + 1
        chk_stop("rs.nicht_endlich", who, inames[c0], r0)
    end
    if aux !== nothing
        okw = findall(ok)
        prev1 = prices ? aux0[okw[1], :] : aux[1, :]
        prev1 = copy(prev1)
        rows = prices ? vcat(okw[1], okw .+ 1) : vcat(okw[1], okw)
        at = _get(config, "aux_type")
        lvl = String[]
        if at !== nothing
            for (n, v) in zip(something(_names(at), String[]), _values(at))
                v == "level" && push!(lvl, n)
            end
        end
        for a in lvl
            j = findfirst(==(a), anames)
            v = vcat(prev1[j], aux[:, j])
            b = findfirst(z -> !isfinite(z) || z <= 0, v)
            if b !== nothing
                _stop(SimLev.chk_msg("m.get_col", a, aux_cols[j], rows[b], _fmt1(v[b])))
            end
        end
        for j in eachindex(prev1)
            isfinite(prev1[j]) || (prev1[j] = aux[1, j])
        end
        den = vcat(reshape(prev1, 1, :), aux[1:end-1, :])
        aux_ratio = NamedMat(SimLev.SLib.ret_paar(aux, den, 1); colnames = anames)   # seit 1.6.7 im Kern
        aux_start = RVector(prev1; names = anames)
        aux = NamedMat(aux; colnames = anames)
    end
    any(<=(0), ret) && chk_stop("rs.rendite_null", who)
    _median(abs.(vec(ret) .- 1)) > 0.5 &&
        _warn(SimLev.chk_msg("b1.m_get_col"))
    # seit 1.6.5: Zeile von data je Renditezeile (Regime-Fenster in Kalendertagen)
    src_rows = prices ? findall(ok) .+ 1 : findall(ok)
    return RList("ret" => NamedMat(ret; colnames = inames), "aux" => aux, "aux_ratio" => aux_ratio, "aux_start" => aux_start,
                 "src_rows" => src_rows)
end

# seit 1.6.5: L und block_length Standard "auto" (bis 1.6.4 fest 20), vol_unit neu
const _PARAM_DEFAULTS = (
    "L" => "auto", "block_length" => "auto", "wild_type" => 0.0, "n_regimes" => 2.0, "vol_window" => 20.0,
    "vol_unit" => "rows", "tail_prob" => 0.05, "both_tails" => true, "p_break" => 0.02, "garch_order" => [1.0, 1.0], "garch_drift" => "model",
    "ms_n_regimes" => 2.0, "ms_garch_model" => "gjrGARCH", "ms_ar_n_regimes" => 2.0,
    "ms_ar_garch_model" => "gjrGARCH", "tvtp_n_regimes" => 2.0, "tvtp_garch_model" => "gjrGARCH")

const _METHOD_PARAMS = Dict{String,Vector{String}}(
    "block" => ["block_length"], "circular" => ["block_length"], "stationary" => ["L"], "wild" => ["wild_type"],
    "regime" => ["n_regimes", "vol_window", "vol_unit"], "evt" => ["tail_prob", "both_tails"], "tails" => ["tail_prob"],
    "reset" => ["p_break"], "garch" => ["garch_drift"], "gjr_garch" => ["garch_drift"],
    "ms_garch" => ["ms_n_regimes", "ms_garch_model"],
    "ms_ar_garch_m" => ["ms_ar_n_regimes", "ms_ar_garch_model"], "tvtp_ms_garch" => ["tvtp_n_regimes", "tvtp_garch_model"])

"""Seit 1.6.5 (R `.check_param_names`): unbekannte Namen in `params` und `ess_grid` sind ein
Fehler, in `ess_grid` auch Namen, die das Verfahren nicht nutzt."""
function _check_param_names(params, ess_grid, method, who)
    ok = String[first(p) for p in _PARAM_DEFAULTS]
    pn = params === nothing ? String[] : something(_names(params), String[])
    if params !== nothing && _len(params) > 0 && (_names(params) === nothing || any(k -> !(k isa AbstractString) || isempty(k), pn))
        chk_stop("e2.benannt", who, "params")
    end
    for nm in pn
        nm in ok || chk_stop("b1.param_unbekannt", who, nm, "params", join(ok, ", "))
    end
    use = get(_METHOD_PARAMS, method, String[])
    gn = ess_grid === nothing ? String[] : something(_names(ess_grid), String[])
    for nm in gn
        nm in ok || chk_stop("b1.param_unbekannt", who, nm, "ess_grid", join(ok, ", "))
        nm in use || chk_stop("b1.gitter_verfahren", who, nm, method, isempty(use) ? "keine" : join(use, ", "))
    end
    return true
end

"Standardparameter je Verfahren (R: `.get_base_params`)."
function _get_base_params(params)
    p = _as_rlist(params)
    for (nm, dv) in _PARAM_DEFAULTS
        haskey(p, nm) || (p[nm] = dv isa Vector ? copy(dv) : dv)
    end
    return p
end

const _ESS_GRIDS = Dict{String,Any}(
    "raw" => nothing, "stationary" => ["L" => [5, 10, 20, 30, 50, 75, 100.0]],
    "block" => ["block_length" => [5, 10, 20, 30, 50, 75, 100.0]],
    "circular" => ["block_length" => [5, 10, 20, 30, 50, 75, 100.0]],
    "wild" => ["wild_type" => [0, 1, 2.0]], "regime" => ["n_regimes" => [2, 3, 4.0]],
    "evt" => ["tail_prob" => [0.01, 0.025, 0.05, 0.10]],
    "tails" => ["tail_prob" => [0.01, 0.025, 0.05, 0.10]],
    "reset" => ["p_break" => [0.01, 0.02, 0.05, 0.10]], "garch" => nothing, "gjr_garch" => nothing,
    "ms_garch" => ["ms_n_regimes" => [2, 3.0]], "ms_ar_garch_m" => ["ms_ar_n_regimes" => [2, 3.0]],
    "tvtp_ms_garch" => ["tvtp_n_regimes" => [2, 3.0]])

"Standard-ESS-Gitter je Verfahren (R: `.get_ess_grid`)."
function _get_ess_grid(method, n)
    g = get(_ESS_GRIDS, method, nothing)
    g === nothing && return nothing
    out = RList()
    for (k, v) in g
        vv = copy(v)
        if k in ("L", "block_length")
            vv = vv[vv .<= n / 2]
            isempty(vv) && (vv = [min(5.0, floor(n / 4))])
        end
        out[k] = vv
    end
    return out
end

_pget(params, nm, default) = (v = _get(params, nm); v === nothing ? default : Float64(_f1(v)))

const _ESS_METHODS = ("raw", "wild", "reset", "garch", "gjr_garch", "stationary", "block", "circular", "regime", "evt",
                       "tails", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
const _ESS_PAR = Dict("stationary" => ("L", 20.0), "block" => ("block_length", 20.0), "circular" => ("block_length", 20.0),
                      "regime" => ("n_regimes", 2.0), "evt" => ("tail_prob", 0.05), "tails" => ("tail_prob", 0.05),
                      "ms_garch" => ("ms_n_regimes", 2.0), "ms_ar_garch_m" => ("ms_ar_n_regimes", 2.0),
                      "tvtp_ms_garch" => ("tvtp_n_regimes", 2.0))

"Effektive Stichprobengröße je Konfiguration (R: `.calculate_ess`; seit 1.6.7 im Kern, research_vec op 42)."
function _calculate_ess(n, method, params, info = nothing)
    q = Float64[]
    if haskey(_ESS_PAR, method)
        nm, dflt = _ESS_PAR[method]
        v = _get(params, nm)
        q = v === nothing ? [dflt] : _dvec(v)
    end
    tr = method == "regime" ? _get(info, "trans") : nothing
    d = Float64[]
    if tr !== nothing
        T = _mat(tr)
        d = Float64[T[i, i] for i in 1:min(size(T)...)]
    end
    code = something(findfirst(==(method), _ESS_METHODS), 0)
    return _rv(42, vcat(q, d), [code, Float64(n), length(q), length(d), tr === nothing ? 0 : 1], 1)[1]
end

# ═══════════════════════════════════════════════════════════════════════════
# Automatische Blocklänge
# ═══════════════════════════════════════════════════════════════════════════

_pw_one() = RVector([1.0, 1.0]; names = ["stationary", "circular"])

"Optimale Blocklänge nach Politis & White (2004), R: `.pw_block` (seit 1.6.7 im Kern, research_vec op 31)."
function _pw_block(x)
    x = _dvec(x)
    r = _rv(31, x, [length(x), 1, 0, 0], 2)
    return RVector([r[1], r[2]]; names = ["stationary", "circular"])
end

"""
    bootstrap_block_length(x; transform = "none")

Optimale Blocklänge nach Politis & White (2004) mit Korrektur von Patton et al. (2009).

Schätzt die optimale (erwartete) Blocklänge für den stationären und den zirkulären Block-Bootstrap nach
Politis & White (2004) mit der Korrektur von Patton, Politis & White (2009) (Flat-Top-Lagfenster, c = 2, K_N =
max(5, √log_10 n)).

# Argumente
- `x`: Numerischer Vektor oder Matrix (Spalten = Reihen), z. B. (Log-)Renditen je Zeile. Nicht-endliche Werte
  werden je Spalte entfernt.
  Seit 1.6.4 nur Zahlen (Text, Wahrheitswerte und Faktoren ergeben einen Fehler).
- `transform`: Transformation vor der Schätzung: `"none"` (Standard, Reihe selbst), `"abs"` (|x - bar x|) oder
  `"squared"` ((x - bar x)^2).

# Rückgabe
Matrix mit Spalten `stationary` (erwartete Blocklänge für den stationären Bootstrap, Parameter `L`) und
`circular` (feste Blocklänge für den zirkulären Block-Bootstrap, Parameter `block_length`), eine Zeile je
Reihe (Zeilennamen = Spaltennamen von `x` bzw. V1, V2, ...). Einheit: Zeilen (Beobachtungen) von `x`; Werte
sind nicht gerundet, mindestens 1 und höchstens ⌈min(3√(n), n/3)⌉; bei weniger als 20 Beobachtungen 1.

# Details
Hinweis: Das Verfahren optimiert die Varianzschätzung des Mittelwerts. Für tägliche Aktienrenditen ergeben
sich oft sehr kurze Blöcke, weil die Renditen kaum autokorreliert sind. Für Pfad-Simulationen mit
Trendfolge-Signalen ist daher `transform = "abs"` (Volatilitäts-Clustering) und eine Sensitivitätsanalyse
über mehrere Blocklängen zu empfehlen; die Blocklänge sollte die Signal-Lookback-Länge nicht weit
unterschreiten.

Mit `params = (L = "auto",)` bzw. `(block_length = "auto",)` verwenden `bootstrap()` und `bootstrap_study()`
diese Schätzung (Maximum über alle Indizes, jeweils für Log-Renditen und deren Beträge).

Wahl des Lagfensters (Regel von Patton, Politis & White): m-Dach ist der kleinste Lag k, ab dem ⌈K_N⌉
aufeinanderfolgende Autokorrelationen (Lags k bis k + ⌈K_N⌉ - 1) dem Betrag nach unter c √(log_10 n / n) liegen;
gibt es keinen solchen Lauf, gilt der größte auffällige Lag (ohne auffälligen Lag 1). Das Fenster ist
M = min(2 m-Dach, ⌊⌈√n⌉ + K_N⌋). So rechnen Pattons eigener Code und die Pakete np (`b.star` mit `c = 2`; Standard dort 1,96) und arch
(`optimal_block_length`). Liest man den Aufsatztext als den Lag vor diesem Lauf (so das R-Paket blocklength),
wird die Blocklänge in Beispielen bis etwa 1 % kleiner, oft ist sie gleich.

# Literatur
Politis, D.N. & White, H. (2004), Econometric Reviews 23(1); Patton, A., Politis, D.N. & White, H. (2009),
Econometric Reviews 28(4).

# Beispiel
```julia
using SimLev, Random
e = randn(MersenneTwister(1), 2000); x = similar(e); x[1] = e[1]
for t in 2:2000; x[t] = 0.5 * x[t-1] + e[t]; end   # AR(1)
println(bootstrap_block_length(x))
```
"""
function bootstrap_block_length(x, transform_ = nothing; transform = nothing)
    SimLev.DataPrep._e5_match_arg(transform === nothing ? transform_ : transform, ("none", "abs", "squared"), "bootstrap_block_length", "transform")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    transform = _match_arg(transform === nothing ? transform_ : transform, ("none", "abs", "squared"))
    # seit 1.6.4: nur Zahlen (vorher Text MethodError; R: Text still 1, Python: Text wie Zahlen)
    # Faktor bzw. Faktorspalte mit eigener Meldung
    SimLev.chk_nofactor(x, "bootstrap_block_length", "x")
    x isa RFrame && for k in names(x); SimLev.chk_col_nofactor(x, k, "bootstrap_block_length"); end
    numel(e) = e === missing || (e isa Real && !(e isa Bool))
    ok = x isa RFrame ? (length(names(x)) >= 1 && all(c -> !(eltype(x[c]) <: Bool) && all(numel, x[c]), names(x))) :
         x isa NamedMat ? (!(eltype(x.data) <: Bool) && all(numel, x.data)) :
         x isa AbstractArray ? (!(eltype(x) <: Bool) && all(numel, x)) : (x isa Real && !(x isa Bool))
    ok || chk_stop("e2.zahlen_matrix", "bootstrap_block_length", "x")
    if x isa RFrame
        cols = names(x)
        M = reduce(hcat, [_as_numeric_col(x[c]) for c in cols])
        M = reshape(M, SimLev.nrow(x), length(cols))
    else
        cols = x isa NamedMat ? x.colnames : nothing
        M = _mat(x)
    end
    # seit 1.6.7 im Kern (research_vec op 31: je Spalte endliche Werte, Umformung, Politis-White)
    tr = findfirst(==(transform), ("none", "abs", "squared")) - 1
    M = Matrix{Float64}(M)
    res = permutedims(reshape(_rv(31, vec(M), [size(M, 1), size(M, 2), tr, 1], 2 * size(M, 2)), 2, size(M, 2)))
    rn = cols !== nothing ? cols : ["V$j" for j in 1:size(M, 2)]
    return NamedMat(res; rownames = rn, colnames = ["stationary", "circular"])
end

"\"auto\"-Parameter auflösen (R: `.resolve_auto`)."
# seit 1.6.5: ohne Angabe gilt "auto" für den Blockparameter von `method`; `skip`: Namen, die das
# ESS-Gitter setzt
function _resolve_auto(params, returns, method = nothing, skip = String[])
    params = _as_rlist(params)
    if method !== nothing
        nm0 = method == "stationary" ? "L" : method in ("block", "circular") ? "block_length" : nothing
        nm0 !== nothing && _get(params, nm0) === nothing && !(nm0 in skip) && (params[nm0] = "auto")
    end
    for nm in ("L", "block_length")
        nm in skip && continue
        v = _get(params, nm)
        if v isa AbstractString && v == "auto"
            # seit 1.6.7 im Kern (research_vec op 56 Art 5): log, Politis-White ohne Umformung und mit Betrag, Maximum
            # über Reihen und beide Formen der Spalte stationary bzw. circular, gerundet, mindestens 1
            R = Matrix{Float64}(_mat(returns))
            params[nm] = _rv(56, vec(R), [5, size(R, 1), size(R, 2), nm == "L" ? 0 : 1], 1)[1]
            _message(@sprintf("Automatische Blocklänge (%s, Politis-White, max. über Reihen und |r|): %d", nm, Int(params[nm])))
        end
    end
    return params
end

# ═══════════════════════════════════════════════════════════════════════════
# Modellanpassung (GARCH-Familie, Regime, EVT)
# ═══════════════════════════════════════════════════════════════════════════

"""
GARCH(1,1) / GJR-GARCH(1,1) schätzen (ML → Momente), R: `.fit_garch11`.
Seit 1.0.0 wie R über die C-Bibliothek slc (`SLib.fit_garch11`):
ML-Punktschätzer unter Normalverteilung (Raster-Starts, BFGS; GJR mit α + γ ≥ 0, also auch
γ < 0, und BFGS von allen sieben Rasterpunkten), bei Fehlschlag die Momente
mit Warnung; Methodenlabel "konstant", "ml" oder "momente". Der frühere Weg über die
rugarch-Nachbildung (mit gosolnp und Uhrzeit-Seed) und Nelder-Mead entfällt.
"""
_fit_garch11(e; gjr = false, quiet = false) = _SL().fit_garch11(_dvec(e); gjr = gjr, quiet = quiet)

"""Nicht-Referenzreihen als GARCH(1,1) modellieren (R: `.fit_cross`); `base` 1-basiert. Seit 1.6.7 `drift = "sample"`:
mu je Reihe = Stichprobenmittel (Kern, research_vec op 56 Art 6) statt ML-mu."""
function _fit_cross(returns, config, base, drift = "model")
    R = _mat(returns)
    n, k = size(R)
    others = [j for j in 1:k if j != base]
    if isempty(others)
        return RList("cols" => Int[], "mu" => Float64[], "om" => Float64[], "al" => Float64[], "be" => Float64[],
                     "ratio" => Bool[], "s2" => Float64[], "z" => zeros(n, 0))
    end
    ratio = config["cross"] == "ratio"
    inames = _cfg_list(config, "index_names")
    fits = RList[]
    for j in others
        e = ratio ? SimLev.SLib.ret_paar(R[:, j], R[:, base], 0) : R[:, j] .- 1   # Verhältnis im Kern
        f = _fit_garch11(e; gjr = false, quiet = true)
        drift == "sample" && (f["mu"] = _rv(56, Float64.(e), [6], 1)[1])
        _message(_sp("  Kopplung %s (%s): mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f [%s]",
                     inames[j], config["cross"], f["mu"], f["omega"], f["alpha"], f["beta"], f["method"]))
        push!(fits, f)
    end
    return RList("cols" => Int[j - 1 for j in others],
                 "mu" => Float64[f["mu"] for f in fits], "om" => Float64[f["omega"] for f in fits],
                 "al" => Float64[f["alpha"] for f in fits], "be" => Float64[f["beta"] for f in fits],
                 "ratio" => fill(ratio, length(others)), "s2" => Float64[f["s2_init"] for f in fits],
                 "z" => reduce(hcat, [f["z"] for f in fits]))
end

"""
Tail-Schätzung (GPD-ML → Momente → empirisch → Default), R: `.fit_tail`.

Den GPD-Fit (`SLib.gpd_fit`, C-Bibliothek slc) nimmt R bei mindestens
30 Überschreitungen; Fehler darin (z. B. Suche an der Grenze ξ = -0,999) führen wie
das `tryCatch` in R zum Momenten-Schätzer.
"""
const _R_QUANT_NA = "missing values and NaN's not allowed if 'na.rm' is FALSE"
const _R_NA_BED = "missing value where TRUE/FALSE needed"
const _TAIL_METH = ("MLE", "Momente", "empirisch", "Default")

function _tail_fehler(code, ne = 0, side = "left", prob = NaN)
    code == 1 && _stop(_R_QUANT_NA)
    code == 2 && _stop(_R_NA_BED)
    # seit 1.6.7 Code 3 (weniger als 5 Überschreitungen) und 4 (alle gleich): Abbruch mit Rat
    seite = SimLev.chk_msg(side == "left" ? "b2.rand_links" : "b2.rand_rechts")
    code == 3 && _stop(SimLev.chk_msg("b2.evt_kurz", seite, Int(ne), SimLev.chk_fmt(prob)))
    code == 4 && _stop(SimLev.chk_msg("b2.evt_gleich", Int(ne), seite))
    return nothing
end

"Ergebnis einer Seite von `_fit_tail` mit den Meldungen aus den Codes (seit 1.6.7)."
function _tail_fit_list(code, out, meth, ne, mask, prob, side)
    _tail_fehler(code, ne, side, prob)
    out[3] >= 0.5 && _warn(SimLev.chk_msg("m.fit_tail_2", out[3], side))
    return RList("prob" => prob, "thresh" => out[1], "scale" => out[2], "shape" => out[3],
                 "pool" => findall(mask), "method" => _TAIL_METH[meth])
end

function _fit_tail(base_ret, prob, side)
    # seit 1.6.7 im Kern (sl_bst_fit_tail)
    prob = Float64(prob)
    out, meth, ne, mask, code = _SL().bst_fit_tail(_dvec(base_ret), prob, side == "left")
    return _tail_fit_list(code, out, meth, ne, mask, prob, side)
end

"""Regime aus rollierender Volatilität (R: `.prepare_regime_info`); seit 1.6.5 Fenster wahlweise in
Kalendertagen (`vol_unit = "days"`, Tage der Renditezeilen in `day`)."""
function _prepare_regime_info(base_ret, vol_window, n_regimes, vol_unit = "rows", day = nothing)
    # seit 1.6.7 im Kern (sl_bst_regime_info): Volatilität, Schwellen, Regime, Übergänge
    dd = vol_unit == "days"
    vol, reg, P = _SL().bst_regime_info(_dvec(base_ret), dd ? _dvec(day) : nothing,
                                        dd ? Float64(vol_window) : Float64(trunc(Float64(vol_window))),
                                        Int(trunc(Float64(n_regimes))))
    return RList("regimes" => reg, "trans" => P, "vol" => vol)
end

"""
MS-GARCH-Familie vorbereiten (R: `.prepare_ms_info`; eigene ML-Schätzung
`SimLev.MsGarch._ms_garch_fit`); `base` 1-basiert.
"""
function _prepare_ms_info(returns, config, base, K, garch_model, ar_gm, tvtp, cores = 1)
    MG = SimLev.MsGarch
    MG._ms_garch_check(K, garch_model)
    R = _mat(returns)
    ex = R[:, base] .- 1; n = length(ex)
    Ki = Int(Float64(K isa AbstractVector || K isa Tuple ? first(K) : K))
    gm = String(garch_model isa AbstractVector || garch_model isa Tuple ? first(garch_model) : garch_model)
    fit = try
        MG._ms_garch_fit(ex, K, garch_model; cores = cores)   # cores Threads für die Starts
    catch e
        e isa InterruptException && rethrow()
        _stop(SimLev.chk_msg("m.prepare_ms_info", Ki, gm, _errmsg(e)))
    end
    K = Ki
    om = fit["omega"]; al = fit["alpha"]; be = fit["beta"]; ga = fit["gamma"]
    P = fit["P"]
    reg = Int.(fit["regimes"])
    # seit 1.6.7 im Kern (sl_bst_ms_info): Regimemittel, AR-M, Langfrist-Varianz, TVTP, Residuen, Pools, stationäre
    # Verteilung
    mu, phi, lam, unc, delta, z, stat, pn = _SL().bst_ms_info(_dvec(ex), Int32.(reg), _dvec(fit["s2"]), _dvec(om), _dvec(al),
                                                             _dvec(be), _dvec(ga), Matrix{Float64}(_mat(P)), ar_gm === true,
                                                             tvtp === true)
    pools = [pn[r] == 0 ? collect(1:n) : findall(==(r), reg) for r in 1:K]
    _message(_sp("MS-GARCH(%d, %s%s%s): P(stay) = %s", K, gm, ar_gm ? ", AR-M" : "", tvtp ? ", TVTP" : "",
                 join([_sp("%.3f", P[r, r]) for r in 1:K], "/")))
    return RList("K" => K, "mu" => mu, "omega" => om, "alpha" => al, "beta" => be, "gamma" => ga, "phi" => phi,
                 "lambda" => lam, "trans" => P, "delta" => delta, "unc" => unc, "stat" => stat,
                 "pools" => [Int.(p) for p in pools], "z" => z, "regimes" => reg, "cross" => _fit_cross(R, config, base))
end

_istrue(x) = x === true || (x isa AbstractVector && length(x) == 1 && x[1] === true)

"Verfahrensspezifische Vorberechnung (R: `.prepare_method_info`)."
function _prepare_method_info(returns, config, method, params, cores = 1, day = nothing)
    R = _mat(returns)
    p = _get_base_params(params)
    base = findfirst(==(config["regime_index"]), _cfg_list(config, "index_names"))
    br = R[:, base]
    info = RList("base" => base)
    if method == "regime"
        ri = _prepare_regime_info(br, p["vol_window"], p["n_regimes"], p["vol_unit"], day)
        for (k, v) in ri
            info[k] = v
        end
    end
    # seit 1.6.7 im Kern (sl_bst_tail_info): Ränder und Kern von evt bzw. tails
    if method == "evt"
        tp = Float64(_f1(p["tail_prob"]))
        both = _istrue(p["both_tails"])
        ol, orr, meth, ne, ml, mr, bk, code, seite = _SL().bst_tail_info(_dvec(br), tp, 1, both)
        code != 0 && seite == 0 && _tail_fehler(code, ne[1], "left", tp)
        info["left"] = _tail_fit_list(0, ol, meth[1], ne[1], ml, tp, "left")
        both && (info["right"] = _tail_fit_list(code, orr, meth[2], ne[2], mr, tp, "right"))
        info["bulk"] = findall(bk)
        info["joint"] = config["cross"] == "joint"   # seit 1.6.7: Kopplung auch bei evt
    end
    if method == "tails"
        tp = _f1(p["tail_prob"])
        ol, orr, meth, ne, ml, mr, bk, code, seite = _SL().bst_tail_info(_dvec(br), Float64(tp), 2, false)
        code != 0 && _stop(_R_QUANT_NA)
        info["left"] = findall(ml)
        info["right"] = findall(mr)
        info["bulk"] = findall(bk)
        info["p"] = tp
    end
    if method in ("garch", "gjr_garch")
        f = _fit_garch11(br .- 1; gjr = method == "gjr_garch")
        # seit 1.6.7: Drift wahlweise das Stichprobenmittel (params garch_drift = "sample"; Standard "model" = ML-mu)
        gd = p["garch_drift"]; gd = gd isa AbstractVector ? first(gd) : gd
        gd == "sample" && (f["mu"] = _rv(56, Float64.(br .- 1), [6], 1)[1])
        _message(_sp("%s(1,1) [%s]: mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f, gamma=%.4f, Persistenz=%.4f",
                     uppercase(method), f["method"], f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"], f["persistence"]))
        f["persistence"] >= 0.999 && _warn(SimLev.chk_msg("m.prepare_method_info", f["persistence"]))
        info["garch"] = f
        info["cross"] = _fit_cross(R, config, base, gd)
    end
    method == "ms_garch" && (info["ms"] = _prepare_ms_info(R, config, base, p["ms_n_regimes"], p["ms_garch_model"], false, false, cores))
    method == "ms_ar_garch_m" && (info["ms"] = _prepare_ms_info(R, config, base, p["ms_ar_n_regimes"], p["ms_ar_garch_model"], true, false, cores))
    method == "tvtp_ms_garch" && (info["ms"] = _prepare_ms_info(R, config, base, p["tvtp_n_regimes"], p["tvtp_garch_model"], true, true, cores))
    return info
end

# ═══════════════════════════════════════════════════════════════════════════
# Pfaderzeugung
# ═══════════════════════════════════════════════════════════════════════════

"`as.integer` (Abschneiden)."
_as_int(x) = x isa Integer ? Int(x) : Int(trunc(Float64(_f1(x))))

"""Eine Renditematrix samt Quellzeilen erzeugen (R: `.generate_returns`); Ziehungen aus dem
Strom des Pfads (Kerne slc_boot per `ccall`)."""
function _generate_returns(returns, method, p, info, n_out, stream; src_ok::Bool = false)
    # seit 1.6.3: die einmal je Lauf umgewandelte Renditematrix ohne Kopie (die Kerne lesen nur, SLib kopiert selbst);
    # src_ok (alle Zeilen endlich und > 0): Zeilenverfahren ohne die Kopie R[idx, :], der Pfad entsteht im Kern aus
    # den Zeilen der Quelle (_build_path, sl_boot_path_src)
    R = returns isa Matrix{Float64} ? returns : _mat(returns)
    n, k = size(R)
    from_idx(idx32) = (idx = Vector{Int}(idx32); src_ok ? RList("src" => R, "idx" => idx) : RList("ret" => R[idx, :], "idx" => idx))
    C = _SL()
    g = if method == "raw"
        from_idx(C.boot_idx_iid(n, n_out; stream = stream))
    elseif method == "block"
        from_idx(C.boot_idx_block(n, n_out, _as_int(p["block_length"]), false; stream = stream))
    elseif method == "circular"
        from_idx(C.boot_idx_block(n, n_out, _as_int(p["block_length"]), true; stream = stream))
    elseif method == "stationary"
        from_idx(C.boot_idx_stationary(n, n_out, Float64(_f1(p["L"])); stream = stream))
    elseif method == "regime"
        from_idx(C.boot_idx_regime(info["regimes"], info["trans"], n_out; stream = stream))
    elseif method == "tails"
        from_idx(C.boot_idx_tails(n_out, info["p"], info["p"], info["bulk"], info["left"], info["right"]; stream = stream))
    elseif method == "wild"
        RList("ret" => C.boot_wild(R, _as_int(p["wild_type"]); stream = stream), "idx" => collect(1:n))
    elseif method == "reset"
        RList("ret" => C.boot_reset(R, _f1(p["p_break"]); stream = stream), "idx" => collect(1:n))
    elseif method == "evt"
        lt = info["left"]; rt = _get(info, "right")
        C.boot_evt(R, info["base"] - 1, n_out, lt["prob"], lt["thresh"], lt["scale"], lt["shape"], lt["pool"],
                   rt === nothing ? 0.0 : rt["prob"], rt === nothing ? Inf : rt["thresh"],
                   rt === nothing ? 0.0 : rt["scale"], rt === nothing ? 0.0 : rt["shape"],
                   rt === nothing ? Int[] : rt["pool"], info["bulk"]; stream = stream, joint = _get(info, "joint") === true)
    elseif method in ("garch", "gjr_garch")
        f = info["garch"]; cr = info["cross"]
        C.boot_garch(n_out, info["base"] - 1, k, f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"],
                     f["s2_init"], f["z"], collect(1:n), cr["cols"], cr["mu"], cr["om"], cr["al"],
                     cr["be"], cr["ratio"], cr["s2"], cr["z"]; stream = stream)
    elseif method in ("ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
        m = info["ms"]; cr = m["cross"]
        C.boot_ms_garch(n_out, info["base"] - 1, k, Int(m["K"]), m["mu"], m["omega"], m["alpha"], m["beta"], m["gamma"],
                        m["phi"], m["lambda"], m["trans"], m["delta"], m["unc"], m["stat"], m["pools"], m["z"],
                        cr["cols"], cr["mu"], cr["om"], cr["al"], cr["be"], cr["ratio"], cr["s2"], cr["z"]; stream = stream)
    else
        _stop(SimLev.chk_msg("m.from_idx", method))
    end
    return g
end

"""Angaben für den Kern `sl_boot_path` (seit 1.6.0; wie `.boot_path_spec` in R) oder `nothing` (seit 1.6.3 ein
interner Fehler in `_build_path`): Zusatzreihen als Matrix, Merker der Niveau-Reihen, Hebelprodukte (`SLib.Letf`)."""
function _boot_path_spec(aux, config, aux_ratio, aux_start, tage = nothing)
    try
        inames = _cfg_list(config, "index_names")
        anames = aux === nothing ? String[] : _cfg_list(config, "aux_names")
        lnames = config["n_letfs"] != 0 ? _cfg_list(config, "letf_names") : String[]
        allnames = vcat(inames, lnames, anames)
        length(unique(allnames)) == length(allnames) || return nothing
        A = aux === nothing ? nothing : _mat(aux)
        A === nothing || size(A, 2) == length(anames) || return nothing
        AR = aux === nothing || aux_ratio === nothing ? nothing : _mat(aux_ratio)
        AR === nothing || size(AR) == size(A) || return nothing
        s0 = AR === nothing || aux_start === nothing ? nothing : _dvec(aux_start)
        s0 === nothing || length(s0) == length(anames) || return nothing
        at = _get(config, "aux_type")
        level = Cint[_aux_type_of(at, a) == "level" for a in anames]
        cv(v) = v isa AbstractString ? (j = findfirst(==(v), anames); j === nothing ? error(SimLev.chk_msg("m.boot_path_spec")) : (Cint(j - 1), 0.0)) :
                (Cint(-1), Float64(_f1(v)))
        letf = SimLev.SLib.Letf[]
        for lt in (isempty(lnames) ? Any[] : config["letfs"])
            b = findfirst(==(lt["base"]), inames)
            b === nothing && return nothing
            # Tage je Zeile: Zusatzreihe, Zahl oder (seit 1.6.7 ohne Angabe) Kalendertage der gezogenen Zeile (-2),
            # ohne Kalender der Daten 7/5 (Montag bis Freitag)
            rc, rv = cv(_get(lt, "finance"))
            dc, dv = _get(lt, "days") !== nothing ? cv(_get(lt, "days")) : (tage !== nothing ? (Cint(-2), 0.0) : (Cint(-1), 7 / 5))
            push!(letf, SimLev.SLib.Letf(Cint(b - 1), Float64(_f1(_get(lt, "leverage"))), rc, rv, dc, dv,
                                         Float64(_f1(_get(lt, "rate_basis"))), Float64(_f1(_get(lt, "ter_basis"))),
                                         Float64(_f1(_get(lt, "expense"))), Float64(_f1(_get(lt, "spread")))))
        end
        tg = tage !== nothing && any(l -> l.days_col == -2, letf) ? Vector{Float64}(tage) : nothing
        return (aux = A, ratio = AR, start = s0, level = level, letf = letf, inames = inames, cols = allnames, anames = anames,
                tage = tg)
    catch e
        (e isa UndefVarError || e isa MethodError) && rethrow()
        return nothing
    end
end

"""Preis-Pfad aus Renditen bauen (R: `.build_path`); NamedMat oder `nothing` (seit 1.6.0 mit `spec` im Kern; seit
1.6.3 ohne Rückfall in Julia: unerreichbar, `bootstrap_config` prüft die LETF-Felder)."""
function _build_path(g, aux, config; start = 100.0, aux_ratio = nothing, aux_start = nothing, spec = nothing)
    if haskey(g, "src")   # Zeilen der geprüften Quelle (seit 1.6.3): gleiche Prüfungen, Kern sl_boot_path_src
        src = g["src"]::Matrix{Float64}
        idx = Vector{Int64}(g["idx"])
        (spec !== nothing && length(idx) >= 1 && size(src, 2) == length(spec.inames) &&
         (spec.aux === nothing || all(i -> 1 <= i <= size(spec.aux, 1), idx))) ||
            _stop("bootstrap: interner Fehler: Angaben für den Pfadkern unvollständig (.boot_path_spec)")
        r = SimLev.SLib.boot_path_src(src, idx, spec.aux, spec.ratio, spec.start, spec.level, spec.letf, Float64(start),
                                      spec.tage)
        r === nothing && return nothing
        out = NamedMat(r[1]; colnames = copy(spec.cols))
        r[2] === nothing || (out.attrs["aux_level"] = NamedMat(r[2]; colnames = copy(spec.anames)))
        return out
    end
    ret = g["ret"]
    idx = _ivec(g["idx"])
    ret isa AbstractMatrix || return nothing
    # seit 1.6.4 ohne Kopie einer Matrix{Float64} und ohne Vorprüfung auf nicht endliche Werte bzw. Werte <= 0:
    # der Kern (sl_boot_path) prüft dieselbe Bedingung und liefert dann nothing (wie bisher); er liest ret nur
    ret = ret isa Matrix{Float64} ? ret : _mat(ret)
    # seit 1.6.0 im Kern (sl_boot_path: Kurspfade, Hebelprodukte, Zusatzreihen und Niveau-Variante in einem Aufruf)
    (spec !== nothing && size(ret, 1) >= 1 && length(idx) == size(ret, 1) && size(ret, 2) == length(spec.inames) &&
     (spec.aux === nothing || all(i -> 1 <= i <= size(spec.aux, 1), idx))) ||
        _stop("bootstrap: interner Fehler: Angaben für den Pfadkern unvollständig (.boot_path_spec)")
    r = SimLev.SLib.boot_path(ret, Int64.(idx), spec.aux, spec.ratio, spec.start, spec.level, spec.letf, Float64(start),
                              spec.tage)
    r === nothing && return nothing
    out = NamedMat(r[1]; colnames = copy(spec.cols))
    r[2] === nothing || (out.attrs["aux_level"] = NamedMat(r[2]; colnames = copy(spec.anames)))
    return out
end

"Läufe gleicher Schlüssel (aufsteigend) als Pfadnummern je Chunk (seit 1.6.4; vorher findall je Schlüssel)."
function _chunk_runs(keyv::Vector{Float64})
    chunks = Vector{Int}[]
    a = 1
    for i in eachindex(keyv)
        if i == length(keyv) || keyv[i+1] != keyv[i]
            push!(chunks, collect(a:i))
            a = i + 1
        end
    end
    return chunks
end

"ESS-Design (R: `.ess_design`): RFrame oder `nothing`."
function _ess_design(method, grid, budget, n_obs, params = nothing, base_ret = nothing, who = "bootstrap", day = nothing)
    grid === nothing && (grid = _get_ess_grid(method, n_obs))
    (grid === nothing || _len(grid) == 0) && return nothing
    ess_params = ("L", "block_length", "n_regimes", "tail_prob", "ms_n_regimes", "ms_ar_n_regimes", "tvtp_n_regimes")
    non_ess = ("vol_window", "wild_type", "both_tails", "p_break", "garch_order")   # seit 1.6.4 ohne Textparameter
    nm = collect(String, _names(grid))
    vals = [_dvec(v) for v in _values(grid)]
    # expand.grid: erster Faktor läuft am schnellsten
    rows = [Float64[]]
    for v in vals
        rows = [vcat(r, x) for x in v for r in rows]
    end
    nr = length(rows)
    # seit 1.6.4 bleiben Wahrheitswerte logisch wie in R expand.grid (bis 1.6.3 als 1.0/0.0, die
    # Parameterprüfung lehnte both_tails dann ab)
    isb = Bool[(v isa Bool) || (v isa Union{AbstractVector,Tuple} && !isempty(v) && all(x -> x isa Bool, v)) for v in _values(grid)]
    cols = Pair{String,Any}[k => (isb[i] ? Bool[r[i] != 0 for r in rows] : Float64[r[i] for r in rows]) for (i, k) in enumerate(nm)]
    rl = [RList((k => (isb[j] ? rows[i][j] != 0 : rows[i][j]) for (j, k) in enumerate(nm))...) for i in 1:nr]
    # seit 1.6.5: jede Kombination vor der ESS-Rechnung prüfen; "regime" mit der Verweildauer der geschätzten
    # Übergangsmatrix (P04-R13)
    if base_ret !== nothing
        for r in rl
            _check_boot_params(method, _get_base_params(_modify_list(_as_rlist(params === nothing ? RList() : params), r)),
                               n_obs, who, _span_days(day))
        end
    end
    infos = Any[nothing for _ in 1:nr]
    if method == "regime" && base_ret !== nothing
        for i in 1:nr
            p = _get_base_params(_modify_list(_as_rlist(params === nothing ? RList() : params), rl[i]))
            infos[i] = _prepare_regime_info(base_ret, p["vol_window"], p["n_regimes"], p["vol_unit"], day)
        end
    end
    ess = Float64[_calculate_ess(n_obs, method, RList((k => rows[i][j] for (j, k) in enumerate(nm))...), infos[i]) for i in 1:nr]
    push!(cols, "ess_per_boot" => ess)
    group = nothing
    if any(k -> k in non_ess, nm)
        ec = [k for k in nm if k in ess_params]
        grp = isempty(ec) ? fill("all", nr) :
              String[join([_as_char(rows[i][findfirst(==(k), nm)]) for k in ec], "_") for i in 1:nr]
        ids = Dict{String,Int32}()
        group = Int32[get!(ids, gname, Int32(length(ids) + 1)) for gname in grp]
        push!(cols, "ess_group" => grp)
    end
    # seit 1.6.7 im Kern (sl_bst_ess_alloc): Anteile, Runden, genau budget Pfade, Gewichte
    nv, wa, ns, tot, wt, _ = _SL().bst_ess_alloc(ess, group, Float64(budget))
    push!(cols, "n_variants" => nv)
    push!(cols, "weight_alloc" => wa)
    push!(cols, "n_sims" => ns)
    push!(cols, "total_ESS" => tot)
    push!(cols, "weight" => wt)
    # Kombinationen ohne Pfad entfallen vor der Vorberechnung (seit 1.6.5 mit Hinweis)
    if any(==(0.0), ns)
        _message(SimLev.chk_msg("b1.ess_ohne_pfad", who, count(==(0.0), ns), nr, _as_char(Float64(budget))))
        keep = ns .> 0
        cols = Pair{String,Any}[k => v[keep] for (k, v) in cols]
    end
    design = RFrame(cols...)
    SimLev.attrs(design)["param_names"] = nm
    return design
end

"Verfahrensparameter vor dem Ziehen prüfen (R: `.check_boot_params`)."
function _check_boot_params(method, p, n_obs, who = "bootstrap", n_days = nothing)
    # seit 1.6.4 vor der Vorberechnung, ohne Eingabewert in den Meldungen; dazu n_regimes, vol_window, tail_prob,
    # both_tails und höchstens 64 MS-GARCH-Regime (R: .check_boot_params)
    if method == "stationary" && (!_num1(_get(p, "L")) || _f1(_get(p, "L")) < 1)
        chk_stop("ut2.param_L", who)
    end
    if method in ("block", "circular")
        b = _get(p, "block_length")
        hi = method == "block" ? n_obs - 1 : n_obs
        bv = _num1(b) ? _f1(b) : nothing
        if bv === nothing || bv != _round0(bv) || bv < 1 || bv > hi
            chk_stop("ut2.param_block", who, Int(hi), Int(n_obs), method == "block" ? ", sonst gäbe es nur einen Blockstart" : "")
        end
    end
    if method == "wild"
        w = _get(p, "wild_type")
        if !_num1(w) || !(_f1(w) in (0.0, 1.0, 2.0))
            chk_stop("ut2.param_wild", who)
        end
    end
    if method == "reset"
        pb = _get(p, "p_break")
        if !_num1(pb) || _f1(pb) < 0 || _f1(pb) > 1
            chk_stop("ut2.param_p_break", who)
        end
    end
    if method == "regime"
        chk_int1(_get(p, "n_regimes"), who, "params\$n_regimes"; lo = 1)
        chk_int1(_get(p, "vol_window"), who, "params\$vol_window"; lo = 2)
        SimLev.chk_choice(_get(p, "vol_unit"), who, "params\$vol_unit", ["rows", "days"])
        # seit 1.6.5: Fenster höchstens so lang wie die Historie, höchstens ein Regime je 10 Beobachtungen
        days = _get(p, "vol_unit") == "days"
        span = days ? n_days : n_obs
        span !== nothing && _f1(_get(p, "vol_window")) > span &&
            chk_stop("b1.vol_window", who, SimLev.chk_fmt(span), days ? "Kalendertage" : "Zeilen")
        mx = max(1, n_obs ÷ 10)
        _f1(_get(p, "n_regimes")) > mx && chk_stop("b1.n_regimes", who, Int(mx), Int(n_obs))
    end
    method in ("evt", "tails") &&
        chk_num1(_get(p, "tail_prob"), who, "params\$tail_prob"; lo = 0, hi = 0.5, lo_open = true, hi_open = true)
    method == "evt" && chk_bool1(_get(p, "both_tails"), who, "params\$both_tails")
    kn = method == "ms_garch" ? "ms_n_regimes" : method == "ms_ar_garch_m" ? "ms_ar_n_regimes" :
         method == "tvtp_ms_garch" ? "tvtp_n_regimes" : nothing
    # K < 2, nicht ganz usw. meldet _ms_garch_check (Vorberechnung); hier nur die Obergrenze des Kerns
    kn !== nothing && _num1(_get(p, kn)) && _f1(_get(p, kn)) > 64 && chk_stop("ganz_bis", who, "params\$" * kn, "2", "64")
    method in ("garch", "gjr_garch") && SimLev.chk_choice(_get(p, "garch_drift"), who, "params\$garch_drift", ["model", "sample"])
    return true
end

"""Seit 1.6.7 (R: `.reset_pruefen`): reset spiegelt um das Spaltenmittel; eine Bruttorendite >= 2 oder ein Spiegelbild
<= 0 ist ein Fehler (Prüfung im Kern, research_vec op 56 Art 7)."""
function _reset_pruefen(ex, config, who)
    R = _mat(ex["ret"])
    r = _rv(56, vec(R), [7, size(R, 1), size(R, 2)], 3)
    if r[1] != 0
        i = Int(r[2]); j = Int(r[3])
        chk_stop("b2.reset_wert", who, SimLev.chk_fmt(R[i, j]), Int(ex["src_rows"][i]), _cfg_list(config, "index_names")[j],
                 SimLev.chk_msg(r[1] == 1 ? "b2.reset_ab2" : "b2.reset_spiegel"))
    end
    return true
end

"Liste wie R `is.list` für Argumente wie sim_args und params (nothing, RList, NamedTuple, Dict, Paare, leerer Vektor)."
_is_listlike(x) = x === nothing || x isa Union{RList,NamedTuple,AbstractDict,AbstractVector,Tuple}

"sim_args wie R is.list: nothing, RList, NamedTuple, Dict, Paare; ein Vektor ohne Paare gilt als unbenannte Liste (Meldung
von _sim_args_set: Argument ohne Namen)."
_e2_sim_args(x) = (x isa Union{AbstractVector,Tuple} && !(x isa AbstractVector{<:Pair})) ? (isempty(x) ? RList() : ["" => first(x)]) : x

"Atomarer Wert wie ein Element eines R-Vektors (Zahl, Text, Wahrheitswert)."
_atomic1(v) = v isa Union{Real,AbstractString,Missing}

"ESS-Gitter: `nothing` oder benannte Liste nicht leerer Wertevektoren (R: `.check_ess_grid`, seit 1.6.4)."
function _check_ess_grid(g, who)
    g === nothing && return nothing
    g isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} && any(v -> v isa SimLev.RFmt.RFactor, _values(g)) &&
        chk_stop("faktor", who, "ess_grid")
    nms = g isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} ? _names(g) : nothing
    ok = nms !== nothing && !isempty(nms) && all(k -> k isa AbstractString && !isempty(k), nms)
    if ok
        for v in _values(g)
            ok &= v isa Union{AbstractVector,Tuple} ? (!isempty(v) && all(_atomic1, v)) : _atomic1(v)   # missing wie R NA (seit 1.6.5)
        end
    end
    ok || chk_stop("e2.gitter", who)
    length(unique(nms)) == length(nms) || chk_stop("e2.doppelt", who, "ess_grid")
    # seit 1.6.4 nur Zahlen (Wahrheitswerte erlaubt); R: is.numeric/is.logical
    for v in _values(g)
        all(z -> z isa Real || z === missing, v isa Union{AbstractVector,Tuple} ? v : (v,)) || chk_stop("gitter_zahlen", who)
    end
    # seit 1.6.5: keine fehlenden Werte (bis 1.6.4 je Sprache andere Rohfehler)
    for v in _values(g)
        any(z -> z === missing || (z isa AbstractFloat && isnan(z)), v isa Union{AbstractVector,Tuple} ? v : (v,)) &&
            chk_stop("b1.gitter_na", who)
    end
    return nothing
end

"""Spalten der Konfiguration nur als Zahlen (seit 1.6.4; R `.boot_numcols`): Faktor -> spalte_faktor,
sonst nicht numerisch -> spalte_typ; eine Spalte nur aus NA zählt als Zahlenspalte. Fehlende
Spalten meldet `_extract_returns`."""
function _boot_numcols(data, config, who)
    cols = String[string(ix["col"]) for ix in config["indices"]]
    config["n_aux"] != 0 && append!(cols, String[string(v) for v in _values(config["aux"])])
    if data isa RFrame
        fr = SimLev._to_frame(data)
        for col in cols
            haskey(fr.kinds, col) || continue
            k = fr.kinds[col]
            k == :factor && chk_stop("spalte_faktor", who, col)
            (k == :numeric || (k == :logical && all(v -> v === missing, fr.cols[col]))) ||
                chk_stop("spalte_typ", who, col, SimLev.chk_msg("typ.numerisch"))
        end
    # seit 1.6.5: Wahrheitswert-Matrix nicht numerisch (wie R/Python), Zahlenmatrix mit missing numerisch
    # (missing = NA; bis 1.6.4 umgekehrt)
    elseif data isa AbstractMatrix && (!(nonmissingtype(eltype(_mat_or_self(data))) <: Real) ||
                                      nonmissingtype(eltype(_mat_or_self(data))) <: Bool)
        nms = data isa NamedMat && data.colnames !== nothing ? data.colnames : String[]
        for col in cols
            col in nms && chk_stop("spalte_typ", who, col, SimLev.chk_msg("typ.numerisch"))
        end
    end
    return nothing
end
_mat_or_self(x) = x isa NamedMat ? x.data : x

"Einträge von params mit Länge 1 wie Einzelwerte; garch_order bleibt."
function _unwrap_params(params)
    params isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} || return params
    nms = _names(params)
    nms === nothing && return params
    out = RList()
    for (k, v) in zip(nms, _values(params))
        out[k] = k == "garch_order" ? v : chk_scalar(v)
    end
    return out
end

"data als Tabelle oder Matrix, nicht leer (R: `.boot_data_check`; seit 1.6.4 kein NamedTuple/Dict mehr)."
function _boot_data_check(data, who = "bootstrap")
    (data isa RFrame || data isa AbstractMatrix) || chk_stop("ut2.boot_data", who)
    (data isa RFrame ? SimLev.nrow(data) : size(data, 1)) == 0 && chk_stop("rs.data_leer", who)
    return nothing
end

"Datum der Renditezeilen als Tage (seit 1.6.5, `vol_unit = \"days\"`; R `.boot_days`)."
function _boot_days(data, ex, who)
    (data isa RFrame && "date" in names(data)) || chk_stop("b1.vol_days", who)
    d = Float64[x === missing ? NaN : Float64(x) for x in SimLev.DeepAnalysis._to_date_days(data["date"], who * ": data\$date")][ex["src_rows"]]
    (any(isnan, d) || (length(d) > 1 && any(<=(0), diff(d)))) && chk_stop("b1.vol_days", who)
    return d
end

_span_days(day) = (day === nothing || isempty(day)) ? nothing : day[end] - day[1] + 1

"Seit 1.6.5 (R `.boot_mem_check`): Speicher aller Pfade gegen den freien Speicher laut System."
function _boot_mem_check(setup, config, who)
    cols = Int(config["n_indices"]) + Int(config["n_letfs"]) + 2 * Int(config["n_aux"])
    need = Float64(setup["n_paths"]) * (setup["n_out"] + 1) * cols * 8
    avail = _SL().mem_avail()
    avail >= 0 && need > avail && chk_stop("b1.speicher", who, _sp("%.1f", need / 1e9))
    return need
end

"Gemeinsame Vorbereitung für bootstrap() und bootstrap_study() (R: `.boot_setup`)."
function _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores = 1, max_tries = 10,
                     progress = true, who = "bootstrap")
    _is_config(config) || chk_stop("klasse", who, "config", "bootstrap_config()")
    # seit 1.6.4: Methode als einzelner Text, n auch NaN, Meldungen ohne Eingabewert; Länge 1 wie Einzelwert
    method, n, path_length = chk_scalar(method), chk_scalar(n), chk_scalar(path_length)
    (method isa AbstractString && method in _BOOT_METHODS) || chk_stop("auswahl", who, "method", join(["\"$m\"" for m in _BOOT_METHODS], ", "))
    (!_isnum(n) || isnan(Float64(n)) || n < 1) && chk_stop("ut2.n_positiv", who)
    if path_length !== nothing && (!_num1(path_length) || _f1(path_length) < 1 || _f1(path_length) != _round0(_f1(path_length)))
        chk_stop("ganz", who, "path_length", "1")
    end
    # einheitliche Eingabeprüfung (seit 1.6.4): data wie _extract_returns, dann die übrigen Argumente vor der Vorberechnung
    _boot_data_check(data, who)
    chk_int1(n, who, "n")
    # seit 1.6.4 Obergrenzen (36 und 46): n <= 10^8, path_length <= 36 600 Tage (100 Jahre)
    SimLev.chk_max(n, SimLev.SL_MAX_N, who, "n")
    path_length === nothing || SimLev.chk_max(path_length, SimLev.SL_MAX_TAGE, who, "path_length")
    _is_listlike(params) || chk_stop("liste", who, "params")
    params = _unwrap_params(params)
    ess = chk_bool1(ess, who, "ess")
    _check_ess_grid(ess_grid, who)
    _check_param_names(params, ess ? ess_grid : nothing, method, who)   # seit 1.6.5
    chk_int1(max_tries, who, "max_tries")
    cores = SimLev.chk_cores(cores, who)   # seit 1.6.4 höchstens Zahl der Prozessoren, mit Hinweis
    chk_bool1(progress, who, "progress")
    _boot_numcols(data, config, who)   # seit 1.6.4 nur Zahlenspalten
    ex = _extract_returns(data, config, who)
    kal = _boot_kalender(data, ex)   # seit 1.6.7: Kalender der Daten (Pfadtage, Tage je Zeile der Hebelprodukte)
    ex["_path_spec"] = _boot_path_spec(ex["aux"], config, ex["aux_ratio"], ex["aux_start"],
                                       kal === nothing ? nothing : kal.tage)   # Kern sl_boot_path (seit 1.6.0)
    # seit 1.6.3: Renditematrix einmal je Lauf (bis 1.6.2 je Pfad und Versuch kopiert) und ob alle Zeilen gültig sind
    ex["_ret_m"] = _mat(ex["ret"])
    ex["_src_ok"] = all(v -> isfinite(v) && v > 0, ex["_ret_m"])
    n_obs = size(ex["ret"], 1)
    # seit 1.6.4: ess = true mit dem Standardgitter braucht für Blocklängen mindestens 4 Renditen
    ess && ess_grid === nothing && method in ("stationary", "block", "circular") && n_obs < 4 && chk_stop("ess_kurz", who, 4)
    n_out = _as_int(path_length !== nothing ? path_length : n_obs)
    # seit 1.6.5: Hinweise bei langen Pfaden und GARCH-Schätzung auf wenigen Beobachtungen
    n_out > 5 * n_obs && _message(SimLev.chk_msg("b1.pfad_lang", who, Int(n_out), Int(n_obs)))
    method in ("garch", "gjr_garch", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch") && n_obs < 500 &&
        _message(SimLev.chk_msg("b1.garch_kurz", who, method, Int(n_obs)))
    if method in ("wild", "reset") && n_out != n_obs
        chk_stop("ut2.chronologie", who, method, Int(n_obs))
    end
    # seit 1.6.5: Datum der Renditezeilen nur für vol_unit = "days"
    day = nothing
    if method == "regime" && params !== nothing && _get(_as_rlist(params), "vol_unit") == "days"
        day = _boot_days(data, ex, who)
    end
    grid0 = ess ? (ess_grid === nothing ? _get_ess_grid(method, n_obs) : ess_grid) : nothing
    params = _resolve_auto(params, ex["ret"], method, grid0 === nothing ? String[] : collect(String, _names(grid0)))   # 178
    bcol = findfirst(==(config["regime_index"]), _cfg_list(config, "index_names"))
    design = ess ? _ess_design(method, ess_grid, _as_int(n), n_obs, params, ex["_ret_m"][:, bcol], who, day) : nothing
    ess && design === nothing && _message("Keine Hyperparameter für ESS - nutze Standard-Bootstrap")
    if design === nothing
        combos = RList[params]
        combo_of_path = ones(Int, Int(floor(Float64(n))))
    else
        pn = SimLev.attrs(design)["param_names"]
        combos = RList[_modify_list(params, RList((k => design[k][i] for k in pn)...)) for i in 1:SimLev.nrow(design)]
        combo_of_path = reduce(vcat, [fill(i, Int(design["n_sims"][i])) for i in 1:SimLev.nrow(design)]; init = Int[])
    end
    n_paths = length(combo_of_path)
    base_p = RList[_get_base_params(cp) for cp in combos]
    for bp in base_p
        _check_boot_params(method, bp, n_obs, who, _span_days(day))   # seit 1.6.4 vor der Vorberechnung
    end
    if method == "reset"
        _reset_pruefen(ex, config, who)   # seit 1.6.7
    end
    infos = RList[]
    for cp in combos
        info = try
            _prepare_method_info(ex["ret"], config, method, cp, cores, day)
        catch err
            (err isa UndefVarError || err isa MethodError) && rethrow()
            _stop(SimLev.chk_msg("m.boot_setup", _errmsg(err)))
        end
        push!(infos, info)
    end
    weights = design === nothing ? ones(n_paths) : design["weight"][combo_of_path]
    weights = _rv(56, Float64.(weights), [0], length(weights))   # seit 1.6.7 im Kern (op 56 Art 0)
    return RList("ex" => ex, "n_obs" => n_obs, "n_out" => n_out, "design" => design, "combos" => combos, "base_p" => base_p,
                 "cal" => kal === nothing ? nothing : kal.cal,
                 "infos" => infos, "combo_of_path" => combo_of_path, "n_paths" => n_paths, "weights" => weights,
                 "cores" => cores)
end

"""Einen gültigen Pfad mit eigenem Zufallsstrom erzeugen (R: `.draw_path`); `i` 1-basiert.
`stream` ist der SimLev-Strom des Pfads; Wiederholungen ziehen daraus weiter."""
function _draw_path(setup, i, stream, config, method, max_tries)
    c_id = setup["combo_of_path"][i]
    err = "Pfad ungültig (Indexrendite <= 0 oder nicht endlich)"
    ex = setup["ex"]
    for tr in 1:Int(max_tries)
        g = try
            _generate_returns(ex["_ret_m"], method, setup["base_p"][c_id], setup["infos"][c_id], setup["n_out"], stream;
                              src_ok = ex["_src_ok"]::Bool)
        catch e
            (e isa UndefVarError || e isa MethodError) && rethrow()
            err = _errmsg(e)
            nothing
        end
        if g !== nothing
            P = _build_path(g, ex["aux"], config; aux_ratio = ex["aux_ratio"], aux_start = ex["aux_start"],
                            spec = _get(ex, "_path_spec"))
            P === nothing || return (path = P, tries = tr, err = nothing)
        end
    end
    return (path = nothing, tries = Int(max_tries), err = err)
end

# ═══════════════════════════════════════════════════════════════════════════
# bootstrap()
# ═══════════════════════════════════════════════════════════════════════════

"`nothing` -> einmal k aus G, sonst geprüft (Wert bleibt)."
_seed_or_draw(seed, fn) = seed === nothing ? _SL().next_seed() : (_SL().check_seed(seed, fn); seed)

"""
    bootstrap(data, config; method = "stationary", n = 1000, params = RList(), ess = false,
              ess_grid = nothing, path_length = nothing, max_tries = 10, seed = nothing,
              cores = "auto", progress = true)

Bootstrap-Pfade erzeugen.

Erzeugt `n` simulierte Preis-Pfade für alle Indizes der Konfiguration, leitet daraus die Hebelprodukte ab und
zieht Zusatzreihen mit. Eingabe ist ein Datensatz mit historischen Renditen oder Kursen (Format siehe
`bootstrap_config()`); Ergebnis sind Pfadmatrizen im Speicher. Einen einzelnen Pfad macht `bootstrap_data()`
zum Tabelle (RFrame) für `simulation()`; `withdrawal_paths()` wandelt alle Pfade in Periodenrenditen für
`withdrawal_simulation()` um. Für Strategievergleiche über viele Pfade ohne Speicherung der Pfade dient
`bootstrap_study()`.

# Argumente
- `data`: Tabelle (RFrame) oder Matrix mit den in `config` genannten Spalten (Index-Spalten als
  Brutto-Renditen je Zeile oder, bei `input = "prices"`, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile
  ist ein Simulationsschritt ("Tag"); eine Datumsspalte wird nicht ausgewertet.
  Seit 1.6.4 keine Faktorspalten (Kategorien).
  Seit 1.6.4 müssen die Spalten aus config Zahlen enthalten (Text, auch Zahlen als Text, ist ein Fehler).
- `config`: Objekt aus `bootstrap_config()`.
- `method`: Verfahren (Standard `"stationary"`, seit 1.7.0 auch in `bootstrap()`, bis 1.6.6 dort `"raw"`). In
  Klammern die Einträge von `params`, die das Verfahren verwendet:

  - "raw": IID-Zeilen-Bootstrap (Efron 1979); zerstört Zeitabhängigkeit (Nullmodell): ruhige und unruhige Phasen gehen
  verloren. Keine Parameter. Bis 1.6.6 der Standard von `bootstrap()`.
  - "block": Moving Block Bootstrap (Künsch 1989) (`block_length`)
  - "circular": Circular Block Bootstrap (Politis & Romano 1992) (`block_length`)
  - "stationary": Stationärer Bootstrap (Politis & Romano 1994), geometrisch verteilte Blöcke (`L`)
  - "wild": Wild Bootstrap mit gemeinsamem Gewicht je Zeile für alle Reihen (`wild_type`); erhält die
    Chronologie
  - "regime": Volatilitätsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilität des
    Referenzindex (`n_regimes`, `vol_window`)
  - "evt": GPD-Tails des Referenzindex plus empirischer Bulk (`tail_prob`, `both_tails`). Rand nach McNeil und Frey
    (2000) in Stufen: GPD-ML ab 30, Momente ab 20, empirisch ab 5 Werten jenseits der Schwelle. Mit weniger als 5
    Werten (z. B. 60 Monatsrenditen bei `tail_prob = 0.05`) oder lauter gleichen Werten bricht SimLev seit 1.7.0 mit
    einem Rat ab (größeres `tail_prob` oder `method = "raw"`; bis 1.6.6 sehr breite Ersatzwerte bzw. eine Grenzlösung
    mit Warnung). Übrige Indizes nach `cross` in `bootstrap_config()` (seit 1.7.0; Standard "joint": unverändert aus
    dem historischen Randtag, "ratio": über das Verhältnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren
    Indizes ist der Randtag seit 1.7.0 der Tag, dessen Überschreitung der gezogenen am nächsten liegt (bis 1.6.6 ein
    zufälliger Tag des Rands)
  - "tails": Empirische Tail-Schichtung des Referenzindex (`tail_prob`): zieht mit Wahrscheinlichkeit `tail_prob` eine
  Zeile aus dem linken Rand, ebenso aus dem rechten Rand, sonst aus der Mitte, also mit denselben Anteilen wie die
  Daten. In der Verteilung ist das dasselbe wie "raw"; `tail_prob` ändert daran nichts (keine Übergewichtung der
  Ränder).
  - "reset": Chronologie mit zufällig gespiegelten Segmenten (`p_break`); erhält die Chronologie. Gespiegelt wird je
  Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2 mu - v (seit 1.7.0; bis 1.6.6 um 1, 2 - v, Pfade ohne
  Drift). Bekannte Einschränkung: Die Pfade treffen die mittlere Rendite der Daten nicht ohne Verzerrung; die
  Abweichung der Drift hängt am Anfang der Daten (in Messungen je Datensatz bis etwa 8 Standardfehler der Pfadmittel).
  Eine Bruttorendite ab 2 (Tagesrendite ab +100 %)
  oder ein Spiegelbild <= 0 ist seit 1.7.0 ein Fehler (bis 1.6.6 still verworfene Pfade).
  - "garch", "gjr_garch": (GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung über
    `cross` in `bootstrap_config()`). Geschätzt per Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev (GJR mit α + γ ≥ 0, also auch γ < 0; bis Version 1.0.0 γ ≥ 0; BFGS von sieben
    Rasterpunkten), notfalls mit Momentschätzern; seit 1.6.6 zusätzlich je ein Lauf von den besten Startpunkten der übrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zählt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewöhnliche Daten wie bisher, bei einem extremen Ausreißer das bessere innere Optimum statt der Randlösung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw. "momente" (bis 0.10.0
    "rugarch"/"optim"). Seit 1.7.0: Landet die Schätzung am Rand (omega = 0 oder keine Reaktion auf Schocks,
    max(alpha, alpha + gamma) <= 1e-6; auf Reihen ohne Schwankungscluster häufig), rechnet SimLev mit konstanter
    Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu = Stichprobenmittel; Weg "konstant" mit
    Hinweis); bis 1.6.6 lief die Randlösung weiter (Abbruch "omega muss > 0 sein" oder gekoppelte Reihen ohne
    Streuung). Bei "gjr_garch" rechnen Persistenz, Startvarianz omega / (1 - Persistenz) und Warnschwelle mit dem
    Anteil kappa = mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa gamma;
    bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig). Ab einer Persistenz von
    0.999 warnt SimLev: Schocks klingen dann kaum ab, und lange Pfade aus kurzen Historien werden deutlich unruhiger
    als die Historie (in einer Probe mit 500 Tagen Historie und 30 Jahren Pfadlänge im Median rund 74 % mehr
    Volatilität, im 95-%-Quantil rund das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Die Drift der
    Pfade ist der ML-Schätzwert mu (`garch_drift = "model"`, Standard) oder das Stichprobenmittel (`garch_drift =
    "sample"`); beide liegen meist innerhalb der Schätzunsicherheit, über lange Pfade aber deutlich auseinander (in
    einer Probe 4,2 % statt 8,3 % geometrische Rendite p. a.).
  - "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch": Markov-Switching-GARCH-Familie: eigene ML-Schätzung des
    MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung, Varianzmodell "sGARCH" oder
    "gjrGARCH" je Regime (GJR mit α + γ ≥ 0, also auch γ < 0; BFGS mit analytischem Gradienten von 12 bzw. bei
    "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden hält), wird mit dieser Untergrenze neu geschätzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen); "ms_ar_garch_m" zusätzlich mit AR- und GARCH-in-Mean-Termen je Regime,
    "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten (`ms_n_regimes`/`ms_garch_model`,
    `ms_ar_n_regimes`/`ms_ar_garch_model` bzw. `tvtp_n_regimes`/`tvtp_garch_model`). Vorgehen in zwei Stufen: zuerst
    die ML-Schätzung des MS-GARCH (omega, alpha, beta, gamma je Regime und die Übergangsmatrix P), dann je Regime auf
    dem Viterbi-Pfad das Mittel mu_s, bei "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in
    [-0.5, 0.5] und lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Übergänge (Logit
    je Übergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes minus 1, delta in [-3, 3]).
    Simuliert wird seit 1.7.0 das geschätzte Modell: alle K Varianzpfade laufen parallel, h_k,t = omega_k + (alpha_k +
    gamma_k 1(eps_t-1 < 0)) eps_t-1^2 + beta_k h_k,t-1 für jedes Regime k mit demselben Schock; im aktuellen Regime s
    = s_t ist eps_t = sqrt(h_s,t) z_t mit z_t aus den standardisierten Residuen des Regimes und die Rendite r_t = mu_s
    + phi_s r_t-1 + lambda_s sqrt(h_s,t) + eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade starten im stationären
    Zustand: Start-Regime aus der stationären Verteilung pi von P, h_k = E[h_k | s]. Diese Erwartungen und die
    Langfrist-Varianz je Regime E[h_s | s] folgen aus pi: mit q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2
    gilt q_.k = (I - beta_k P')^-1 (omega_k pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d;
    E[eps^2] = Summe d_j. Ohne stationäre Lösung gilt je Regime die Stichprobenvarianz. Bis 1.6.6 lief ein einziger
    Varianzpfad mit Glättung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega / (1 - alpha - beta
    - gamma/2) (Pfade in Proben bis 271 % zu unruhig).

  Bei "wild" und "reset" muss `path_length` der Länge der Historie entsprechen.
- `n`: Anzahl Pfade (Standard 1000); bei `ess = true` das Gesamtbudget, das auf die Parameterkombinationen
  verteilt wird. Pfade, die nach `max_tries` Versuchen ungültig bleiben, fehlen im Ergebnis.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
  Seit 1.6.4 höchstens 10^8.
- `params`: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
  (Standard `()` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:
  Seit 1.6.4 geprüft: n_regimes ganze Zahl ≥ 1, vol_window ganze Zahl ≥ 2, tail_prob > 0 und < 0.5, both_tails TRUE oder FALSE, MS-GARCH-Regime höchstens 64.
  Hinweis: Fenster und Blöcke zählen Zeilen der Basisrenditen auf dem Kalender der Simulation (mit
  `vol_unit = "days"` Kalendertage).

  - L: Erwartete Blocklänge in Zeilen für "stationary" (Zahl >= 1) oder `"auto"` (Standard seit 1.6.5, bis
    1.6.4 fest 20; `bootstrap_block_length()`, Spalte `stationary`; der gewählte Wert wird als Meldung ausgegeben).
  - block_length: Feste Blocklänge in Zeilen für "block" und "circular" (ganze Zahl; bei "block"
    höchstens Zeilen der Historie minus 1, bei "circular" höchstens Zeilen der Historie) oder `"auto"`
    (Standard seit 1.6.5, bis 1.6.4 fest 20; `bootstrap_block_length()`, Spalte `circular`).
  - wild_type: Gewichte beim Wild Bootstrap: 0 = Rademacher (Standard), 1 = Mammen, 2 = Standardnormal; andere
    Werte sind ein Fehler.
  - n_regimes: Anzahl Volatilitätsregime für "regime" (Standard 2).
  - vol_window: Fensterlänge der rollierenden Volatilität für "regime" (Standard 20) in der Einheit von
    `vol_unit`; seit 1.6.5 höchstens so lang wie die Historie (bis 1.6.4 still gekürzt). `n_regimes` ist seit
    1.6.5 höchstens ein Regime je 10 Renditen.
  - vol_unit: Seit 1.6.5, nur "regime": `"rows"` (Standard, Fenster in Zeilen wie bis 1.6.4) oder `"days"`
    (Fenster in Kalendertagen über die Spalte `date`; Lücken wie Wochenenden zählen mit).
  - tail_prob: Tail-Wahrscheinlichkeit je Seite als Anteil für "evt" und "tails" (Standard 0.05 = 5 Prozent).
  - both_tails: Logisch, nur "evt": auch den rechten Tail mit einer GPD modellieren (Standard `true`).
  - p_break: Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass bei "reset" ein neues Segment beginnt
    (Standard 0.02).
  - garch_drift: Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, `"model"` (Standard, der
    ML-Schätzwert mu wie bis 1.6.6) oder `"sample"` (Stichprobenmittel der Renditen; ebenso für die
    gekoppelten Reihen).
  - ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes: Anzahl Regime für "ms_garch", "ms_ar_garch_m" bzw.
    "tvtp_ms_garch" (Standard je 2). Hat die Reihe weniger deutlich getrennte Regime als angefordert (z. B.
    drei Regime auf einer Reihe mit nur einem oder zwei Volatilitätszuständen), kann ein Regime entarten:
    Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"), kaum oder keine Tage im Regimepfad, mitunter
    Persistenz nahe 1 mit unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann kaum über der
    mit einem Regime weniger. In diesem Fall die Anzahl Regime verkleinern.
  - ms_garch_model, ms_ar_garch_model, tvtp_garch_model: Varianzmodell je Regime: "sGARCH" (GARCH(1,1)) oder
    "gjrGARCH" (GJR-GARCH(1,1), Standard je "gjrGARCH"); andere Werte sind ein Fehler.

  Der Eintrag `garch_order` (Standard `[1, 1]`) ist vorhanden, ändert aber nichts: die GARCH-Verfahren
  schätzen immer GARCH(1,1).
- `ess`: Logisch (Standard `false`): ESS-gewichtete Gittersuche über Hyperparameter (wie im Original). Das
  Budget `n` wird invers zur effektiven Stichprobengröße (ESS) je Kombination verteilt; die Pfade erhalten
  Gewichte (Mittel 1), mit denen `bootstrap_probability()` und `summary()` rechnen. Für "raw", "garch" und
  "gjr_garch" gibt es kein Standardgitter (dann normaler Bootstrap). Die Gewichte gleichen die ESS aus, nicht den
  Anteil der Pfade: Kombinationen mit langen Blöcken (kleine ESS) erhalten mehr Pfade, beim Standardgitter von
  "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts (in einer Probe 34,5 %). Die Pfade liegen nach
  Kombination geordnet; wer nur einen Teil auswertet, sollte gleichmäßig über alle Pfade wählen (wie seit 1.7.0
  `dependence_validate()`).
  Seit 1.6.4 nur TRUE oder FALSE.
  Seit 1.6.4 braucht ess = True mit dem Standardgitter bei stationary, block und circular mindestens 4 Renditen
  (sonst Fehler).
- `ess_grid`: Benannte Liste von Wertevektoren je Hyperparameter (z. B. `(L = [20, 50, 100],)`); `nothing`
  (Standard) = Standardgitter des Verfahrens (z. B. `L` bzw. `block_length` 5, 10, 20, 30, 50, 75, 100 Zeilen,
  begrenzt auf die halbe Historienlänge). Nur bei `ess = true` verwendet.
  Seit 1.6.4 eine benannte Liste nicht leerer Wertevektoren (kein Faktor).
  Seit 1.6.4 nur Zahlen (und Wahrheitswerte); Text wie ms_garch_model ist ein Fehler.
- `path_length`: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); `nothing` (Standard) =
  Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren Historie
  erzeugen. Jeder Pfad hat `path_length + 1` Zeilen (Startzeile plus Schritte).
  Seit 1.6.4 höchstens 36600 (100 Jahre in Tagen).
- `max_tries`: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
  endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `seed`: Ganzzahliger Startwert (|seed| < 2^53); `nothing` (Standard) = genau einmal aus dem Zufallszustand
  von SimLev gezogen (siehe `simlev_seed()`; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter `seed`
  gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte je
  Pfad), so dass Pfad i unabhängig von `cores` (und bei `bootstrap_study()` von `chunk_size`) ist und
  `bootstrap()` und `bootstrap_study()` mit gleichem Seed (und gleichen Daten, Verfahren, `params`, `ess` und
  `path_length`) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der Zufallszustand von SimLev
  unverändert; mit `seed = nothing` liefern wiederholte Aufrufe verschiedene Pfade. `Random.seed!()` wirkt nicht.
- `cores`: Anzahl Läufe:
  `"auto"` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
  Mit `"auto"` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
  die Zahl der Aufgaben (Tasks auf Threads statt Prozesse) und der Kern-Threads je Lauf selbst (Planer,
  gleiche Regel in R, Python und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende
  Prozesse gleicher oder höherer Priorität) und der Julia-Threads, so viele, wie
  der freie Speicher trägt, und nur, wenn die Startkosten kleiner sind als der Gewinn (kleine Rechnungen
  bleiben bei einer Aufgabe; mit einem Thread, `julia` ohne `-t`, immer einer).
  Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit `cores = 1`, in
  Einheitenreihenfolge.
  Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
  `"auto"`, nimmt aber höchstens so viele Aufgaben (bis 1.6.4 immer so viele ohne Messung; höchstens Zahl der
  Julia-Threads, mit einem Thread nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
  Das Ergebnis hängt nicht von
  cores ab.
  Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
  Bei den MS-GARCH-Verfahren (`ms_garch`, `ms_ar_garch_m`, `tvtp_ms_garch`) rechnet der Fit seine
  Startpunkte zudem auf so vielen Threads (mit `"auto"` auf den Kern-Threads: Zahl der Prozessoren bzw.
  `SIMLEV_THREADS`); das Ergebnis hängt davon nicht ab.
- `progress`: Logisch: Fortschritts- und Abschlussmeldung per `message()` ausgeben (Standard `true`).
  Seit 1.6.4 nur TRUE oder FALSE.

# Rückgabe
Objekt der Klasse `bootstrap_result`, eine Liste mit

- paths: Liste von Matrizen, eine je gültigem Pfad, mit `path_length + 1` Zeilen: Zeile 1 = Startwert 100 für
  Indizes und Hebelprodukte, danach je Simulationsschritt. Spalten: Indizes, Hebelprodukte, Zusatzreihen in
  dieser Reihenfolge. Keine Datumsspalte. Zusatzreihen mit `aux_type = "rate"` (Prozent p. a.) und ohne Angabe
  in `aux_type` enthalten die Originalwerte der gezogenen Zeilen, solche mit `"level"` das kumulierte Niveau
  (Startwert = erste verwendete Historienzeile bzw. Startzeile der Kurse, danach die historischen
  Zeilenverhältnisse der gezogenen Zeilen kumuliert; keine Sprünge an Blockgrenzen). Bei Zusatzreihen trägt
  jede Matrix zusätzlich das Attribut `aux_level`: diese Niveau-Variante für alle Zusatzreihen (für
  `"level"`-Reihen identisch mit der Pfadspalte). Ihr Startwert (Zeile 1) ist die erste Historienzeile (bzw.
  Startzeile der Kurse) und damit für alle Pfade gleich; früher war es der Wert der Historienzeile vor dem
  ersten gezogenen Schritt (je Pfad verschieden). Die Zeilenverhältnisse sind unverändert die historischen
  Verhältnisse der gezogenen Zeilen, können aber durch die andere Startskalierung um 1 ulp von früheren Läufen
  abweichen (beabsichtigt; betrifft z. B. `withdrawal_paths()` mit `inflation_type = "level"` und `keep_aux`).
  Es dient als Inflation für Reihen ohne Angabe in `aux_type` (`withdrawal_paths()` mit `inflation_type =
  "level"`, `keep_aux` in `bootstrap_study()`); für Reihen mit `aux_type = "rate"` wird es dort nicht
  verwendet.
- weights: Pfadgewichte (Mittel 1; ohne ESS alle 1).
- method, config, seed: Verfahren, Konfiguration und verwendeter Seed.
- params: Vollständige Parameterliste (bei ESS: der ersten Kombination).
- ess, ess_design: Logisch, ob ESS verwendet wurde, und das ESS-Design (Tabelle (RFrame) je Kombination mit
  Parametern, `ess_per_boot`, `n_sims`, `weight` u. a.) bzw. `nothing`.
- param_values: Bei ESS: Parameterliste je Pfad, sonst `nothing`.
- knockout_rate: Anteil der ungültigen Versuche an allen Versuchen in Prozent (`100 *
  stats["knockout_rate"]`).
- stats: Liste mit `attempts` (Versuche gesamt), `success` (gültige Pfade), `null` (Versuche ohne gültigen
  Pfad) und `knockout_rate` (`null / attempts`, als Anteil).

# Literatur
Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D. (1989),
Econometrica 57(2) (Filter).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(2)
us = 1 .+ 3e-4 .+ 0.01 .* randn(rng, 1500)
d = RFrame("us" => us, "eu" => us .* (1 .+ 0.004 .* randn(rng, 1500)))
d["rate"] = fill(2.0, 1500)
cfg = bootstrap_config((us = "us", eu = "eu"); aux = (rate = "rate",),
                       letfs = [(base = "eu", leverage = 2, finance = "rate")])
b = bootstrap(d, cfg; method = "stationary", n = 5, params = (L = 50,), seed = 1, progress = false)
println(size(b["paths"][1]))
```
"""
function bootstrap(data, config, method_pos = nothing; method = "stationary", n = 1000, params = RList(), ess = false,
                   ess_grid = nothing, path_length = nothing, max_tries = 10, seed = nothing, cores = "auto", progress = true)
    method_pos === nothing || (method = method_pos)   # seit 1.6.4 data nur als RFrame oder Matrix
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    t0 = time()
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, "bootstrap")
    _boot_mem_check(setup, config, "bootstrap")   # seit 1.6.5
    cores = setup["cores"]   # begrenzt
    seed = _seed_or_draw(seed, "bootstrap")
    streams = _SL().streams(seed, setup["n_paths"])            # U_i = J^i(S_0)
    res = _par_lapply(1:setup["n_paths"],
        i -> _draw_path(setup, i, streams[i], config, method, max_tries), cores)
    ok = Bool[r.path !== nothing for r in res]
    tries = Float64[r.tries for r in res]
    # seit 1.6.7 im Kern (research_vec op 56 Art 1): Versuche, Erfolge, ungültige, Anteil ungültiger Versuche, Prozent
    ks = _rv(56, vcat(tries, Float64.(ok)), [1, length(ok)], 5)
    st = ks[1]; nok = Int(ks[2])
    if !any(ok)
        last = isempty(res) ? nothing : res[end].err
        _stop(SimLev.chk_msg("m.bootstrap", Int(st), last === nothing ? "unbekannt" : last))
    end
    w = Float64.(setup["weights"][ok])
    w = _rv(56, w, [0], length(w))   # Gewichte (op 56 Art 0)
    progress && _message(_sp("Bootstrap '%s': %d Pfade x %d Tage in %.1f s (Knockout-Rate %.2f %%).",
                             method, nok, setup["n_out"], time() - t0, ks[5]))
    design = setup["design"]
    return RList("paths" => Any[r.path for (r, o) in zip(res, ok) if o], "weights" => w, "method" => method,
                 "config" => config, "params" => setup["base_p"][1], "ess" => design !== nothing, "ess_design" => design,
                 "param_values" => design === nothing ? nothing : Any[setup["combos"][c] for (c, o) in zip(setup["combo_of_path"], ok) if o],
                 "seed" => seed, "knockout_rate" => ks[5],
                 "stats" => RList("attempts" => st, "success" => nok, "null" => ks[3], "knockout_rate" => ks[4]),
                 "calendar" => setup["cal"];   # seit 1.6.7: Tage der Renditezeilen der Daten (Pfadtage ohne dates)
                 class = "bootstrap_result")
end

_is_boot_result(x) = x isa RList && SimLev.inherits(x, "bootstrap_result")
_nrow(p) = p isa RFrame ? SimLev.nrow(p) : p isa AbstractMatrix ? size(p, 1) : 0
_ncol(p) = p isa RFrame ? SimLev.ncol(p) : p isa AbstractMatrix ? size(p, 2) : 0

function _print_boot_result(io::IO, x)
    P = x["paths"][1]
    ess = _istrue(_get(x, "ess")) ? _sp(", ESS-gewichtet (%d Kombinationen)", SimLev.nrow(x["ess_design"])) : ""
    cn = _colnames(P)
    print(io, _sp("SimLev Bootstrap '%s': %d Pfade, je %d Zeilen x %d Spalten (%s)%s\n",
                  x["method"], length(x["paths"]), _nrow(P), _ncol(P), join(cn === nothing ? String[] : cn, ", "), ess))
end

"""
    bootstrap_validate(result; min_rows = nothing, verbose = true)

Bootstrap-Ergebnis validieren und bereinigen.

Entfernt leere, unvollständige (`NA`) oder nicht endliche Pfade sowie Pfade, deren Zeilenzahl von der
häufigsten Zeilenzahl abweicht, und normiert die Gewichte neu auf Mittel 1 (wie im Original). Nützlich vor der
Weiterverarbeitung von `bootstrap()`-Ergebnissen, die z. B. von Hand verändert oder aus mehreren Läufen
zusammengesetzt wurden. Die Funktion prüft nur Form und Gültigkeit der Pfade, nicht ihre Verteilung (Mittel, Schwankung, Wölbung)
gegen die Daten; dafür `dependence_validate()` oder ein eigener Vergleich.

# Argumente
- `result`: Objekt der Klasse `bootstrap_result` aus `bootstrap()`.
- `min_rows`: Mindestzeilenzahl je Pfad; `nothing` (Standard) = keine Mindestlänge.
  Seit 1.6.4 eine ganze Zahl ≥ 0.
- `verbose`: Logisch: Anzahl entfernter und gültiger Pfade ausgeben (Standard `true`).
  Seit 1.6.4 nur TRUE oder FALSE.

# Rückgabe
Das bereinigte `bootstrap_result` (`paths`, `weights` und `param_values` gekürzt). Bleibt kein Pfad übrig,
bricht die Funktion mit einem Fehler ab.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 3e-4 .+ 0.01 .* randn(MersenneTwister(1), 500))
b = bootstrap(d, bootstrap_config((idx = "r",)); method = "stationary", n = 3, params = (L = 20,), seed = 1,
              progress = false)
b["paths"][2][10, 1] = NaN       # einen Pfad beschädigen
b = bootstrap_validate(b)
println(length(b["paths"]))
```
"""
function bootstrap_validate(result; min_rows = nothing, verbose = true)
    _is_boot_result(result) || chk_stop("klasse", "bootstrap_validate", "result", "bootstrap()")
    P = collect(Any, something(_get(result, "paths"), Any[]))
    isempty(P) && chk_stop("rs.keine_pfade", "bootstrap_validate")
    min_rows = chk_int1(min_rows, "bootstrap_validate", "min_rows"; lo = 0, null_ok = true)   # seit 1.6.4
    verbose = chk_bool1(verbose, "bootstrap_validate", "verbose")
    function valid(p)
        (p === nothing || !(p isa AbstractMatrix || p isa RFrame) || _nrow(p) == 0) && return false
        a = p isa RFrame ? reduce(vcat, [_as_numeric_col(c) for c in p.cols]) : vec(_mat(p))
        return !any(isnan, a) && all(isfinite, a)
    end
    ok = Bool[valid(p) for p in P]
    if any(ok)
        ln = [p === nothing ? nothing : _nrow(p) for p in P]
        # seit 1.6.7 im Kern (research_vec op 56 Art 2): häufigste Länge, bei Gleichstand die kleinste
        best = _rv(56, Float64[v for (v, o) in zip(ln, ok) if o], [2], 1)[1]
        ok = ok .& Bool[v !== nothing && v == best for v in ln]
        min_rows === nothing || (ok = ok .& Bool[v !== nothing && v >= min_rows for v in ln])
    end
    any(ok) || _stop(SimLev.chk_msg("b1.m_bootstrap_validate"))
    verbose && any(!, ok) && print(stdout, @sprintf("%d von %d Pfaden entfernt\n", count(!, ok), length(ok)))
    out = copy(result)
    out["paths"] = P[ok]
    if _get(result, "weights") !== nothing
        w = _dvec(result["weights"])[ok]
        out["weights"] = _rv(56, w, [0], length(w))   # seit 1.6.7 im Kern (op 56 Art 0)
    end
    pv = _get(result, "param_values")
    pv === nothing || (out["param_values"] = collect(Any, pv)[ok])
    verbose && print(stdout, @sprintf("%d valide Pfade, je %d Zeilen\n", length(out["paths"]), _nrow(out["paths"][1])))
    return out
end

"Matrix/RFrame-Pfad als RFrame mit führender Datumsspalte."
function _path_frame(dates, P)
    cols = Pair{String,Any}["date" => dates]
    if P isa RFrame
        for c in names(P)
            push!(cols, c => P[c])
        end
    else
        M = _mat(P)
        cn = _colnames(P)
        cn === nothing && (cn = ["V$j" for j in 1:size(M, 2)])
        for (j, c) in enumerate(cn)
            push!(cols, c => M[:, j])
        end
    end
    return RFrame(cols...)
end

"""
    bootstrap_data(result, i = 1; dates = nothing, start = "2000-01-01")

Bootstrap-Pfad als `RFrame` für `simulation`.

Wandelt einen Pfad aus `bootstrap()` in einen Tabelle (RFrame) mit Datumsspalte um, der direkt an
`simulation()` übergeben werden kann. Die Spaltennamen sind die Pfadnamen aus `bootstrap_config()` (Indizes,
Hebelprodukte, Zusatzreihen); die Strategie muss Assets mit diesen Namen verwenden.

# Argumente
- `result`: `bootstrap_result` aus `bootstrap()` oder eine einzelne Pfadmatrix (z. B. `result["paths"][[i]]`).
  Seit 1.6.4 auch wie beschrieben ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen heißen V1, V2, …) oder Tabelle
  aus Zahlenspalten.
- `i`: Pfadnummer (Standard 1); nur bei `bootstrap_result` verwendet.
  Seit 1.6.4 eine ganze Zahl von 1 bis zur Pfadzahl.
- `dates`: Datumsvektor mit genau so vielen Elementen wie der Pfad Zeilen hat (`path_length + 1`), z. B. ein
  Handelstagskalender; `nothing` (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag: ab `start` der erste Tag mit
  dem Wochentag des ersten Datentags, dann die Abstände der Tage in `data\$date` von `bootstrap()` der Reihe nach
  (bei längeren Pfaden wieder von vorn); ohne Datumsspalte Montag bis Freitag; mit Hinweis (bis 1.6.6 Kalendertage).
  Die Tabelle trägt das Attribut `filled` (jede Zeile ein Handelstag).
- `start`: Startdatum für `dates = nothing` (Zeichenkette oder Date, Standard "2000-01-01").
  Seit 1.6.4 ein einzelnes Datum (Date oder "JJJJ-MM-TT"), keine Zahl.

# Rückgabe
Tabelle (RFrame) mit Spalte `date` (Klasse Date) und allen Pfadspalten (Kursniveaus mit Startwert 100;
Zusatzreihen mit `aux_type = "rate"` (Prozent p. a.) und ohne Angabe als Originalwerte der gezogenen Zeilen,
mit `"level"` als kumuliertes Niveau, z. B. ein durchgehender CPI ohne Sprünge an Blockgrenzen; siehe
`bootstrap_config()`). Bei einem `bootstrap_result`, dessen Konfiguration Reihen ausdrücklich als `aux_type =
"rate"` kennzeichnet, trägt der Tabelle (RFrame) das Attribut `aux_type` mit diesen Reihen (z. B. `(infl =
"rate",)`); `withdrawal_cohorts()` behandelt sie als Inflationsrate in Prozent p. a. Ohne solche Angabe
entfällt das Attribut (Ergebnis wie bisher). Umformungen wie `transform()`, `merge()`, `cbind()` oder
CSV-Export entfernen das Attribut; dann in `withdrawal_cohorts()` `inflation_type = "rate_pa"` angeben.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 3e-4 .+ 0.01 .* randn(MersenneTwister(1), 800))
cfg = bootstrap_config((idx = "r",); letfs = [(base = "idx", leverage = 2)])
b = bootstrap(d, cfg; method = "stationary", n = 2, params = (L = 20,), path_length = 400, seed = 1, progress = false)
x = bootstrap_data(b, 2; start = "2030-01-01")
res = simulation(x, create_strategy(idx_l2 = asset_config("etf")))
println(res["cagr"])
```
"""
function bootstrap_data(result, i_pos = 1; i = i_pos, dates = nothing, start = "2000-01-01")
    is_res = _is_boot_result(result)
    # seit 1.6.4: Pfadnummer als ganze Zahl von 1 bis zur Pfadzahl (vorher z. B. 2.5 InexactError), start als Datum
    is_res && (i = chk_int1(i, "bootstrap_data", "i"; lo = 1, hi = length(result["paths"])))
    # seit 1.6.4 wie dokumentiert auch ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen V1, V2, …
    # wie R as.data.frame) oder RFrame aus Zahlenspalten (bis 1.6.3 Matrix Fehler, Dict/NamedTuple angenommen)
    if !is_res
        ok = if result isa AbstractMatrix
            eltype(_mat_or_self(result)) <: Real && !(eltype(_mat_or_self(result)) <: Bool) && size(result, 2) >= 1
        elseif result isa RFrame
            fr = SimLev._to_frame(result)
            !isempty(fr.names) && all(nm -> fr.kinds[nm] == :numeric, fr.names)
        else
            false
        end
        ok || chk_stop("pfad", "bootstrap_data")
    end
    chk_date1(start, "bootstrap_data", "start")
    start = chk_scalar(start)
    P = is_res ? result["paths"][Int(i)] : result
    # seit 1.6.5: eine Pfadspalte 'date' ist ein Fehler (bis 1.6.4 zwei Spalten date)
    pc = P isa RFrame ? names(P) : (P isa NamedMat && P.colnames !== nothing ? P.colnames : String[])
    "date" in pc && chk_stop("b1.pfad_date", "bootstrap_data")
    nr = _nrow(P)
    SimLev.chk_nofactor(dates, "bootstrap_data", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.6.7 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    dates === nothing && (dates = _seq_dates(_todate(start, "start")[1], nr, is_res ? _get(result, "calendar") : nothing,
                                             "bootstrap_data"))
    _len(dates) != nr && chk_stop("rs.dates_pfad", "bootstrap_data", _len(dates), nr)
    d = _todate(dates, "dates")
    out = _pfad_filled(_path_frame(d, P))
    if is_res
        cfg = result["config"]
        sets = _cfg_list(cfg, "aux_type_set")
        at = _get(cfg, "aux_type")
        keep = [s for s in sets if _aux_type_of(at, s) == "rate"]
        isempty(keep) || (SimLev.attrs(out)["aux_type"] = RVector(fill("rate", length(keep)); names = keep))
    end
    return out
end

_is_result(x) = x isa SimLev.SimLevResult || (x isa RList && SimLev.inherits(x, "SimLevResult"))

"Summe aller Werte eines benannten Vektors/einer Liste (NULL → 0)."
function _flach(v)
    v === nothing && return Float64[]
    if v isa AbstractDict || v isa NamedTuple
        vals = Float64[]
        for x in values(v)
            x === nothing || append!(vals, _dvec(x))
        end
        return vals
    end
    return _dvec(v)
end

"""
    bootstrap_study_metrics(res)

Standard-Kennzahlen für `bootstrap_study` (benannter Vektor).

Fasst ein Ergebnis von `simulation()` zu einem benannten Kennzahlenvektor zusammen. Standardwert des Arguments
`metrics` von `bootstrap_study()`, `sensitivity_grid()`, `sensitivity_rebalancing()` und
`sensitivity_leverage()`; eigene Kennzahlfunktionen müssen ebenfalls ein `SimLevResult` entgegennehmen und
einen benannten numerischen Vektor liefern.

# Argumente
- `res`: `SimLevResult` aus `simulation()`.

# Rückgabe
Benannter numerischer Vektor mit

- cagr, ttwror: CAGR und annualisierte TTWROR als Anteil (0.05 = 5 Prozent). Mit Sparplan (Einzahlungen nach
  dem Starttag, `res["external_flows"]`) ist `cagr` die geldgewichtete Jahresrendite (XIRR, siehe
  `simulation()`), `ttwror` die zeitgewichtete.
- final_value: Endwert des Depots (Währungseinheiten).
- max_drawdown, avg_drawdown: Maximaler und mittlerer Drawdown (Mittel über Zeilen mit Drawdown > 0), als
  positiver Anteil.
- dd_q50, dd_q90: Median und 90-Prozent-Quantil der Drawdowns über alle Zeilen, als Anteil.
- ulcer_index: Ulcer Index (Drawdowns als Anteil).
- longest_drawdown: Längste Drawdown-Phase in Zeilen der Daten.
- sharpe, sortino, calmar, omega: Kennzahlen aus `res["statistics"]`, wie in `simulation()` berechnet.
- mean, sd, skewness, kurtosis, lpm, hpm: Momente und partielle Momente der Renditen je Zeile aus
  `res["statistics"]`.
- taxes: Gezahlte Steuern gesamt (Währungseinheiten; 0 ohne Steuerbericht).
- trades: Käufe plus Verkäufe je Jahr, summiert über alle Assets.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
res = simulation(d, create_strategy(aktien = asset_config("etf")))
println(bootstrap_study_metrics(res))
```
"""
function bootstrap_study_metrics(res)
    _is_result(res) || chk_stop("klasse", "bootstrap_study_metrics", "res", "simulation()")   # seit 1.6.4
    s = _get(res, "statistics", RList())
    # seit 1.6.7 im Kern (research_vec op 56 Art 3): Quantile der Drawdowns, Käufe plus Verkäufe
    dd = _dvec(_get(res, "drawdowns")); b = _flach(_get(res, "buys")); sl = _flach(_get(res, "sells"))
    dq = _rv(56, vcat(dd, b, sl), [3, length(dd), length(b), length(sl)], 4)
    dq[4] != 0 && _quantile7(dd, [0.5, 0.9])   # NA/NaN: Fehler von quantile wie bisher
    worth = _dvec(_get(res, "worth"))
    tr = _get(res, "tax_report")
    taxes = _get(tr, "total_taxes_paid")
    items = Pair{String,Any}["cagr" => _get(res, "cagr"), "ttwror" => _get(res, "ttwror"), "final_value" => worth[end],
             "max_drawdown" => _get(s, "max_drawdown"), "avg_drawdown" => _get(s, "average_drawdown"),
             "dd_q50" => dq[1], "dd_q90" => dq[2], "ulcer_index" => _get(s, "ulcer_index"),
             "longest_drawdown" => _get(s, "longest_drawdown"), "sharpe" => _get(s, "sharpe"),
             "sortino" => _get(s, "sortino"), "calmar" => _get(s, "calmar"), "omega" => _get(s, "omega"),
             "mean" => _get(s, "mean"), "sd" => _get(s, "sd"), "skewness" => _get(s, "skewness"),
             "kurtosis" => _get(s, "kurtosis"), "lpm" => _get(s, "lpm"), "hpm" => _get(s, "hpm"),
             "taxes" => taxes === nothing ? 0.0 : taxes,
             "trades" => dq[3]]
    nm = String[]; vals = Float64[]
    for (k, v) in items
        v === nothing && continue
        for z in _dvec(v)
            push!(nm, k); push!(vals, z)
        end
    end
    return RVector(vals; names = nm)
end

# ═══════════════════════════════════════════════════════════════════════════
# bootstrap_study()
# ═══════════════════════════════════════════════════════════════════════════

_is_study(x) = x isa RList && SimLev.inherits(x, "SimLevBootstrapStudy")
_is_strategy(s) = s isa SimLev.Strategy || (s isa RList && SimLev.inherits(s, "strategy"))

"Einfaches `deparse()` für Argumentwerte in Fehlermeldungen."
function _deparse(v)
    v === nothing && return "NULL"
    v isa Bool && return v ? "TRUE" : "FALSE"
    v isa AbstractString && return "\"" * escape_string(v) * "\""
    v isa Real && return _as_char(v)
    if v isa AbstractVector
        isempty(v) && return "NULL"
        length(v) == 1 && return _deparse(v[1])
        return "c(" * join([_deparse(x) for x in v], ", ") * ")"
    end
    return string(v)
end

"`simulation()` mit den aufgelösten sim_args (R: `.sim_call`)."
_sim_call(df, strategy, args) = SimLev._sim_call(df, strategy, args)

"Logische Spalten: `NA` → `FALSE`."
function _logical_fill(v)
    v isa RVector && (v = v.values)
    v isa AbstractVector || return v
    T = eltype(v)
    if T <: Union{Missing,Bool} && T !== Missing
        return Bool[x === missing ? false : x for x in v]
    end
    if !isempty(v) && all(x -> x === missing || x isa Bool, v)
        return Bool[x === missing ? false : x for x in v]
    end
    return v
end

function _set_col!(df::RFrame, k::AbstractString, v)
    v = _logical_fill(v)
    df[String(k)] = v isa AbstractVector ? collect(v) : v
    df
end

_sim_rows(df::RFrame, rows) = SimLev.rows(df, rows)

# ── Zwischenspeicher der Chunks (chunk_dir) ───────────────────────────────
# Seit 1.6.3 eigenes Binärformat (bis 1.6.2 Julia-Quelltext, gelesen mit Meta.parse und Core.eval): Kopf
# _CHUNK_KOPF (8 Byte) und Fassung (UInt32), dann der Wert als Baum aus Kennbyte und Inhalt. Zahlen mit ihren rohen
# Bits (Float64 bitgleich, auch die NaN-Nutzlast), Längen und ganze Zahlen als Int64, Text als UTF-8 mit Länge, alles
# little-endian. Gelesen wird nur dieses Format, kein Code. Gespeichert werden dieselben Typen wie bis 1.6.2:
# nothing, Bool, ganze Zahl (als Int), Float64, Text, Date, RVector (Werte, Namen), NamedMat (Werte, Größe, Zeilen- und
# Spaltennamen, Attribute), RList (Einträge, Klasse), NamedTuple, AbstractDict (Schlüssel als Text), Matrix und Vektor
# (Elementtyp Float64, Bool, Int, String, Date oder Any wie bis 1.6.2).
# Dateiname (seit 1.6.3 je Sprache, R: .chunk_stem, .chunk_pruefen): <Stamm>_jl.bin, Stamm
# chunk_<Nr>_seed<Seed>[_<keep_returns>][_keep<k>]; R schreibt <Stamm>_r.rds, Python <Stamm>_py.pkl, bis 1.6.2 alle
# drei <Stamm>.rds. Liegt zu einem Chunk ohne eigene Datei eine fremde oder alte vor (oder hat die eigene einen anderen
# Kopf): Fehler mit derselben Meldung wie in R und Python.

const _CHUNK_KOPF = collect(codeunits("SLVCHNK\0"))   # 8 Byte
const _CHUNK_FASSUNG = UInt32(1)
const _CHUNK_KENNUNG = (".rds", "_r.rds", "_py.pkl", "_jl.bin")
_chunk_stem(ci, seed, keep_returns, keep_paths) =
    @sprintf("chunk_%05d_seed%d%s%s", ci, Int(seed), keep_returns != "none" ? "_" * keep_returns : "",
             keep_paths > 0 ? @sprintf("_keep%d", Int(keep_paths)) : "")
_chunk_meldung(datei) = SimLev.chk_msg("m.chunk_fremd", datei)
"""Seit 1.6.5 (R `.chunk_tmp_weg`): verwaiste Zwischendateien `<Chunk-Datei>.tmp<Prozessnummer>` der eigenen
Sprache vor dem Rechnen entfernen, mit Hinweis."""
function _chunk_tmp_weg(d, eigen, fn)
    pat = Regex("^chunk_.*" * replace(eigen, "." => "\\.") * "\\.tmp[0-9]+\$")
    f = sort([x for x in readdir(d) if occursin(pat, x)])
    k = 0
    for x in f
        try
            rm(joinpath(d, x)); k += 1
        catch e
            e isa InterruptException && rethrow()
        end
    end
    k > 0 && _message(SimLev.chk_msg("b1.chunk_tmp", fn, k))
    return k
end

function _chunk_pruefen(d, n_chunks, seed, keep_returns, keep_paths, eigen)
    for ci in 1:n_chunks
        st = _chunk_stem(ci, seed, keep_returns, keep_paths)
        isfile(joinpath(d, st * eigen)) && continue
        for k in _CHUNK_KENNUNG
            k != eigen && isfile(joinpath(d, st * k)) && _stop(_chunk_meldung(st * k))
        end
    end
    nothing
end

# Kennbytes der Werte und Elementtypen der Vektoren
const _CK_NOTHING, _CK_BOOL, _CK_INT, _CK_F64, _CK_STR, _CK_DATE = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05
const _CK_RV, _CK_NM, _CK_RL, _CK_NT, _CK_DICT, _CK_MAT, _CK_VEC = 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c
const _CE_ANY, _CE_F64, _CE_BOOL, _CE_INT, _CE_STR, _CE_DATE = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05

_cw_i64(io, v) = write(io, htol(Int64(v)))
_cw_str(io, x) = (b = codeunits(String(x)); _cw_i64(io, length(b)); write(io, b))
function _cw_pairs(io, ps)
    _cw_i64(io, length(ps))
    for (k, v) in ps
        _cw_str(io, string(k)); _chunk_write(io, v)
    end
end
function _chunk_write(io::IO, x)
    if x === nothing
        write(io, _CK_NOTHING)
    elseif x isa Bool
        write(io, _CK_BOOL, UInt8(x))
    elseif x isa Integer
        write(io, _CK_INT); _cw_i64(io, Int(x))
    elseif x isa Float64
        write(io, _CK_F64, htol(reinterpret(UInt64, x)))
    elseif x isa AbstractString
        write(io, _CK_STR); _cw_str(io, x)
    elseif x isa Date
        write(io, _CK_DATE); _cw_i64(io, Dates.value(x))
    elseif x isa RVector
        write(io, _CK_RV); _chunk_write(io, x.values); _chunk_write(io, x.names)
    elseif x isa NamedMat
        write(io, _CK_NM); _chunk_write(io, vec(x.data)); _cw_i64(io, size(x, 1)); _cw_i64(io, size(x, 2))
        _chunk_write(io, x.rownames); _chunk_write(io, x.colnames); _cw_pairs(io, collect(x.attrs))
    elseif x isa RList
        write(io, _CK_RL); _cw_pairs(io, collect(x)); _chunk_write(io, collect(String, x.class))
    elseif x isa NamedTuple
        write(io, _CK_NT); _cw_pairs(io, collect(pairs(x)))
    elseif x isa AbstractDict
        write(io, _CK_DICT); _cw_pairs(io, collect(x))
    elseif x isa AbstractMatrix
        write(io, _CK_MAT); _chunk_write(io, vec(collect(x))); _cw_i64(io, size(x, 1)); _cw_i64(io, size(x, 2))
    elseif x isa AbstractVector
        T = eltype(x)
        e = T <: Float64 ? _CE_F64 : T <: Bool ? _CE_BOOL : T <: Integer ? _CE_INT : T <: AbstractString ? _CE_STR :
            T <: Date ? _CE_DATE : _CE_ANY
        write(io, _CK_VEC, e); _cw_i64(io, length(x))
        if e == _CE_F64
            for v in x
                write(io, htol(reinterpret(UInt64, Float64(v))))
            end
        elseif e == _CE_BOOL
            for v in x
                write(io, UInt8(v))
            end
        elseif e == _CE_INT
            for v in x
                _cw_i64(io, Int(v))
            end
        elseif e == _CE_STR
            for v in x
                _cw_str(io, v)
            end
        elseif e == _CE_DATE
            for v in x
                _cw_i64(io, Dates.value(v))
            end
        else
            for v in x
                _chunk_write(io, v)
            end
        end
    else
        chk_stop("b1.m_chunk_write", typeof(x))
    end
    nothing
end

_cr_i64(io) = Int(ltoh(read(io, Int64)))
_cr_str(io) = String(read(io, _cr_i64(io)))
_cr_pairs(io) = [(_cr_str(io) => _chunk_read(io)) for _ in 1:_cr_i64(io)]
function _chunk_read(io::IO)
    t = read(io, UInt8)
    t == _CK_NOTHING && return nothing
    t == _CK_BOOL && return read(io, UInt8) != 0x00
    t == _CK_INT && return _cr_i64(io)
    t == _CK_F64 && return reinterpret(Float64, ltoh(read(io, UInt64)))
    t == _CK_STR && return _cr_str(io)
    t == _CK_DATE && return Date(Dates.UTD(_cr_i64(io)))
    if t == _CK_RV
        v = _chunk_read(io)
        return RVector(v; names = _chunk_read(io))
    elseif t == _CK_NM
        v = _chunk_read(io); r = _cr_i64(io); c = _cr_i64(io)
        rn = _chunk_read(io); cn = _chunk_read(io)
        m = NamedMat(reshape(v, r, c); rownames = rn, colnames = cn)
        for (k, a) in _cr_pairs(io)
            m.attrs[k] = a
        end
        return m
    elseif t == _CK_RL
        ps = _cr_pairs(io)
        return RList(ps...; class = _chunk_read(io))
    elseif t == _CK_NT
        ps = _cr_pairs(io)
        return NamedTuple{Tuple(Symbol(p.first) for p in ps)}(Tuple(p.second for p in ps))
    elseif t == _CK_DICT
        return Dict{String,Any}(_cr_pairs(io))
    elseif t == _CK_MAT
        v = _chunk_read(io); r = _cr_i64(io); c = _cr_i64(io)
        return reshape(v, r, c)
    elseif t == _CK_VEC
        e = read(io, UInt8); n = _cr_i64(io)
        e == _CE_F64 && return Float64[reinterpret(Float64, ltoh(read(io, UInt64))) for _ in 1:n]
        e == _CE_BOOL && return Bool[read(io, UInt8) != 0x00 for _ in 1:n]
        e == _CE_INT && return Int[_cr_i64(io) for _ in 1:n]
        e == _CE_STR && return String[_cr_str(io) for _ in 1:n]
        e == _CE_DATE && return Date[Date(Dates.UTD(_cr_i64(io))) for _ in 1:n]
        e == _CE_ANY && return Any[_chunk_read(io) for _ in 1:n]
    end
    chk_stop("b1.m_chunk_read", t)
end

"""Seit 1.6.7 (R: `.chunk_kenndaten`): Kenndaten des Laufs für eine Zwischendatei als ein Text (Verfahren, Zahl der
Pfade, chunk_size, Pfadlänge, Daten, Parameter je Kombination, Pfade des Chunks mit Kombination und Gewicht, Daten der
Pfadzeilen, burn_in, keep_*, Strategien); Zahlen mit 17 signifikanten Stellen."""
function _chunk_kenndaten(setup, method, ids, snames, dates, burn_in, keep_returns, keep_paths, keep_aux, chunk_size)
    g1(z) = z isa Union{Real,Bool} ? @sprintf("%.17g", Float64(z)) : string(z)
    g(v) = v isa Union{AbstractVector,Tuple} ? join([g1(z) for z in v], ",") : g1(v)
    R = _mat(setup["ex"]["ret"])
    par = [join([string(k) * "=" * g(v) for (k, v) in p], ";") for p in setup["base_p"]]
    cop = setup["combo_of_path"]; w = setup["weights"]
    teile = String["simlev-chunk-1", string(method), string(Int(setup["n_paths"])), g(chunk_size), string(Int(setup["n_out"])),
                   string(size(R, 1), "x", size(R, 2)), g(R[1, :]), g(R[end, :]), par...,
                   join(string.(Int.(ids)), ","), join([string(Int(cop[i])) for i in ids], ","),
                   g(Float64[w[i] for i in ids]), string(first(dates)), string(last(dates)), string(Int(burn_in)),
                   string(keep_returns), string(keep_paths), keep_aux === nothing ? "" : join(string.(keep_aux), ","),
                   join(snames, ",")]
    return join(teile, "|")
end

function _save_chunk(f, x)
    io = IOBuffer()
    write(io, _CHUNK_KOPF, htol(_CHUNK_FASSUNG))
    _chunk_write(io, x)
    write(f, take!(io))
    nothing
end
function _load_chunk(f)
    io = IOBuffer(read(f))
    k = length(_CHUNK_KOPF)
    (bytesavailable(io) >= k + 4 && read(io, k) == _CHUNK_KOPF && ltoh(read(io, UInt32)) == _CHUNK_FASSUNG) ||
        _stop(_chunk_meldung(basename(f)))
    return _chunk_read(io)
end

"""
    _keep_count(x, n, who)

Anzahl behaltener Pfade aus `keep_paths` (R: `.keep_count`): `true` = alle Pfade, `false` oder 0 =
keine, ganze Zahl k ≥ 1 = die ersten k Pfade (k > n: still alle). Logisch wird vor der Ganzzahl geprüft (`Bool` ist
in Julia eine Ganzzahl). Fehler bei NA, Text, Vektor, negativen oder nicht ganzen Zahlen. Ergebnis: Anzahl in `0..n`
(Float64; `n` darf `Inf` sein).
"""
function _keep_count(x, n, who)
    x = chk_scalar(x)   # Länge 1 wie Einzelwert
    x isa Bool && return x ? Float64(n) : 0.0
    ok = x isa Real && !(x isa Bool) && isfinite(Float64(x)) && Float64(x) >= 0 && Float64(x) == _round0(Float64(x))
    ok || chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
    return min(Float64(x), Float64(n))
end

"""
    bootstrap_study(data, config; method = "stationary", n = 1000, strategies, params = RList(),
                    ess = false, ess_grid = nothing, path_length = nothing, dates = nothing,
                    start = "2000-01-01", burn_in = 0, sim_args = RList(), metrics = bootstrap_study_metrics,
                    benchmark = nothing, chunk_dir = nothing, keep_paths = 0, keep_returns = "none",
                    keep_aux = nothing, max_tries = 10, chunk_size = 25, seed = nothing, cores = "auto", progress = true)

Strategien auf Bootstrap-Pfaden auswerten.

Erzeugt Bootstrap-Pfade wie `bootstrap()`, berechnet je Pfad die Signale, simuliert alle Strategien mit
`simulation()` auf DEMSELBEN Pfad (Common Random Numbers, gepaarter Vergleich) und speichert nur Kennzahlen.
Pfade werden nach der Auswertung verworfen; der Speicherbedarf ist daher unabhängig von `n`. Entspricht der
Pipeline aus '06 Bootstraps' (Chunks, Parallelisierung), ohne die Pfade zwischenzuspeichern.

# Argumente
- `data`: Tabelle (RFrame) oder Matrix mit den in `config` genannten Spalten (Index-Spalten als
  Brutto-Renditen je Zeile oder, bei `input = "prices"`, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile
  ist ein Simulationsschritt ("Tag"); eine Datumsspalte wird nicht ausgewertet.
- `config`: Objekt aus `bootstrap_config()`.
- `method`: Verfahren (Standard `"stationary"`, seit 1.7.0 auch in `bootstrap()`, bis 1.6.6 dort `"raw"`). In
  Klammern die Einträge von `params`, die das Verfahren verwendet:

  - "raw": IID-Zeilen-Bootstrap (Efron 1979); zerstört Zeitabhängigkeit (Nullmodell): ruhige und unruhige Phasen gehen
  verloren. Keine Parameter. Bis 1.6.6 der Standard von `bootstrap()`.
  - "block": Moving Block Bootstrap (Künsch 1989) (`block_length`)
  - "circular": Circular Block Bootstrap (Politis & Romano 1992) (`block_length`)
  - "stationary": Stationärer Bootstrap (Politis & Romano 1994), geometrisch verteilte Blöcke (`L`)
  - "wild": Wild Bootstrap mit gemeinsamem Gewicht je Zeile für alle Reihen (`wild_type`); erhält die
    Chronologie
  - "regime": Volatilitätsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilität des
    Referenzindex (`n_regimes`, `vol_window`)
  - "evt": GPD-Tails des Referenzindex plus empirischer Bulk (`tail_prob`, `both_tails`). Rand nach McNeil und Frey
    (2000) in Stufen: GPD-ML ab 30, Momente ab 20, empirisch ab 5 Werten jenseits der Schwelle. Mit weniger als 5
    Werten (z. B. 60 Monatsrenditen bei `tail_prob = 0.05`) oder lauter gleichen Werten bricht SimLev seit 1.7.0 mit
    einem Rat ab (größeres `tail_prob` oder `method = "raw"`; bis 1.6.6 sehr breite Ersatzwerte bzw. eine Grenzlösung
    mit Warnung). Übrige Indizes nach `cross` in `bootstrap_config()` (seit 1.7.0; Standard "joint": unverändert aus
    dem historischen Randtag, "ratio": über das Verhältnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren
    Indizes ist der Randtag seit 1.7.0 der Tag, dessen Überschreitung der gezogenen am nächsten liegt (bis 1.6.6 ein
    zufälliger Tag des Rands)
  - "tails": Empirische Tail-Schichtung des Referenzindex (`tail_prob`): zieht mit Wahrscheinlichkeit `tail_prob` eine
  Zeile aus dem linken Rand, ebenso aus dem rechten Rand, sonst aus der Mitte, also mit denselben Anteilen wie die
  Daten. In der Verteilung ist das dasselbe wie "raw"; `tail_prob` ändert daran nichts (keine Übergewichtung der
  Ränder).
  - "reset": Chronologie mit zufällig gespiegelten Segmenten (`p_break`); erhält die Chronologie. Gespiegelt wird je
  Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2 mu - v (seit 1.7.0; bis 1.6.6 um 1, 2 - v, Pfade ohne
  Drift). Bekannte Einschränkung: Die Pfade treffen die mittlere Rendite der Daten nicht ohne Verzerrung; die
  Abweichung der Drift hängt am Anfang der Daten (in Messungen je Datensatz bis etwa 8 Standardfehler der Pfadmittel).
  Eine Bruttorendite ab 2 (Tagesrendite ab +100 %)
  oder ein Spiegelbild <= 0 ist seit 1.7.0 ein Fehler (bis 1.6.6 still verworfene Pfade).
  - "garch", "gjr_garch": (GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung über
    `cross` in `bootstrap_config()`). Geschätzt per Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev (GJR mit α + γ ≥ 0, also auch γ < 0; bis Version 1.0.0 γ ≥ 0; BFGS von sieben
    Rasterpunkten), notfalls mit Momentschätzern; seit 1.6.6 zusätzlich je ein Lauf von den besten Startpunkten der übrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zählt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewöhnliche Daten wie bisher, bei einem extremen Ausreißer das bessere innere Optimum statt der Randlösung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw. "momente" (bis 0.10.0
    "rugarch"/"optim"). Seit 1.7.0: Landet die Schätzung am Rand (omega = 0 oder keine Reaktion auf Schocks,
    max(alpha, alpha + gamma) <= 1e-6; auf Reihen ohne Schwankungscluster häufig), rechnet SimLev mit konstanter
    Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu = Stichprobenmittel; Weg "konstant" mit
    Hinweis); bis 1.6.6 lief die Randlösung weiter (Abbruch "omega muss > 0 sein" oder gekoppelte Reihen ohne
    Streuung). Bei "gjr_garch" rechnen Persistenz, Startvarianz omega / (1 - Persistenz) und Warnschwelle mit dem
    Anteil kappa = mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa gamma;
    bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig). Ab einer Persistenz von
    0.999 warnt SimLev: Schocks klingen dann kaum ab, und lange Pfade aus kurzen Historien werden deutlich unruhiger
    als die Historie (in einer Probe mit 500 Tagen Historie und 30 Jahren Pfadlänge im Median rund 74 % mehr
    Volatilität, im 95-%-Quantil rund das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Die Drift der
    Pfade ist der ML-Schätzwert mu (`garch_drift = "model"`, Standard) oder das Stichprobenmittel (`garch_drift =
    "sample"`); beide liegen meist innerhalb der Schätzunsicherheit, über lange Pfade aber deutlich auseinander (in
    einer Probe 4,2 % statt 8,3 % geometrische Rendite p. a.).
  - "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch": Markov-Switching-GARCH-Familie: eigene ML-Schätzung des
    MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung, Varianzmodell "sGARCH" oder
    "gjrGARCH" je Regime (GJR mit α + γ ≥ 0, also auch γ < 0; BFGS mit analytischem Gradienten von 12 bzw. bei
    "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden hält), wird mit dieser Untergrenze neu geschätzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen); "ms_ar_garch_m" zusätzlich mit AR- und GARCH-in-Mean-Termen je Regime,
    "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten (`ms_n_regimes`/`ms_garch_model`,
    `ms_ar_n_regimes`/`ms_ar_garch_model` bzw. `tvtp_n_regimes`/`tvtp_garch_model`). Vorgehen in zwei Stufen: zuerst
    die ML-Schätzung des MS-GARCH (omega, alpha, beta, gamma je Regime und die Übergangsmatrix P), dann je Regime auf
    dem Viterbi-Pfad das Mittel mu_s, bei "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in
    [-0.5, 0.5] und lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Übergänge (Logit
    je Übergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes minus 1, delta in [-3, 3]).
    Simuliert wird seit 1.7.0 das geschätzte Modell: alle K Varianzpfade laufen parallel, h_k,t = omega_k + (alpha_k +
    gamma_k 1(eps_t-1 < 0)) eps_t-1^2 + beta_k h_k,t-1 für jedes Regime k mit demselben Schock; im aktuellen Regime s
    = s_t ist eps_t = sqrt(h_s,t) z_t mit z_t aus den standardisierten Residuen des Regimes und die Rendite r_t = mu_s
    + phi_s r_t-1 + lambda_s sqrt(h_s,t) + eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade starten im stationären
    Zustand: Start-Regime aus der stationären Verteilung pi von P, h_k = E[h_k | s]. Diese Erwartungen und die
    Langfrist-Varianz je Regime E[h_s | s] folgen aus pi: mit q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2
    gilt q_.k = (I - beta_k P')^-1 (omega_k pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d;
    E[eps^2] = Summe d_j. Ohne stationäre Lösung gilt je Regime die Stichprobenvarianz. Bis 1.6.6 lief ein einziger
    Varianzpfad mit Glättung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega / (1 - alpha - beta
    - gamma/2) (Pfade in Proben bis 271 % zu unruhig).

  Bei "wild" und "reset" muss `path_length` der Länge der Historie entsprechen.
- `n`: Anzahl Pfade (Standard 1000); bei `ess = true` das Gesamtbudget, das auf die Parameterkombinationen
  verteilt wird. Pfade, die nach `max_tries` Versuchen ungültig bleiben, fehlen im Ergebnis.
- `strategies`: Benannte, nicht leere Liste. Jedes Element ist entweder direkt eine Strategie
  (`create_strategy()`) oder eine Liste mit
  Seit 1.6.4 ohne doppelte Namen.

  - strategy: Strategie (Pflicht).
  - signal: Optional Funktion, die den Pfad-Tabelle (RFrame) (alle Zeilen einschließlich `burn_in`) erhält und
    entweder einen Tabelle (RFrame) (ersetzt den Pfad-Tabelle (RFrame)) oder eine benannte Liste von Spalten
    gleicher Länge zurückgibt, z. B. `(buy = ..., sell = ...)`; `NA` in logischen Spalten wird zu `false`.
  - args: Liste von Argumenten für `simulation()`, die `sim_args` für diese Strategie überschreiben.
  - map: Spalten-Aliase als benannter Zeichenvektor Alias -> Pfadspalte, z. B. `(letf = "eu_l2",)`.

  Die Asset-Namen der Strategien müssen Spaltennamen des Pfads (bzw. Aliase aus `map`) sein. Schlägt Signal,
  Simulation oder Kennzahlberechnung für einen Pfad fehl, fehlt diese Zeile im Ergebnis; die Funktion warnt
  mit der Anzahl und der häufigsten Fehlermeldung (alle in `errors`). Schlagen alle Kombinationen fehl, bricht
  sie mit dieser Meldung ab. Warnungen aus Signal, Simulation und Kennzahlen werden je Pfad gesammelt,
  dedupliziert und am Ende als eine Warnung ausgegeben (mit Anzahl der betroffenen Pfade; alle in `warnings`);
  bei `cores > 1` ebenso.
- `params`: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
  (Standard `()` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:

  - L: Erwartete Blocklänge in Zeilen für "stationary" (Zahl >= 1) oder `"auto"` (Standard seit 1.6.5, bis
    1.6.4 fest 20; `bootstrap_block_length()`, Spalte `stationary`; der gewählte Wert wird als Meldung ausgegeben).
  - block_length: Feste Blocklänge in Zeilen für "block" und "circular" (ganze Zahl; bei "block"
    höchstens Zeilen der Historie minus 1, bei "circular" höchstens Zeilen der Historie) oder `"auto"`
    (Standard seit 1.6.5, bis 1.6.4 fest 20; `bootstrap_block_length()`, Spalte `circular`).
  - wild_type: Gewichte beim Wild Bootstrap: 0 = Rademacher (Standard), 1 = Mammen, 2 = Standardnormal; andere
    Werte sind ein Fehler.
  - n_regimes: Anzahl Volatilitätsregime für "regime" (Standard 2).
  - vol_window: Fensterlänge der rollierenden Volatilität für "regime" (Standard 20) in der Einheit von
    `vol_unit`; seit 1.6.5 höchstens so lang wie die Historie (bis 1.6.4 still gekürzt). `n_regimes` ist seit
    1.6.5 höchstens ein Regime je 10 Renditen.
  - vol_unit: Seit 1.6.5, nur "regime": `"rows"` (Standard, Fenster in Zeilen wie bis 1.6.4) oder `"days"`
    (Fenster in Kalendertagen über die Spalte `date`; Lücken wie Wochenenden zählen mit).
  - tail_prob: Tail-Wahrscheinlichkeit je Seite als Anteil für "evt" und "tails" (Standard 0.05 = 5 Prozent).
  - both_tails: Logisch, nur "evt": auch den rechten Tail mit einer GPD modellieren (Standard `true`).
  - p_break: Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass bei "reset" ein neues Segment beginnt
    (Standard 0.02).
  - garch_drift: Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, `"model"` (Standard, der
    ML-Schätzwert mu wie bis 1.6.6) oder `"sample"` (Stichprobenmittel der Renditen; ebenso für die
    gekoppelten Reihen).
  - ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes: Anzahl Regime für "ms_garch", "ms_ar_garch_m" bzw.
    "tvtp_ms_garch" (Standard je 2). Hat die Reihe weniger deutlich getrennte Regime als angefordert (z. B.
    drei Regime auf einer Reihe mit nur einem oder zwei Volatilitätszuständen), kann ein Regime entarten:
    Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"), kaum oder keine Tage im Regimepfad, mitunter
    Persistenz nahe 1 mit unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann kaum über der
    mit einem Regime weniger. In diesem Fall die Anzahl Regime verkleinern.
  - ms_garch_model, ms_ar_garch_model, tvtp_garch_model: Varianzmodell je Regime: "sGARCH" (GARCH(1,1)) oder
    "gjrGARCH" (GJR-GARCH(1,1), Standard je "gjrGARCH"); andere Werte sind ein Fehler.

  Der Eintrag `garch_order` (Standard `[1, 1]`) ist vorhanden, ändert aber nichts: die GARCH-Verfahren
  schätzen immer GARCH(1,1).
- `ess`: Logisch (Standard `false`): ESS-gewichtete Gittersuche über Hyperparameter (wie im Original). Das
  Budget `n` wird invers zur effektiven Stichprobengröße (ESS) je Kombination verteilt; die Pfade erhalten
  Gewichte (Mittel 1), mit denen `bootstrap_probability()` und `summary()` rechnen. Für "raw", "garch" und
  "gjr_garch" gibt es kein Standardgitter (dann normaler Bootstrap). Die Gewichte gleichen die ESS aus, nicht den
  Anteil der Pfade: Kombinationen mit langen Blöcken (kleine ESS) erhalten mehr Pfade, beim Standardgitter von
  "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts (in einer Probe 34,5 %). Die Pfade liegen nach
  Kombination geordnet; wer nur einen Teil auswertet, sollte gleichmäßig über alle Pfade wählen (wie seit 1.7.0
  `dependence_validate()`).
- `ess_grid`: Benannte Liste von Wertevektoren je Hyperparameter (z. B. `(L = [20, 50, 100],)`); `nothing`
  (Standard) = Standardgitter des Verfahrens (z. B. `L` bzw. `block_length` 5, 10, 20, 30, 50, 75, 100 Zeilen,
  begrenzt auf die halbe Historienlänge). Nur bei `ess = true` verwendet.
- `path_length`: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); `nothing` (Standard) =
  Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren Historie
  erzeugen. Jeder Pfad hat `path_length + 1` Zeilen (Startzeile plus Schritte).
- `dates`, `start`: Kalender der Pfade: `dates` ist ein Datumsvektor der Länge `path_length + 1`; `nothing`
  (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag im Kalender der Daten ab `start` (Standard "2000-01-01"; bis
  1.6.6 Kalendertage), siehe `bootstrap_data()`. Mit `keep_returns` bricht die Studie ab, wenn die Pfadzeilen weiter
  auseinander liegen als die Periode.
- `burn_in`: Anzahl Anfangszeilen des Pfads, die nach der Signalberechnung verworfen werden (Signal-Vorlauf,
  z. B. 730 Tage für eine 430-Tage-SMA; Standard 0). Muss kleiner als `path_length` sein.
  Seit 1.6.4 eine ganze Zahl ≥ 0.
- `sim_args`: Benannte Liste gemeinsamer Argumente für `simulation()` (Standard `()`), z. B. `(start_value =
  1000, tax = tax_profile())`: Argumente von `simulation()` außer `data` und `strategy`, also auch Bausteine
  (z. B. `dca = dca_plan(100, 1)`, `tax = tax_profile()`) und Pfade zu Parametern der Bausteine
  (`"dca.value"`, siehe `sensitivity_grid`). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
  `dca_value`) ergeben einen Fehler, der den Baustein nennt.
- `metrics`: Funktion `SimLevResult -> benannter numerischer Vektor` (Standard `bootstrap_study_metrics()`);
  die Namen werden zu Spalten von `results`.
  Seit 1.6.4 geprüft: eine Funktion.
  Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen nicht path, weight, combo,
  tries oder strategy heißen (sonst Fehler nach dem Rechnen).
- `benchmark`: Name einer Strategie aus `strategies` als Vergleich für die gepaarte Auswertung in `summary()`;
  `nothing` (Standard) = keine. Seit 1.7.0 gelten dort sd, lpm und taxes als „kleiner ist besser“, Kennzahlen ohne
  feste Richtung (skewness, kurtosis, hpm, trades, eigene) als neutral (Anteil mit größerem Wert; Spalte
  `direction`), dazu das Wilson-Intervall `p_lower`, `p_upper`.
- `chunk_dir`: Optional (Standard `nothing`) Verzeichnis für Zwischenergebnisse je Chunk (Dateien
  `chunk_<Nr>_seed<Seed>_jl.bin` im Binärformat von SimLev, bei `keep_returns` mit Frequenz-Suffix, bei
  `keep_paths` > 0 mit Suffix `_keep<k>`, jeweils vor `_jl.bin`; R schreibt `_r.rds`, Python `_py.pkl`). Liegt zu
  einem Chunk nur eine Datei einer anderen Sprache oder der Form bis 1.6.2 (`chunk_<Nr>_seed<Seed>.rds`, in Julia
  Quelltext), bricht die Studie mit einer Meldung ab. Vorhandene Dateien werden gelesen statt neu gerechnet; so wird ein abgebrochener Lauf mit
  gleichem Seed fortgesetzt. Die Dateinamen tragen Chunk-Nummer, Seed, `keep_returns` und `keep_paths`; seit 1.7.0
  enthält jede Datei zusätzlich die Kenndaten des Laufs (Verfahren, Parameter je Kombination, Zahl der Pfade,
  `chunk_size`, Pfadlänge, Daten, Pfade des Chunks mit Kombination und Gewicht, Daten der Pfadzeilen, `burn_in`,
  `keep_aux` und Strategien). Eine Datei eines Laufs mit anderen Einstellungen oder ohne Kenndaten (geschrieben bis
  1.6.6) bricht mit einer Meldung ab (bis 1.6.6 still gelesen: z. B. mit `ess = true` und größerem `n` falsche
  Parameter je Pfad); dann ein eigenes Verzeichnis verwenden oder die Dateien löschen.
  Seit 1.6.4 ein einzelner, nicht leerer Text.
  Seit 1.6.4 werden die Dateien atomar geschrieben (temporärer Name, dann umbenannt); eine unvollständige oder
  beschädigte Datei bricht bei jedem cores mit derselben Meldung ab.
- `keep_paths`: Pfadmatrizen zusätzlich zurückgeben (Diagnose): `true` = alle Pfade, `false` oder 0 (Standard)
  = keine, ganze Zahl k >= 1 = die ersten k Pfade (k größer als die Pfadzahl: alle); `NA`, Text, Vektoren,
  negative oder nicht ganze Zahlen ergeben einen Fehler. Speicherbedarf: Alle behaltenen Pfadmatrizen bleiben
  im Ergebnis und gehen bei `cores > 1` auch durch die Prozessgrenze, ungefähr Pfade x (Pfadlänge + 1) x
  Reihen x 8 Byte (z. B. 10 000 Pfade x 7 300 Tage x 3 Reihen x 8 Byte = 1,75 GB).
- `keep_returns`: `"none"` (Standard) oder `"year"`, `"quarter"`, `"month"`: speichert je Strategie und Pfad
  die zeitgewichteten Brutto-Periodenrenditen (aus `result_index()`, Perioden ab dem ersten Tag nach
  `burn_in`). Die Studie kann dann direkt an `withdrawal_simulation()` bzw. `withdrawal_paths()` übergeben
  werden.
- `keep_aux`: Zeichenvektor mit Namen von Zusatzreihen aus `config`, deren Brutto-Inflation je Periode
  ebenfalls gespeichert wird (Inflation für die Entnahmephase, Argument `inflation` von `withdrawal_paths()`);
  nur zusammen mit `keep_returns` wirksam. Die Behandlung folgt `aux_type` in `bootstrap_config()`: `"level"`
  (Preisindex) = Periodenverhältnisse des kumulierten Niveaus in der Pfadspalte; ausdrücklich `"rate"` =
  Inflationsrate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil), je Pfadzeile über
  die Kalendertage aus `dates` aufgezinst, Π (1 + r/100)^Tage/365.25 über die Zeilen der Periode (wie
  `inflation_type = "rate_pa"` in `withdrawal_paths()`, das dann nicht erneut angegeben werden muss). Ohne
  Angabe in `aux_type` gilt die Reihe wie bisher als Niveau (Niveau-Variante des Pfads, Attribut `aux_level`,
  siehe `bootstrap()`: Verhältnis der kumulierten Zeilenverhältnisse an den Periodenenden), so dass jede
  Periode die Inflation der gezogenen Zeilen eines Preisindex enthält; eine Ratenspalte ergibt so keine
  Inflation in Prozent p. a. Sind gespeicherte Faktoren nicht endlich oder <= 0 (z. B. eine nicht
  gekennzeichnete Zinsreihe mit Vorzeichenwechsel), warnt die Funktion, und `withdrawal_paths()` bricht mit
  dieser Reihe als Inflation ab. Standard `nothing`.
  Seit 1.6.4 ohne doppelte Namen.
- `max_tries`: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
  endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig.
- `chunk_size`: Pfade je Arbeitspaket (Standard 25); Einheit der Parallelisierung und der Zwischenspeicherung.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `seed`: Ganzzahliger Startwert (|seed| < 2^53); `nothing` (Standard) = genau einmal aus dem Zufallszustand
  von SimLev gezogen (siehe `simlev_seed()`; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter `seed`
  gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte je
  Pfad), so dass Pfad i unabhängig von `cores` (und bei `bootstrap_study()` von `chunk_size`) ist und
  `bootstrap()` und `bootstrap_study()` mit gleichem Seed (und gleichen Daten, Verfahren, `params`, `ess` und
  `path_length`) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der Zufallszustand von SimLev
  unverändert; mit `seed = nothing` liefern wiederholte Aufrufe verschiedene Pfade. `Random.seed!()` wirkt nicht.
- `cores`: Anzahl Läufe; parallelisiert wird über Chunks:
  `"auto"` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
  Mit `"auto"` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
  die Zahl der Aufgaben (Tasks auf Threads statt Prozesse) und der Kern-Threads je Lauf selbst (Planer,
  gleiche Regel in R, Python und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende
  Prozesse gleicher oder höherer Priorität) und der Julia-Threads, so viele, wie
  der freie Speicher trägt, und nur, wenn die Startkosten kleiner sind als der Gewinn (kleine Rechnungen
  bleiben bei einer Aufgabe; mit einem Thread, `julia` ohne `-t`, immer einer).
  Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit `cores = 1`, in
  Einheitenreihenfolge.
  Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
  `"auto"`, nimmt aber höchstens so viele Aufgaben (bis 1.6.4 immer so viele ohne Messung; höchstens Zahl der
  Julia-Threads, mit einem Thread nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
  Ausgaben, die eigene Funktionen
  (etwa `metrics`) direkt mit `println` oder `print` schreiben, erscheinen bei mehreren Aufgaben in der Reihenfolge,
  in der die Einheiten fertig werden; Warnungen (`@warn`) und SimLevs eigene Meldungen erscheinen in
  Einheitenreihenfolge (R und Python: alle Ausgaben in Einheitenreihenfolge). Das Ergebnis hängt nicht von cores ab.
  Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
  Der MS-GARCH-Fit der Vorberechnung nutzt ebenso viele Threads
  (mit `"auto"` die Kern-Threads; Ergebnis unabhängig davon).
- `progress`: Logisch: Fortschrittsmeldungen per `message()` (Standard `true`; Meldung je Chunk bei jedem `cores`,
  seit 1.6.4; bis dahin nur bei `cores = 1` und `cores = "auto"`).

# Rückgabe
Objekt der Klasse `SimLevBootstrapStudy`, eine Liste mit

- results: Tabelle (RFrame) mit einer Zeile je Pfad und Strategie: `strategy`, `path` (Pfadnummer), `weight`
  (Pfadgewicht), `combo` (ESS-Kombination), `tries` (Versuche) und den Kennzahlen aus `metrics` (bei
  `bootstrap_study_metrics()` z. B. `cagr` und `max_drawdown` als Anteil).
- method, n_paths, strategies, benchmark, config, params, seed, burn_in, path_length, elapsed: Metadaten
  (`elapsed` in Sekunden).
- ess_design, path_weights: ESS-Design (oder `nothing`) und Gewichte aller Pfade.
- paths: Liste der mit `keep_paths` behaltenen Pfadmatrizen.
- returns, aux_returns: Bei `keep_returns`: je Strategie bzw. Zusatzreihe eine Matrix (Perioden x Pfade) von
  Brutto-Periodenrenditen bzw. Brutto-Inflation (z. B. 1.05 bzw. 1.02), sonst `nothing`.
- returns_frequency, returns_dates: Frequenz und Periodenenden (Datum) der gespeicherten Renditen.
- errors: Tabelle (RFrame) der Fehler der Einzelsimulationen (`strategy`, `stage` = "Signal", "Simulation"
  oder "Kennzahlen", `message`, `n` = Anzahl Pfade, `first_path`), nach Häufigkeit sortiert; `nothing`, wenn
  keine.
- warnings: Tabelle (RFrame) der deduplizierten Warnungen (`strategy`, `message`, `n` = Anzahl Pfade mit
  dieser Warnung, `first_path`); `nothing`, wenn keine.

# Details
Ablauf je Pfad: Pfadmatrix erzeugen, mit `dates` zu einem Tabelle (RFrame) wie in `bootstrap_data()` machen
(Spalte `date` plus Pfadspalten aus `bootstrap_config()`), je Strategie optional `signal` und `map` anwenden,
die ersten `burn_in` Zeilen verwerfen, `simulation()` mit `sim_args` aufrufen und `metrics` auswerten.
Weiterverarbeitung: `summary()` und `plot()` (siehe SimLevBootstrap-methods), `bootstrap_probability()`; mit
`keep_returns` zusätzlich `withdrawal_paths()` bzw. `withdrawal_simulation()` (Entnahmephase auf den
simulierten Strategiepfaden).

# Literatur
Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D. (1989),
Econometrica 57(2) (Filter).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
cfg = bootstrap_config((akt = "aktien",); input = "prices", letfs = [(base = "akt", leverage = 2, finance = 2)])
st = bootstrap_study(d, cfg; method = "stationary", n = 5, params = (L = 30,), path_length = 500, seed = 1,
                     progress = false,
                     strategies = (etf = create_strategy(akt = asset_config("etf")),
                                   letf = create_strategy(akt_l2 = asset_config("etf"))))
println(st["results"])
```

# Reihen ohne Schwankung (seit 1.7.0)
Läufe (Strategie und Pfad) ohne Sharpe Ratio (Pfad ohne Schwankung) nennt ein Sammelhinweis mit ihrer Zahl.
"""
SimLev.@study function bootstrap_study(data, config, method_pos = nothing, n_pos = 1000, strategies_pos = nothing;
                         method = "stationary", n = n_pos, strategies = strategies_pos,
                         params = RList(), ess = false, ess_grid = nothing, path_length = nothing, dates = nothing,
                         start = "2000-01-01", burn_in = 0, sim_args = RList(), metrics = bootstrap_study_metrics,
                         benchmark = nothing, chunk_dir = nothing, keep_paths = 0, keep_returns = nothing,
                         keep_aux = nothing, max_tries = 10, chunk_size = 25, seed = nothing, cores = "auto", progress = true)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    method_pos === nothing || (method = method_pos)   # seit 1.6.4 data nur als RFrame oder Matrix
    SimLev.DataPrep._e5_match_arg(keep_returns, ("none", "year", "quarter", "month"), "bootstrap_study", "keep_returns")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    keep_returns = _match_arg(keep_returns, ("none", "year", "quarter", "month"))
    fn = "bootstrap_study"
    _ungeordnet(strategies) && @warn SimLev.chk_msg("b1.dict_reihenfolge", fn, "strategies")   # seit 1.6.5
    # seit 1.6.4: config vor keep_aux, keep_aux nur Text ohne Doppel; einheitliche Eingabeprüfung (R gleich)
    _is_config(config) || chk_stop("klasse", "bootstrap_study", "config", "bootstrap_config()")
    if keep_aux !== nothing
        ka = keep_aux isa AbstractString ? Any[keep_aux] : keep_aux isa Union{AbstractVector,Tuple} ? collect(Any, keep_aux) : Any[keep_aux]
        (all(a -> a isa AbstractString, ka) && all(a -> a in _cfg_list(config, "aux_names"), ka)) ||
            chk_stop("ut2.keep_aux", "bootstrap_study")
        keep_aux = String[String(a) for a in ka]
        length(unique(keep_aux)) == length(keep_aux) || chk_stop("e2.doppelt", fn, "keep_aux")
    end
    t0 = time()
    snm = strategies === nothing || _is_strategy(strategies) || !(strategies isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}}) ?
          nothing : _names(strategies)
    if strategies === nothing || snm === nothing || _len(strategies) == 0 || any(==(""), snm)
        chk_stop("ut2.strategies", "bootstrap_study")
    end
    length(unique(snm)) == length(snm) || chk_stop("e2.doppelt", fn, "strategies")   # vorher: R erste, Julia letzte
    snames = collect(String, snm)
    specs = Dict{String,Any}()
    for (k, s) in zip(snames, _values(strategies))
        if !_is_strategy(s) && (s isa Union{RList,NamedTuple,AbstractDict}) && _get(s, "strategy") !== nothing
            specs[k] = s
        else
            specs[k] = (strategy = s,)
        end
    end
    for k in snames
        SimLev.Sensitivity._e2_check_strategy(_get(specs[k], "strategy"))   # wie simulation(), vor dem Ziehen (seit 1.6.4)
    end
    benchmark = chk_scalar(benchmark)
    benchmark !== nothing && !(benchmark isa AbstractString && benchmark in snames) && chk_stop("ut2.benchmark_name", "bootstrap_study")
    _is_listlike(sim_args) || chk_stop("liste", fn, "sim_args")
    sim_args = _e2_sim_args(sim_args)
    metrics isa Function || chk_stop("e2.funktion", fn, "metrics")
    chunk_dir = chk_name1(chunk_dir, fn, "chunk_dir"; null_ok = true)
    chunk_dir !== nothing && ispath(chunk_dir) && !isdir(chunk_dir) && chk_stop("e2.verzeichnis", fn, "chunk_dir")
    burn_in = chk_int1(burn_in, fn, "burn_in"; lo = 0)
    chunk_size = chk_int1(chunk_size, fn, "chunk_size")
    chk_date1(start, fn, "start")
    start = chk_scalar(start)
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    # Argumente für simulation() je Strategie einmal auflösen (Bausteine, Pfade; alte flache Namen: Fehler)
    sim_args = SimLev._sim_args_set(RList(), sim_args, "bootstrap_study")
    spec_sim = Dict{String,Any}(k => SimLev._sim_args_set(sim_args, _get(specs[k], "args"), "bootstrap_study") for k in snames)
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, fn)
    cores = setup["cores"]   # begrenzt
    keep_paths = _keep_count(keep_paths, setup["n_paths"], "bootstrap_study")   # true = alle Pfade
    n_out = setup["n_out"]
    SimLev.chk_nofactor(dates, "bootstrap_study", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.6.7 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    dates === nothing && (dates = _seq_dates(_todate(start, "start")[1], n_out + 1, setup["cal"], fn))
    _len(dates) != n_out + 1 && chk_stop("rs.dates_studie", fn, n_out + 1)
    dates = _todate(dates, "dates")
    burn_in >= n_out && chk_stop("rs.burn_in", fn)
    seed = _seed_or_draw(seed, "bootstrap_study")
    n_paths = setup["n_paths"]
    streams = _SL().streams(seed, n_paths)                     # U_i = J^i(S_0)
    cs = Float64(chunk_size)
    keyv = Float64[ceil(i / cs) for i in 1:n_paths]
    # seit 1.6.4 über die Wechselstellen der (aufsteigenden) Schlüssel statt findall je Chunk über alle Pfade;
    # gleiche Chunks in gleicher Reihenfolge
    chunks = _chunk_runs(keyv)
    cached = Vector{Any}(nothing, length(chunks))
    kenn(ci) = _chunk_kenndaten(setup, method, chunks[ci], snames, dates, burn_in, keep_returns, keep_paths, keep_aux, cs)
    if chunk_dir !== nothing
        mkpath(chunk_dir)
        _chunk_pruefen(chunk_dir, length(chunks), seed, keep_returns, keep_paths, "_jl.bin")
        _chunk_tmp_weg(chunk_dir, "_jl.bin", fn)   # seit 1.6.5
        # seit 1.6.4: vorhandene Zwischendateien vor dem Rechnen lesen; eine unvollständige oder
        # beschädigte Datei bricht bei jedem cores mit derselben Meldung ab (R: gleiche Prüfung)
        for ci in eachindex(chunks)
            f = joinpath(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) * "_jl.bin")
            isfile(f) || continue
            x = try
                _load_chunk(f)
            catch e
                e isa InterruptException && rethrow()
                nothing
            end
            # seit 1.6.7 mit Kenndaten des Laufs (RList kenndaten, ergebnis); Dateien eines anderen Laufs oder ohne
            # Kenndaten (bis 1.6.6) brechen ab
            (x isa AbstractVector && length(x) == length(chunks[ci])) && chk_stop("b2.chunk_alt", fn, ci)
            (x isa RList && _names(x) == ["kenndaten", "ergebnis"] && x["ergebnis"] isa AbstractVector &&
             length(x["ergebnis"]) == length(chunks[ci])) || chk_stop("chunk_kaputt", fn, ci)
            x["kenndaten"] == kenn(ci) || chk_stop("b2.chunk_kenndaten", fn, ci)
            cached[ci] = x["ergebnis"]
        end
    end
    bi = Int(burn_in)
    sim_rows = collect(bi+1:n_out+1)
    dsim = dates[sim_rows]
    ret_ends = keep_returns != "none" ? SimLev.Withdrawal._anniv_ends(dsim, keep_returns, fn) : nothing
    ret_ends !== nothing && length(ret_ends) < 2 && chk_stop("rs.burn_in_kurz", fn)
    per_ret(v) = (w = _dvec(v)[ret_ends]; SimLev.SLib.ret_paar(w[2:end], w[1:end-1], 1))   # Quotienten im Kern
    at = _get(config, "aux_type")
    sets = _cfg_list(config, "aux_type_set")
    rate_set = [s for s in sets if _aux_type_of(at, s) == "rate"]
    rate_aux = _uniq(String[a for a in something(keep_aux, String[]) if a in rate_set])
    day_sim = Float64[_days(d) for d in dsim]
    function aux_level_of(P, a)
        if a in rate_aux   # seit 1.6.7 im Kern (research_vec op 56 Art 4)
            v = Float64.(P[:, a][sim_rows[2:end]])
            return _rv(56, vcat(v, day_sim), [4, length(v)], length(v) + 1)
        end
        _aux_type_of(at, a) == "level" && return P[:, a][sim_rows]
        return P.attrs["aux_level"][:, a][sim_rows]
    end
    # seit 1.6.6: Hinweise je Pfad gesammelt und nach der Rechnung gleiche nur einmal mit Anzahl ausgegeben
    eval_path(i) = SimLev.DataPrep._hinweise_sammeln(() -> eval_path0(i))
    function eval_path0(i)
        dp = _draw_path(setup, i, streams[i], config, method, max_tries)
        dp.path === nothing && return nothing
        P = dp.path
        df0 = _path_frame(dates, P)
        rows = Dict{String,Any}()
        df_cut = nothing   # seit 1.6.3: Ausschnitt nach burn_in einmal je Pfad für Strategien ohne signal und map
        for nm in snames
            sp = specs[nm]
            plain = _get(sp, "signal") === nothing && _get(sp, "map") === nothing
            # Kopie nur, wenn signal oder map den Rahmen verändern können (simulation() liest ihn nur)
            df = plain ? df0 : copy(df0)
            wr = String[]
            fail(stage, msg) = (row = nothing, ret = nothing, err = (stage = stage, message = msg), warn = _uniq(wr))
            run(f) = _collect_warnings(f, wr)
            sig = _get(sp, "signal")
            if sig !== nothing
                sg = try
                    run(() -> sig(df))
                catch e
                    e isa UndefVarError && rethrow()
                    rows[nm] = fail("Signal", _errmsg(e)); continue
                end
                if sg === nothing
                    rows[nm] = fail("Signal", "Signal-Funktion lieferte NULL"); continue
                end
                if sg isa RFrame
                    df = sg
                else
                    for (k2, v) in zip(_names(sg), _values(sg))
                        _set_col!(df, k2, v)
                    end
                end
            end
            mp = _get(sp, "map")
            if mp !== nothing
                for (a2, col) in zip(_names(mp), _values(mp))
                    # wie R df[[a]] <- df[[col]]: fehlt col, entfällt a (seit 1.6.4; vorher KeyError)
                    if String(col) in names(df)
                        df[String(a2)] = df[String(col)]
                    elseif String(a2) in names(df)
                        df = SimLev.RFrame((c => df[c] for c in names(df) if c != String(a2))...)
                    end
                end
            end
            if bi > 0
                if plain
                    df_cut === nothing && (df_cut = _sim_rows(df0, bi+1:SimLev.nrow(df0)))
                    df = df_cut
                else
                    df = _sim_rows(df, bi+1:SimLev.nrow(df))
                end
            end
            args = spec_sim[nm]
            # seit 1.6.4 lokal: ohne `local` schrieb die Zuweisung das `res` von bootstrap_study (eine
            # gemeinsame Variable aller Aufgaben); mit cores >= 2 bekamen Pfade Kennzahlen und Renditen anderer Pfade
            local res
            res = try
                _no_messages(() -> run(() -> _sim_call(_pfad_filled(df), _get(sp, "strategy"), args)))
            catch e
                e isa UndefVarError && rethrow()
                rows[nm] = fail("Simulation", _errmsg(e)); continue
            end
            m = try
                run(() -> metrics(res))
            catch e
                e isa UndefVarError && rethrow()
                rows[nm] = fail("Kennzahlen", _errmsg(e)); continue
            end
            if m === nothing
                rows[nm] = fail("Kennzahlen", "metrics() lieferte NULL"); continue
            end
            mn = _names(m); mv = Float64[Float64(v) for v in Iterators.flatten(_dvec.(_values(m)))]
            mn === nothing && (mn = fill("", length(mv)))
            row = RVector(vcat(Float64(i), Float64(setup["weights"][i]), Float64(setup["combo_of_path"][i]), Float64(dp.tries), mv);
                          names = vcat(["path", "weight", "combo", "tries"], collect(String, mn)))
            rows[nm] = (row = row, ret = ret_ends !== nothing ? per_ret(SimLev.Withdrawal.result_index(res)["value"]) : nothing,
                        err = nothing, warn = _uniq(wr))
        end
        aux_ret = nothing
        if ret_ends !== nothing && keep_aux !== nothing && !isempty(keep_aux)
            aux_ret = Dict{String,Any}(a => per_ret(aux_level_of(P, a)) for a in keep_aux)
        end
        return (id = i, rows = rows, aux = aux_ret, path = i <= keep_paths ? P : nothing)
    end
    function run_chunk(ci)
        f = nothing
        if chunk_dir !== nothing
            f = joinpath(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) * "_jl.bin")
        end
        cached[ci] === nothing || return cached[ci]
        out = Any[eval_path(i) for i in chunks[ci]]
        if f !== nothing   # seit 1.6.4 atomar: erst unter einem temporären Namen, dann umbenennen
            tmp = f * ".tmp" * string(getpid())
            _save_chunk(tmp, RList("kenndaten" => kenn(ci), "ergebnis" => out))
            mv(tmp, f; force = true)
        end
        # seit 1.6.4 bei jedem cores (bis dahin nur bei cores = 1 und "auto")
        progress && _message(@sprintf("  Chunk %d/%d fertig (%.0f s)", ci, length(chunks), time() - t0))
        return out
    end
    progress && _message(@sprintf("Bootstrap-Studie '%s': %d Pfade x %d Strategien, %d Chunks, %s Kern(e)",
                                  method, n_paths, length(specs), length(chunks), cores == "auto" ? cores : string(Int(cores))))
    resc = _par_lapply(1:length(chunks), run_chunk, cores)
    res = Any[r for ch in resc for r in ch]
    SimLev.DataPrep._hinweise_ausgeben(Any[r === nothing ? nothing : get(r, :hinweise, nothing) for r in res])
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte (R: gleiche
    # Prüfung nach dem Rechnen)
    # seit 1.6.5: je Strategie dieselben Kennzahlen in jedem Pfad; andere Reihenfolge
    # wird nach Namen eingeordnet (wie bisher in Julia), andere Menge ist ein Fehler (bis 1.6.4 still weggelassen)
    ref = Dict{String,Vector{String}}()
    for r in res
        r === nothing && continue
        for nm0 in snames
            rw = r.rows[nm0].row
            rw === nothing && continue
            mn = rw.names[5:end]
            (any(isempty, mn) || length(unique(mn)) != length(mn) ||
             any(k -> k in ("path", "weight", "combo", "tries", "strategy"), mn)) && chk_stop("kennzahl_namen", fn)
            if !haskey(ref, nm0)
                ref[nm0] = collect(String, mn)
                continue
            end
            fehlt = [k for k in ref[nm0] if !(k in mn)]
            extra = [k for k in mn if !(k in ref[nm0])]
            if !isempty(fehlt) || !isempty(extra)
                chk_stop("b1.kennzahl_pfad", fn, Int(r.id), nm0,
                         join(vcat(isempty(fehlt) ? String[] : ["fehlt " * join(fehlt, ", ")],
                                   isempty(extra) ? String[] : ["zusätzlich " * join(extra, ", ")]), "; "))
            end
        end
    end
    # Ergebnistabelle
    tcols = nothing
    strat_col = String[]
    mats = Vector{Float64}[]
    for nm in snames
        rws = [r.rows[nm].row for r in res if r !== nothing && r.rows[nm].row !== nothing]
        isempty(rws) && continue
        if tcols === nothing
            tcols = rws[1].names
        end
        for rw in rws
            push!(strat_col, nm)
            push!(mats, Float64[rw.values[findfirst(==(c), rw.names)] for c in tcols])
        end
    end
    tab = nothing
    if tcols !== nothing
        cols = Pair{String,Any}["strategy" => strat_col]
        for (j, c) in enumerate(tcols)
            push!(cols, c => Float64[m[j] for m in mats])
        end
        tab = RFrame(cols...)
    end
    function cond_tab(field)
        st = String[]; sg = Union{Missing,String}[]; ms = String[]; pa = Int[]
        for r in res
            r === nothing && continue
            for nm in snames
                v = getfield(r.rows[nm], field)
                (v === nothing || (v isa AbstractVector && isempty(v))) && continue
                if field === :err
                    push!(sg, v.stage); vv = [v.message]
                else
                    vv = collect(String, v); append!(sg, fill(missing, length(vv)))
                end
                append!(st, fill(nm, length(vv))); append!(ms, vv); append!(pa, fill(Int(r.id), length(vv)))
            end
        end
        isempty(st) && return nothing
        key = String[string(a, "\r", b === missing ? "NA" : b, "\r", c) for (a, b, c) in zip(st, sg, ms)]
        cnt = Dict{String,Int}()
        for k in key
            cnt[k] = get(cnt, k, 0) + 1
        end
        idx = findall(.!_duplicated(key))
        nvals = Int[cnt[key[i]] for i in idx]
        o = sortperm(-nvals; alg = MergeSort)
        idx = idx[o]
        cols = Pair{String,Any}["strategy" => st[idx]]
        field === :err && push!(cols, "stage" => String[x for x in sg[idx]])
        push!(cols, "message" => ms[idx]); push!(cols, "n" => Int[cnt[key[i]] for i in idx]); push!(cols, "first_path" => pa[idx])
        return RFrame(cols...)
    end
    errs = cond_tab(:err)
    warns = cond_tab(:warn)
    first_err = errs === nothing ? nothing :
                @sprintf("Strategie '%s', %s, %d-mal: %s", errs["strategy"][1], errs["stage"][1], errs["n"][1], errs["message"][1])
    if tab === nothing
        first_err === nothing && _stop(SimLev.chk_msg("m.cond_tab_3"))
        _stop(SimLev.chk_msg("m.cond_tab_4", n_paths * length(specs), SimLev.nrow(errs), first_err))
    end
    n_fail = n_paths * length(specs) - SimLev.nrow(tab)
    if n_fail > 0
        _warn(SimLev.chk_msg("m.cond_tab", n_fail, first_err === nothing ? "" : @sprintf("; häufigster Fehler (%s); alle Fehler in \$errors", first_err)))
    end
    if warns !== nothing
        k = min(3, SimLev.nrow(warns))
        txt = join([@sprintf("[Strategie '%s', %d von %d Pfaden] %s", warns["strategy"][j], warns["n"][j], n_paths, warns["message"][j]) for j in 1:k], "; ")
        _warn(SimLev.chk_msg("m.cond_tab_2", SimLev.nrow(warns), txt, SimLev.nrow(warns) > k ? @sprintf("; ... und %d weitere", SimLev.nrow(warns) - k) : ""))
    end
    # seit 1.6.7: Läufe ohne Sharpe Ratio (Pfad ohne Schwankung) -> ein Sammelhinweis je Studie
    if "sharpe" in names(tab)
        nna = count(v -> v === missing || (v isa AbstractFloat && isnan(v)), tab["sharpe"])
        nna > 0 && _message(SimLev.chk_msg("k.studie_pfade", "bootstrap_study", nna, SimLev.nrow(tab)))
    end
    returns = aux_returns = nothing
    if ret_ends !== nothing
        n_per = length(ret_ends) - 1
        function fill_mat(get)
            M = fill(NA, n_per, n_paths)
            for r in res
                r === nothing && continue
                v = get(r)
                v === nothing || (M[:, Int(r.id)] = v)
            end
            return M
        end
        returns = RList((nm => fill_mat(r -> r.rows[nm].ret) for nm in snames)...)
        if keep_aux !== nothing && !isempty(keep_aux)
            aux_returns = RList((a => fill_mat(r -> r.aux === nothing ? nothing : get(r.aux, a, nothing)) for a in keep_aux)...)
        end
        for a in something(keep_aux, String[])
            r = vec(aux_returns[a]); r = r[.!isnan.(r)]
            badv = r[.!isfinite.(r) .| (r .<= 0)]
            if !isempty(badv)
                _warn(SimLev.chk_msg(a in rate_aux ? "m.keep_aux_rate" : "m.keep_aux_niveau", a, _fmt1(badv[1]; digits = 4)))
            end
        end
    end
    elapsed = time() - t0
    progress && _message(@sprintf("Fertig: %d Ergebniszeilen in %.1f s.", SimLev.nrow(tab), elapsed))
    return RList("results" => tab, "method" => method, "n_paths" => n_paths, "strategies" => snames,
                 "benchmark" => benchmark, "config" => config, "params" => setup["base_p"][1],
                 "ess_design" => setup["design"], "seed" => seed, "burn_in" => burn_in, "path_length" => n_out,
                 "elapsed" => elapsed, "paths" => Any[r.path for r in res if r !== nothing && r.path !== nothing],
                 "returns" => returns, "aux_returns" => aux_returns,
                 "returns_frequency" => keep_returns != "none" ? keep_returns : nothing,
                 "returns_dates" => ret_ends !== nothing ? dsim[ret_ends] : nothing,
                 "path_weights" => setup["weights"], "errors" => errs, "warnings" => warns;
                 class = "SimLevBootstrapStudy")
end

# ═══════════════════════════════════════════════════════════════════════════
# Gewichtete Quantile, Wahrscheinlichkeiten, Zusammenfassung
# ═══════════════════════════════════════════════════════════════════════════

const _R_LAENGE = "longer object length is not a multiple of shorter object length"

"Rohwarnung und Rohfehler von R's `.wquantile` aus den Merkern des Kerns (seit 1.6.7)."
function _wq_meldung(code, laenge = 0)
    laenge != 0 && _warn(_R_LAENGE)
    code == 1 && _stop(_R_NA_BED)
    code == 2 && _stop(_R_QUANT_NA)
    return nothing
end

"Gewichtete Quantile (gewichteter Typ 7, Akinshin 2023), R: `.wquantile`; seit 1.6.7 im Kern (research_vec op 32, mit
R's Regeln für Gewichte anderer Länge)."
function _wquantile(x, w, probs)
    x = _dvec(x); w = _dvec(w); probs = _dvec(probs)
    np_ = length(probs)
    r = _rv(32, vcat(x, w, probs), [length(x), length(w), np_], np_ + 2)
    _wq_meldung(r[np_ + 1], r[np_ + 2])
    return r[1:np_]
end

# ── Bedingungen in R-Syntax (gemeinsamer Auswerter SimLev.RExpr) ─────────

const _LGL = Vector{Union{Missing,Bool}}

_as_lgl(v::_LGL) = v
_as_lgl(v::AbstractVector{Bool}) = _LGL(v)
_as_lgl(v::AbstractVector{<:Real}) = _LGL([isnan(Float64(x)) ? missing : Float64(x) != 0 for x in v])
_as_lgl(v::AbstractVector) = _LGL([x === missing ? missing : x isa Bool ? x : x isa Real ? (isnan(Float64(x)) ? missing : x != 0) :
                                   x isa AbstractString ? (x in ("TRUE", "true", "T", "True") ? true : x in ("FALSE", "false", "F", "False") ? false : missing) : missing
                                   for x in v])

"""
Bedingung in `d` auswerten wie `as.logical(eval(cond, d, env))`; Ergebnis
`Vector{Union{Missing,Bool}}`. Text in R-Syntax über `SimLev.RExpr` (Länge wie
in R), Julia-Funktionen `RFrame -> Vektor` (Skalar wird auf `nrow(d)` erweitert).
"""
function _eval_condition(cond, d::RFrame, env)
    cond isa Function || return SimLev.RExpr.as_logical(SimLev.RExpr.eval_r(string(cond), d; env = env))
    v = cond(d)
    v isa NamedMat && (v = v.data)
    v isa AbstractMatrix && (v = vec(v))   # seit 1.6.5: Matrix spaltenweise wie R as.logical (bis 1.6.4 NA)
    v isa AbstractVector || (v = [v])
    l = _as_lgl(collect(v))
    nr = SimLev.nrow(d)
    length(l) == 1 && nr != 1 && (l = _LGL(fill(l[1], nr)))
    return l
end

"""
    bootstrap_probability(study, conds...; thresholds = nothing, env = Main, named...)

Wahrscheinlichkeiten aus einer Bootstrap-Studie.

Wertet beliebige logische Bedingungen je Strategie über alle Pfade einer `bootstrap_study()` aus (mit den
Pfadgewichten, also ESS-gewichtet), z. B. die gemeinsame Wahrscheinlichkeit, eine Mindestrendite zu erreichen
und einen maximalen Drawdown nicht zu überschreiten (wie `calc_metrics` in '06 Bootstraps').

# Argumente
- `study`: Objekt der Klasse `SimLevBootstrapStudy` aus `bootstrap_study()`.
- `conds...`: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. `ttwror >= 0.13`, `joint = ttwror
  >= 0.13 & max_drawdown <= 0.95`. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.
- `thresholds`: Optional (Standard `nothing`) benannte Liste je Strategiename mit einer benannten Liste von
  Ausdrücken (`quote()`), z. B. `(sma = (ziel = quote(cagr >= 0.08),),)`. Für eine hier genannte Strategie
  ersetzen diese Bedingungen die Bedingungen aus `...` (strategiespezifische Schwellen).
  Seit 1.6.4 geprüft: benannte Liste benannter Listen; ohne Bedingung (weder hier noch in ...) bricht die Funktion ab.
- `env`: Modul, in dem freie Variablen und Funktionen der Bedingungen gesucht werden (Standard `Main`).
- `named...`: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. `ttwror >= 0.13`, `joint = ttwror
  >= 0.13 & max_drawdown <= 0.95`. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Strategie und Bedingung: `strategy`, `condition` (Name), `probability`
(gewichtete Wahrscheinlichkeit als Anteil), `se` (Monte-Carlo-Standardfehler √p(1-p)/n_eff mit effektiver
Pfadzahl n_eff = (Σ w)^2 / Σ w^2) und `n` (Anzahl ausgewerteter Pfade), seit 1.7.0 dazu `lower` und `upper`:
Wilson-Intervall 95 % (Wilson 1927) mit der effektiven Pfadzahl, (p + z^2/(2 n) -+ z sqrt(p (1 - p)/n + z^2/(4 n^2)))
/ (1 + z^2/n) mit z = qnorm(0.975). Es bleibt auch bei p = 0 oder 1 sinnvoll (bei 1000 Pfaden ohne Treffer obere
Grenze 0,38 %), wo `se` 0 ist.

# Details
Die Bedingungen werden zeilenweise in `study["results"]` ausgewertet; verwendbar sind dort alle Spalten, also
die Kennzahlen aus `metrics` (bei `bootstrap_study_metrics()` z. B. `cagr`, `ttwror`, `max_drawdown` als
Anteil) sowie `path`, `weight`, `combo` und `tries`. Zeilen mit `NA`-Ergebnis zählen nicht. Freie Variablen in
den Bedingungen (z. B. eine Schwelle `thr`) werden im Modul `env` gesucht (Standard `Main`, also globale
Variablen); lokale Werte einer aufrufenden Funktion nicht – dafür die Zahl in den Text einsetzen oder eine
Funktion `d -> d["cagr"] .> thr` übergeben (seit 1.6.5 richtiggestellt). Spalten von
`study["results"]` haben Vorrang.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
cfg = bootstrap_config((akt = "aktien",); input = "prices", letfs = [(base = "akt", leverage = 2, finance = 2)])
st = bootstrap_study(d, cfg; method = "stationary", n = 5, params = (L = 30,), path_length = 500, seed = 1,
                     progress = false,
                     strategies = (etf = create_strategy(akt = asset_config("etf")),
                                   letf = create_strategy(akt_l2 = asset_config("etf"))))
println(bootstrap_probability(st, "cagr > 0"; joint = "cagr > 0.05 & max_drawdown <= 0.3"))
```
"""
function bootstrap_probability(study, conds...; thresholds = nothing, env = Main, named...)
    _is_study(study) || chk_stop("klasse", "bootstrap_probability", "study", "bootstrap_study()")
    # seit 1.6.4: thresholds als benannte Liste (je Strategie eine benannte Liste von Bedingungen)
    if thresholds !== nothing
        isnamed(t) = t isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} && (nm = _names(t); nm !== nothing &&
                     !isempty(nm) && all(k -> k isa AbstractString && !isempty(k), nm))
        (isnamed(thresholds) && all(isnamed, _values(thresholds))) || chk_stop("e2.benannt", "bootstrap_probability", "thresholds")
    end
    cl0 = Pair{String,Any}[]
    for c in conds
        push!(cl0, (c isa Function ? string(nameof(c)) : string(c)) => c)
    end
    for (k, c) in named
        push!(cl0, string(k) => c)
    end
    isempty(cl0) && thresholds === nothing && chk_stop("e2.bedingung", "bootstrap_probability")   # seit 1.6.4 (vorher leer; R NULL)
    tab = study["results"]
    s_out = String[]; c_out = String[]; p_out = Float64[]; se_out = Float64[]; n_out = Int[]
    lo_out = Float64[]; hi_out = Float64[]
    for s in _uniq(collect(String, tab["strategy"]))
        d = SimLev.rows(tab, tab["strategy"] .== s)
        th = thresholds === nothing ? nothing : _get(thresholds, s)
        cl = th !== nothing ? collect(zip(_names(th), _values(th))) : [(p.first, p.second) for p in cl0]
        for (cn, ce) in cl
            v = _eval_condition(ce, d, env)
            w = _dvec(d["weight"])
            # seit 1.6.7 im Kern (research_vec op 33): R's Index- und Recycling-Regeln von w[ok] * v[ok]
            vd = Float64[z === missing ? NaN : (z === true ? 1.0 : 0.0) for z in v]
            # seit 1.6.7 mit Wilson-Intervall 95 % (intervall 1): lower, upper
            r = _rv(33, vcat(vd, w), [0, length(vd), length(w), 0, 1], 8)
            r[6] != 0 && _warn(_R_LAENGE)
            r[5] != 0 && _warn("NaNs produced")
            push!(s_out, s); push!(c_out, string(cn)); push!(p_out, r[1])
            push!(se_out, r[3]); push!(n_out, Int(r[4])); push!(lo_out, r[7]); push!(hi_out, r[8])
        end
    end
    return RFrame("strategy" => s_out, "condition" => c_out, "probability" => p_out, "se" => se_out, "n" => n_out,
                  "lower" => lo_out, "upper" => hi_out)
end

function _rbind_frames(fs::Vector{RFrame})
    isempty(fs) && return nothing
    nms = names(fs[1])
    cols = Pair{String,Any}[]
    for (j, k) in enumerate(nms)
        push!(cols, k => reduce(vcat, [collect(f[k]) for f in fs]))
    end
    return RFrame(cols...)
end

"""Paare (Zeile Strategie, Zeile Benchmark) mit gleichem Pfad wie `merge(d, b, by = "path")`: Pfade aufsteigend, je
Pfad alle Zeilen von d mal alle von b in Zeilenfolge. Seit 1.6.3 über ein Verzeichnis je Pfad (O(n)); bis 1.6.2
`findall` je Pfadwert (O(n²)). Nur endliche Pfadnummern ohne −0 (wie aus `bootstrap_study`), sonst der bisherige Weg."""
function _study_pairs(dpath::Vector{Float64}, bpath::Vector{Float64}, dsel, bsel)
    pairs_ = Tuple{Int,Int}[]
    if all(v -> isfinite(v) && !(v == 0 && signbit(v)), dpath) && all(v -> isfinite(v) && !(v == 0 && signbit(v)), bpath)
        gd = Dict{Float64,Vector{Int}}(); gb = Dict{Float64,Vector{Int}}()
        for (i, v) in enumerate(dpath); push!(get!(Vector{Int}, gd, v), i); end
        for (j, v) in enumerate(bpath); push!(get!(Vector{Int}, gb, v), j); end
        for pv in sort(unique(vcat(dpath, bpath)); lt = (a, b) -> a < b)
            ii = get(gd, pv, nothing); jj = get(gb, pv, nothing)
            (ii === nothing || jj === nothing) && continue
            for i in ii, j in jj
                push!(pairs_, (dsel[i], bsel[j]))
            end
        end
        return pairs_
    end
    for pv in sort(unique(vcat(dpath, bpath)); lt = (a, b) -> a < b)
        for i in findall(==(pv), dpath), j in findall(==(pv), bpath)
            push!(pairs_, (dsel[i], bsel[j]))
        end
    end
    return pairs_
end

"""Spaltennamen der Quantile (seit 1.6.5; R `.q_names`): ganze Prozente "q05", sonst mit so vielen
Nachkommastellen wie nötig ("q02.5"); bis 1.6.4 gerundet ("q02", doppelte Namen)."""
function _q_names(probs)
    out = String[]
    for p0 in probs
        p = 100 * Float64(p0)
        if abs(p - _round0(p)) < 1e-8
            push!(out, @sprintf("q%02d", Int(_round0(p))))
            continue
        end
        d = 1
        while d < 8 && abs(p - round(p; digits = d)) >= 1e-8
            d += 1
        end
        push!(out, "q" * Printf.format(Printf.Format("%0$(d + 3).$(d)f"), p))
    end
    return out
end

"probs der Zusammenfassungen (seit 1.6.5; R `.check_probs`): Zahlen von 0 bis 1 ohne NA, doppelte einmal."
function _check_probs(probs, fn)
    vals = probs isa Union{AbstractVector,Tuple} ? collect(Any, probs) : Any[probs]
    ok = !isempty(vals) && all(v -> v isa Real && !(v isa Bool) && !isnan(Float64(v)) && 0 <= Float64(v) <= 1, vals)
    ok || chk_stop("b1.probs", fn)
    out = Float64[]
    for v in vals
        Float64(v) in out || push!(out, Float64(v))
    end
    return out
end

# Argumente ohne Namen in der Reihenfolge der R-Methode (seit 1.6.5; bis 1.6.4 still übergangen)
_pos_kw(args, nms) = (Symbol(k) => v for (k, v) in zip(nms, args))

"Zusammenfassung einer Bootstrap-Studie (R: `summary.SimLevBootstrapStudy`)."
function _summary_study(obj; metrics = ["cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"],
                        probs = [0.05, 0.25, 0.5, 0.75, 0.95])
    probs = _check_probs(probs, "summary")   # seit 1.6.5
    tab = obj["results"]
    metrics = metrics isa AbstractString ? [metrics] : collect(String, metrics)
    metrics = [m for m in _uniq(metrics) if haskey(tab, m)]
    qn = _q_names(probs)
    rows = RFrame[]
    # Spalten einmal umgewandelt (seit 1.6.3; bis 1.6.2 je Strategie, Metrik und Paar, gleiche Werte)
    # (erst beim ersten Gebrauch, damit Fehler wie bisher nur bei Bedarf entstehen)
    wref = Ref{Union{Nothing,Vector{Float64}}}(nothing); mcol = Dict{String,Vector{Float64}}()
    wcol() = (wref[] === nothing && (wref[] = _dvec(tab["weight"])); wref[]::Vector{Float64})
    mc(m) = get!(() -> _dvec(tab[m]), mcol, m)
    for s in collect(String, _values(obj["strategies"]))
        sel = tab["strategy"] .== s
        for m in metrics
            x = mc(m)[sel]; w = wcol()[sel]
            q = _wquantile(x, w, probs)
            cols = Pair{String,Any}["strategy" => [s], "metric" => [m], "mean" => [_weighted_mean(x, w; na_rm = true)]]
            for (k, v) in zip(qn, q)
                push!(cols, k => [v])
            end
            push!(rows, RFrame(cols...))
        end
    end
    dist = _rbind_frames(rows)
    paired = nothing
    bm = _get(obj, "benchmark")
    if bm !== nothing
        bsel = findall(tab["strategy"] .== bm)
        bpath = _dvec(tab["path"])[bsel]
        prow = RFrame[]
        for s in [x for x in collect(String, _values(obj["strategies"])) if x != bm]
            dsel = findall(tab["strategy"] .== s)
            dpath = _dvec(tab["path"])[dsel]
            # merge(d, b, by = "path"): innerer Join, nach path sortiert
            pairs_ = _study_pairs(dpath, bpath, dsel, bsel)
            for m in metrics
                # seit 1.6.7 im Kern (research_vec op 33, art 1; Richtung je Kennzahl aus dem Kern)
                col = mc(m)
                a = Float64[col[i] for (i, _) in pairs_]
                ab = Float64[col[j] for (_, j) in pairs_]
                wc = wcol()
                w = Float64[wc[i] for (i, _) in pairs_]
                # seit 1.6.7 mit Wilson-Intervall (intervall 1) und Richtung 2 (neutral: Anteil größer)
                ri = _SL().bst_richtung(m; regel = 1)
                r = _rv(33, vcat(a, ab, w), [1, length(a), length(a), ri, 1], 12)
                _wq_meldung(r[10])
                r[5] != 0 && _warn("NaNs produced")
                push!(prow, RFrame("strategy" => [s], "metric" => [m], "direction" => [("higher", "lower", "neutral")[ri + 1]],
                                   "p_better" => [r[1]], "se" => [r[3]],
                                   "diff_q05" => [r[7]], "diff_median" => [r[8]], "diff_q95" => [r[9]],
                                   "p_lower" => [r[11]], "p_upper" => [r[12]]))
            end
        end
        paired = _rbind_frames(prow)
    end
    return RList("distribution" => dist, "paired" => paired, "n_paths" => obj["n_paths"], "method" => obj["method"],
                 "benchmark" => bm, "path_length" => obj["path_length"], "burn_in" => something(_get(obj, "burn_in"), 0);
                 class = "summary.SimLevBootstrapStudy")
end

const _LINE = repeat("═", 62)

function _print_summary_study(io::IO, x)
    function fv(v, m)
        m in ("cagr", "ttwror", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "p_better") && return _sp("%8.2f%%", 100 * v)
        m in ("final_value", "taxes") && return _sp("%10.0f", v)
        m in ("mean", "sd", "lpm", "hpm") && return _sp("%9.4g", v)   # seit 1.6.7 mit 4 gültigen Stellen
        return _sp("%9.3f", v)
    end
    print(io, "\n", _LINE, "\n")
    print(io, "                 SimLev Bootstrap-Studie                       \n")
    print(io, _LINE, "\n")
    bi = _get(x, "burn_in")   # seit 1.6.7 Zeilen mit Vorlauf (bis 1.6.6 "Tage")
    vl = bi !== nothing && bi > 0 ? _sp(" (davon %d Vorlauf)", Int(bi)) : ""
    print(io, _sp("  Verfahren: %s | Pfade: %d | Pfadlänge: %d Zeilen%s\n", x["method"], x["n_paths"], Int(x["path_length"]), vl))
    d = x["distribution"]
    if d !== nothing
        qc = [c for c in names(d) if length(c) > 1 && c[1] == 'q' && isdigit(c[2])]
        for m in _uniq(collect(String, d["metric"]))
            sel = findall(d["metric"] .== m)
            lab = m == "cagr" ? "cagr (mit Sparplan geldgewichtet, XIRR)" : m
            print(io, _sp("\n  %s\n  %-14s %10s %s\n", lab, "Strategie", "Mittel", join([_sp("%10s", q) for q in qc])))
            for i in sel
                print(io, _sp("  %-14s %10s %s\n", d["strategy"][i], fv(d["mean"][i], m),
                              join([_sp("%10s", fv(d[q][i], m)) for q in qc])))
            end
        end
    end
    p = _get(x, "paired")
    if p !== nothing
        print(io, _sp("\n  Gepaarter Vergleich gegen '%s' (gleiche Pfade)\n", x["benchmark"]))
        hatr = "direction" in names(p)
        labs = [hatr && p["direction"][i] == "neutral" ? p["metric"][i] * "*" : p["metric"][i] for i in 1:SimLev.nrow(p)]
        wk = maximum([14; [length(t) for t in labs]])   # seit 1.6.7: Spalte Kennzahl so breit wie der längste Name
        print(io, _sp("  %-14s %-*s %10s %8s %17s %11s %11s %11s\n", "Strategie", wk, "Kennzahl", "P(besser)", "SE",
                      "95%-Intervall", "Diff q05", "Diff Median", "Diff q95"))
        for i in 1:SimLev.nrow(p)
            m = p["metric"][i]
            lab = labs[i]
            print(io, _sp("  %-14s %-*s %9.1f%% %7.1f%%  [%5.1f%%, %5.1f%%] %11s %11s %11s\n", p["strategy"][i], wk, lab,
                          100 * p["p_better"][i], 100 * p["se"][i], 100 * p["p_lower"][i], 100 * p["p_upper"][i],
                          fv(p["diff_q05"][i], m), fv(p["diff_median"][i], m), fv(p["diff_q95"][i], m)))
        end
        hatr && any(==("neutral"), p["direction"]) &&
            print(io, "  * ohne feste Richtung: Anteil der Pfade mit größerem Wert als der Benchmark\n")
    end
    print(io, _LINE)   # ohne abschließenden Zeilenumbruch (wie capture.output)
end

function _print_study(io::IO, x)
    print(io, _sp("SimLev Bootstrap-Studie '%s': %d Pfade, Strategien: %s, %d Ergebniszeilen, %.1f s\n",
                  x["method"], x["n_paths"], join(collect(String, _values(x["strategies"])), ", "),
                  SimLev.nrow(x["results"]), x["elapsed"]))
    _print_summary_study(io, _summary_study(x))
end

# ── Grafik (SVG) ──────────────────────────────────────────────────────────

const _DARK3 = ["#E16A86", "#50A315", "#009ADE", "#B88A00", "#00AD9A", "#C86DD7"]
_svgnum(v) = @sprintf("%.2f", v)

"""
Ungewichtete Dichten einer Kennzahl je Strategie als SVG (R: `plot.SimLevBootstrapStudy`).

Liefert `(svg, data)`; `data`: `density` (`strategy`, `x`, `density`: die gezeichneten Punkte von
der Kerndichte `.sl_kde` je Strategie im Wertebereich der Kennzahl).
"""
function _plot_study(x; metric = "cagr", width = 640, height = 420)
    tab = x["results"]
    strats = collect(String, _values(x["strategies"]))
    # seit 1.6.5: metric aus den Zahlenspalten von results; Strategien mit weniger als 2 endlichen Werten
    # fehlen mit Hinweis, sind es alle: Fehler (bis 1.6.4 innere Meldung bzw. KeyError)
    fr = SimLev._to_frame(tab)
    num = String[c for c in fr.names if fr.kinds[c] == :numeric && !(c in ("path", "weight", "combo", "tries"))]
    metric = chk_scalar(metric)
    SimLev.chk_choice(metric, "plot", "metric", num)
    dl = [_dvec(tab[metric])[tab["strategy"] .== s] for s in strats]
    okl = Bool[count(isfinite, v) >= 2 for v in dl]
    any(okl) || chk_stop("b1.plot_keine", "plot", metric)
    all(okl) || _message(SimLev.chk_msg("b1.plot_undef", "plot", metric, join(strats[.!okl], ", ")))
    allv = filter(isfinite, reduce(vcat, dl[okl]; init = Float64[]))
    dens = Any[]
    for (v, o) in zip(dl, okl)
        if !o
            push!(dens, nothing)
            continue
        end
        v = filter(isfinite, v)
        dd = _SL().kde(v)   # Gauß-Kerndichte wie .sl_kde in R (slc; nur Grafik)
        push!(dens, (_dvec(dd["x"]), _dvec(dd["y"])))
    end
    x0, x1 = isempty(allv) ? (0.0, 1.0) : (minimum(allv), maximum(allv))
    x1 == x0 && (x1 = x0 + 1)
    y1 = maximum([isempty(d[2]) ? 0.0 : maximum(d[2]) for d in dens if d !== nothing]; init = 1e-12)
    ml, mr, mt, mb = 60, 20, 40, 50
    pw, ph = width - ml - mr, height - mt - mb
    sx(v) = ml + (v - x0) / (x1 - x0) * pw
    sy(v) = mt + ph - v / y1 * ph
    io = IOBuffer()
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\" font-size=\"12\">\n")
    print(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>\n")
    print(io, "<text x=\"", width / 2, "\" y=\"22\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"bold\">",
          SimLev._esc(@sprintf("Verteilung %s (%s, %d Pfade)", metric, x["method"], x["n_paths"])), "</text>\n")
    print(io, "<rect x=\"$ml\" y=\"$mt\" width=\"$pw\" height=\"$ph\" fill=\"none\" stroke=\"black\"/>\n")
    print(io, "<text x=\"", ml + pw / 2, "\" y=\"", height - 12, "\" text-anchor=\"middle\">", SimLev._esc(metric), "</text>\n")
    print(io, "<text x=\"16\" y=\"", mt + ph / 2, "\" text-anchor=\"middle\" transform=\"rotate(-90 16 ", mt + ph / 2, ")\">Dichte</text>\n")
    rs = String[]; rx = Float64[]; ry = Float64[]
    for (i, dd) in enumerate(dens)
        col = _DARK3[(i-1)%length(_DARK3)+1]
        if dd === nothing
            print(io, "<text x=\"", width - mr - 95, "\" y=\"", mt + 16 * i + 4, "\">", SimLev._esc(strats[i] * " (nicht definiert)"), "</text>\n")
            continue
        end
        gx, gy = dd
        keep = [(a, b) for (a, b) in zip(gx, gy) if x0 <= a <= x1]
        pts = join([string(_svgnum(sx(a)), ",", _svgnum(sy(b))) for (a, b) in keep], " ")
        append!(rs, fill(strats[i], length(keep))); append!(rx, first.(keep)); append!(ry, last.(keep))
        print(io, "<polyline fill=\"none\" stroke=\"$col\" stroke-width=\"1.5\" points=\"$pts\"/>\n")
        print(io, "<line x1=\"", width - mr - 120, "\" y1=\"", mt + 16 * i, "\" x2=\"", width - mr - 100, "\" y2=\"", mt + 16 * i,
              "\" stroke=\"$col\" stroke-width=\"1.5\"/><text x=\"", width - mr - 95, "\" y=\"", mt + 16 * i + 4, "\">", SimLev._esc(strats[i]), "</text>\n")
    end
    print(io, "</svg>\n")
    svg = String(take!(io))
    return (svg, SimLev.RList("density" => SimLev.RFrame("strategy" => rs, "x" => rx, "density" => ry)))
end

# ── Registrierung der S3-Methoden ─────────────────────────────────────────

function __init__()
    SimLev.register_print!("bootstrap_config", _print_config)
    SimLev.register_print!("bootstrap_result", _print_boot_result)
    SimLev.register_print!("SimLevBootstrapStudy", _print_study)
    SimLev.register_print!("summary.SimLevBootstrapStudy", _print_summary_study)
    SimLev.register_summary!("SimLevBootstrapStudy", (x, args...; kw...) -> _summary_study(x; _pos_kw(args, ("metrics", "probs"))..., kw...))
    SimLev.register_plot!("SimLevBootstrapStudy", SimLev._plot_method(_plot_study, "SimLevBootstrapStudy"))
end

end # module
