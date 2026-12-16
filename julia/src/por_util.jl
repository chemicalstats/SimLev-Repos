# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `which.max`, `which.min` (`match.arg`: `_match_arg` in ipr_pruefen.jl); seit 1.6.3 auch die wortgleichen kleinen
# R-Hilfen von Optimize und Tactical (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`,
# `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"R's `which.min` wie [`_which_max`](@ref)."
function _which_min(v)
    x_v = Float64[Float64(v[i]) for i in eachindex(v)]; o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_which_minmax(x_v, length(x_v), 0.0, o, length(o)))
    k = Int(o[1])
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
