# Bootstrap – Gegenstück zu r/R/boo_bootstrap.R und python/simlev/_boo_bootstrap.py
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

const RList = SimLev.RList
const RFrame = SimLev.RFrame
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

_warn(msg) = (@warn String(msg); nothing)

_round0(x::Real) = Float64(SimLev.RFmt.r_round(Float64(x), 0))

_isnum(x) = x isa Real && !(x isa Bool)

_colnames(x) = x isa NamedMat ? x.colnames : x isa RFrame ? names(x) : nothing

"""
Tage der Pfadzeilen ohne dates (seit 1.7.0 eine Pfadzeile = ein Handelstag; Kern sl_kal_pfadtage): Abstände der
Handelstage der Daten `cal` ab start (erster Tag mit dem Wochentag des ersten Datentags), ohne Kalender Montag bis
Freitag; Hinweis mit dem ersten Pfadtag (bis 1.6.6 still Kalendertage ab start; R `.pfad_tage`).
"""
function _seq_dates(start::Date, n::Integer, cal, who)
    out = Date[Date(1970, 1, 1) + Day(Int(d)) for d in SimLev.SLib.kal_pfadtage(n, _days(start), cal)]
    _message(SimLev.chk_msg(cal === nothing ? "kal.pfad_mofr" : "kal.pfad_daten", who, isempty(out) ? "NA" : string(out[1])))
    return out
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
        # Bruttorenditen aus Kursen (seit 1.7.0 im Kern); seit 1.7.0 keine Rendite über eine Nahtstelle der Episoden von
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
        aux_ratio = NamedMat(SimLev.SLib.ret_paar(aux, den, 1); colnames = anames)   # seit 1.7.0 im Kern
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

const _R_NA_BED = "missing value where TRUE/FALSE needed"

"Liste wie R `is.list` für Argumente wie sim_args und params (nothing, RList, NamedTuple, Dict, Paare, leerer Vektor)."
_is_listlike(x) = x === nothing || x isa Union{RList,NamedTuple,AbstractDict,AbstractVector,Tuple}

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

"data als Tabelle oder Matrix, nicht leer (R: `.boot_data_check`; seit 1.6.4 kein NamedTuple/Dict mehr)."
function _boot_data_check(data, who = "bootstrap")
    (data isa RFrame || data isa AbstractMatrix) || chk_stop("ut2.boot_data", who)
    (data isa RFrame ? SimLev.nrow(data) : size(data, 1)) == 0 && chk_stop("rs.data_leer", who)
    return nothing
end

function _message(msg)
    println(SimLev.RParallel.r_stderr(), msg)
    nothing
end

_f1(v) = _numvec(v)[1]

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

_cfg_list(x, k) = (v = _get(x, k); v === nothing ? String[] : v isa AbstractString ? [String(v)] : collect(String, _values(v)))

function _as_numeric_col(v)
    v isa RVector && (v = v.values)
    T = Base.nonmissingtype(eltype(v))
    if T <: Real
        return Float64[x === missing ? NA : Float64(x) for x in v]
    end
    return Float64[x === missing || x === nothing ? NA : x isa Real ? Float64(x) :
                   (x isa AbstractString ? something(tryparse(Float64, strip(x)), NA) : NA) for x in v]
end

_stop(msg) = error(msg)

_sp(fmt::AbstractString, args...) = SimLev.RFmt.sprintf(fmt, args...)
function _fmtstrs(x; kw...)
    r = SimLev.RFmt.format(x; kw...)
    r isa AbstractString && return [String(r)]
    return String[string(s) for s in r]
end
"R-`format(x)` als ein Text (bei Vektoren `paste(format(x), collapse = \", \")`)."
_fmt1(x; kw...) = join(_fmtstrs(x; kw...), ", ")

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

"Gleitkommavektor aus beliebigen numerischen Eingaben (immer eine neue Kopie)."
_dvec(x::Vector{Float64}) = copy(x)   # seit 1.6.3 eine Kopie (bis 1.6.2 collect und Umwandlung je Wert, gleiche Bits)
_dvec(x) = x === nothing ? Float64[] : x isa Real ? [Float64(x)] : x isa RVector ? Float64.(x.values) :
           x isa NamedMat ? Float64.(vec(x.data)) : Float64[v === missing ? NA : Float64(v) for v in vec(collect(x))]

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

_days(d::Date) = Dates.value(d - Date(1970, 1, 1))

"`stats::median(x)` (Doubles, NA → NA; R's Teilsortierung über `RStats.median`)."
_median(x) = Float64(SimLev.RStats.median(_dvec(x)))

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

_len(x) = x === nothing ? 0 : x isa AbstractString ? 1 : x isa Union{AbstractArray,Tuple,NamedTuple,AbstractDict} ? length(x) : 1

function _todate(x, what)
    d = SimLev.DataPrep._to_date(x, what)
    d isa Date && return [d]
    return d isa AbstractVector ? collect(d) : [d]
end

_is_result(x) = x isa SimLev.SimLevResult || (x isa RList && SimLev.inherits(x, "SimLevResult"))
