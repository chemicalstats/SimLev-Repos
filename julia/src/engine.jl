# ─────────────────────────────────────────────────────────────────────────────
# Backtest-Engine: simulation() mit Vorbereitung, Kern-Aufruf und Auswertung (Gegenstück zu r/R/simulation.R und python/simlev/engine.py)
#
# Die Struktur folgt den Phasen des R-Pakets (simulation.R, sim_base.R, sim_validate.R,
# sim_prepare.R, sim_engine.R, sim_evaluate.R), damit beide
# Implementierungen Zeile für Zeile vergleichbar bleiben und bitgleich rechnen:
#
#   1. _sim_check_inputs   Eingabeprüfung, Steuer- und Gebühreneinstellungen
#   2. _sim_prepare_data   Kalenderraster, LOCF; _sim_build_state (sim_mem);
#      _sim_build_calendar (Angaben der Termine, Ereignis-Spalte, Prüfungen)
#   3.-5. _sim_engine_input/_sim_engine_output! Termine, Tages-Flags und Startgewichte (core/prepare_core_impl.h; bis 1.3.0
#      _sim_build_calendar, _sim_init_weights!, _sim_build_schedule!), Tagesschleife und Abschluss des letzten
#      Jahres im gemeinsamen C++-Kern (core/engine_core_impl.h; bis 1.3.0 _sim_run_days! und _sim_close_years!)
#   6. _sim_evaluate (Kennzahlen im gemeinsamen Kern, core/evaluate_core_impl.h; früher _sim_returns,
#      _sim_risk_stats, _sim_undefined_metrics) und _sim_result (sim_evaluate.jl)
#
# Tagesindizes (`time`) sind wie in R 1-basiert. Hier stehen die Terminangaben, der
# Tarifweg (Prüfung, TariffEnv) und die Kennzahlen aus sim_base.R (Python: _sim_base.py); die
# Phasen in sim_*.jl.
# ─────────────────────────────────────────────────────────────────────────────

include("tax_tariff.jl")

"Sentinel für nicht angegebene Argumente (R: `missing(arg)`)."
struct _Unset end
const _UNSET = _Unset()
_val(x, d) = x isa _Unset ? d : x

"R `isTRUE()`."
_is_true(x) = x isa Bool && x
_is_num(x) = x isa Real && !(x isa Bool)

"`.n_tage()`: \"1 Tag\" bzw. \"n Tage\"."
function _n_tage(n)
    s = n isa AbstractString ? String(n) : string(Int(n))
    return s == "1" ? "1 Tag" : s * " Tage"
end

"Zahlenvektor aus Skalar/Folge (nothing, wenn nicht numerisch)."
function _num_vec(x)
    @nospecialize
    _is_num(x) && return Float64[Float64(x)]
    x isa RVector && (x = x.values)
    if x isa Union{AbstractVector,Tuple}
        vals = collect(Any, x)
        all(v -> _is_num(v) || v === nothing || v === missing, vals) || return nothing
        return Float64[_is_num(v) ? Float64(v) : NA for v in vals]
    end
    return nothing
end

# ═══════════════════════════════════════════════════════════════════════════
# Datumswerte
# ═══════════════════════════════════════════════════════════════════════════

"`as.Date(s, format = \"%Y-%m-%d\")` wie R's strptime (Ziffernfelder, Rest ignoriert; core/slc_rbase_date.cpp)."
_r_strptime_ymd(s::AbstractString) = _rb_strptime_ymd(s, '-')

"`as.Date(x)` für einen Wert (Text JJJJ-MM-TT bzw. JJJJ/MM/TT, Datum, Zahl); nothing = NA."
function _as_date(x)
    @nospecialize
    x === nothing && return nothing
    if x isa Union{AbstractVector,Tuple}
        length(x) == 1 || return nothing
        x = first(x)
    end
    if x isa AbstractString
        z = _r_strptime_ymd(x)
        if z === nothing && occursin(r"^\s*\d{1,4}/\d{1,2}/\d", x)
            z = _r_strptime_ymd(replace(x, "/" => "-"; count = 2))
        end
        return z
    end
    x isa Date && return to_days(x)
    x isa DateTime && return to_days(Date(x))
    if _is_num(x)
        isnan(Float64(x)) && return nothing
        return Int(floor(Float64(x)))
    end
    return nothing
end

function _date_or_fail(x)
    z = _as_date(x)
    z === nothing && error("character string is not in a standard unambiguous format")
    return z
end

# ═══════════════════════════════════════════════════════════════════════════
# Gebühren (R: .fee_env, .fee_spec; Gebühr je Order im Kern engine_core_impl.h)
# ═══════════════════════════════════════════════════════════════════════════

struct FeeSpec
    fixed::Float64
    percent::Float64
    min::Float64
    max::Float64
end

# fn, arg: Funktion und Argument für Meldungen (seit 1.6.4; bis dahin "order_fee/dca_fee" bzw. ganz ohne
# Funktionsnamen); doppelte Felder (Pair-Vektor) ein Fehler wie in R (bis dahin galt still das letzte)
function _fee_spec(x, fn::AbstractString, arg::AbstractString)
    @nospecialize
    x === nothing && return nothing
    _is_num(x) && (x = ["fixed" => x])
    _is_mapping(x) || chk_stop("ut1.gebuehr", fn, arg)
    ps = _kvpairs(x)
    !isempty(ps) && any(p -> isempty(p.first), ps) && chk_stop("e2.benannt", fn, arg)
    unk = [p.first for p in ps if !(p.first in ("fixed", "percent", "min", "max"))]
    isempty(unk) || chk_stop("ut1.gebuehr_feld", fn, unk[1], arg)
    length(unique(p.first for p in ps)) < length(ps) && chk_stop("e2.doppelt", fn, arg)
    d = Dict(ps)
    g(k, dflt) = (v = get(d, k, nothing); v === nothing ? dflt : Float64(v))
    s = FeeSpec(g("fixed", 0.0), g("percent", 0.0) / 100, g("min", 0.0), g("max", Inf))
    (s.fixed < 0 || s.percent < 0 || s.min < 0 || s.max < s.min) && chk_stop("ut1.gebuehr_negativ", fn, arg)
    (s.fixed == 0 && s.percent == 0 && s.min == 0) && return nothing
    return s
end

# ═══════════════════════════════════════════════════════════════════════════
# Termine und Flags
# ═══════════════════════════════════════════════════════════════════════════

# die Termine rechnet der Kern core/prepare_core_impl.h (dates_flags, Monatsarithmetik wie seq.Date)
const _Sched = Tuple{Vector{Int32},Float64,Vector{Float64},Vector{Int32}}

"""Angaben eines Terminplans für den Kern: (si, start, days, dcode) wie `.sched_spec` in R; den Schritt
liest R aus `"<span> months"` (`as.integer`), den Tag von `days` für anchor = "start" aus `as.Date("2000-1-<days>")`
(0 = NA). Ohne days sind days und dcode leer (si[6] = 0)."""
function _sched_spec(mode, span, unit, days, dates::Vector{Int}, value, anchor, start_date, skip_start)::_Sched
    @nospecialize
    if !_truthy_mode(mode) || unit === nothing || (value !== nothing && value <= 0)
        return (zeros(Int32, 7), 0.0, Float64[], Int32[])
    end
    span === nothing && (span = 1)
    unit = _match_arg(unit, ("month", "quarter", "year"))
    anchor = _match_arg(anchor, ("start", "end"))
    start = start_date === nothing ? minimum(dates) : _date_or_fail(start_date)
    dmax = maximum(dates)
    step = trunc(Int, parse(Float64, r_as_character(unit == "quarter" ? span * 3 : span)))
    sy, sm, _ = ymd(start)
    ty, tm, _ = ymd(dmax)
    first = days_from_civil(sy, unit == "year" ? 1 : sm, 1)
    on = 1
    if step < 1 || first > dmax   # wie seq(): Fehler, sonst höchstens first (= letzter Tag)
        sy == ty && (unit == "year" || sm == tm) ||
            error(step == 0 ? "invalid '(to - from)/by'" : "wrong sign in 'by' argument")
        on, step = Int(first == dmax), 1
    end
    dd = days === nothing ? Float64[] : _num_vec(days)
    dcode = Int32[(z = _r_strptime_ymd("2000-1-" * r_as_character(v)); z === nothing ? 0 : z - 10956) for v in dd]
    si = Int32[on, unit == "year", unit == "quarter", anchor == "end", skip_start == true, days !== nothing,
               min(step, typemax(Int32))]
    return (si, Float64(start), dd, dcode)
end

function _calculate_dates_flags(mode, span, unit, days, dates::Vector{Int}, value, anchor, start_date,
                                skip_start, liquidate)
    @nospecialize
    si, start, dd, dcode = _sched_spec(mode, span, unit, days, dates, value, anchor, start_date, skip_start)
    d = Float64.(dates)
    out = zeros(Int32, length(d))
    rc = ccall((:simlev_c_dates_flags, LIBSLC), Cint,
               (Int64, Ptr{Float64}, Ptr{Int32}, Float64, Int64, Ptr{Float64}, Ptr{Int32}, Int32, Ptr{Int32}),
               length(d), d, si, start, length(dd), dd, dcode, Int32(si[1] != 0 && liquidate == true), out)
    CAbi.check(rc)
    return BitVector(out .!= 0)
end
_truthy_mode(m) = m isa Bool ? m : (m isa Real ? m != 0 : false)

# ═══════════════════════════════════════════════════════════════════════════
# Lauf-Kontext (Gebühren, Ausgabe, Konfiguration)
# ═══════════════════════════════════════════════════════════════════════════

mutable struct TariffEnv
    tariff::Any
    zve_all::Union{Nothing,Float64}
    zve::Union{Nothing,Dict{String,Float64}}
    ks::Dict{String,Float64}
    church_k::Float64
    use_gp::Bool
    rows::Vector{RList}
end
TariffEnv() = TariffEnv(nothing, nothing, nothing, Dict{String,Float64}(), 0.0, false, RList[])

mutable struct Cfg
    tax_mode::String
    start_value::Float64
    marginal_tax_rate::Union{Nothing,Float64}
    effective_tax_rate::Float64
    soli_factor_income::Float64
    church_k::Float64
    tariff_env::Union{Nothing,TariffEnv}
    private_sale_threshold::Float64
    sparer_pauschbetrag::Float64
    use_sparer_pauschbetrag::Bool
    fractions::Bool
    fee_order::Union{Nothing,FeeSpec}
    fee_dca::Union{Nothing,FeeSpec}
    fees_on::Bool
    order_fee::Any
    dca_mode::Any
    dca_value::Any
    dca_days::Any
    balance_mode::Any
    balance_days::Any
    balance_thresh::Union{Nothing,Float64}
    balance_thresh_type::String
    base_rate::Any
    risk_free::Any
    harvest_mode::Any
    split_mode::Any
    event_col::Any
    pre_filled::BitVector
    strategy::Vector{Pair{String,Dict{String,Any}}}
    no_split::Vector{String}       # Fonds-Wrapper: Assets ohne Splits (Anteilswert)
    wrappers::Any                  # Fonds-Wrapper: RList der Anteilswerte (nur mit details = true), sonst nothing
    fee_cust::Union{Nothing,FeeSpec}   # seit 1.6.5: Depotgebühr (setzt _simulation_flat)
    dd_basis::Int                  # seit 1.6.7: Grundlage der Drawdowns (1 Depotwert, 2 twr_index; setzt _simulation_flat)
    # seit 1.6.7: Tage ohne eigenen Handel je Anlage (Zeilen x Anlagen; nach _sim_prepare_data auf dem Kalenderraster)
    # oder nothing (alle Anlagen handeln an jedem Handelstag des Depots)
    nohandel::Union{Nothing,Matrix{Bool}}
    cash_rate::Float64             # seit 1.6.7: Geldzins in Prozent p. a. (setzt _sim_phases12)
end

mutable struct Flags
    flag_date::Vector{Int}
    flag_filled::BitVector
    flag_assets::Vector{String}
    dca::_Sched                         # Terminplan Sparplan (_sched_spec)
    balance::_Sched                     # Terminplan Rebalancing
    flag_event::Union{Nothing,BitVector}   # event_col als TRUE/FALSE (ohne event_col nothing)
    event_replace::Bool
    flag_harvest::BitVector             # Freibetragstage (setzt _sim_engine_output! aus dem Kern)
    tax_regimes::Vector{String}         # Steuerregime je Asset (setzt _sim_engine_output!)
end

mutable struct Run
    cfg::Cfg
    fl::Flags
    details::Bool
    io::IO
    tax_unpaid_total::Float64
    fee_paid::Float64
end

@inline _cat(R::Run, s::AbstractString) = print(R.io, s)
_message(s::AbstractString) = println(SimLev.RParallel.r_stderr(), s)

# Tarifweg: die zvE-Prüfung steht seit 1.6.4 nur noch in sim_blocks.jl (_blk_check_taxable_income)

# ═══════════════════════════════════════════════════════════════════════════
# Kennzahlen
# ═══════════════════════════════════════════════════════════════════════════

# Warnungen von uniroot (Codes 1-3 der Auswertung, core/meldungen.tsv)
const _XIRR_WARN = (_MELD_EVAL_WARN["1"], _MELD_EVAL_WARN["2"], _MELD_EVAL_WARN["3"])

"`.xirr_rate()`: interner Zinsfuß p. a. (Brent über u = T log(1 + r)); im C++-Kern
(core/evaluate_core_impl.h, `simlev_c_xirr`), Warnungen von `uniroot` mit den Texten von R."
function xirr_rate(t::Union{Real,AbstractVector}, amount::Union{Real,AbstractVector}, end_value::Real, horizon::Real)
    tt = Float64[x for x in t]; aa = Float64[x for x in amount]
    length(tt) == length(aa) || throw(BoundsError(tt, length(aa)))
    v = Ref(0.0); nw = Ref{Int64}(0); w = zeros(Int32, 1100)
    rc = ccall((:simlev_c_xirr, LIBSLC), Cint,
               (Int64, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Ref{Float64}, Ptr{Int32}, Int64, Ref{Int64}),
               length(tt), tt, aa, Float64(end_value), Float64(horizon), v, w, length(w), nw)
    CAbi.check(rc)
    for i in 1:min(nw[], length(w))
        @warn _XIRR_WARN[w[i]]
    end
    return v[]
end

"""Schiefe und Kurtosis im Kern (seit 1.6.7: research_vec op 38, `sl_num_moments` in core/slc_num.h, dieselbe Rechnung
wie die Auswertung von simulation() und result_analysis(), seit 1.6.7 auch deren Rauschschwelle: eine Streuung im
Rundungsrauschen gilt als 0) -> (Schiefe, Kurtosis, NA-Merker je)."""
_skew_kurt(x::AbstractVector, na_rm::Bool, excess::Bool) =
    SimLev.SignalsCore.research_vec(38, collect(Float64, x), Float64[na_rm ? 1 : 0, excess ? 1 : 0, 1], 4)

"""Übrige Rechnungen der Engine-Schicht im Kern (seit 1.6.7, research_vec op 64; Arten in `core/research_core_impl.h`):
0 Zahlen des Steuerberichts, 1 `summary`, 2 offene Lots."""
_eng_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(64, Float64[Float64(v) for v in x],
                                                             Float64[art; Float64[Float64(p) for p in par]], nout)

"Stichproben-Schiefe wie `calculate_skewness(x, na.rm = TRUE)`."
function calculate_skewness(x::AbstractVector; na_rm::Bool = true)
    o = _skew_kurt(x, na_rm, true)
    return o[3] != 0 ? NA : o[1]
end

"Stichproben-Kurtosis wie `calculate_kurtosis(x, na.rm = TRUE, excess = TRUE)`."
function calculate_kurtosis(x::AbstractVector; na_rm::Bool = true, excess::Bool = true)
    o = _skew_kurt(x, na_rm, excess)
    return o[4] != 0 ? NA : o[2]
end

"`calculate_dates_flags()`: logischer Vektor der Termine (Sparplan, Rebalancing) zu `dates`."
function calculate_dates_flags(mode, span, unit, days, dates; value = nothing, anchor = ("start", "end"),
                               start_date = nothing, skip_start = false, liquidate = false)
    dates isa AbstractVector || (dates = [dates])   # ein Tag (R: Vektor der Länge 1)
    d = Int[x isa Date ? to_days(x) : Int(x) for x in dates]
    return _calculate_dates_flags(mode, span, unit, days, d, value, anchor, start_date, skip_start, liquidate)
end

include("sim_phases.jl")
include("sim_engine.jl")   # Tagesengine im C++-Kern
include("sim_evaluate.jl")
include("sim_blocks.jl")
include("sim_prepared.jl")  # Studienkern: vorbereiteter Kernlauf je Pfad (seit 1.6.5)
include("wrapper.jl")       # Fonds-Wrapper: Anteilswert über simulation()
