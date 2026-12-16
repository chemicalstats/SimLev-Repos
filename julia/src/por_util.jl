# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""
    _match_arg(arg, choices; fn = nothing, arg = nothing)

R's `match.arg(arg, choices)` (R 4.3.3, base/R/match.R): `nothing` oder der vollständige
Auswahlvektor ergeben die erste Wahl, eindeutige Präfixe werden ergänzt; Prüfungen und
Meldungen wortgleich zu R. Seit 1.6.1 die einzige Fassung (bis 1.6.0 daneben zwei
Varianten ohne R's Meldungen bei einer Wahl, leerem oder nicht textförmigem Vektor); seit 1.6.3 auch für die
damaligen Dateien config, dashboard, engine, sim_blocks und sim_phases (bis 1.6.2 dort noch `match_arg` aus der damaligen Datei config.jl, die einen
Vektor mit Symbolen ablehnte und einen nicht textförmigen Vektor, dessen `string()` der ganzen Auswahl glich, als
erste Wahl nahm). Seit 1.7.0 mit `fn` (Funktion) und `arg` (Argument): jede Ablehnung mit der Paketmeldung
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

"R's `which.min` wie [`_which_max`](@ref)."
function _which_min(v)
    k = Int(_da_rv(8, Float64[Float64(v[i]) for i in eachindex(v)], [0], 1)[1])
    k == 0 ? nothing : k
end

# ── Kleine R-Hilfen von Optimize und Tactical (seit 1.6.3 eine Fassung; bis 1.6.2 je eine wortgleiche Kopie) ──

"R-`sprintf` für Skalare → String."
_sprintf(fmt, args...) = (s = RFmt.sprintf(fmt, args...); s isa AbstractString ? String(s) : String(first(s)))

"`sum(x)` in long double (sequenziell)."
_ldsum(x) = r_sum(x)
"`colMeans` (long double, Division in long double); 0 Zeilen: NaN je Spalte."
_colmeans(A::AbstractMatrix{Float64}) = size(A, 1) == 0 ? fill(NaN, size(A, 2)) : _ld_colsums(A; mean = true)
"`rowSums` (long double; C-Kern)."
_rowsums(A::AbstractMatrix{Float64}) = _ld_rowsums(A)
"`mean` eines logischen Vektors."
_mean_lgl(x) = r_mean_int(Int[v ? 1 : 0 for v in x])

_setdiff(a, b) = _unique([x for x in a if !(x in b)])

"Text ohne abschließenden Zeilenumbruch."
_strip_nl(s) = endswith(s, "\n") ? s[1:prevind(s, lastindex(s))] : s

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
