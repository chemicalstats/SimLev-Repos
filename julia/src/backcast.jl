# Backcast – Gegenstück zu r/R/backcast.R und python/simlev/backcast.py
#
# Verlängert die Historie eines ETF/ETP (auch gehebelt oder invers) über
# dessen Auflegung hinaus:
#   1. backcast_fit()  passt die Modellparameter auf dem Überlappungszeitraum
#                      von Produkt und Basisindex an,
#   2. backcast()      rechnet das Produkt zurück und verkettet mit der echten
#                      Kursreihe.
#
# Strukturmodell:
#   r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
#       - spread * m(L) * T_t / rate_basis - drag * T_t / 365
# PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.
module Backcast

import ..SimLev
using ..SimLev: _bc_doc, _bc_panel
using ..SimLev: RList, RFrame, RVector, nrow, ncol, attrs, NA, rows,
                register_print!, register_summary!, register_plot!, inherits
using Dates
using ..SimLev: chk_msg, chk_stop   # pruefen.jl (seit 1.6.5)

export backcast_fit, backcast

const DP = SimLev.DataPrep
_bcs_rv(art, x, par = Float64[], nout = length(x)) = SimLev.SLib.bcs_rv(art, x, par, nout)   # research_vec op 63

_stats() = SimLev.RStats

# ═══════════════════════════════════════════════════════════════════════════
# Interne Helfer
# ═══════════════════════════════════════════════════════════════════════════

_isnumval(x) = (x isa Real && !(x isa Bool)) ||
               (x isa AbstractVector && !isempty(x) && DP._is_numeric_col(x))

# --- Eingabeprüfung Backcast (seit 1.6.4; Hilfen in pruefen.jl und dependence.jl) ----------

_E() = SimLev.Dependence

"""Angabe einer Reihe (ter, rate, fx) vor `_resolve_series` (R `.bc_check_series`): Zahl(en) endlich, Spaltenname
einer Zahlenspalte mit endlichen Werten oder NA, Tabelle (date, Wert) mit endlichen Zahlen; Faktor, Wahrheitswerte,
Listen aus Text und Matrizen sind ein Fehler."""
function _bc_check_series(@nospecialize(x), data, fn, arg)
    E = _E()
    x === nothing && return x
    x isa SimLev.RFmt.RFactor && SimLev.chk_stop("faktor", fn, arg)
    if x isa RFrame
        if ncol(x) >= 2
            nm = names(x)
            dcol = "date" in nm ? "date" : nm[1]
            vcol = [k for k in nm if k != dcol][1]
            x[dcol] isa SimLev.RFmt.RFactor && SimLev.chk_stop("spalte_faktor", fn, dcol)
            E._e4_numcol(x, vcol, fn)
            # seit 1.6.5: Tabelle ohne Zeile wie fehlende Werte abgelehnt
            (nrow(x) > 0 && all(isfinite, DP._as_numeric(x[vcol]))) || SimLev.chk_stop("e3.werte", fn, arg)
        end
        return x
    end
    xs = x isa RVector ? x.values : x
    (xs isa AbstractVector && length(xs) == 1 && xs[1] isa AbstractString) && (xs = String(xs[1]))
    if xs isa AbstractString
        isempty(xs) && SimLev.chk_stop("e4.reihe", fn, arg)
        if String(xs) in names(data)
            E._e4_numcol(data, String(xs), fn)
            vv = DP._as_numeric(data[String(xs)])
            any(isinf, vv) && SimLev.chk_stop("e1.spalte_endlich", fn, String(xs))
            # seit 1.6.5: Spalte ohne Wert Fehler, späterer Beginn Hinweis (R .bc_check_series); seit 1.6.7 gilt davor
            # kein Wert (bis 1.6.6 der erste Wert; Hinweis mit Datum statt Zeilenzahl)
            i1 = findfirst(!isnan, vv)
            (!isempty(vv) && i1 === nothing) && SimLev.chk_stop("c.bc_spalte_leer", fn, String(xs), arg)
            if i1 !== nothing && i1 > 1
                dd = try
                    DP._days(DP._to_date(data["date"], "x"))
                catch
                    nothing
                end
                dd === nothing || SimLev.Dependence.message(SimLev.chk_msg("c.bc_spalte_spaet", fn, String(xs), arg,
                                                                           DP._date_str(dd[i1]), DP._date_str(dd[1])))
            end
        end
        return x
    end
    vals = xs isa NamedTuple ? collect(Any, values(xs)) : xs isa AbstractDict ? collect(Any, values(xs)) :
           (xs isa AbstractVector && !isempty(xs) && all(p -> p isa Pair, xs)) ? Any[p.second for p in xs] :
           xs isa AbstractMatrix ? nothing : xs isa Union{AbstractVector,Tuple} ? collect(Any, xs) : Any[xs]
    (vals === nothing || isempty(vals) || !all(v -> E._e4_numscalar(v) || E._e4_isna(v), vals)) && SimLev.chk_stop("e4.reihe", fn, arg)
    all(v -> E._e4_numscalar(v) && isfinite(Float64(v)), vals) || SimLev.chk_stop("e3.werte", fn, arg)
    return x
end

"Gemeinsame Modellangaben von `backcast_fit()` und `backcast()` ohne Fit (R `.bc_check_args`)."
function _bc_check_args(fn, data, product, index, ter, leverage, rate, fx, rate_lag, ter_basis, rate_basis)
    E = _E()
    SimLev.chk_df(data, fn, "data")
    SimLev.chk_name1(product, fn, "product"); SimLev.chk_name1(index, fn, "index")
    "date" in names(data) && SimLev.chk_col_nofactor(data, "date", fn)
    for col in (product, index)
        String(col) in names(data) && E._e4_numcol(data, String(col), fn)
    end
    lv = leverage isa RVector ? leverage.values : leverage
    (!(lv isa SimLev.RFmt.RFactor) && _isnumval(lv) && length(lv) == 1 && isfinite(Float64(first(lv))) && Float64(first(lv)) != 0) ||
        chk_stop("c.m_bc_check_args")    # seit 1.6.4 auch NA und Inf
    # seit 1.6.7 ohne Rückwärtsfüllen: ter, rate und fx gelten erst ab ihrem ersten Datum bzw. Wert (Hinweis statt
    # Warnung bzw. "davor gilt ihr erster Wert")
    _bc_check_series(ter, data, fn, "ter"); _bc_check_series(rate, data, fn, "rate"); _bc_check_series(fx, data, fn, "fx")
    # seit 1.6.5: Stufentabelle beginnt nach dem ersten Datentag -> Warnung; seit 1.6.7 Hinweis (davor kein Wert)
    SimLev.Bonds._step_start_warn(_pairs_as_named(ter), data, fn, "ter"; vorher = false)
    SimLev.Bonds._step_start_warn(_pairs_as_named(rate), data, fn, "rate"; vorher = false)
    SimLev.Bonds._step_start_warn(_pairs_as_named(fx), data, fn, "fx"; vorher = false)
    SimLev.chk_int1(rate_lag, fn, "rate_lag"; lo = 0, hi = max(0, nrow(data) - 1))
    SimLev.chk_num1(ter_basis, fn, "ter_basis"; lo = 0, lo_open = true)
    SimLev.chk_num1(rate_basis, fn, "rate_basis"; lo = 0, lo_open = true)
    return true
end

"lag: \"auto\" oder ganze Zahl mit |lag| < nrow(data) (R `.bc_check_lag`)."
function _bc_check_lag(@nospecialize(lag), data, fn; auto_ok::Bool = true)
    key = auto_ok ? "e4.lag" : "e4.lag_ohne_fit"
    lag = SimLev.chk_scalar(lag)
    auto_ok && lag isa AbstractString && lag == "auto" && return lag
    (_E()._e4_numscalar(lag) && isfinite(Float64(lag)) && Float64(lag) == trunc(Float64(lag)) && abs(Float64(lag)) < nrow(data)) ||
        SimLev.chk_stop(key, fn)
    return lag
end

"drag, spread, beta als benannte Liste einzelner endlicher Zahlen (fixed, params; R `.bc_check_par`)."
function _bc_check_par(@nospecialize(p), fn, arg; null_ok::Bool = false)
    p === nothing && null_ok && return p
    pr = p isa RList ? [k => p[k] for k in keys(p)] : p isa NamedTuple ? [String(k) => v for (k, v) in pairs(p)] :
         p isa AbstractDict ? [string(k) => v for (k, v) in p] :
         (p isa AbstractVector && all(q -> q isa Pair, p)) ? [string(q.first) => q.second for q in p] : nothing
    ok = pr !== nothing && all(q -> q.first in ("drag", "spread", "beta"), pr) && length(unique(first.(pr))) == length(pr)
    ok && for q in pr
        v = SimLev.chk_scalar(q.second)
        (_E()._e4_numscalar(v) && isfinite(Float64(v))) || (ok = false)
    end
    ok || SimLev.chk_stop("e4.parameter", fn, arg)
    return p
end

# Vektor von Paaren mit Zahlenwerten (["2010-02-24" => 0.35, …]) als benannter Vektor (seit 1.6.5)
function _pairs_as_named(x)
    ok = x isa AbstractVector && !isempty(x) && all(p -> p isa Pair && p.second isa Real && !(p.second isa Bool), x)
    ok || return x
    RVector(Float64[Float64(p.second) for p in x]; names = String[string(p.first) for p in x])
end

"""
    _resolve_series(x, data, what; default = 0)

Zeitreihe aus flexibler Nutzerangabe auflösen (R: `.resolve_series`):
`nothing` (→ `default`), Skalar, Vektor der Länge `nrow(data)`, Spaltenname
in `data`, `RFrame(date, value)` als Stufenfunktion oder benannter Vektor mit
Datumsnamen (Wert gilt ab diesem Datum). Liefert einen Float64-Vektor der
Länge `nrow(data)`.
"""
# seit 1.6.7 vorher = false (Lückenregel, nie rückwärts füllen): vor dem ersten Datum einer Tabelle bzw. dem ersten Wert
# einer Spalte NA (bis 1.6.6 und mit vorher = true der erste Wert)
function _resolve_series(x, data, what; default = 0, vorher::Bool = true)
    data = SimLev.as_rframe(data)
    n = DP._nrow(data)
    x === nothing && return fill(Float64(default), n)
    # seit 1.6.5: Vektor von Paaren "Datum" => Zahl ist ein benannter Vektor (bis 1.6.4 als Tabelle gedeutet)
    x = _pairs_as_named(x)
    # seit 1.6.5: Stufentabelle bzw. benannter Vektor braucht die Spalte date in data (R .resolve_series)
    ((x isa RFrame || DP._is_named_numeric(x)) && !("date" in DP._names(data))) && SimLev.chk_stop("spalten", what, "'date'")
    xf = DP._as_frame(x)
    if xf isa RFrame
        ncol(xf) < 2 && chk_stop("c.m_resolve_series", what)
        nm = names(xf)
        dcol = "date" in nm ? "date" : nm[1]
        vcol = [k for k in nm if k != dcol][1]
        fd = DP._to_date(xf[dcol], "$(what): Datum")
        # seit 1.6.4 abgelehnt wie in R und Python (bis 1.6.3 wurde die Zeile still übergangen)
        i0 = findfirst(isnan, DP._days(fd))
        i0 === nothing || SimLev.chk_stop("ut3.datum_fehlt", what, i0)
        return _step_series(fd, DP._as_numeric(xf[vcol]), DP._to_date(DP._col(data, "date"), what); vorher = vorher)
    end
    xs = x isa RVector ? x.values : x
    if xs isa AbstractString || (xs isa AbstractVector && length(xs) == 1 && xs[1] isa AbstractString)
        c = xs isa AbstractString ? String(xs) : String(xs[1])
        c in DP._names(data) || chk_stop("a.m_cpi_level", what, c)
        v = DP._as_numeric(DP._col(data, c))
        # seit 1.6.7 Rolle stufe (sl_kal_spalte), LOCF; mit vorher = false ohne Rückwärtsfüllen
        any(isnan, v) && (v = SimLev.SLib.kal_spalte(Vector{Float64}(v), vorher ? 1 : 2; rolle = 1))
        return v
    end
    if DP._is_named_numeric(x)
        nms, vals = DP._named_parts(x)
        nd = DP._names_as_dates_optional(nms)
        if length(vals) >= 1 && !any(isnan, nd)
            return _step_series(nd, vals, DP._to_date(DP._col(data, "date"), what); vorher = vorher)
        end
        xs = vals
    end
    if _isnumval(xs)
        a = xs isa AbstractVector ? DP._as_numeric(xs) : [Float64(xs)]
        length(a) == 1 && return fill(a[1], n)
        length(a) == n && return a
    end
    chk_stop("m.resolve_series", what, n)
end

"""
    _step_series(from, value, dates)

Stufenfunktion: Wert gilt ab Datum (vor dem ersten Datum: erster Wert).
`from` und `dates` als Datumsvektor oder Float64-Tage.
"""
function _step_series(from, value, dates; vorher::Bool = true)
    f = DP._days(from)
    v = DP._as_numeric(value)
    o = DP._stable_order(f)
    f = f[o]; v = v[o]
    k = SimLev.SLib.kal_asof(Vector{Float64}(f), Vector{Float64}(DP._days(dates)), vorher)   # seit 1.6.7 im Kern
    # seit 1.6.7 mit vorher = false vor dem ersten Datum NA
    return Float64[k[i] <= 0 ? NA : (k[i] <= length(v) ? Float64(v[k[i]]) : NA) for i in eachindex(k)]
end

using ..SimLev: _getel   # util.jl (seit 1.6.4 eine Fassung)

"""
    _fill_na(v, method = "locf"; keep_leading = false)

Fehlende Werte füllen (R: `.fill_na`): `"locf"`, `"linear"`,
`"stine"` (Stineman-Interpolation der inneren Lücken, seit 1.0.0; Stützstellen sind die Positionen der
vorhandenen Werte) oder `"none"`; seit 1.6.7 im Kern (`SLib.kal_spalte`). Mit `keep_leading = true` bleiben führende NA erhalten, sonst wird
rückwärts gefüllt. Liefert eine Float64-Kopie.
"""
function _fill_na(v, method = ("locf", "linear", "stine", "none"); keep_leading::Bool = false)
    method = DP._match_arg(method, ("locf", "linear", "stine", "none"))
    return _fill_na_m(DP._as_numeric(v), method, keep_leading)
end
# seit 1.6.7 im Kern (sl_kal_spalte, core/slc_kal.cpp; Rolle kurs, Füllung je Verfahren)
function _fill_na_m(v, method::String, keep_leading::Bool)
    method == "none" && return v
    SimLev.SLib.kal_spalte(Vector{Float64}(v), (method == "locf" ? 1 : method == "linear" ? 3 : 5) + (keep_leading ? 1 : 0))
end

"Vektor um `k` Zeilen verschieben (k > 0: Verzögerung). R: `.shift`."
function _shift(v, k)
    v = Float64.(v)
    n = length(v)
    k = Int(k)
    k == 0 && return copy(v)
    k > 0 && return vcat(fill(NA, k), v[1:max(n - k, 0)])
    return vcat(v[1-k:n], fill(NA, -k))
end

const _BC_LOSS = ("rmse", "mse", "mae", "median", "max")
const _BC_METRIK = ["median_absolute_error", "mean_absolute_error", "mean_squared_error", "root_mean_squared_error",
                    "max_absolute_error", "final_absolute_error"]

"Verlustfunktionen für den Fit (R: `.bc_loss`; seit 1.6.7 im Kern, kompensierte Summen wie die Zielfunktion)."
function _bc_loss(e, loss)
    any(isfinite, e) || return Inf
    k = findfirst(==(loss), _BC_LOSS)
    k === nothing && error(chk_msg("m.bc_loss", loss))
    return SimLev.SLib.backcast_loss(Float64.(collect(e)), k)
end

"Grid-Search-Metriken (R: `.bc_metric_table`): bestes Gitterelement je Metrik (seit 1.6.7 im Kern)."
function _bc_metric_table(err_mat::AbstractMatrix, grid)
    b = SimLev.SLib.backcast_metric_table(err_mat)
    return RVector(Float64[Float64(grid[k]) for k in b]; names = _BC_METRIK)
end

struct _Prep
    data::RFrame
    n::Int
    dates::Vector{Float64}
    idx::Vector{Float64}
    prod::Vector{Float64}
    x::Vector{Float64}
    dd::Vector{Float64}
    leverage::Float64
    ter::Vector{Float64}
    rate::Vector{Float64}
    ter_cost::Vector{Float64}
    fin::Vector{Float64}
    sp_unit::Vector{Float64}
    dr_unit::Vector{Float64}
    handel::Vector{Bool}            # seit 1.6.7: Handelszeilen (alle Zeilen von data)
    n_voll::Int
    dates_voll::Vector{Float64}
    prod_voll::Vector{Float64}
end

"Überlappung, Komponenten und Hilfsgrößen vorbereiten (R: `.bc_prepare`)."
function _bc_prepare(data, product, index, ter, leverage, rate, fx, rate_lag,
                     ter_basis, rate_basis, accrual, index_fill, lag)
    data = DP._as_frame(data)
    data isa RFrame || chk_stop("c.m_bc_prepare")
    "date" in names(data) || chk_stop("c.m_bc_prepare_2")
    data = copy(data)
    dts = DP._to_date(data["date"], "'data\$date'")
    data["date"] = dts
    dd0 = DP._days(dts)
    any(isnan, dd0) && chk_stop("c.m_bc_prepare_3")
    any(i -> dd0[i+1] <= dd0[i], 1:length(dd0)-1) &&
        chk_stop("c.m_bc_prepare_4")
    for col in (product, index)
        String(col) in names(data) || chk_stop("c.m_bc_prepare_5", col)
    end
    lv = leverage isa RVector ? leverage.values : leverage
    (_isnumval(lv) && length(lv) == 1 && Float64(first(lv)) != 0) || chk_stop("c.m_bc_check_args")
    L = Float64(first(lv))
    nv = nrow(data)
    # seit 1.6.7: Rechnung nur auf den Handelszeilen (Index oder Produkt handelt; Kern trading_mask: Attribut filled der
    # Spalte, sonst Regel auto, Zeilen ohne Kurs zählen nicht); Kurse an Tagen ohne Handel gelten als fehlend, Kosten und
    # Zins laufen über die Kalendertage seit der letzten Handelszeile (R .bc_prepare)
    hI = Vector{Bool}(SimLev.Tactical._tac_handel(data, [String(index)], dd0))
    hP = Vector{Bool}(SimLev.Tactical._tac_handel(data, [String(product)], dd0))
    hd = hI .| hP
    z = findall(hd)
    idx = DP._as_numeric(data[String(index)])
    # seit 1.6.7 ohne Rückwärtsfüllen (vorher = false): vor dem ersten Datum bzw. Wert von fx, ter, rate kein Wert
    fx !== nothing && (idx = _bcs_rv(0, vcat(idx, _resolve_series(fx, data, "fx"; vorher = false)), [length(idx)], length(idx)))   # Index mal Wechselkurs
    prod_voll = _bcs_rv(1, DP._as_numeric(data[String(product)]))   # Kurse <= 0 als NA (seit 1.6.7 im Kern)
    ter_v = Float64.(_resolve_series(ter, data, "ter"; vorher = false))[z]
    rate_v = Float64.(_resolve_series(rate, data, "rate"; vorher = false))[z]
    idx = Float64.(idx)[z]
    idx[.!hI[z] .& .!isnan.(idx)] .= NA                          # nur Werte an Tagen ohne Handel (fehlende bleiben)
    prod = Float64.(prod_voll)[z]
    prod[.!hP[z] .& .!isnan.(prod)] .= NA
    any(isnan, idx) && (idx = _fill_na(idx, index_fill; keep_leading = true))
    any(v -> !isnan(v) && v <= 0, idx) && chk_stop("c.m_bc_prepare_6")
    n = length(z)
    rate_lag != 0 && (rate_v = _fill_na(_shift(rate_v, rate_lag), "locf"; keep_leading = true))
    # Index erst ab der ersten Zeile mit allen Angaben (ter, rate; davor NA, Startwert dort)
    k0 = findfirst(i -> !isnan(idx[i]) && !isnan(ter_v[i]) && !isnan(rate_v[i]), 1:n)
    idx = Float64.(idx)
    if k0 === nothing
        idx .= NA
    elseif k0 > 1
        idx[1:k0-1] .= NA
    end
    # seit 1.6.7 im Kern (sl_backcast_prep): Kalendertage, Indexrendite (um lag verschoben), TER linear bzw. geometrisch,
    # Finanzierung, Einheiten für spread und drag
    k = SimLev.SLib.backcast_prep(idx, dd0[z], Float64.(ter_v), Float64.(rate_v), L, accrual == "geometric", Float64(ter_basis),
                                  Float64(rate_basis), Int(lag))
    return _Prep(data, n, dd0[z], idx, prod, k.x, k.dd, L, ter_v, rate_v, k.ter_cost, k.fin, k.sp_unit, k.dr_unit,
                 hd, nv, dd0, Float64.(prod_voll))
end

_par(p, k) = Float64(p[k])

"Modellrenditen für einen Parametersatz (R: `.bc_model_returns`; seit 1.6.7 im Kern, dieselbe Formel wie die Zielfunktion)."
function _bc_model_returns(prep::_Prep, par, model, reg = nothing)
    p = Float64[_par(par, "drag"), _par(par, "spread"), _par(par, "beta")]
    model == "structural" &&
        return SimLev.SLib.backcast_mr(0, prep.x, prep.fin, prep.ter_cost, prep.leverage, nothing, prep.sp_unit, prep.dr_unit, p)
    if model == "linear"
        cf = _coef(reg)
        return SimLev.SLib.backcast_mr(1, prep.x, prep.dd, nothing, prep.leverage, Float64[cf[1], cf[2]], prep.sp_unit, prep.dr_unit, p)
    end
    base = fill(NA, prep.n)
    ok = findall(isfinite, prep.x)
    base[ok] .= SimLev.SLib.smspline_predict(reg["fit"], prep.x[ok])   # außerhalb linear fortgesetzt
    return SimLev.SLib.backcast_mr(2, nothing, base, nothing, prep.leverage, nothing, prep.sp_unit, prep.dr_unit, p)
end

_coef(reg) = (c = reg["coef"]; c isa RVector ? c.values : collect(Float64, c))

# Problem der Zielfunktion aus gegebenen Modellrenditen r[win] (Basis, ohne spread und drag)
function _bc_rprob(r, win, obs, objective, horizon, loss, hybrid_weight)
    rr = Float64[r[i] for i in win]; z = zeros(length(rr))
    o = objective == "level" ? 1 : objective == "return" ? 2 : 3
    h = horizon === nothing ? 1 : max(1, Int(trunc(horizon)))
    return (nothing, rr, nothing, 1.0, z, z, collect(obs.pos), Float64.(obs.logp), (o, loss, h), Float64(hybrid_weight))
end

"Abweichungsvektor(en) im Fit-Fenster (R: `.bc_errors`; seit 1.6.7 im Kern)."
function _bc_errors(r, win, obs, objective, horizon)
    e = SimLev.SLib.backcast_err(_bc_rprob(r, win, obs, objective, horizon, 1, 0.5), [0.0, 0.0, 1.0])
    objective == "level" && return e.level
    objective == "return" && return e.ret
    return (level = e.level, ret = e.ret)
end

"Daten der Zielfunktion für die C-Bibliothek (R: `.bc_cprob`)."
function _bc_cprob(prep, model, reg, rws, obs, objective, loss, horizon, hybrid_weight)
    if model == "structural"
        x = Float64.(prep.x[rws]); c1 = Float64.(prep.fin[rws]); c2 = Float64.(prep.ter_cost[rws])
    else
        x = nothing; c2 = nothing
        c1 = Float64.(_bc_model_returns(prep, RList("drag" => 0.0, "spread" => 0.0, "beta" => 1.0), model, reg)[rws])
    end
    return (x, c1, c2, Float64(prep.leverage), Float64.(prep.sp_unit[rws]), Float64.(prep.dr_unit[rws]), collect(obs.pos),
            Float64.(obs.logp), (findfirst(==(objective), ("level", "return", "hybrid")),
                                 findfirst(==(loss), ("rmse", "mse", "mae", "median", "max")), max(1, Int(trunc(horizon)))),
            Float64(hybrid_weight))
end

"Zielfunktion (R: `.bc_objective`; seit 1.6.7 im Kern, kompensierte Summen)."
function _bc_objective(r, win, obs, objective, horizon, loss, hybrid_weight)
    l = objective == "hybrid" ? 1 : findfirst(==(loss), _BC_LOSS)
    l === nothing && return _bc_loss(_bc_errors(r, win, obs, objective, horizon), loss)
    return SimLev.SLib.backcast_obj(_bc_rprob(r, win, obs, objective, horizon, l, hybrid_weight), [0.0, 0.0, 1.0], Int[])["value"]
end

"Kennzahlen Simulation vs. Produkt (R: `.bc_diagnostics`; seit 1.6.7 im Kern, Summenregeln von R)."
_bc_diagnostics(r, win, obs, dates) = _bc_diag_kern(r, win, obs, dates)[1]

"Diagnosen und Merker des Kerns (R `.bc_diag_kern`; seit 1.6.7 Bit 1 = R² unter der Hinweisschwelle)."
function _bc_diag_kern(r, win, obs, dates)
    pos = obs.pos
    m = length(pos)
    d_obs = Float64.(dates[win])[pos]
    k = SimLev.SLib.backcast_diag(Float64[r[i] for i in win], pos, obs.logp, d_obs)
    o = k.out
    (k.flags & 1) != 0 && @warn "the standard deviation is zero"   # wie cor() (Standardabweichung 0)
    out = RList()
    out["n_obs"] = m
    out["years"] = o[1]
    out["start"] = DP._date_of(d_obs[1])
    out["end"] = DP._date_of(d_obs[m])
    out["tracking_error"] = o[2]
    out["tracking_difference"] = o[3]
    out["cagr_sim"] = o[4]
    out["cagr_product"] = o[5]
    out["final_deviation"] = o[6]
    out["max_abs_deviation"] = o[7]
    out["rmse_level"] = o[8]
    c = o[9]
    out["correlation"] = c
    out["r_squared"] = _bcs_rv(2, [c], [m])[1]
    out["deviation"] = RFrame("date" => DP._as_dates(d_obs), "deviation" => k.rel)
    return out, Int(k.flags)
end

# ── Listen wie R (modifyList, benannte Listen) ─────────────────────────────

function _as_rlist(x)
    x === nothing && return RList()
    x isa RList && return copy(x)
    out = RList()
    if x isa Union{NamedTuple,AbstractDict}
        for (k, v) in pairs(x)
            out[String(string(k))] = v
        end
    elseif x isa AbstractVector{<:Pair} || x isa Tuple
        for p in x
            out[String(string(p.first))] = p.second
        end
    elseif x isa Pair
        out[String(string(x.first))] = x.second
    elseif x isa RVector && x.names !== nothing
        for (k, v) in zip(x.names, x.values)
            out[k] = v
        end
    else
        return nothing
    end
    return out
end

"`utils::modifyList` für flache Listen (`nothing` entfernt Einträge)."
function _modify_list(base, val)
    out = copy(base)
    for (k, v) in _as_rlist(val)
        v === nothing ? delete!(out, k) : (out[k] = v)
    end
    return out
end

# ═══════════════════════════════════════════════════════════════════════════
# Öffentliche Funktionen
# ═══════════════════════════════════════════════════════════════════════════

_default_grid() = _stats().seq_by(-3, 3, 0.005)   # seq(-3, 3, by = 0.005) (seit 1.6.7 über den Kern sl_r_seq_by)
_bounds0() = RList("drag" => [-10.0, 10.0], "spread" => [-5.0, 10.0], "beta" => [0.5, 1.5])

_as_chr_vec(x) = x === nothing ? String[] : x isa AbstractString ? [String(x)] : String[string(v) for v in x]

"""
    backcast_fit(data, product, index; ter = 0, leverage = 1, rate = nothing, fx = nothing,
                 model = "structural", fit = "drag", fixed = RList(), objective = "level",
                 loss = "rmse", horizon = 1, hybrid_weight = 0.5, lag = 0, rate_lag = 0,
                 start = nothing, end_ = nothing, method = "optimize", grid = nothing,
                 bounds = nothing, ter_basis = 365, rate_basis = 360, accrual = "linear",
                 index_fill = "locf", validate = true)

Backcast-Modell an ein Produkt anpassen.

Passt das Rückrechnungsmodell eines ETF/ETP (auch gehebelt oder invers) auf dem Zeitraum an, in dem sowohl das
Produkt als auch sein Basisindex vorliegen. Die freien Parameter werden so gewählt, dass die Abweichung
zwischen simuliertem und echtem Produkt minimal wird (täglich, kumuliert oder beides). Eingabe ist ein Tabelle
(RFrame) mit Datum, Produktkursen (vor der Auflegung `NA`) und Indexniveaus; das Ergebnis wird mit
`backcast()` in eine verlängerte Kursreihe umgerechnet.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date oder umwandelbar, streng aufsteigend, ohne Duplikate) sowie
  den Spalten für Produkt und Basisindex. Typisch ein Kalendertagsraster (wie in den Projekt-Skripten) oder
  Handelstage; Lücken im Produkt (Feiertage, Börsenschluss) sind erlaubt.
  Seit 1.7.0 rechnen Fit und Rückrechnung nur auf den Handelszeilen, an denen der Index oder das Produkt
  handelt (Attribut filled der Spalte, sonst Regel auto der Indikatoren; Zeilen ohne Kurs zählen nicht):
  fortgeschriebene Kurse zählen nicht als Beobachtung, Kosten, Zins und drag laufen über die Kalendertage seit
  der letzten Handelszeile, lag und rate_lag zählen Handelszeilen. Handelstagstabelle, Kalendertabelle mit
  oder ohne filled und Rohtabelle geben damit dieselben Ergebnisse.
- `product`: Spaltenname der Produkt-Kursreihe (NAV oder Börsenkurs; Niveaus, `NA` vor der Auflegung; Werte <=
  0 gelten als fehlend).
- `index`: Spaltenname der Basisindex-Reihe (Niveau > 0, nicht Rendite; Lücken werden nach `index_fill`
  gefüllt).
- `ter`: Laufende Kosten in Prozent p. a. (0.5 = 0,5 Prozent; Standard 0): Skalar, Vektor der Länge
  `nrow(data)`, Spaltenname, Tabelle (RFrame)(date, ter) (Stufenfunktion, gültig ab Datum) oder benannter
  Vektor mit Datumsnamen, z. B. `["2010-02-24" => 0.35, "2023-10-10" => 0.50]`.
  Seit 1.6.5 (für `ter`, `rate`, `fx` gleich): eine Spalte ohne einen Wert ist ein Fehler, eine Tabelle ohne
  Zeile ist ein Fehler.
  Seit 1.7.0 gilt jede dieser Angaben erst ab ihrem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis):
  davor rechnet die Rückrechnung nicht (Index und Ergebnis dort NA, das Fit-Fenster beginnt später); bis 1.6.6
  galt davor der erste Wert.
- `leverage`: Hebel L des Produkts relativ zum Index als Zahl ungleich 0 (Standard 1; z. B. 2, -1, -2). Ist
  der Index bereits ein Hebelindex (z. B. MSCI USA Leveraged 2x Daily), ist `leverage = 1` zu setzen.
- `rate`: Finanzierungszins in Prozent p. a. (Tagesgeld, z. B. ESTR, EONIA, SOFR, EFFR) in denselben Formen
  wie `ter`; `nothing` (Standard) = 0. Wirkt nur für `leverage != 1` (Faktor 1 - L).
- `fx`: Optional (Standard `nothing` = keine Umrechnung): Umrechnungsfaktor Indexwährung -> Produktwährung in
  denselben Formen wie `ter` (z. B. Spaltenname). Der Index wird mit `fx` multipliziert.
- `model`: `"structural"` (Standard, Hebel-/Kostenmodell oben), `"linear"` (Regression Produktrendite ~
  Indexrendite, Stambaugh- Backfill) oder `"spline"` (kubischer Glättungsspline nach Reinsch mit Knoten an
  allen Stützstellen und GCV-Wahl der Glättung, Ersatz für das GAM aus '01 Base Indices'; die Kurve weicht
  leicht von `smooth.spline()` ab, das bei vielen Punkten Knoten auswählt). Die Regressionsmodelle werden auf
  Renditen direkt aufeinanderfolgender Produktbeobachtungen geschätzt und eignen sich für Proxy-Rückrechnungen
  (z. B. MSCI USA aus S&P 500).
  Seit 1.7.0 gilt der Achsenabschnitt der linearen Regression je Kalendertag (r = a T + b x; bis 1.6.6 je
  Zeile). Beide Regressionsmodelle setzen den bedingten Erwartungswert ein: ihre Schwankung ist um den Faktor
  sqrt(R²) kleiner als die des Produkts; bei R² der Tagesrenditen unter 0,9 gibt es einen Hinweis
  (Reststreuung über backcast(residuals = "resample")).
- `fit`: Zeichenvektor der zu schätzenden Parameter (Standard `"drag"`): Teilmenge von `"drag"`
  (Restabweichung in Prozent p. a.), `"spread"` (Spread auf den finanzierten Anteil in Prozent p. a., nur für
  L != 1, sonst mit Warnung ignoriert) und `"beta"` (effektiver Hebel-Multiplikator, Faktor; nur
  Strukturmodell). `character(0)` schätzt nichts (reine Kostenrechnung).
  `drag` und `spread` wirken beide je Kalendertag und sind gemeinsam nicht bestimmbar: stehen beide in `fit`,
  wird seit 1.6.5 mit Warnung nur `drag` geschätzt (`spread` bleibt beim festen Wert aus `fixed`). Liegt ein
  Schätzwert an der Grenze von `bounds` bzw. auf dem ersten oder letzten Gitterpunkt, warnt die Funktion seit
  1.6.5; das Ergebnis enthält seit 1.6.5 `convergence` (0 = konvergiert).
  Seit 1.7.0 wird spread auch für 0 < leverage < 1 (m(L) = 0) nicht geschätzt (Warnung).
- `fixed`: Benannte Liste fester Parameterwerte, z. B. `(spread = 0.4,)`; nicht genannte Parameter: drag = 0,
  spread = 0 (Prozent p. a.), beta = 1. Die Werte dienen auch als Startwerte der Optimierung.
- `objective`: `"level"` (Standard; kumulierte Pfadabweichung der Log-Niveaus, wie im Skript '02 Funds Data';
  bestimmt die Tracking Difference), `"return"` (Log-Renditeabweichungen über `horizon` Beobachtungen;
  Tracking Error) oder `"hybrid"` (gewichtete Kombination beider RMS-Fehler).
  Hinweis: Renditen und `horizon` zählen Zeilen der Daten, bei Kalendertagsdaten also Kalendertage (Wochenenden mit Rendite 0); Handelstagsdaten bevorzugen.
- `loss`: Fehlermaß für "level" und "return": "rmse" (Standard), "mse", "mae", "median" (Median der Beträge)
  oder "max". Bei "hybrid" ohne Wirkung (immer RMS).
- `horizon`: Renditehorizont in Produktbeobachtungen für "return"/"hybrid" (ganze Zahl >= 1, Standard 1).
  Werte > 1 (z. B. 5) dämpfen asynchrone Schlusskurse (Xetra vs. US-Index).
  Seit 1.6.4 kleiner als die Zahl der Produktbeobachtungen im Fit-Fenster.
- `hybrid_weight`: Gewicht des Renditeterms bei "hybrid" als Anteil (0..1, Standard 0.5); der Niveauterm
  erhält 1 - `hybrid_weight`.
  Seit 1.7.0 zählen beide mittleren Quadrate in Einheiten der Wirkung von drag: der Niveaufehler geteilt durch
  das Mittel von ((t_j - t_1) / 36500)², der Renditefehler durch das Mittel von ((t_{j+h} - t_j) / 36500)²
  über die Beobachtungstage t_j. Das Gewicht wirkt damit wie ein Anteil zwischen den beiden reinen Lösungen
  (bis 1.6.6 überwog der Niveaufehler, die Lösung lag fast bei "level"); loss_value hat bei "hybrid" die
  Einheit Prozent p. a.
- `lag`: Verzögerung des Index gegenüber dem Produkt in Zeilen (ganzzahlig, Standard 0; bei k > 0 wird die
  Produktrendite in Zeile t mit der Indexrendite aus Zeile t - k modelliert) oder `"auto"` (Lag aus -2..2 mit
  der höchsten Korrelation, bei negativem Hebel der niedrigsten).
  Seit 1.6.4 mit Betrag kleiner als die Zeilenzahl von data.
  Ist bei "auto" keine der fünf Korrelationen bestimmbar (jede braucht mindestens 30 gemeinsame Renditen, keine konstante Reihe), meldet die Funktion das seit 1.6.4 (lag dann angeben).
- `rate_lag`: Verzögerung des Zinssatzes in Zeilen (Standard 0 = Satz des Tages t; k > 0 = Satz aus Zeile t -
  k).
- `start`, `end_`: Optionales Fit-Fenster, Beginn und Ende (in R `start`, `end`; Datum oder Zeichenkette
  "JJJJ-MM-TT", keine Zahl); `nothing` (Standard) = gesamte Überlappung. Mindestens 20 gemeinsame Beobachtungen.
- `method`: `"optimize"` (Standard; ein Parameter mit `stats::optimize()` (Brent), mehrere mit projiziertem
  BFGS (C-Bibliothek von SimLev) innerhalb von `bounds`) oder `"grid"` (Gittersuche für genau einen Parameter,
  wie im Skript).
- `grid`: Gitterwerte für `method = "grid"` in der Einheit des Parameters (drag, spread: Prozent p. a.; beta:
  Faktor); Standard `seq(-3, 3, by = 0.005)`.
- `bounds`: Benannte Liste von Suchintervallen `[unten, oben]` je Parameter für `method = "optimize"`, in der
  Einheit des Parameters; Standard `list(drag = [-10, 10], spread = [-5, 10], beta = [0.5, 1.5]`. Eine eigene
  Liste ergänzt die Standardliste: Nicht genannte Parameter behalten ihr Standardintervall (je Eintrag
  `[unten, oben]` mit unten < oben).
- `ter_basis`, `rate_basis`: Tagesbasis für TER (Standard 365) und für Zins und Spread (Standard 360,
  Act/360).
  Seit 1.6.4 Zahlen > 0.
- `accrual`: Abgrenzung der TER: `"linear"` (Standard, TER * T / 365, Fondsbuchhaltung) oder `"geometric"` ((1
  + TER)^(T/365) - 1, wie in den Skripten).
- `index_fill`: Füllmethode für Indexlücken: "locf" (Standard), "linear" oder "stine" (Stineman-Interpolation
  nach Stineman 1980, skaliert wie stinepack; eigene Umsetzung in der C-Bibliothek von SimLev). Führende
  Lücken bleiben `NA`.
- `validate`: Logisch (Standard `true`): Out-of-Sample-Prüfung (Fit auf der jüngeren Hälfte der
  Produktbeobachtungen, Test auf der älteren, also in Backcast-Richtung); erst ab 80 Beobachtungen.

# Rückgabe
Objekt der Klasse `SimLevBackcastFit`, eine Liste mit u. a.

- params: Liste `drag`, `spread` (Prozent p. a.) und `beta` (Faktor).
- fitted, model, objective, loss, loss_value, method, horizon, lag: Fit-Einstellungen, Wert der Zielfunktion
  und verwendeter Lag (Zeilen).
- diagnostics, diagnostics_unfitted: Kennzahlen Simulation vs. Produkt mit bzw. ohne gefittete Parameter:
  `n_obs`, `years`, `start`, `end`, `tracking_error` (Prozent p. a.), `tracking_difference` (Prozentpunkte p.
  a.), `cagr_sim`, `cagr_product`, `final_deviation`, `max_abs_deviation` (jeweils Prozent), `rmse_level`
  (RMSE der Log-Niveaus x 100), `correlation`, `r_squared` und `deviation` (Tabelle (RFrame) date, deviation =
  1 - Sim/Produkt als Anteil).
- grid, grid_metrics: Bei `method = "grid"`: Tabelle (RFrame) (value, loss) und bestes Gitterelement je
  Fehlermetrik, sonst `nothing`.
- validation: Out-of-Sample-Ergebnis (Zeiträume `train`, `test`, Parameter `par`, Testkennzahlen in Prozent)
  oder `nothing`.
- regression: Regressionsfit (nur "linear"/"spline"): `coef` (Achsenabschnitt, Steigung) bzw. `fit`
  (Splineobjekt der C-Bibliothek mit `x`, `y`, `gam`, `lambda`, `df`, `gcv`; kein `smooth.spline`-Objekt).
- inception, window: Erstes Produktdatum und Fit-Fenster.
- drag_per_day: Drag in Prozent je Kalendertag.
- call_args: Daten und Modellangaben für `backcast()`.

# Details
Strukturmodell (`model = "structural"`) je Zeile t mit Kalendertagen T_t seit der Vorzeile und Indexrendite
x_t: r_t = β L x_t + (1 - L) i_t T_t / B_r - TER_t T_t / B_T
- s m(L) T_t / B_r - drag T_t / 365 mit m(L) = max(L-1, 0) + max(-L, 0), B_r = `rate_basis`, B_T =
  `ter_basis`; i, TER, s und drag gehen als Prozent p. a. / 100 ein. Bei den Regressionsmodellen ersetzt die
  geschätzte Regression die ersten drei Terme (`ter` und `rate` gehen dann nicht ein); `spread` und `drag`
  werden zusätzlich abgezogen.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 3000
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["idx"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
r = [0; diff(d["idx"]) ./ d["idx"][1:end-1]]
etf = 50 .* cumprod(1 .+ 2 .* r .- 2 / 100 / 360 .- 0.6 / 100 / 365)
etf[1:1500] .= NaN                              # Produkt erst ab Tag 1501
d["etf"] = etf; d["rate"] = fill(2.0, n)
fit = backcast_fit(d, "etf", "idx"; ter = 0.5, leverage = 2, rate = "rate")
println(fit["params"]["drag"])                  # etwa 0.1 Prozent p. a.
```
"""
function backcast_fit(data, product, index; ter = 0, leverage = 1, rate = nothing, fx = nothing,
                      model = ("structural", "linear", "spline"), fit = "drag", fixed = RList(),
                      objective = ("level", "return", "hybrid"), loss = ("rmse", "mse", "mae", "median", "max"),
                      horizon = 1, hybrid_weight = 0.5, lag = 0, rate_lag = 0, start = nothing, end_ = nothing,
                      method = ("optimize", "grid"), grid = nothing, bounds = nothing, ter_basis = 365,
                      rate_basis = 360, accrual = ("linear", "geometric"), index_fill = ("locf", "linear", "stine"),
                      validate = true)
    model = DP._match_arg(model, ("structural", "linear", "spline"); fn = "backcast_fit", arg = "model")
    objective = DP._match_arg(objective, ("level", "return", "hybrid"); fn = "backcast_fit", arg = "objective")
    loss = DP._match_arg(loss, ("rmse", "mse", "mae", "median", "max"); fn = "backcast_fit", arg = "loss")
    method = DP._match_arg(method, ("optimize", "grid"); fn = "backcast_fit", arg = "method")
    accrual = DP._match_arg(accrual, ("linear", "geometric"); fn = "backcast_fit", arg = "accrual")
    index_fill = DP._match_arg(index_fill, ("locf", "linear", "stine"); fn = "backcast_fit", arg = "index_fill")
    fn = "backcast_fit"                                        # seit 1.6.4 vor der Rechnung
    _bc_check_args(fn, data, product, index, ter, leverage, rate, fx, rate_lag, ter_basis, rate_basis)
    data = SimLev.as_rframe(data)
    leverage = SimLev.chk_scalar(leverage isa RVector ? leverage.values : leverage)
    ter_basis = SimLev.chk_scalar(ter_basis); rate_basis = SimLev.chk_scalar(rate_basis); rate_lag = SimLev.chk_scalar(rate_lag)
    fit isa SimLev.RFmt.RFactor && SimLev.chk_stop("faktor", fn, "fit")
    _bc_check_par(fixed, fn, "fixed")
    horizon = _E()._e4_count(horizon, fn, "horizon")
    hybrid_weight = SimLev.chk_prob(hybrid_weight, fn, "hybrid_weight")
    lag = _bc_check_lag(lag, data, fn)
    start === nothing || (start = SimLev.chk_date1(start, fn, "start"))   # keine Zahl
    end_ === nothing || (end_ = SimLev.chk_date1(end_, fn, "end"))
    if grid !== nothing
        gv = grid isa Tuple ? collect(Any, grid) : grid
        (!(gv isa SimLev.RFmt.RFactor) && (_E()._e4_numscalar(gv) || (gv isa AbstractVector && !(gv isa AbstractMatrix) &&
            !isempty(gv) && all(_E()._e4_numscalar, gv))) && all(v -> isfinite(Float64(v)), gv isa AbstractVector ? gv : [gv])) ||
            SimLev.chk_stop("e2.zahlen_endlich", fn, "grid")
    end
    validate = SimLev.chk_bool1(validate, fn, "validate")::Bool
    grid = grid === nothing ? _default_grid() : Float64.(grid isa AbstractVector ? grid : grid isa Tuple ? collect(grid) : [grid])
    fit = unique(_as_chr_vec(fit))
    (!isempty(fit) && !all(f -> f in ("drag", "spread", "beta"), fit)) &&
        chk_stop("c.m_backcast_fit")
    bl = bounds === nothing ? RList() : _as_rlist(bounds)
    (bl === nothing || (length(bl) > 0 && !all(k -> k in ("drag", "spread", "beta"), keys(bl)))) &&
        chk_stop("c.m_backcast_fit_2")
    bounds = _modify_list(_bounds0(), bl)
    for (k, b) in bounds
        ok = _isnumval(b) && length(b) == 2 && !(b isa SimLev.RFmt.RFactor)
        bb = ok ? DP._as_numeric(b) : Float64[]
        ok = ok && all(isfinite, bb) && bb[1] < bb[2] && isfinite(bb[2] - bb[1])   # Breite endlich
        ok || chk_stop("c.m_backcast_fit_3", k)   # seit 1.6.4 ohne Wert, endlich
        bounds[k] = bb
    end
    # seit 1.6.7: Parametersatz im Kern (sl_backcast_fitset), Warnungen in derselben Reihenfolge
    PAR = ("drag", "spread", "beta")
    fs = SimLev.SLib.backcast_fitset(model == "structural" ? 0 : 1, Float64(leverage), Int[findfirst(==(f), PAR) for f in fit])
    for cd in fs.codes
        if cd == 4
            @warn chk_msg("c.m_backcast_fit_4")
        elseif cd == 5
            @warn chk_msg("c.m_backcast_fit_5", SimLev.RFmt.format(Float64(leverage)))
        else
            @warn SimLev.chk_msg("c.bc_kollinear", fn)   # seit 1.6.5: gemeinsam nicht bestimmbar, nur drag
        end
    end
    fit = String[PAR[i] for i in fs.fit]

    lag_auto = lag isa AbstractString && lag == "auto"
    rl = Int(trunc(rate_lag))
    prep = _bc_prepare(data, product, index, ter, leverage, rate, fx, rl, ter_basis, rate_basis,
                       accrual, index_fill, lag_auto ? 0 : Int(trunc(lag)))
    if lag_auto
        # seit 1.6.7 im Kern (sl_backcast_lag)
        lg = SimLev.SLib.backcast_lag(prep.x, prep.prod, prep.leverage)
        for z in lg.sd0
            z != 0 && @warn "the standard deviation is zero"   # wie cor() (Standardabweichung 0)
        end
        # keine Korrelation bestimmbar: seit 1.6.4 Meldung wie R und Python (bis 1.6.3 BoundsError)
        lg.code != 0 && SimLev.chk_stop("ut3.lag_auto", "backcast_fit")
        lag = lg.lag
        prep = _bc_prepare(data, product, index, ter, leverage, rate, fx, rl, ter_basis, rate_basis,
                           accrual, index_fill, Int(lag))
    end

    # Fit-Fenster: Überlappung Produkt & Index (seit 1.6.7 im Kern, sl_backcast_window)
    t0 = start === nothing ? NaN : Float64(DP._as_date_any(start)[1])
    t1 = end_ === nothing ? NaN : Float64(DP._as_date_any(end_)[1])
    wd = SimLev.SLib.backcast_window(prep.prod, prep.idx, prep.dates, t0, t1)
    wd.code != 0 && chk_stop("c.m_backcast_fit_6")
    w0, w1 = wd.w0, wd.w1
    win = collect(w0:w1)
    inception = DP._date_of(prep.dates[Int(_bcs_rv(4, prep.prod, Float64[], 1)[1])])

    make_obs(rws) = (k = SimLev.SLib.backcast_window(prep.prod, prep.idx, prep.dates, t0, t1, rws[1], rws[end]); (pos = k.pos, logp = k.logp))
    obs = (pos = wd.pos, logp = wd.logp)
    # seit 1.6.4: ohne Renditepaare wäre die Zielfunktion leer (bis 1.6.3 Ergebnis an der Suchgrenze)
    objective != "level" && horizon >= length(obs.pos) && SimLev.chk_stop("e4.horizont", fn, length(obs.pos))

    function fit_reg(rws)
        model == "structural" && return nothing
        # seit 1.6.7 im Kern; direkt aufeinanderfolgende Zeilen
        rp = SimLev.SLib.backcast_regpairs(prep.prod, prep.x, prep.dd, make_obs(rws).pos, rws[1])
        length(rp.y) < 20 && chk_stop("c.m_fit_reg")
        if model == "linear"
            # seit 1.6.7 Achsenabschnitt je Kalendertag: y = a dd + b x (bis 1.6.6 a je Zeile)
            X = hcat(rp.dd, rp.x)
            f = SimLev.SLib.lsfit(X, rp.y)                         # kleinste Quadrate
            return RList("coef" => SimLev.RVector(f["coefficients"]; names = ["x1", "x2"]))
        end
        fs = SimLev.SLib.smspline_fit(rp.x, rp.y)                 # Glättungsspline (Reinsch 1967, GCV)
        return RList("fit" => RList("x" => fs["x"], "y" => fs["y"], "gam" => fs["gam"], "lambda" => fs["lambda"],
                                    "df" => fs["df"], "gcv" => fs["gcv"]))
    end
    reg = fit_reg(win)
    fixed1 = _as_rlist(fixed)                                  # seit 1.6.4: Länge 1 wie Einzelwert
    for k in collect(keys(fixed1))
        fixed1[k] = SimLev.chk_scalar(fixed1[k])
    end
    par0 = _modify_list(RList("drag" => 0.0, "spread" => 0.0, "beta" => 1.0), fixed1)

    # seit 1.6.7 alle Suchwege im Kern mit der einen Zielfunktion (kompensierte Summen): ohne Parameter ein Zielwert,
    # Gitter (metrics = false in der Validierung nur die Zielwerte), ein Parameter Brent (tol 1e-8, danach ein weiterer
    # Zielwert wie optimize), mehrere projizierter BFGS (rmse, mse, hybrid analytisch, sonst zentrale Differenzen)
    function run_fit(rws, ob, rg; metrics::Bool = true)
        pb = _bc_cprob(prep, model, rg, rws, ob, objective, loss, horizon, hybrid_weight)
        p0 = Float64[_par(par0, "drag"), _par(par0, "spread"), _par(par0, "beta")]
        isempty(fit) && return (par = copy(par0), value = Float64(SimLev.SLib.backcast_obj(pb, p0, Int[])["value"]), grid = nothing,
                                metrics = nothing, rand = 0)
        fi = Int[findfirst(==(k), PAR) for k in fit]
        if method == "grid"
            length(fit) != 1 && chk_stop("c.m_run_fit")
            g = SimLev.SLib.backcast_grid(pb, p0, fi[1], grid, metrics)
            p = copy(par0); p[fit[1]] = grid[g.best]
            metrics || return (par = p, value = g.value, grid = nothing, metrics = nothing, rand = 0)
            return (par = p, value = g.value, grid = RFrame("value" => copy(grid), "loss" => g.vals),
                    metrics = RVector(Float64[grid[k] for k in g.metrics]; names = _BC_METRIK), rand = Int(g.rand))
        end
        if length(fit) == 1
            b = bounds[fit[1]]
            o = SimLev.SLib.backcast_fit1(pb, p0, fi[1], b[1], b[2], 1e-8)
            o.nbad > 0 && @warn "NA/Inf replaced by maximum positive value"
            p = copy(par0); p[fit[1]] = o.par
            return (par = p, value = o.value, grid = nothing, metrics = nothing, rand = Int(o.rand))
        end
        lo = Float64[bounds[k][1] for k in fit]; hi = Float64[bounds[k][2] for k in fit]
        o = SimLev.SLib.backcast_fit(pb, p0, fi, lo, hi; rand = true)
        p = copy(par0)
        for (k, t) in zip(fit, _getel(o, "par"))
            p[k] = Float64(t)
        end
        return (par = p, value = Float64(_getel(o, "value")), grid = nothing, metrics = nothing,
                convergence = Int(_getel(o, "convergence")), rand = Int(_getel(o, "rand")))
    end

    res = run_fit(win, obs, reg)
    # seit 1.6.5: Schätzwert an der Suchgrenze bzw. am Gitterrand und fehlende Konvergenz melden (Rand seit 1.6.7 aus
    # dem Kern)
    for (i, k) in enumerate(fit)
        if (res.rand >> (i - 1)) & 1 != 0
            @warn SimLev.chk_msg("c.bc_rand", fn, k, SimLev.RFmt.format(Float64(res.par[k]); digits = 6))
        end
    end
    conv = haskey(res, :convergence) ? res.convergence : 0
    conv != 0 && @warn SimLev.chk_msg("c.bc_konvergenz", fn, conv)
    r_all = _bc_model_returns(prep, res.par, model, reg)
    diag, dflags = _bc_diag_kern(r_all[win], 1:length(win), obs, prep.dates[win])
    # seit 1.6.7: Regressionsmodelle setzen den bedingten Erwartungswert ein; bei niedrigem R² ein Hinweis (Merker des Kerns)
    if model != "structural" && (dflags & 2) != 0
        r2 = Float64(diag["r_squared"])
        SimLev.Dependence.message(SimLev.chk_msg("c.bc_r2", fn, model, SimLev.RFmt.format(r2; digits = 3),
                                                 SimLev.RFmt.format(sqrt(r2); digits = 3)))
    end
    diag_naive = _bc_diagnostics(_bc_model_returns(prep, par0, model, reg)[win], 1:length(win), obs, prep.dates[win])

    oos = nothing
    if validate && length(obs.pos) >= 80
        cut_row = win[obs.pos[div(length(obs.pos), 2)]]
        tr_rows = collect(cut_row:w1); te_rows = collect(w0:cut_row)
        ob_tr = make_obs(tr_rows); ob_te = make_obs(te_rows)
        rg_tr = try
            fit_reg(tr_rows)
        catch e
            e isa ErrorException || rethrow()
            nothing
        end
        if model == "structural" || rg_tr !== nothing
            res_tr = run_fit(tr_rows, ob_tr, rg_tr; metrics = false)   # nur par
            d_te = _bc_diagnostics(_bc_model_returns(prep, res_tr.par, model, rg_tr)[te_rows],
                                   1:length(te_rows), ob_te, prep.dates[te_rows])
            d_te0 = _bc_diagnostics(_bc_model_returns(prep, par0, model, rg_tr)[te_rows],
                                    1:length(te_rows), ob_te, prep.dates[te_rows])
            oos = RList("train" => DP._as_dates([prep.dates[tr_rows[1]], prep.dates[w1]]),
                        "test" => DP._as_dates([prep.dates[w0], prep.dates[cut_row]]),
                        "par" => res_tr.par,
                        "test_rmse_level" => d_te["rmse_level"], "test_tracking_difference" => d_te["tracking_difference"],
                        "test_tracking_error" => d_te["tracking_error"],
                        "naive_rmse_level" => d_te0["rmse_level"],
                        "naive_tracking_difference" => d_te0["tracking_difference"])
        end
    end

    out = RList(; class = ["SimLevBackcastFit"])
    out["params"] = res.par
    out["fitted"] = fit
    out["model"] = model
    out["objective"] = objective
    out["loss"] = loss
    out["loss_value"] = res.value
    out["method"] = method
    out["horizon"] = horizon
    out["lag"] = Int(lag)
    out["diagnostics"] = diag
    out["diagnostics_unfitted"] = diag_naive
    out["grid"] = res.grid
    out["grid_metrics"] = res.metrics
    out["validation"] = oos
    out["convergence"] = conv                                  # seit 1.6.5
    out["regression"] = reg
    out["inception"] = inception
    out["window"] = DP._as_dates([prep.dates[w0], prep.dates[w1]])
    out["drag_per_day"] = _bcs_rv(3, [_par(res.par, "drag")])[1]   # seit 1.6.7 im Kern
    out["call_args"] = RList("data" => data, "product" => product, "index" => index, "ter" => ter,
                             "leverage" => leverage, "rate" => rate, "fx" => fx, "rate_lag" => rl,
                             "ter_basis" => ter_basis, "rate_basis" => rate_basis, "accrual" => accrual,
                             "index_fill" => index_fill)
    return out
end

"""
    backcast(fit = nothing; data = nothing, params = nothing, splice = "inception",
             fill = "locf", rebase = nothing, residuals = "none", seed = nothing, kwargs...)

Produkt-Kursreihe zurückrechnen und verketten.

Rechnet ein Produkt mit den Parametern aus `backcast_fit()` (oder fest vorgegebenen Parametern) über die
gesamte Indexhistorie und verkettet die Simulation renditebasiert (Chain-Linking) mit der echten Produktreihe
ab Auflegung. Es entsteht kein Sprung am Verkettungstag; ab dem Verkettungstag stimmt `value` (ohne `rebase`)
an allen Beobachtungstagen mit den echten Kursen überein. Das Ergebnis kann z. B. nach Umbenennen von `value`
als Kursspalte für `simulation()` dienen.

# Argumente
- `fit`: Ein `SimLevBackcastFit`-Objekt aus `backcast_fit()`. Alternativ `nothing` (Standard), dann werden
  `data`, `product`, `index` und die Modellangaben über `...` übergeben und `params` direkt verwendet (nur
  Strukturmodell).
- `data`: Bei `fit`: optional anderer Datensatz (z. B. längere Indexhistorie) mit denselben Spaltennamen;
  `nothing` (Standard) = Datensatz des Fits. Bei `fit = nothing` Pflicht (Format wie in `backcast_fit()`).
  Seit 1.7.0 rechnet die Rückrechnung nur auf den Handelszeilen (wie in backcast_fit()); Zeilen ohne Handel
  von Index und Produkt tragen den Vorwert (return 0, source "filled" nach dem Verkettungstag).
- `params`: Optional Liste mit `drag`, `spread` (Prozent p. a.) und/oder `beta` (Faktor). Überschreibt
  einzelne Parameter des Fits; ohne Fit gelten für fehlende Einträge drag = 0, spread = 0, beta = 1.
- `splice`: `"inception"` (Standard: echte Renditen ab dem ersten Produktkurs), `"none"` (reine Modellreihe)
  oder ein Datum: echte Renditen ab dem ersten Produktkurs an oder nach diesem Datum (Fehler, wenn danach kein
  Produktkurs vorliegt).
- `fill`: Füllmethode für Produktlücken nach der Verkettung: "locf" (Standard, wie die Engine), "linear",
  "stine" (Stineman, wie bei `index_fill`) oder "model" (Lückentage mit Modellrenditen, Endpunkte aus echten
  Kursen; erhält die echten Kurse an allen Beobachtungstagen).
- `rebase`: `nothing` (Standard; Produkteinheiten, echte Kurse bleiben erhalten) oder Startwert der Reihe am
  ersten Indextag, z. B. 100 (`value` und `model` werden skaliert, `product` nicht).
  Seit 1.6.4 eine Zahl > 0.
- `residuals`: "none" (Standard) oder "resample" (seit 1.7.0, nur mit fit): zu den Modellrenditen der
  Rückrechnungszeilen wird je Zeile ein Residuum addiert (Produkt- minus Modellrendite aufeinanderfolgender
  Handelszeilen im Fit-Fenster, gleichmäßig mit Zurücklegen gezogen); die Schwankung der Rückrechnung
  entspricht dann der des Produkts. model bleibt ohne Residuen.
- `seed`: Startwert der Ziehung der Residuen (nur mit residuals = "resample"); nothing = aus dem
  Zufallszustand der Sitzung (simlev_seed()).
- `kwargs...`: Bei `fit = nothing`: Argumente wie in `backcast_fit()` (`product`, `index` als Pflicht; `ter`
  (Standard 0), `leverage` (1), `rate` (`nothing` = 0), `fx`, `rate_lag`, `ter_basis`, `rate_basis`,
  `accrual`, `index_fill`, `lag`; `model` nur "structural").
  Seit 1.6.4 mit `fit` nicht erlaubt (die Angaben stammen aus dem Fit).

# Rückgabe
Tabelle (RFrame) der Klasse `["SimLevBackcast", "data.frame"]` mit einer Zeile je Zeile von `data`: `date`,
`value` (verkettete Reihe; `NA` vor dem ersten Indexwert), `return` (einfache Rendite von `value` als Anteil),
`model` (reine Modellreihe auf gleichem Niveau), `product` (Rohdaten) und `source` ("backcast", "product" oder
"filled"). Attribute `"fit"` (Fit-Objekt oder `nothing`), `"params"` (verwendete Parameter) und
`"splice_date"` (Verkettungsdatum oder `NA`).
Seit 1.6.5: an Produkttagen ist `value` genau der Produktkurs (bei `rebase` mal Faktor); beginnt der Index erst
nach dem Verkettungstag, gelten die echten Kurse ab der Verkettung (`model` dann ab dem ersten Tag mit Index und
Produkt); enden die Produktkurse vor dem Datenende, warnt die Funktion (die Zeilen danach sind fortgeschrieben,
`source = "filled"`).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1000
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["idx"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
etf = series_leverage(d, "idx"; leverage = 2, rate = 2, expense = 0.6)
etf[1:600] .= NaN                               # Produkt erst ab Tag 601
d["etf"] = etf
bc = backcast(; data = d, product = "etf", index = "idx", leverage = 2, rate = 2, ter = 0.6, rebase = 100)
println(count(==("product"), bc["source"]))
```
"""
function backcast(fit_pos = nothing; fit = fit_pos, data = nothing, params = nothing, splice = "inception",
                  fill = ("locf", "linear", "stine", "model"), rebase = nothing, residuals = ("none", "resample"),
                  seed = nothing, kwargs...)
    fill = DP._match_arg(fill, ("locf", "linear", "stine", "model"); fn = "backcast", arg = "fill")
    residuals = DP._match_arg(residuals, ("none", "resample"); fn = "backcast", arg = "residuals")
    fn = "backcast"                                            # seit 1.6.4 vor der Rechnung
    SimLev.chk_dots([String(k) for (k, _) in kwargs], ["product", "index", "ter", "leverage", "rate", "fx", "rate_lag",
                    "ter_basis", "rate_basis", "accrual", "index_fill", "lag", "model"], fn)
    fit === nothing || (fit isa RList && inherits(fit, "SimLevBackcastFit")) || chk_stop("c.m_backcast")
    SimLev.chk_df(data, fn, "data"; null_ok = true)
    _bc_check_par(params, fn, "params"; null_ok = true)
    splice = SimLev.chk_scalar(splice)
    splice isa Union{AbstractString,Date,DateTime} || SimLev.chk_stop("e4.splice", fn)
    rebase = SimLev.chk_num1(rebase, fn, "rebase"; lo = 0, lo_open = true, null_ok = true)
    data = SimLev.as_rframe(data)
    if fit === nothing
        dots = RList((String(k) => v for (k, v) in kwargs)...)
        data === nothing && chk_stop("c.m_backcast_2")
        a = _modify_list(RList("ter" => 0, "leverage" => 1, "rate" => nothing, "fx" => nothing, "rate_lag" => 0,
                               "ter_basis" => 365, "rate_basis" => 360, "accrual" => "linear",
                               "index_fill" => "locf"), dots)
        (get(a, "product", nothing) === nothing || get(a, "index", nothing) === nothing) &&
            chk_stop("c.m_backcast_3")
        a["data"] = data
        model = something(get(dots, "model", nothing), "structural")
        (model isa AbstractString && model == "structural") || chk_stop("c.m_backcast_4")
        _bc_check_args(fn, data, a["product"], a["index"], get(a, "ter", nothing), get(a, "leverage", nothing),
                       get(a, "rate", nothing), get(a, "fx", nothing), get(a, "rate_lag", nothing), get(a, "ter_basis", nothing),
                       get(a, "rate_basis", nothing))
        for k in ("leverage", "rate_lag", "ter_basis", "rate_basis", "accrual", "index_fill")
            a[k] = SimLev.chk_scalar(a[k])
        end
        SimLev.chk_choice(a["accrual"], fn, "accrual", ["linear", "geometric"])   # bis 1.6.3 unbekannte Werte still "linear"
        SimLev.chk_choice(a["index_fill"], fn, "index_fill", ["locf", "linear", "stine"])
        _bc_check_lag(something(get(dots, "lag", nothing), 0), data, fn; auto_ok = false)   # ohne Fit kein 'auto'
        reg = nothing
        par = _modify_list(RList("drag" => 0.0, "spread" => 0.0, "beta" => 1.0), params)
        lag = Int(trunc(something(get(dots, "lag", nothing), 0)))
    else
        (fit isa RList && inherits(fit, "SimLevBackcastFit")) || chk_stop("c.m_backcast")
        isempty(kwargs) || SimLev.chk_stop("e4.fit_angabe", fn, String(first(keys(kwargs))))
        a = copy(fit["call_args"])
        if data !== nothing
            a["data"] = data                                   # seit 1.6.4 wie im Fit geprüft
            _bc_check_args(fn, data, a["product"], a["index"], get(a, "ter", nothing), get(a, "leverage", nothing),
                           get(a, "rate", nothing), get(a, "fx", nothing), get(a, "rate_lag", nothing),
                           get(a, "ter_basis", nothing), get(a, "rate_basis", nothing))
        end
        model, reg, lag = fit["model"], fit["regression"], fit["lag"]
        par = _modify_list(fit["params"], params)
    end
    ga(k) = get(a, k, nothing)
    prep = _bc_prepare(a["data"], a["product"], a["index"], ga("ter"), ga("leverage"), ga("rate"), ga("fx"),
                       Int(trunc(something(ga("rate_lag"), 0))), ga("ter_basis"), ga("rate_basis"), ga("accrual"),
                       ga("index_fill"), lag)
    r_mod = _bc_model_returns(prep, par, model, reg)
    n = prep.n
    prod = prep.prod
    first_idx = findfirst(!isnan, prep.idx)
    first_idx === nothing && (1:first_idx)                     # ohne Indexwert wie bisher (MethodError)
    obs = findall(!isnan, prod)
    # Verkettungszeitpunkt (seit 1.6.7 im Kern, sl_backcast_k0)
    md, sday = if (splice isa AbstractString && splice == "none") || isempty(obs)
        0, NaN
    elseif splice isa AbstractString && splice == "inception"
        1, NaN
    else
        sd0 = DP._days(DP._to_date(splice, "splice"))
        (length(sd0) != 1 || isnan(sd0[1])) && chk_stop("c.m_backcast_5")
        2, Float64(sd0[1])
    end
    kk = SimLev.SLib.backcast_k0(prod, prep.dates, md, sday)
    kk.code != 0 && error(chk_msg("m.backcast", DP._date_str(prep.dates[kk.last_obs])))   # seit 1.6.4 ohne Eingabewert
    k0 = kk.k0
    # Verkettung im Kern (seit 1.6.7, sl_backcast_chain)
    # seit 1.6.7 Reststreuung auf Wunsch: Residuen (Produkt- minus Modellrendite) des Fit-Fensters, gleichmäßig mit
    # Zurücklegen gezogen (Hauptstrom von seed) und zur Modellrendite der Rückrechnungszeilen addiert (Kern; R backcast)
    resid = nothing
    if residuals == "resample"
        fit === nothing && SimLev.chk_stop("c.bc_resid_fit", fn)
        wv = DP._days(fit["window"])
        wd = SimLev.SLib.backcast_window(prod, prep.idx, prep.dates, Float64(wv[1]), Float64(wv[2]))
        w0, w1 = Int(wd.w0), Int(wd.w1)
        rz = SimLev.SLib.backcast_resid(prod, r_mod, max(w0, 1), max(w1, 1), k0)
        (w0 < 1 || rz.pool_n < 1) && SimLev.chk_stop("c.bc_resid_leer", fn)
        dr = SimLev.SLib.sample(rz.pool_n, rz.back_n; replace = true, stream = SimLev.SLib.main_stream(seed, fn))
        resid = SimLev.SLib.backcast_resid(prod, r_mod, w0, w1, k0, dr).out
    end
    # seit 1.6.7 auf den Handelszeilen; Zeilen ohne Handel tragen den Vorwert (Kern, handel)
    ch = SimLev.SLib.backcast_chain(prod, prep.idx, r_mod, k0, fill == "locf" ? 1 : fill == "linear" ? 3 : fill == "stine" ? 5 : 8,
                                    rebase === nothing ? NaN : Float64(rebase); handel = prep.handel, resid = resid)
    nv = prep.n_voll
    # seit 1.6.5: Produktkurse enden vor dem Datenende -> Warnung (R backcast)
    k0 > 0 && ch.last_obs < nv && @warn SimLev.chk_msg("c.bc_ende", fn, DP._date_str(prep.dates_voll[ch.last_obs]), nv - ch.last_obs)
    value, ret, model_v = ch.value, ch.ret, ch.model
    source = String[("backcast", "product", "filled")[c + 1] for c in ch.source]
    out = RFrame("date" => DP._as_dates(prep.dates_voll), "value" => value, "return" => ret, "model" => model_v,
                 "product" => prep.prod_voll, "source" => source; class = ["SimLevBackcast", "data.frame"])
    attrs(out)["fit"] = fit
    attrs(out)["params"] = par
    attrs(out)["splice_date"] = k0 > 0 ? DP._date_of(prep.dates[k0]) : missing
    return out
end

# ═══════════════════════════════════════════════════════════════════════════
# Methoden
# ═══════════════════════════════════════════════════════════════════════════

const _DLINE = "═"^62
const _SLINE = "─"^21

"Druckausgabe von `SimLevBackcastFit` (Text wie `print.SimLevBackcastFit`)."
function format_SimLevBackcastFit(x)
    sp = DP._sprintf
    d = x["diagnostics"]; d0 = x["diagnostics_unfitted"]
    io = IOBuffer()
    print(io, "\n", _DLINE, "\n", "                    SimLev Backcast-Fit                        \n", _DLINE, "\n\n")
    print(io, sp("  Modell:           %s (Ziel: %s, Verlust: %s, Methode: %s)\n", x["model"], x["objective"], x["loss"], x["method"]))
    print(io, sp("  Fit-Fenster:      %s bis %s (%d Beobachtungen, %.1f Jahre)\n",
                 DP._date_str(d["start"]), DP._date_str(d["end"]), d["n_obs"], d["years"]))
    lev = x["call_args"]["leverage"]
    print(io, sp("  Hebel / Lag:      %s / %d Zeilen\n", DP._fmt_num(lev isa AbstractVector ? first(lev) : lev), x["lag"]))
    print(io, "\n  Parameter\n  ", _SLINE, "\n")
    p = x["params"]
    mark(k) = k in x["fitted"] ? "(gefittet)" : "(fest)"
    x["model"] == "structural" && print(io, sp("  Beta:             %.5f %s\n", _par(p, "beta"), mark("beta")))
    Float64(first(lev)) != 1 && print(io, sp("  Spread:           %+.4f %% p. a. %s\n", _par(p, "spread"), mark("spread")))
    print(io, sp("  Drag:             %+.4f %% p. a. %s  (= %+.6f %% je Tag)\n", _par(p, "drag"), mark("drag"), x["drag_per_day"]))
    reg = get(x, "regression", nothing)
    if reg !== nothing && haskey(reg, "coef") && reg["coef"] !== nothing
        cf = _coef(reg)
        print(io, sp("  Regression:       a = %.3e je Kalendertag, b = %.5f\n", cf[1], cf[2]))
    end
    print(io, "\n  Abweichung Simulation vs. Produkt     ohne Fit     mit Fit\n  ", _SLINE, "\n")
    row(lbl, a, b, unit = "%") = print(io, sp("  %-34s %9.4f%s %9.4f%s\n", lbl, a, unit, b, unit))
    row("Tracking Error p. a.", d0["tracking_error"], d["tracking_error"])
    row("Tracking Difference p. a.", d0["tracking_difference"], d["tracking_difference"])
    row("Endabweichung kumuliert", d0["final_deviation"], d["final_deviation"])
    row("Max. Pfadabweichung", d0["max_abs_deviation"], d["max_abs_deviation"])
    row("RMSE Log-Niveau", d0["rmse_level"], d["rmse_level"])
    print(io, sp("  %-34s %10.4f  %10.4f\n", "Korrelation Tagesrenditen", d0["correlation"], d["correlation"]))
    v = x["validation"]
    if v !== nothing
        print(io, "\n  Out-of-Sample (Fit jüngere, Test ältere Hälfte)\n  ", _SLINE, "\n")
        te = DP._days(v["test"])
        print(io, sp("  Test-Zeitraum:    %s bis %s\n", DP._date_str(te[1]), DP._date_str(te[2])))
        print(io, sp("  RMSE Log-Niveau:  %.4f %% (ohne Fit: %.4f %%)\n", v["test_rmse_level"], v["naive_rmse_level"]))
        print(io, sp("  Tracking Diff.:   %+.4f %% p. a. (ohne Fit: %+.4f %%)\n",
                     v["test_tracking_difference"], v["naive_tracking_difference"]))
    end
    gm = x["grid_metrics"]
    if gm !== nothing
        print(io, "\n  Gittersuche: bestes Gitterelement je Metrik\n  ", _SLINE, "\n")
        for (k, val) in zip(gm.names, gm.values)
            print(io, sp("  %-26s %+.4f\n", k, val))
        end
    end
    print(io, "\n", _DLINE, "\n")
    return String(take!(io))
end

"`summary.SimLevBackcastFit`: druckt den Fit, liefert Parameter, Kennzahlen (ohne Pfad) und Validierung."
function summary_SimLevBackcastFit(object; io::IO = stdout)
    print(io, format_SimLevBackcastFit(object))
    diag = RList()
    for (k, v) in object["diagnostics"]
        k == "deviation" || (diag[k] = v)
    end
    return RList("params" => object["params"], "diagnostics" => diag, "validation" => object["validation"])
end

"Druckausgabe von `SimLevBackcast` (Kopfzeile und die ersten 6 Zeilen)."
function format_SimLevBackcast(x; kw...)
    val = x["value"]
    n_bc = count(i -> x["source"][i] == "backcast" && isfinite(val[i]), 1:nrow(x))
    dd = DP._days(x["date"])
    sd0 = get(attrs(x), "splice_date", missing)
    head = DP._sprintf("SimLev Backcast: %d Zeilen, %s bis %s; %d Backcast-Tage, Verkettung am %s\n",
                       nrow(x), DP._date_str(minimum(dd)), DP._date_str(maximum(dd)), n_bc,
                       sd0 === missing || sd0 === nothing ? "NA" : DP._date_str(sd0))
    h = rows(x, 1:min(6, nrow(x)))
    h.class = String[]
    h.attrs = Dict{String,Any}()
    return head * DP._chomp(SimLev.RFmt.print_data_frame(h; kw...))
end

"Registrierte Druckmethode (R `print.SimLevBackcast(x, ...)`)."
function _print_backcast(io::IO, x; kw...)
    print(io, format_SimLevBackcast(x; kw...))
    return nothing
end

# ── Grafiken (SVG ohne externe Pakete; Bausteine `_bc_*` in svg.jl) ───────────

"""
    plot_SimLevBackcastFit(x; file = nothing, width = 720, height = 360)

Pfadabweichung im Fit-Fenster (und Verlustkurve der Gittersuche) als SVG.
Liefert `(svg, data)`; `data`: `deviation` (`date`, `deviation` als Anteil,
gezeichnet in %) und mit Gittersuche `grid` (`value`, `loss`).
"""
function plot_SimLevBackcastFit(x; file = nothing, width = 720, height = 360)
    dev = x["diagnostics"]["deviation"]
    ng = x["grid"] === nothing ? 1 : 2
    data = SimLev.RList("deviation" => RFrame("date" => collect(dev["date"]), "deviation" => collect(Float64, dev["deviation"])))
    ng == 2 && (data["grid"] = RFrame("value" => Float64.(x["grid"]["value"]), "loss" => Float64.(x["grid"]["loss"])))
    svg = _bc_doc(width, height * ng) do io
        _bc_panel(io, [(DP._days(dev["date"]), dev["deviation"] .* 100, "#2C6E9B", 1)];
                  w = width, h = height, title = "Pfadabweichung im Fit-Fenster", xlab = "Datum",
                  ylab = "1 - Sim/Produkt (%)", hlines = [0.0], xdate = true)
        if ng == 2
            g = x["grid"]
            _bc_panel(io, [(Float64.(g["value"]), Float64.(g["loss"]), "#B5562B", 1)]; y0 = height, w = width, h = height,
                      title = "Gittersuche", xlab = DP._sprintf("%s (%% p. a.)", x["fitted"][1]), ylab = x["loss"],
                      vlines = [_par(x["params"], x["fitted"][1])])
        end
    end
    return (svg, data)
end

"""
    plot_SimLevBackcast(x; log = true, file = nothing, width = 720, height = 450)

Verkettete Reihe (Backcast/Produkt), Modellreihe und Verkettungsdatum als SVG.
Liefert `(svg, data)`; `data`: `backcast` (`date`, `value`, `model`, `source`
der gezeichneten Zeilen, d. h. mit endlichem `value`).
"""
function plot_SimLevBackcast(x; log = true, file = nothing, width = 720, height = 450)
    log = SimLev.chk_bool1(log, "plot.SimLevBackcast", "log")::Bool   # seit 1.6.4
    val = x["value"]; mdl = x["model"]
    d = DP._days(x["date"])
    ok = isfinite.(val)
    bc = [x["source"][i] == "backcast" && ok[i] for i in eachindex(val)]
    nb = [!bc[i] && ok[i] for i in eachindex(val)]
    sd0 = get(attrs(x), "splice_date", missing)
    vl = sd0 === missing || sd0 === nothing ? Float64[] : DP._days(sd0)
    data = SimLev.RList("backcast" => RFrame("date" => collect(x["date"])[ok], "value" => val[ok], "model" => mdl[ok],
                                            "source" => String[string(v) for v in x["source"][ok]]))
    svg = _bc_doc(width, height) do io
        _bc_panel(io, [(d[ok], mdl[ok], "#A6A6A6", 1), (d[bc], val[bc], "#B5562B", 1.2), (d[nb], val[nb], "#2C6E9B", 1.2)];
                  w = width, h = height, title = "Backcast und Produkt", xlab = "Datum",
                  ylab = log ? "Wert (log. Skala)" : "Wert", logy = log, vlines = vl, xdate = true,
                  legend = [("Backcast", "#B5562B"), ("Produkt", "#2C6E9B"), ("Modell durchgehend", "#A6A6A6")])
    end
    return (svg, data)
end

function __init__()
    register_print!("SimLevBackcastFit", (io, x) -> print(io, format_SimLevBackcastFit(x)))
    register_summary!("SimLevBackcastFit", (x, args...; kw...) -> summary_SimLevBackcastFit(x))
    register_plot!("SimLevBackcastFit", SimLev._plot_method(plot_SimLevBackcastFit, "SimLevBackcastFit"))
    register_print!("SimLevBackcast", _print_backcast)
    register_plot!("SimLevBackcast", SimLev._plot_method(plot_SimLevBackcast, "SimLevBackcast"))
end

end # module
