# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""
    _match_arg(arg, choices; fn = nothing, arg = nothing)

R's `match.arg(arg, choices)` (R 4.3.3, base/R/match.R): `nothing` oder der vollständige
Auswahlvektor ergeben die erste Wahl, eindeutige Präfixe werden ergänzt; Prüfungen und
Meldungen wortgleich zu R. Seit 1.6.1 die einzige Fassung (bis 1.6.0 daneben zwei
Varianten ohne R's Meldungen bei einer Wahl, leerem oder nicht textförmigem Vektor); seit 1.6.3 auch für
config, dashboard, engine, sim_blocks und sim_phases (bis 1.6.2 dort noch `match_arg` aus config.jl, die einen
Vektor mit Symbolen ablehnte und einen nicht textförmigen Vektor, dessen `string()` der ganzen Auswahl glich, als
erste Wahl nahm). Seit 1.6.7 mit `fn` (Funktion) und `arg` (Argument): jede Ablehnung mit der Paketmeldung
`auswahl` (R `.sl_arg`); ohne `fn` die Meldungen von R's `match.arg`.
"""
function _match_arg(value, choices; fn = nothing, arg = nothing)
    if fn !== nothing
        chs = String[String(c) for c in choices]
        try
            return _match_arg(value, chs)
        catch e
            e isa ErrorException || rethrow()
            chk_stop("auswahl", fn, arg, join(("\"$(c)\"" for c in chs), ", "))
        end
    end
    choices = String[String(c) for c in choices]
    value === nothing && return choices[1]
    if value isa Union{AbstractVector,Tuple}
        all(v -> v isa Union{AbstractString,Symbol}, value) || error("'arg' must be NULL or a character vector")
        String[String(v) for v in value] == choices && return choices[1]
        length(value) > 1 && error("'arg' must be of length 1")
        value = isempty(value) ? "" : first(value)
    end
    value isa Union{AbstractString,Symbol} || error("'arg' must be NULL or a character vector")
    v = String(value)
    i = findfirst(==(v), choices)
    if i === nothing && !isempty(v)
        hits = findall(c -> startswith(c, v), choices)
        length(hits) == 1 && (i = hits[1])
    end
    if i === nothing
        chs = unique(filter(!isempty, choices))
        error((length(chs) == 1 ? "'arg' should be " : "'arg' should be one of ") * join(("“$(c)”" for c in chs), ", "))
    end
    choices[i]
end

"""Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.6.7; `research_vec` op 59, Arten
in `core/research_core_impl.h`; SignalsCore ist erst zur Laufzeit geladen)."""
_da_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(59, Float64[Float64(v) for v in x],
                                                            Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

"""R's `which.max`: erster Index des größten Werts, NaN (und NA) übergangen; `nothing`, wenn es keinen gibt (R: `integer(0)`).
Seit 1.6.7 im Kern (op 59 Art 8)."""
function _which_max(v)
    k = Int(_da_rv(8, Float64[Float64(v[i]) for i in eachindex(v)], [1], 1)[1])
    k == 0 ? nothing : k
end

"R's `which.min` wie [`_which_max`](@ref)."
function _which_min(v)
    k = Int(_da_rv(8, Float64[Float64(v[i]) for i in eachindex(v)], [0], 1)[1])
    k == 0 ? nothing : k
end

# ─────────────────────────────────────────────────────────────────────────────
# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck wie .cagr_q, .pow1m, .pow1m_v, .geo_ret, .geo_ann,
# .log1mr2 in r/R/utils.R, Python _util und im Kern): außerhalb der Bereiche, in denen die genaue Fassung dasselbe
# bedeutet, die bisherige Formel.
# ─────────────────────────────────────────────────────────────────────────────
# Seit 1.6.7 rechnet der Kern (core/slc_num.h über research_vec op 39; SignalsCore ist erst zur Laufzeit geladen).
_num39(w, a::Vector{Float64}, nb, extra, nout) =
    SimLev.SignalsCore.research_vec(39, a, Float64[w, length(a) - nb, nb, extra], nout)
"`q^(1/yrs) - 1` als `expm1(log(q) / yrs)` (q >= 0, yrs endlich und != 0)."
_cagr_q(q::Real, yrs::Real) = _num39(2, Float64[q, yrs], 1, 0.0, 1)[1]
"`(1 + x)^e - 1` als `expm1(log1p(x) * e)` (x >= -1, e endlich und != 0)."
_pow1m(x::Real, e::Real) = _num39(1, Float64[x, e], 1, 0.0, 1)[1]
"`prod(1 + x) - 1` als `expm1(sum(log1p(x)))` (kein NA, alle x >= -1)."
_geo_ret(x::AbstractVector) = _num39(4, Float64.(x), 0, 0.0, 1)[1]
"`prod(1 + x)^(1/yrs) - 1` als `expm1(sum(log1p(x)) / yrs)` (wie `_geo_ret` und `_cagr_q`)."
_geo_ann(x::AbstractVector, yrs::Real) = _num39(5, Float64.(x), 0, Float64(yrs), 1)[1]
"`log(1 - r^2)`: `log1p(-r^2)` für r^2 < 1/2, sonst `log((1 - r)(1 + r))` (höchstens 1,4 ulp)."
function _log1mr2(r::Real)
    o = _num39(3, Float64[r], 0, 0.0, 2)
    o[2] > 0 && @warn "NaNs produced"                    # wie R's log
    o[1]
end

# ── Kleine R-Hilfen von Optimize und Tactical (seit 1.6.3 eine Fassung; bis 1.6.2 je eine wortgleiche Kopie) ──

"R-`sprintf` für Skalare → String."
_sprintf(fmt, args...) = (s = RFmt.sprintf(fmt, args...); s isa AbstractString ? String(s) : String(first(s)))
"R-`format(x)` eines Vektors → Zeichenvektor (gemeinsame Breite)."
function _fmt1(x)
    r = RFmt.format(x)
    r isa AbstractString ? [String(r)] : String[String(s) for s in r]
end
"`sum(x)` in long double (sequenziell)."
_ldsum(x) = r_sum(x)
"`colMeans` (long double, Division in long double); 0 Zeilen: NaN je Spalte."
_colmeans(A::AbstractMatrix{Float64}) = size(A, 1) == 0 ? fill(NaN, size(A, 2)) : _ld_colsums(A; mean = true)
"`rowSums` (long double; C-Kern)."
_rowsums(A::AbstractMatrix{Float64}) = _ld_rowsums(A)
"`mean` eines logischen Vektors."
_mean_lgl(x) = r_mean_int(Int[v ? 1 : 0 for v in x])
"`unique` mit erster Reihenfolge (Vergleich mit `in`)."
_unique(v) = (out = similar(v, 0); for s in v; s in out || push!(out, s); end; out)
_setdiff(a, b) = _unique([x for x in a if !(x in b)])
"""Element `k` (Text) eines Dict, NamedTuple oder Objekts (Ergebnis einer Hülle). Seit 1.6.4 eine Fassung für Backcast
und Optimize (bis 1.6.3 `_getel` bzw. `_getf`)."""
_getel(r, k) = r isa AbstractDict ? r[k] : r isa NamedTuple ? getfield(r, Symbol(k)) : getproperty(r, Symbol(k))
"Zahl als Skalar, kein Wahrheitswert (seit 1.6.4 eine Fassung für DataPrep, DeepAnalysis und Scenarios)."
_isnum(x) = x isa Real && !(x isa Bool)
"""R's `cummax()` über den Kern `sl_r_cummax` (wie R und Python: NA ab dem ersten NA, sonst NaN ab dem ersten NaN; seit
1.6.4 eine Fassung für DeepAnalysis und Scenarios)."""
_cummax(x) = r_cummax(collect(Float64, x))
"Text ohne abschließenden Zeilenumbruch."
_strip_nl(s) = endswith(s, "\n") ? s[1:prevind(s, lastindex(s))] : s

"""R's `pmax(a, b)`/`pmin(a, b)` für zwei Skalare mit R's NA/NaN-Regel (`RBase._pext`: `b`, wenn `b` NaN ist oder
gewinnt, sonst `a`). Seit 1.6.3 eine Fassung für Bootstrap, Withdrawal, Overfitting und Tactical (bis 1.6.2 drei
Varianten, die sich nur bei NaN im zweiten Argument bzw. in beiden unterschieden; an allen Aufrufstellen ist ein
Argument eine endliche Konstante oder eine von `withdrawal_horizon()` geprüfte endliche Grenze)."""
_pmax(a::Float64, b::Float64) = isnan(b) ? b : isnan(a) ? a : (b > a ? b : a)
_pmin(a::Float64, b::Float64) = isnan(b) ? b : isnan(a) ? a : (b < a ? b : a)

"""
Umgebung eines Moduls nur mit den eigenen Namen des Moduls (seit 1.6.4): Regeltexte
(`tactical_rules`, `regime_subset`, `view_prob`) kennen in allen drei Sprachen nur den gemeinsamen RExpr-Umfang und
eigene Variablen und Funktionen des Aufrufers, nicht die Funktionen der Sprache oder geladener Pakete (bis 1.6.3 z. B.
`cumprod` aus `Base` über `Main`, in `regime_subset` und `view_prob` auch `minimum`, `first`, `nrow`). Eigen ist ein
Name, dessen Bindung im Modul selbst liegt (`which(mod, s) === mod`, dokumentierte Form von `Base.binding_module`);
mit `import Paket: f` oder `using` geholte Namen gelten als fremd. Zuerst nur in Tactical für `tactical_rules` mit der Regel „alles außer `Base`/`Core`“
(dort waren Paketfunktionen wie `nrow` sichtbar); gemeinsam und mit der Regel des eigenen Moduls.
"""
struct _UserEnv <: AbstractDict{String,Any}
    mod::Module
end
function _user_binding(e::_UserEnv, s::Symbol)
    isdefined(e.mod, s) || return false
    m = try
        Base.which(e.mod, s)
    catch
        e.mod
    end
    return m === e.mod
end
Base.haskey(e::_UserEnv, k::AbstractString) = _user_binding(e, Symbol(k))
Base.haskey(e::_UserEnv, k::Symbol) = _user_binding(e, k)
Base.getindex(e::_UserEnv, k::AbstractString) = getglobal(e.mod, Symbol(k))
Base.getindex(e::_UserEnv, k::Symbol) = getglobal(e.mod, k)
Base.length(::_UserEnv) = 0
Base.iterate(::_UserEnv, st...) = nothing

"""
    _regel_fang(f, fn, txt, i = nothing)

`f()`; ein Fehler beim Zerlegen oder Auswerten eines Ausdrucks als Text wird zur Paketmeldung mit Funktion,
Regelnummer (`regel_text`) bzw. ohne (`ausdruck_text`), dem Ausdruck und der Ursache (seit 1.6.7; R `.regel_fang`).
"""
function _regel_fang(f, fn, txt, i = nothing)
    try
        return f()
    catch e
        e isa InterruptException && rethrow()
        u = e isa ErrorException ? e.msg : sprint(showerror, e)
        i === nothing ? chk_stop("ausdruck_text", fn, txt, u) : chk_stop("regel_text", fn, Int(i), txt, u)
    end
end
