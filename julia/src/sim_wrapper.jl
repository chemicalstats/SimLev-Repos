# ─────────────────────────────────────────────────────────────────────────────
# Fonds-Wrapper (Gegenstück zu r/R/wra_wrapper.R): Anteilswert (NAV) aus einer
# inneren Strategie. Vorlage: python/simlev/_wra_wrapper.py.
#
#   wrapper_config(strategy; rebalance, costs, order_fee, volume)  → RList der Klasse SimLevWrapperConfig
#   asset_config(...; wrapper = wrapper_config(...))                Wrapper als ein Asset der Strategie
#   wrapper_nav(data, wrapper; splits)                              → RFrame der Klasse SimLevWrapperNav
#
# simulation() rechnet je Wrapper-Asset den Anteilswert (`_wrapper_nav_calc`) und hängt ihn als
# Kursspalte mit dem Asset-Namen an die Daten an (`_sim_check_inputs`, nach der Prüfung der
# Datumsspalte); danach ist das Asset ein gewöhnliches Asset ohne `wrapper`. Für die NAV-Spalte
# gibt es keine Splits (`cfg.no_split`).
#
# Rechenregeln (wörtlich wie im Kopf von r/R/wra_wrapper.R; Reihenfolge der Operationen wie dort):
#   1. Innere Bruttorechnung simulation(d, strategy; start_value = S, costs = sim_costs(order_fee),
#      rebalance, splits, tax = nothing, fractions = true), S = volume bzw. 100; d = Daten ab der
#      ersten Zeile mit mindestens einem inneren Kurs; G = worth an den NAV-Tagen (Datenzeilen, die
#      in result.filled nicht als aufgefüllt gelten).
#   2. Start U = 100, H = 100, G_prev = S, d_prev = erster Tag von d.
#   3. Je NAV-Tag: a = U * (G_t / G_prev); k = fee / 100 * dd / D (D = 366 im Schaltjahr von t);
#      fee_t = a * k; U = a - fee_t; acc_t = pf / 100 * max(0, U - H); nav_t = U - acc_t; am letzten
#      NAV-Tag eines Kalenderjahres (nicht am letzten insgesamt) paid_t = acc_t, U = nav_t,
#      H = max(H, U); gross_t = 100 * G_t / S; hwm_t = H.
#
# Paketzustand: Die gezahlten Ordergebühren (R: `.fee_env$paid`) hält Julia je Lauf im Feld
# `Run.fee_paid` (sim_simulation.jl), nicht im Paket; die innere Rechnung ist ein eigener Lauf und
# lässt den äußeren daher unverändert (nichts zu sichern). Meldungen der inneren Rechnung
# erscheinen als "Hinweis: <tag> (innere Rechnung): …" (`RParallel.with_message_stream`),
# Warnungen und Fehler als "<who> (innere Rechnung): …" (Logger `_WrapperWarnLogger`).
# ─────────────────────────────────────────────────────────────────────────────

# ── Meldungen und Warnungen der inneren Rechnung ──────────────────────────────

"Strom für Meldungen der inneren Rechnung: je Meldung (bis Zeilenende) mit Präfix an `target`."
mutable struct _WrapperMsgIO <: IO
    target::IO
    tag::String
    buf::Vector{UInt8}
    used::Bool          # seit 1.6.3: etwas geschrieben (dann merkt die Studie den Anteilswert nicht)
end
_WrapperMsgIO(target::IO, tag::String, buf::Vector{UInt8}) = _WrapperMsgIO(target, tag, buf, false)
function _wmsg_add!(s::_WrapperMsgIO, bytes)
    isempty(bytes) || (s.used = true)
    append!(s.buf, bytes)
    !isempty(s.buf) && s.buf[end] == UInt8('\n') && _wmsg_emit!(s)
    nothing
end
function _wmsg_emit!(s::_WrapperMsgIO)
    m = String(copy(s.buf)); empty!(s.buf)
    startswith(m, "Hinweis: ") && (m = m[length("Hinweis: ")+1:end])
    write(s.target, "Hinweis: $(s.tag) (innere Rechnung): $m")
    nothing
end
# ohne Kopie bzw. Vektor je Byte (seit 1.6.3): _wmsg_add! hängt an s.buf an
Base.unsafe_write(s::_WrapperMsgIO, p::Ptr{UInt8}, n::UInt) = (_wmsg_add!(s, unsafe_wrap(Array, p, n)); Int(n))
Base.write(s::_WrapperMsgIO, b::UInt8) = (_wmsg_add!(s, (b,)); 1)
Base.isopen(::_WrapperMsgIO) = true
Base.iswritable(::_WrapperMsgIO) = true
Base.flush(s::_WrapperMsgIO) = (isempty(s.buf) || _wmsg_emit!(s); flush(s.target); nothing)

"Logger der inneren Rechnung: Warnungen mit Präfix `who` an den äußeren Logger (R: `warning(…)` im Handler)."
struct _WrapperWarnLogger <: AbstractLogger
    parent::AbstractLogger
    who::String
    seen::Base.RefValue{Bool}   # seit 1.6.3: eine Meldung wurde angefragt (auch wenn der äußere Logger sie verwirft)
end
_WrapperWarnLogger(parent::AbstractLogger, who::String) = _WrapperWarnLogger(parent, who, Ref(false))
# Jede Anfrage kommt hier an (BelowMinLevel), damit `seen` sie zählt; durchgelassen wird wie vom äußeren Logger.
Base.CoreLogging.min_enabled_level(l::_WrapperWarnLogger) = Base.CoreLogging.BelowMinLevel
function Base.CoreLogging.shouldlog(l::_WrapperWarnLogger, level, args...)
    l.seen[] = true
    return level >= Base.CoreLogging.min_enabled_level(l.parent) && Base.CoreLogging.shouldlog(l.parent, level, args...)
end
Base.CoreLogging.catch_exceptions(l::_WrapperWarnLogger) = Base.CoreLogging.catch_exceptions(l.parent)
function Base.CoreLogging.handle_message(l::_WrapperWarnLogger, level, message, args...; kw...)
    msg = (level >= Base.CoreLogging.Warn && level < Base.CoreLogging.Error) ? "$(l.who) (innere Rechnung): $(message)" : message
    Base.CoreLogging.handle_message(l.parent, level, msg, args...; kw...)
end

_wrapper_errmsg(e) = e isa ErrorException ? e.msg : e isa KeyError ? string(e.key) :
                     hasproperty(e, :msg) ? string(getproperty(e, :msg)) : sprint(showerror, e)

# ── Anteilswert ───────────────────────────────────────────────────────────────

"Zeilen `i0:end` von `fr` (ohne Attribut filled)."
_frame_rows(fr::_Frame, i0::Int) = _Frame(copy(fr.names), Dict{String,AbstractVector}(nm => fr.cols[nm][i0:end] for nm in fr.names),
                                          copy(fr.kinds), nothing)

"""
    _wrapper_nav_calc(data::_Frame, wrapper, splits, tag, who)

Anteilswert eines Wrappers (R: `.wrapper_nav_calc`); Rechenregeln im Kopf der Datei. `data`: Spaltendaten
mit `date` (Tage, aufsteigend, ohne Doppelte) und den inneren Kursspalten (`filled_attr` geht an die innere
Rechnung); `splits`: `nothing` oder `split_rule()`; `tag`/`who`: Kennung für Meldungen bzw. Warnungen und
Fehler. Ergebnis: RFrame der Klasse `SimLevWrapperNav` mit Attributen `inner` und `wrapper`.
"""
_wrapper_nav_calc(data::_Frame, wrapper, splits, tag::String, who::String) =
    _wrapper_nav_calc_q(data, wrapper, splits, tag, who)[1]

"""Wie `_wrapper_nav_calc`, dazu ob die innere Rechnung ohne Meldung und ohne Warnung blieb: `(nav, still)`."""
function _wrapper_nav_calc_q(data::_Frame, wrapper, splits, tag::String, who::String)
    @nospecialize
    st = wrapper["strategy"]
    cols = _strategy_columns(st)
    miss = [c for c in cols if !haskey(data, c)]
    if !isempty(miss)
        error(chk_msg("m.wrapper_nav_calc", who, length(miss) == 1 ? "Kursspalte" : "Kursspalten", join(("'$m'" for m in miss), ", "), length(miss) == 1 ? "fehlt" : "fehlen", join((nm for nm in data.names if nm != "date"), ", ")))
    end
    n0 = _fnrow(data)
    has = falses(n0)
    for cc in cols
        has .|= .!_isna_vec(data.cols[cc])
    end
    any(has) || error(chk_msg("m.wrapper_nav_calc_2", who, join(cols, ", ")))
    r0 = findfirst(has)
    d = data
    if r0 > 1
        fa = data.filled_attr
        d = _frame_rows(data, r0)
        fa_m, fa_cols, fa_n = _filled_matrix(fa)
        if fa_m !== nothing && fa_n == n0
            sub = fa_m[r0:end, :]
            d.filled_attr = fa_cols === nothing ? Matrix{Bool}(sub) :
                            RFrame((String(c) => Vector{Bool}(sub[:, j]) for (j, c) in enumerate(fa_cols))...)
        end
    end
    S = wrapper["volume"] === nothing ? 100.0 : Float64(wrapper["volume"])
    # Ordergebühren: Zustand je Lauf (Run), die innere Rechnung ist ein eigener Lauf (siehe Kopf)
    msg = _WrapperMsgIO(SimLev.RParallel.r_stderr(), tag, UInt8[])
    wlog = _WrapperWarnLogger(current_logger(), who)
    res = try
        with_logger(wlog) do
            SimLev.RParallel.with_message_stream(msg) do
                try
                    simulation(d, st; start_value = S, costs = sim_costs(; order_fee = wrapper["order_fee"]),
                               rebalance = wrapper["rebalance"], splits = splits, tax = nothing, fractions = true)
                finally
                    flush(msg)
                end
            end
        end
    catch e
        e isa InterruptException && rethrow()
        error(chk_msg("m.wrapper_nav_calc_3", who, _wrapper_errmsg(e)))
    end
    # seit 1.6.5: Datumsumrechnung und Zeilenzuordnung in typisierten Hilfen (Funktionsgrenze), Zuordnung über
    # searchsortedfirst auf den aufsteigenden Tagen wie in Python (bis 1.6.4 Dict und Schleifen über untypisierte Spalten,
    # mehr Zeit als die innere Rechnung); gleiche Stellen
    rdays = _wn_days(res["dates"])
    rfilled = res["filled"]
    idx = _wn_index(rdays, d.cols["date"])
    idx = idx[.!rfilled[idx]]
    isempty(idx) && chk_stop("a.m_wrapper_nav_calc", who)
    day = rdays[idx]
    G = Float64.(res["worth"])[idx]
    yr = _wn_years(day)
    fee = Float64(wrapper["costs"]["fee"]); pf = Float64(wrapper["costs"]["performance_fee"])
    n = length(idx)
    # Tagesschleife im Kern (core/slk_sim_wrapper.h, wrapper_nav_core; bis 1.5.0 hier in Julia)
    nav = zeros(n); gross = zeros(n); fee_t = zeros(n); acc_t = zeros(n); paid_t = zeros(n); hwm = zeros(n)
    bad = Ref{Int64}(-1)
    dayf = Float64.(day); yri = Int64.(yr)
    CAbi.check(SLib.simlev_c_wrapper_nav(
                     n, G, dayf, length(dayf), yri, length(yri), fee, pf, Float64(S), Float64(rdays[1]), nav, gross,
                     fee_t, acc_t, paid_t, hwm, bad))
    if bad[] >= 0
        t = Int(bad[]) + 1
        G_prev = t == 1 ? Float64(S) : G[t-1]
        chk_stop("a.m_wrapper_nav_calc_2", who, fmt_date(day[t]), r_format1(G[t]), r_format1(G_prev))
    end
    out = RFrame("date" => _wn_dates(day), "nav" => nav, "gross" => gross, "fee" => fee_t,
                 "perf_fee" => acc_t, "perf_paid" => paid_t, "hwm" => hwm;
                 class = ["SimLevWrapperNav", "data.frame"], attrs = Dict{String,Any}("inner" => res, "wrapper" => wrapper))
    return out, !msg.used && !wlog.seen[]
end

# typisierte Hilfen von _wrapper_nav_calc_q (seit 1.6.5)
_wn_days(v) = _wn_days_t(collect(v))
_wn_days_t(v::Vector{Date}) = Int[to_days(z) for z in v]
_wn_days_t(v::AbstractVector) = Int[to_days(z) for z in v]
function _wn_index(rdays::Vector{Int}, dd::AbstractVector)
    n = length(rdays)
    sorted = all(i -> rdays[i+1] > rdays[i], 1:n-1)
    out = Vector{Int}(undef, length(dd))
    if sorted
        @inbounds for k in eachindex(dd)
            z = Int(dd[k])
            j = searchsortedfirst(rdays, z)
            if j > n || rdays[j] != z
                sorted = false
                break
            end
            out[k] = j
        end
        sorted && return out
    end
    pos = Dict{Int,Int}(z => i for (i, z) in enumerate(rdays))   # wie bis 1.6.4 (fehlender Tag: KeyError)
    return Int[pos[Int(z)] for z in dd]
end
_wn_years(day::Vector{Int}) = Int[year_of(z) for z in day]
_wn_dates(day::Vector{Int}) = Date[from_days(z) for z in day]

# Jede Zeilenauswahl (rows) ist eine gewöhnliche Tabelle ohne Klasse und Attribute (R: `[.SimLevWrapperNav`)
register_plain_rows!("SimLevWrapperNav")
