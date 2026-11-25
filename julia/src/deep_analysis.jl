# DeepAnalysis – Gegenstück zu r/R/deep_analysis.R und python/simlev/deep_analysis.py
#
# result_analysis() analysiert ein oder mehrere Ergebnisse von simulation()
# (oder beliebige Kursreihen) nachträglich: Benchmark-Kennzahlen (Alpha, Beta,
# Capture, Tracking Error, Information Ratio, M²), VaR/CVaR, Rendite- und
# Monatstabellen, Saisonalität, Drawdown-Tabelle, rollierende Kennzahlen und
# geldgewichtete Rendite (MWRR).
#
# Die Hilfen im ersten Abschnitt (Datum, Schlüssel, Statistik-/Formatierungs-
# aufrufe, SVG) nutzen auch Planning und AnalysisTests.
module DeepAnalysis

import ..SimLev
using ..SimLev: _match_arg, _which_min, _da_rv   # util.jl (seit 1.6.1 eine Fassung; _da_rv seit 1.6.7)
using ..SimLev: _AnaSvg, _MONATE_KURZ, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_ramp, _ana_rect,
                _ana_svg_done, _ana_text, _ana_year_ticks
using Dates

export result_analysis

const _NA = SimLev.NA
const _MONTH_ABB = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const _EPOCH = Date(1970, 1, 1)

# ═══════════════════════════════════════════════════════════════════════════
# Gemeinsame Hilfen (auch für Planning und AnalysisTests)
# ═══════════════════════════════════════════════════════════════════════════

"`message()`: Hinweis auf stderr."
_message(text::AbstractString) = (println(SimLev.RParallel.r_stderr(), text); nothing)

"R-Fehler (`stop(text)`)."
_stop(text::AbstractString) = error(text)

# ── Vektoren ────────────────────────────────────────────────────────────────

using ..SimLev: _isnum   # util.jl (seit 1.6.4 eine Fassung)
using ..SimLev: chk_fmt, chk_msg, chk_num1, chk_scalar, chk_stop   # pruefen.jl (seit 1.6.4)
const _isnum_el = _isnum
"Werte eines Vektors/Skalars als `Vector{Float64}` (missing/nothing → NA)."
_f64(x::Real) = [Float64(x)]
_f64(::Missing) = [_NA]
_f64(x::AbstractVector) = Float64[_f64el(e) for e in x]
_f64(x::Tuple) = Float64[_f64el(e) for e in x]
_f64el(e) = e === missing || e === nothing ? _NA : e isa Bool ? Float64(e) : Float64(e)
"Erstes Element (Skalar bleibt Skalar)."
_first(x) = x isa AbstractVector || x isa Tuple ? first(x) : x
"Zeichenketten eines (Vektor-)Ergebnisses."
_strs(x) = x isa AbstractString ? [String(x)] : String[String(e) for e in x]
_str1(x) = x isa AbstractString ? String(x) : String(first(x))

"`which(c(key[-1] != key[-length(key)], TRUE))` (1-basiert)."
function _last_of_key(key::AbstractVector)
    n = length(key)
    [i for i in 1:n if i == n || key[i+1] != key[i]]
end

"`match(a, b)` (1-basiert, 0 = kein Treffer)."
function _match(a, b)
    pos = Dict{eltype(b),Int}()
    for (i, v) in enumerate(b)
        haskey(pos, v) || (pos[v] = i)
    end
    Int[get(pos, v, 0) for v in a]
end

"R's `max()` für Doubles (NA vor NaN, erstes Maximum bei Gleichstand)."
function _rmax(x)
    s = -Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v > s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to max; returning -Inf"
    s
end
"R's `min()` für Doubles."
function _rmin(x)
    s = Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v < s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to min; returning Inf"
    s
end


"`mean(<logical>)` (Ganzzahlsumme / n in long double)."
_mean_lgl(b) = isempty(b) ? NaN : SimLev.r_mean_int(Int[x ? 1 : 0 for x in b])


# ── Datum ───────────────────────────────────────────────────────────────────

"Tage seit 1970 (Float64; missing/NA → NaN) aus Date, Zahl oder Vektor davon."
_day1(x::Date) = Float64(Dates.value(x - _EPOCH))
_day1(x::DateTime) = _day1(Date(x))
_day1(x::Real) = Float64(x)
_day1(::Missing) = NaN
_day1(::Nothing) = NaN
_days(x::AbstractVector) = Float64[_day1(e) for e in x]
_days(x) = [_day1(x)]
"Tage → Date-Vektor (NaN → missing)."
function _dates(d::AbstractVector)
    any(isnan, d) && return Union{Missing,Date}[isnan(v) ? missing : _EPOCH + Day(Int(v)) for v in d]
    Date[_EPOCH + Day(Int(v)) for v in d]
end
_date1(v::Real) = _EPOCH + Day(Int(v))

"`.to_date(x, what)` (Teil A) → Tage als Float64."
_to_date_days(x, what) = _days(SimLev.DataPrep._to_date(x, what))

"`format(<Date>)` eines Tages (NaN → \"NA\")."
_fmt_date1(day::Real) = isnan(day) ? "NA" : _fmt_ymd(_date1(day))
function _fmt_ymd(d::Date)
    y, m, dd = Dates.yearmonthday(d)
    string(y < 0 ? "-" * lpad(-y, 4, '0') : lpad(y, 4, '0'), "-", lpad(m, 2, '0'), "-", lpad(dd, 2, '0'))
end

"Schlüssel `format(date, \"%Y-%m\")` als Zahl Jahr*100+Monat."
_key_month(days) = Int[(d = _date1(v); Dates.year(d) * 100 + Dates.month(d)) for v in days]
"Schlüssel `format(date, \"%Y\")`."
_key_year(days) = Int[Dates.year(_date1(v)) for v in days]
# ── Argumente ───────────────────────────────────────────────────────────────

"Element eines Ergebnisobjekts (Feld oder Schlüssel; fehlt → nothing)."
function _rget(x, name::AbstractString, default = nothing)
    x === nothing && return default
    if x isa AbstractDict
        return haskey(x, name) ? x[name] : default
    elseif x isa NamedTuple
        return haskey(x, Symbol(name)) ? getfield(x, Symbol(name)) : default
    end
    s = Symbol(name)
    hasproperty(x, s) || return default
    v = try
        getproperty(x, s)
    catch
        return default
    end
    v
end

"""
Ergebnis ohne Element `filled` (wie `x\$filled <- NULL` in R, ältere Ergebnisse):
bei einer Liste wird das Element entfernt, bei einem Strukturtyp leer gesetzt.
"""
function _without_filled(x)
    if x isa SimLev.SimLevResult
        d = copy(getfield(x, :data)); delete!(d, "filled")
        return SimLev.SimLevResult(d, getfield(x, :trades))
    elseif x isa AbstractDict
        y = copy(x); delete!(y, "filled"); return y
    end
    T = typeof(x)
    vals = Any[f == :filled ? similar(getfield(x, f), 0) : getfield(x, f) for f in fieldnames(T)]
    T(vals...)
end

_is_result(x) = x isa SimLev.SimLevResult || (x isa SimLev.RList && "SimLevResult" in SimLev.r_class(x))
_is_frame(x) = x isa SimLev.RFrame || x isa NamedTuple ||
               ((x isa AbstractVector{<:Pair} || (x isa AbstractDict && !(x isa SimLev.RList))) && SimLev.as_rframe(x) isa SimLev.RFrame)
"data.frame aus natürlichen Julia-Formen (NamedTuple, Dict, Pair-Vektor; siehe `SimLev.as_rframe`)."
_as_frame(x::SimLev.RFrame) = x
_as_frame(x::NamedTuple) = SimLev.RFrame((String(k) => v for (k, v) in pairs(x))...)
_as_frame(x::Union{AbstractVector{<:Pair},AbstractDict}) = SimLev.as_rframe(x)

"`is.numeric()` einer data.frame-Spalte."
function _col_is_numeric(v)
    v isa AbstractVector || return _isnum_el(v)
    T = nonmissingtype(eltype(v))
    T <: Bool && return false
    T <: Real && return true
    T === Any || return false
    vals = [e for e in v if e !== missing && e !== nothing]
    !isempty(vals) && all(_isnum_el, vals)
end
"`as.numeric()` einer Spalte."
_as_numeric_col(v) = Float64[e === missing || e === nothing ? _NA : Float64(e) for e in v]

# ── Statistik / Formatierung (Infrastruktur) ────────────────────────────────

_vecf(x) = x isa AbstractArray ? Float64[Float64(e) for e in vec(collect(x isa SimLev.RVector ? x.values : x))] :
           x isa Real ? [Float64(x)] : _f64(collect(x))

"`stats::quantile(x, probs, names = FALSE)` (Typ 7)."
_quantile(x, probs) = _vecf(SimLev.RStats.quantile(collect(Float64, x), collect(Float64, probs); names = false))

"`sprintf(fmt, ...)` mit skalaren Argumenten (R-Regeln)."
_sp(fmt::AbstractString, args...) = _str1(SimLev.RFmt.r_sprintf(fmt, args...))
"`formatC(strs, width = w)` → zusammengefügt (gemeinsame Breite wie R)."
_fmtc_w(strs, w) = isempty(strs) ? "" : join(_strs(SimLev.RFmt.formatC(String[String(s) for s in strs]; width = w)))
"`format(x)` (R's Standardformat) als Zeichenketten."
_format(x) = _strs(SimLev.RFmt.r_format(x))
"`nchar(s)`."
_nchar(s::AbstractString) = length(s)
"Druckausgabe (Text von `print()`, RFmt.print_*) mit abschließendem Zeilenumbruch."
_print_txt(f::Function, args...; kw...) = String(f(args...; kw...)) * "\n"
"`print(<matrix>)`."
_print_matrix(io::IO, M) = print(io, _print_txt(SimLev.RFmt.print_matrix, M))
"`print(<data.frame>, row.names = FALSE)`."
_print_df(io::IO, df; row_names::Bool = true) = print(io, _print_txt(SimLev.RFmt.print_data_frame, df; row_names = row_names))
"`print(<named vector>)`."
_print_vector(io::IO, v) = print(io, _print_txt(SimLev.RFmt.print_vector, v))
"`round(x, digits)` elementweise (Matrix/Vektor/NamedMat)."
_rround(x::Real, d = 0) = Float64(SimLev.RFmt.r_round(Float64(x), d))
function _rround(M::SimLev.NamedMat, d = 0)
    SimLev.NamedMat(map(v -> _rround(v, d), M.data); rownames = M.rownames, colnames = M.colnames)
end
_rround(M::AbstractArray, d = 0) = map(v -> _rround(v, d), M)

# ═══════════════════════════════════════════════════════════════════════════
# Reihen aufbereiten
# ═══════════════════════════════════════════════════════════════════════════

"Aufbereitete Reihe (`.da_series`): Datum als Tage seit 1970."
mutable struct DASeries
    name::String
    date::Vector{Float64}
    value::Vector{Float64}
    filled::Vector{Bool}
    worth::Union{Nothing,Vector{Float64}}
    flows::Union{Nothing,Vector{Float64}}
    result::Any
    start_gross::Union{Nothing,Float64}
    defl::Union{Nothing,Vector{Float64}}
end

function _logical_or_false(e)
    (e === missing || e === nothing) && return false
    e isa Bool && return e
    e isa Real && return !isnan(Float64(e)) && e != 0
    false
end

"Eine Reihe für die Analyse aufbereiten (`.da_series`)."
function _da_series(x, name::AbstractString)
    name = String(name)
    if _is_result(x)
        ix = SimLev.Withdrawal.result_index(x)
        value = _f64(ix["value"]); n = length(value)
        fl0 = _rget(x, "filled")
        fl = if fl0 === nothing || !(fl0 isa AbstractVector) || length(fl0) != n
            fill(false, n)
        else
            Bool[_logical_or_false(e) for e in fl0]
        end
        inv = _rget(x, "invested")
        sg = inv === nothing ? nothing : (v = _f64(inv); isempty(v) ? nothing : v[1])
        return DASeries(name, _to_date_days(ix["date"], "'$name'"), value, fl, _f64(ix["worth"]), _f64(ix["flows"]),
                        x, sg, nothing)
    end
    if _is_frame(x)
        x = _as_frame(x)
        nms = names(x)
        if !("date" in nms)
            _stop(chk_msg("c.m_da_series", name, join(nms, ", "), length(nms) == 1 ? "; nur eine Spalte: Trennzeichen prüfen (Semikolon-Dateien mit Semikolon als Trennzeichen und Dezimalkomma einlesen)" : ""))   # seit 1.6.5 sprachneutral
        end
        vc = if "value" in nms
            "value"
        else
            txt = _strs(SimLev.DataPrep._num_text_cols(x, "date"))
            isempty(txt) || SimLev.DataPrep._num_text_stop(x, txt, name)
            num = [k for k in nms if _col_is_numeric(x[k]) && k != "date"]
            isempty(num) && _stop(chk_msg("c.m_da_series_2", name))
            length(num) > 1 && _message(_sp("Hinweis: '%s': Wertspalte '%s' verwendet (weitere numerische Spalten: %s).",
                                            name, num[1], join(num[2:end], ", ")))
            num[1]
        end
        col = x[vc]
        col isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", "result_analysis", vc)   # wie R und Python; seit 1.6.4
        if !_col_is_numeric(col)
            sub = SimLev.RFrame(vc => col)
            isempty(_strs(SimLev.DataPrep._num_text_cols(sub))) || SimLev.DataPrep._num_text_stop(x, [vc], name)
            _stop(chk_msg("c.m_da_series_3", name, vc))   # seit 1.6.4 ohne Klasse
        end
        v = _as_numeric_col(col)
        x["date"] isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", "result_analysis", "date")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
        d = _to_date_days(x["date"], "'$name': Spalte 'date'")
        fm = get(SimLev.attrs(x), "filled", nothing)
        fl = fill(false, length(v))
        if fm isa SimLev.RFrame && SimLev.nrow(fm) == length(v)        # series_align(): Bool-Spalten als RFrame
            fn = names(fm)
            j = vc in fn ? vc : length(fn) == 1 ? fn[1] : nothing
            j === nothing || (fl = Bool[e === true for e in fm[j]])
        elseif fm isa AbstractMatrix && size(fm, 1) == length(v)
            cn = fm isa SimLev.NamedMat ? fm.colnames : nothing
            j = cn !== nothing && vc in cn ? findfirst(==(vc), cn) : size(fm, 2) == 1 ? 1 : nothing
            j === nothing || (fl = Bool[fm[i, j] === true for i in 1:size(fm, 1)])
        end
        # seit 1.6.7 Zeilenauswahl im Kern (sl_da_reihe): Zeilen ohne Datum weg, stabil nach Datum sortiert, je Datum der
        # letzte vorhandene Wert (seit 1.6.5), führende und nachlaufende NA weg
        rows, n_ohne, n_dopp, code = SimLev.SLib.da_reihe(Vector{Float64}(d), Vector{Float64}(v))
        n_ohne > 0 && _message(chk_msg("c.da_ohne_datum", name, n_ohne))   # seit 1.6.5: Hinweis auf Zeilen ohne Datum
        n_dopp > 0 && _message(_sp("Hinweis: '%s' hat %d doppelte Daten; der letzte Wert je Datum wird verwendet.", name, n_dopp))
        code == 1 && _stop(chk_msg("c.m_da_series_4", name, vc))
        d = d[rows]; v = v[rows]; fl = fl[rows]
        # innere Lücken: als aufgefüllt markiert (seit 1.6.7 über die Kernstelle der Handelstage: Zeilen mit Wert, ohne
        # aufgefüllte Tage), LOCF
        IN = SimLev.Indicators
        hm, _, _ = IN._mask(Vector{Float64}(v), fl, nothing, IN._MASK["filled"], IN._HANDEL["wert"])
        fl = Bool[e == 0 for e in hm]
        any(isnan, v) && (v = _f64(SimLev.Backcast._fill_na(v, "locf")))
        bad = findall(e -> !isfinite(e) || e <= 0, v)
        if !isempty(bad)
            _stop(chk_msg("m.da_series", name, vc, length(bad), _fmt_date1(d[bad[1]])))   # seit 1.6.4 ohne den Wert
        end
        length(v) < 2 && _stop(chk_msg("c.m_da_series_5", name))
        return DASeries(name, d, v, collect(Bool, fl), nothing, nothing, nothing, nothing, nothing)
    end
    _stop(chk_msg("c.m_da_series_6", name))
end

"Warnungen „NaNs produced“ von log1p(rate / 100) und log(defl) aus den Zählern des Kerns (seit 1.6.7)."
function _da_nan_warn(nn)
    nn[1] > 0 && @warn "NaNs produced"
    nn[2] > 0 && @warn "NaNs produced"
    nothing
end

"""
Risikoloser Zins je ausgewerteter Rendite (`.da_rf`); `kk` 1-basiert. Seit 1.6.7 im Kern (`sl_da_rf`).
Liefert `RList(r, ann, cum)`.
"""
function _da_rf(date, rate, kk, defl = nothing)
    date = date isa AbstractVector{Float64} ? Vector{Float64}(date) : _days(date)
    kk = Int32[Int32(k) for k in (kk isa AbstractVector ? kk : [kk])]
    r, ann, L, nn = SimLev.SLib.da_rf(date, _f64(rate), kk, defl === nothing ? nothing : _f64(defl))
    _da_nan_warn(nn)
    SimLev.RList("r" => r, "ann" => ann, "cum" => L)
end

"Reihe deflationieren (Kaufkraft des Startdatums), `.da_deflate`."
function _da_deflate(s::DASeries, inflation)
    d = s.date
    infl1 = inflation isa Real && !(inflation isa Bool) ? Float64(inflation) :
            (inflation isa AbstractVector && !(inflation isa SimLev.RVector && inflation.names !== nothing) &&
             length(inflation) == 1 && _isnum_el(inflation[1])) ? Float64(inflation[1]) : nothing
    cpi = if infl1 !== nothing
        Float64[]
    else
        dd = _dates(d)
        _f64(SimLev.DataPrep._cpi_level(inflation, SimLev.RFrame("date" => dd), dd, "inflation"))
    end
    # seit 1.6.7 im Kern (research_vec op 59 Art 0): Faktor (1 + inflation / 100)^(Tage / 365.25) bzw. Preisindex /
    # erster Stand, Wert, Depotwert und Zahlungen in Kaufkraft des Startdatums; NA im Preisindex mit erster Zeile mit Wert
    w = s.worth === nothing ? Float64[] : _f64(s.worth)
    fl = s.flows === nothing ? Float64[] : _f64(s.flows)
    n, nw, nf = length(d), length(w), length(fl)
    z = _da_rv(0, vcat(Vector{Float64}(d), cpi, _f64(s.value), w, fl), [n, length(cpi), nw, nf, infl1 === nothing ? 0.0 : infl1],
               2 + 2 * n + nw + nf)
    if z[1] == 1
        k = Int(z[2])
        _stop(chk_msg("m.da_deflate", k == 0 ? "NA" : _fmt_date1(d[k]), s.name, _fmt_date1(d[1])))
    end
    z = z[3:end]
    DASeries(s.name, s.date, z[n+1:2n], s.filled, s.worth === nothing ? nothing : z[2n+1:2n+nw],
             s.flows === nothing ? nothing : z[2n+nw+1:end], s.result, s.start_gross, z[1:n])
end

"Wertreihe auf Perioden-Endwerte reduzieren (letzter verfügbarer Tag); seit 1.6.7 Periodenenden im Kern (`sl_da_periods`)."
function _da_period_values(date::AbstractVector{Float64}, value::AbstractVector, unit::AbstractString)
    last, _ = SimLev.SLib.da_periods(Vector{Float64}(date), _f64(value), unit)
    dl = date[last]
    key = unit == "month" ? _key_month(dl) : _key_year(dl)
    (key = key, date = dl, value = Float64.(value[last]), start_value = Float64(value[1]),
     start_date = date[1])
end
"Quotient - 1 aufeinanderfolgender Werte (auch analysis_tests.jl; seit 1.6.7 im Kern, op 59 Art 9)."
_ratio_m1(v) = _da_rv(9, v, Float64[], max(length(v) - 1, 0))

"Interne-Zinsfuß-Rendite (MWRR, p. a.) eines Ergebnisses (`.da_mwrr`)."
function _da_mwrr(s::DASeries)
    s.worth === nothing && return _NA
    w = s.worth; n = length(w)
    n < 2 && return _NA
    fl = s.flows === nothing ? Float64[] : _f64(s.flows)
    start = s.start_gross !== nothing ? s.start_gross : w[1]   # Start brutto wie cagr der Engine
    # seit 1.6.7 im Kern (research_vec op 59 Art 1): Jahre seit Beginn (Kalendertage / 365,25), Zahlungen nach dem
    # Starttag (NA wie 0); ohne sie _cagr_q(Endwert / start, horizon), wenn start > 0, horizon > 0 und Endwert >= 0 (seit
    # 1.6.5 Startbetrag brutto; eine fehlende Angabe: seit 1.6.7 Paketmeldung mwrr_na), sonst die Eingaben von _xirr_rate
    z = _da_rv(1, vcat(Vector{Float64}(s.date), _f64(w), fl), [n, length(fl), Float64(start)], 5 + 2 * n)
    z[1] == 3 && chk_stop("mwrr_na")
    z[1] < 2 && return z[2]
    m = Int(z[5])
    Float64(_xirr_rate(z[6:5+m], z[6+n:5+n+m], z[4], z[3]))
end
"`.xirr_rate()` der Engine (J-ENG: `SimLev.xirr_rate`, früher `_xirr_rate`)."
_xirr_rate(t, amount, end_value, horizon) =
    SimLev.xirr_rate(t, amount, end_value, horizon)

"Drawdown-Episoden (`.da_drawdowns`), nach Tiefe sortiert; seit 1.6.7 im Kern (`sl_da_drawdowns`, Tiefe (Hoch - Wert) / Hoch)."
function _da_drawdowns(date, value, top = 10)
    date = date isa AbstractVector{Float64} ? Vector{Float64}(date) : _days(date)
    ro, depth, dy = SimLev.SLib.da_drawdowns(date, _f64(value))
    if isempty(depth)
        return SimLev.RFrame("start" => Date[], "trough" => Date[], "end" => Date[], "depth" => Float64[],
                             "days_to_trough" => Float64[], "days_to_recover" => Float64[], "days_total" => Float64[])
    end
    m = Int(min(top, length(depth))); o = 1:max(0, m)
    endv = Float64[ro[i, 3] > 0 ? date[ro[i, 3]] : NaN for i in o]
    SimLev.RFrame("start" => _dates(date[ro[o, 1]]), "trough" => _dates(date[ro[o, 2]]), "end" => _dates(endv),
                  "depth" => depth[o], "days_to_trough" => dy[o, 1], "days_to_recover" => dy[o, 2], "days_total" => dy[o, 3])
end

"Alle Zahlen eines Werts aus dem Ergebnis (Vektor, benannte Liste, Skalar; `nothing` leer) als ein Vektor."
function _vals_any(v)
    v === nothing && return Float64[]
    v isa Real && return Float64[v]
    v isa AbstractDict && return reduce(vcat, [_vals_any(e) for e in values(v)]; init = Float64[])
    _f64(collect(v))
end

const _DA_KZ = String["start_value", "end_value", "years", "total_return", "cagr", "volatility", "sharpe", "sortino",
                      "calmar", "max_drawdown", "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days",
                      "recovery_factor", "required_to_recover", "skewness", "excess_kurtosis", "best_day", "worst_day",
                      "best_month", "worst_month", "best_year", "worst_year", "positive_months", "avg_gain", "avg_loss",
                      "gain_loss_ratio"]

"""Kennzahlen einer Reihe (`.da_metrics`): (Namen, Werte). Seit 1.6.7 im Kern (`sl_da_metrics` mit den Kennzahlformeln
von simulation(), core/slc_num.h); `dd_memo` (bis 1.6.6 Merker der Drawdown-Tabelle) wird nicht mehr gefüllt."""
function _da_metrics(s::DASeries, rate, ppy, var_levels, dd_memo = nothing)
    hd = Cint[f ? 0 : 1 for f in s.filled]; hd[1] = 1
    # seit 1.6.5: bei einem Ergebnis von simulation() Bezug auf den Indexstand vor den
    # Kaufkosten des Starttags (Basis 100 von result_index(), wie ttwror bzw. cagr der Engine); bis dahin val[1]
    b0 = s.result !== nothing ? 100.0 : Float64(s.value[1])
    lev = Float64[Float64(a) for a in var_levels]
    o, _, rw = SimLev.SLib.da_metrics(Vector{Float64}(s.date), Vector{Float64}(s.value), hd, _f64(rate),
                                      s.defl === nothing ? nothing : Vector{Float64}(s.defl), b0, Float64(ppy), lev)
    _da_nan_warn(rw[4:5])
    nm = vcat(_DA_KZ[1:5], "mwrr", _DA_KZ[6:end])
    vals = vcat(o[1:5], _da_mwrr(s), o[6:28])
    nl = length(lev)
    lab = String[_sp("%g", 100 * a) for a in var_levels]
    for (j, pre) in enumerate(("var_daily_", "cvar_daily_", "var_monthly_", "cvar_monthly_"))
        for (l, lb) in enumerate(lab)
            push!(nm, pre * lb); push!(vals, o[28 + (j - 1) * nl + l])
        end
    end
    res = s.result
    push!(nm, "taxes", "trades_per_year")
    if res !== nothing
        tr = _rget(res, "tax_report")
        tx = tr === nothing ? nothing : _rget(tr, "total_taxes_paid")
        push!(vals, tx === nothing ? 0.0 : Float64(_first(tx)))
        b = _vals_any(_rget(res, "buys"))
        push!(vals, _da_rv(2, vcat(b, _vals_any(_rget(res, "sells"))), [length(b)], 1)[1])   # seit 1.6.7 im Kern
    else
        push!(vals, _NA, _NA)
    end
    nm, vals
end

const _BM_ROWS = ["alpha", "beta", "correlation", "r_squared", "correlation_up", "correlation_down",
                  "up_capture", "down_capture", "capture_spread", "active_return", "tracking_error",
                  "information_ratio", "m2", "treynor"]

"Warnungen „the standard deviation is zero“ der Korrelationen aus den Merkern des Kerns (seit 1.6.7; wie cor())."
function _da_cor_warn(n)
    for _ in 1:Int(n)
        @warn "the standard deviation is zero"
    end
    nothing
end

"""
Benchmark-Kennzahlen auf gemeinsamen Tagen (`.da_benchmark`). Seit 1.6.7 im Kern (`sl_da_benchmark`): Renditen von echtem
zu echtem gemeinsamen Tag, Zins je Rendite, Beta, Alpha, Tracking Error, Capture auf Monatsbasis, Korrelationen,
Information Ratio, M², Treynor (seit 1.6.4 NA bei Beta NaN wie R).
"""
function _da_benchmark(s::DASeries, b::DASeries, rate, ppy, cagr_s, cagr_b)
    out, nk, code, sd0, nn = SimLev.SLib.da_benchmark(Vector{Float64}(s.date), _f64(s.value), Cint[f ? 0 : 1 for f in s.filled],
                                                      _f64(rate), s.defl === nothing ? nothing : _f64(s.defl),
                                                      Vector{Float64}(b.date), _f64(b.value), Cint[f ? 0 : 1 for f in b.filled],
                                                      Float64(ppy), Float64(cagr_s), Float64(cagr_b))
    code == 1 && _stop(chk_msg("m.da_benchmark", b.name, s.name, nk))
    _da_nan_warn(nn)
    _da_cor_warn(sum(sd0))
    out
end

"Monatsrenditen-Tabelle (Jahr x Monat, plus Jahr) als NamedMat."
function _da_monthly_table(s::DASeries)
    m = _da_period_values(s.date, s.value, "month")
    _, mr = SimLev.SLib.da_periods(Vector{Float64}(s.date), _f64(s.value), "month")   # seit 1.6.7 im Kern
    yy = [fld(k, 100) for k in m.key]; mm = [mod(k, 100) for k in m.key]   # seit 1.6.4 (RP) auch für Jahre < 0
    years = sort(unique(yy))
    pos = Dict(y => i for (i, y) in enumerate(years))
    M = fill(_NA, length(years), 13)
    for (y, mo, v) in zip(yy, mm, mr)
        M[pos[y], mo] = v
    end
    yv = _da_period_values(s.date, s.value, "year")
    _, yr = SimLev.SLib.da_periods(Vector{Float64}(s.date), _f64(s.value), "year")
    yi = _match(years, yv.key)
    for (i, j) in enumerate(yi)
        M[i, 13] = j == 0 ? _NA : yr[j]
    end
    SimLev.NamedMat(M; rownames = string.(years), colnames = vcat(_MONTH_ABB, "Year"))
end

const _ROLL_COLS = ["cagr", "volatility", "sharpe", "max_drawdown", "beta", "excess_cagr"]

"""Rollierende Kennzahlen auf Monatsbasis (`.da_rolling`); `nothing` bei zu kurzer Reihe. Seit 1.6.7 im Kern
(`sl_da_rolling`: as-of des Benchmarks, Drawdown wie simulation())."""
function _da_rolling(s::DASeries, b, window_m, rf_cum)
    z = SimLev.SLib.da_rolling(Vector{Float64}(s.date), Vector{Float64}(s.value), _f64(rf_cum),
                               b === nothing ? nothing : Vector{Float64}(b.date), b === nothing ? nothing : Vector{Float64}(b.value),
                               Int(window_m))
    z === nothing && return nothing
    row, out, ne = z
    # seit 1.6.7: nach dem letzten Benchmarktag kein Benchmarkwert (bis 1.6.6 fortgeschrieben), mit Hinweis
    (b !== nothing && ne > 0) && _message(chk_msg("kal.bm_ende", s.name, b.name, SimLev.fmt_date(Int(b.date[end])), ne))
    SimLev.RFrame("date" => _dates(s.date[row]), (c => out[:, j] for (j, c) in enumerate(_ROLL_COLS))...)
end

# ═══════════════════════════════════════════════════════════════════════════
# result_analysis
# ═══════════════════════════════════════════════════════════════════════════

_is_listlike(x) = (x isa AbstractDict && !_is_result(x)) || x isa AbstractVector{<:Pair} ||
                  (x isa AbstractVector && !(x isa SimLev.RVector) &&
                   !(eltype(x) <: Union{Real,Missing,AbstractString,Date}))

"""Namen und Elemente einer R-Liste (`names(x)` → nothing, wenn unbenannt). Seit 1.6.5: ein
ungeordnetes `Dict` mit mehr als einem Eintrag gibt eine Warnung (Hash-Reihenfolge; später ein Fehler); `fn` nennt
die aufrufende Funktion."""
function _list_items(x; fn = nothing)
    if x isa Base.Dict && length(x) > 1
        @warn chk_msg("c.dict_reihenfolge", fn === nothing ? "SimLev" : String(fn))
    end
    if x isa AbstractDict
        return String[String(string(k)) for k in keys(x)], Any[v for v in values(x)]
    elseif x isa AbstractVector{<:Pair}
        return String[String(string(p.first)) for p in x], Any[p.second for p in x]
    end
    nothing, Any[v for v in x]
end

"""
    result_analysis(x; benchmark = nothing, risk_free = 0, rolling_years = 3,
                  var_levels = [0.01, 0.05, 0.10], top_drawdowns = 10, inflation = nothing)

Vertiefte Analyse von Simulationsergebnissen.

Wertet ein oder mehrere gespeicherte Ergebnisse von `simulation()` (oder Kursreihen) aus, im Umfang gängiger
Portfolio-Backtester wie testfol.io. Bei `SimLevResult` ist Grundlage der zeitgewichtete Wertindex
(`result_index()`); Sparpläne und Entnahmen verzerren die Renditen daher nicht. Tage, die `simulation()` per
LOCF aufgefüllt hat, werden aus den Tagesrenditen für Volatilität, Sharpe, VaR usw. ausgeschlossen.

# Argumente
- `x`: Ein `SimLevResult`, ein `data.frame(date, value)` oder eine (benannte) Liste davon, z. B. mehrere
  gespeicherte Läufe (siehe Details).
- `benchmark`: Benchmark für die Benchmark-Kennzahlen: `nothing` (Standard; keine), ein Name aus `x`
  (Zeichenkette) oder ein eigenes `SimLevResult` bzw. `data.frame(date, value)`; dieses wird unter dem Namen
  `"Benchmark"` als weitere Reihe aufgenommen. Verglichen wird auf den gemeinsamen Daten (mindestens 3
  gemeinsame Renditen). Enthält `x` schon eine Reihe `"Benchmark"`, ist ein eigenes Objekt hier ein Fehler.
- `risk_free`: Risikoloser Zins in Prozent p. a. (1 = 1 %): Skalar (Standard 0), `data.frame(date, rate)` oder
  benannter Vektor mit Datumsnamen (jeweils Stufenfunktion: Wert gilt ab seinem Datum). Je ausgewerteter
  Rendite gilt der Zins über den Kalenderabstand zur vorigen ausgewerteten Zeile, (1 + Zins/100)^Tage/365.25 -
  1 (Handels- und Kalendertagsdaten ergeben so dieselbe Überschussrendite; in 0.5.0 (Vorfassung vor den Korrekturen)
  je Zeile Zins / 100 / 365.25, bei Handelstagen also nur rund 69 % des Zinses). Mit `inflation` wird auch der
  Zins deflationiert (real). `upi`, rollierende Sharpe und M² verwenden den daraus aufgezinsten Zins p. a.
  Seit 1.7.0 gilt eine Tabelle bzw. ein benannter Vektor erst ab dem ersten Datum (kein Rückwärtsfüllen,
  Hinweis); für eine Reihe, die vorher beginnt, sind die Kennzahlen mit Zins NA (bis 1.6.6 galt davor der
  erste Wert).
- `rolling_years`: Fensterlänge der rollierenden Kennzahlen in Jahren (auf ganze Monate gerundet, mindestens 2
  Monate; Standard 3).
- `var_levels`: Wahrscheinlichkeiten für VaR und CVaR als Anteile (Standard `[0.01, 0.05, 0.10]`); historisch
  aus Tages- und Monatsrenditen.
- `top_drawdowns`: Anzahl Einträge der Drawdown-Tabelle je Reihe (Standard 10, nach Tiefe sortiert); eine ganze
  Zahl `>= 0` oder `Inf` (alle). Seit 1.6.4 geprüft: `rolling_years` endlich, `var_levels` ohne doppelte Werte,
  `risk_free` und `inflation` als einzelne Zahl endlich (`inflation > -100`).
- `inflation`: Optional: Inflation in Prozent p. a. (Skalar, 2 = 2 %) oder ein Preisindex-Niveau als
  `data.frame(date, value)` bzw. benannter Vektor mit Datumsnamen (z. B. mit `series_align_macro()`
  vorbereitet). Dann werden alle Kennzahlen real (in Kaufkraft des Startdatums) berechnet, auch die MWRR und
  der risikolose Zins. Ein Preisindex muss am Start jeder Reihe bekannt sein. Standard `nothing` = nominal.

# Rückgabe
Objekt der Klasse `SimLevAnalysis`, eine Liste mit

- metrics: Matrix Kennzahl x Reihe. Renditen, Volatilität, Drawdowns, VaR/CVaR (`var_daily_5`,
  `cvar_monthly_5` usw.) als Anteile (0.07 = 7 %), Drawdowns positiv; `years` in Jahren,
  `longest_drawdown_days` in Kalendertagen; `taxes` in Währungseinheiten und `trades_per_year` nur bei
  `SimLevResult`, sonst NA (ebenso `mwrr`).
- benchmark_metrics: Matrix Kennzahl x Reihe (ohne Benchmark): `alpha`, `beta`, `correlation`, `r_squared`,
  `correlation_up`, `correlation_down`, `up_capture`, `down_capture`, `capture_spread`, `active_return`,
  `tracking_error`, `information_ratio`, `m2`, `treynor`; `nothing` ohne Benchmark.
  Seit 1.6.4 ist `treynor` bei einem Benchmark ohne Schwankung (Überschussrendite konstant) NA wie in R und Python
  (bis 1.6.3 NaN; R und Python brachen dort ab); `alpha` und `beta` sind NaN.
- benchmark: Name der Benchmark-Reihe oder `nothing`.
- annual: Matrix Jahr x Reihe der Jahresrenditen (Anteile); Zeilen = alle Jahre aller Reihen, NA, wo eine
  Reihe kein Jahr hat.
- monthly: Liste je Reihe: Matrix Jahr x Monat (`Jan` bis `Dec`) plus Spalte `Year` (Anteile).
- seasonality: Matrix Monat x Reihe: mittlere Monatsrendite.
- drawdowns: Liste je Reihe: Tabelle (RFrame) mit `start`, `trough`, `end` (NA, solange nicht erholt), `depth`
  (negativer Anteil), `days_to_trough`, `days_to_recover`, `days_total` (Kalendertage).
- rolling: Liste je Reihe: Tabelle (RFrame) (Monatsende) mit `cagr`, `volatility`, `sharpe`, `max_drawdown`,
  `beta`, `excess_cagr` über `rolling_years` (`sharpe` = (CAGR - risikoloser Zins im Fenster p. a.) /
  Volatilität); `nothing`, wenn die Reihe zu kurz ist.
- rolling_years, risk_free, var_levels: die Eingaben.
- correlation: Liste `daily` und `monthly`: Korrelationsmatrizen der Renditen auf gemeinsamen Daten (bei
  mindestens zwei Reihen und mehr als 30 gemeinsamen Tagen, sonst `nothing`).
- series: Liste je Reihe: `data.frame(date, value)` der ausgewerteten (ggf. realen) Wertreihe.
- real: `true`, wenn `inflation` gesetzt war.

Ausgabe mit `print()`, `summary()` und `plot()`, siehe SimLevAnalysis-methods.

# Details
Akzeptierte Eingaben (je Reihe):

- ein `SimLevResult` aus `simulation()`, `tactical_simulation()` usw.; nur hier gibt es MWRR, Steuern und
  Transaktionen (ältere Ergebnisse ohne Element `filled` gelten als ungefüllt);
- ein `data.frame` mit Spalte `date` (Date, POSIXct mit dem Kalendertag in seiner Zeitzone oder
  `"JJJJ-MM-TT"`) und einer Wertspalte (positive Niveaus, keine Renditen): `value`, sonst die erste numerische
  Spalte außer `date` (bei mehreren mit Hinweis auf die gewählte); weitere Spalten werden ignoriert. Zahlen
  als Text oder Faktor (etwa mit Dezimalkomma eingelesen) sind ein Fehler. Die Zeilen werden nach Datum
  sortiert, bei doppeltem Datum gilt der letzte Wert (mit Hinweis). Führende und nachlaufende NA werden
  abgeschnitten, innere NA per LOCF gefüllt und wie gefüllte Tage behandelt. Trägt der Tabelle (RFrame) das
  Attribut `filled` aus `series_align()` (Spalte der Wertspalte bzw. einzige Spalte), werden diese Tage aus
  den Tagesrenditen ausgeschlossen. Handelstagsdaten ohne Wochenenden sind zulässig; z. B. eine eigene
  Kursreihe, ein Ergebnis von `series_splice()` oder `result_index()`;
- eine Liste solcher Objekte (auch gemischt); Namen werden zu Spaltennamen; ist die Liste nicht vollständig
  benannt, heißen alle Reihen `S1`, `S2`, ... Ein einzelnes Objekt heißt `Strategie`.

Numerische Vektoren werden nicht akzeptiert (vorher als `data.frame(date, value)` aufbereiten).

Die Annualisierung (`ppy`) wird je Reihe aus den Daten ermittelt: Anzahl nicht aufgefüllter Tagesrenditen je
Jahr (rund 365 bei Kalendertagen, rund 252 bei Handelstagen). Tagesrenditen laufen von einem echten (nicht
gefüllten) Wert zum nächsten. Monats- und Jahreswerte sind die letzten vorhandenen Werte je Kalendermonat bzw.
-jahr; das erste Jahr und der erste Monat können daher unvollständig sein.

Kennzahlen je Reihe: Gesamtrendite, CAGR, geldgewichtete Rendite (MWRR, interner Zinsfuß der Ein- und
Auszahlungen), Volatilität, Sharpe, Sortino, Calmar, maximaler und mittlerer Drawdown, Ulcer Index, UPI,
längste Drawdown-Dauer, Recovery Factor, nötige Rendite zur Erholung, Schiefe, Kurtosis, beste und
schlechteste Tage, Monate und Jahre, Anteil positiver Monate, Gewinn/Verlust-Verhältnis, historischer VaR und
CVaR (täglich und monatlich), bei SimLev-Ergebnissen auch Steuern und Transaktionen.

Bei einem `SimLevResult` zählen die Kaufkosten am Starttag (Spread, Ordergebühr) in Gesamtrendite, CAGR, MWRR,
Calmar, UPI und Recovery Factor mit, wie in `simulation()` (seit 1.6.5): Bezug ist der Startbetrag brutto
(`invested[1]`) bzw. der Indexstand 100 vor den Kosten, nicht der Depotwert am Starttag (`start_value` der
Kennzahlen). Ohne Einzahlungen ist `mwrr` dann gleich `simulation()["cagr"]`, die CAGR gleich `ttwror`.

Gegen einen Benchmark: Alpha (annualisiert, CAPM auf Überschussrenditen), Beta, Korrelation gesamt sowie in
Auf- und Abwärtsphasen, R², Up-/Down-Capture (Monatsbasis), Capture Spread, aktive Rendite, Tracking Error,
Information Ratio, M² (Modigliani) und Treynor.

VaR und CVaR (historisch, je Tag und je Monat, Verluste positiv): VaR_α = -q_α mit dem Quantil q_α der
Renditen nach Typ 7 (lineare Interpolation, Standard von R `quantile()`) und CVaR_α = minus dem Mittel aller
Renditen <= q_α. So rechnen auch PerformanceAnalytics (`ES(method = "historical")`) und empyrical; die Werte
sind mit diesen Paketen vergleichbar. `scenario_risk()` rechnet dagegen nach Rockafellar & Uryasev (2002): VaR
als Quantil Typ 1, CVaR als Mittel über genau die Wahrscheinlichkeitsmasse α der schlechtesten Szenarien, das
Grenzszenario anteilig. Dieser Weg ist kohärent, fällt monoton in α und passt zu ungleich gewichteten Szenarien
(etwa nach `scenario_entropy_pooling()`). Auf denselben Renditen unterscheiden sich beide meist erst in der
vierten Stelle.

Formeln der Benchmark-Kennzahlen (Renditen r_t der Reihe und b_t des Benchmarks auf den gemeinsamen echten
Tagen, r_f risikoloser Zins je Periode, ppy Perioden je Jahr, Mittelwerte mean() arithmetisch, sd() mit Teiler
n - 1):

- Tracking Error TE = sd(r - b) √ppy, Information Ratio IR = mean(r - b) ppy / TE (Grinold & Kahn);
- Beta β = cov(r - r_f, b - r_f) / var(b - r_f), Treynor = mean(r - r_f) ppy / β;
- Up-Capture (Down-Capture): geometrisches Mittel der Monatsrenditen der Reihe in den Monaten mit
  Benchmarkrendite > 0 (< 0), (∏(1 + r_m))^(1/n) - 1, geteilt durch dasselbe Mittel des Benchmarks in diesen
  Monaten (Art von Morningstar); Capture Spread = Up- minus Down-Capture;
- Sharpe = mean(r - r_f) ppy / (sd(r - r_f) √ppy) (arithmetisch nach Sharpe 1994, wie quantstats und empyrical).

Schiefe und Kurtosis (Exzess) sind die stichprobenbereinigten Größen G1 und G2. PerformanceAnalytics rechnet
Information Ratio, Treynor und standardmäßig auch Sharpe geometrisch und die Capture-Kennzahlen auf anderer
Grundlage; die Werte weichen daher ab.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 3000
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.010 .* randn(rng, n))
d["B"] = 100 .* cumprod(1 .+ 2e-4 .+ 0.006 .* randn(rng, n))
a = simulation(d, create_strategy(A = asset_config("etf")))
b = simulation(d, create_strategy(A = asset_config("etf"; share = 0.6), B = asset_config("etf"; share = 0.4));
               rebalance = rebalance_plan(1; unit = "year"))
da = result_analysis(RList("Aktien" => a, "Mischung" => b); benchmark = "Aktien", risk_free = 1)
println(da["metrics"])
```
"""
function result_analysis(x; benchmark = nothing, risk_free = 0, rolling_years = 3,
                       var_levels = [0.01, 0.05, 0.10], top_drawdowns = 10, inflation = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    # seit 1.6.5: nur RFrame als Tabelle; Dict, NamedTuple und Paare sind wie in R und Python eine Liste
    # von Reihen (bis 1.6.4 wurden Dict/NamedTuple mit date und value als Tabelle angenommen)
    x isa Union{AbstractDict,NamedTuple,AbstractVector{<:Pair}} || (x = SimLev.as_rframe(x))
    x isa NamedTuple && (x = SimLev.RList((String(k) => v for (k, v) in pairs(x))...))
    benchmark = SimLev.as_rframe(benchmark)
    risk_free = SimLev.as_rframe(risk_free)
    inflation = SimLev.as_rframe(inflation)
    if _is_result(x) || x isa SimLev.RFrame
        x = SimLev.RList("Strategie" => x)
    end
    (_is_listlike(x) && length(x) > 0) || _stop(chk_msg("c.m_result_analysis"))
    keys_, vals = _list_items(x; fn = "result_analysis")
    if keys_ === nothing || any(==(""), keys_)
        keys_ = ["S$i" for i in eachindex(vals)]
    end
    ry = rolling_years
    ryv = ry isa AbstractVector ? collect(ry) : Any[ry]
    rynum = all(_isnum_el, ryv)
    if !rynum || length(ryv) != 1 || isnan(Float64(ryv[1])) || _rround(12 * Float64(ryv[1])) < 2
        _stop(chk_msg("c.m_result_analysis_2"))   # seit 1.6.4 ohne Eingabewert
    end
    fn = "result_analysis"
    chk_num1(ryv[1], fn, "rolling_years")   # seit 1.6.4 endlich
    vl = var_levels isa AbstractVector ? collect(var_levels) : Any[var_levels]
    if isempty(vl) || !all(_isnum_el, vl) || any(e -> isnan(Float64(e)), vl) || any(e -> e <= 0 || e >= 1, vl)
        _stop(chk_msg("c.m_result_analysis_3"))
    end
    vlf = Float64[Float64(e) for e in vl]
    # seit 1.6.4: var_levels ohne doppelte Werte, top_drawdowns eine ganze Zahl >= 0 oder Inf,
    # risk_free und inflation als einzelne Zahl endlich (inflation > -100)
    length(unique(vlf)) == length(vlf) || chk_stop("e1.doppelt", fn, "var_levels")
    td = chk_scalar(top_drawdowns)
    (_isnum_el(td) && !isnan(Float64(td)) &&
     (Float64(td) == Inf || (isfinite(Float64(td)) && Float64(td) == trunc(Float64(td)) && Float64(td) >= 0))) ||
        chk_stop("e1.ganz_inf", fn, "top_drawdowns", chk_fmt(0))
    top_drawdowns = td
    for (a, nm) in ((risk_free, "risk_free"), (inflation, "inflation"))   # kein Faktor
        SimLev.chk_nofactor(a, fn, nm)
        a isa SimLev.RFrame && for k in SimLev.names(a); SimLev.chk_col_nofactor(a, k, fn); end
    end
    rf1 = risk_free isa Union{AbstractVector,Tuple} && !(risk_free isa SimLev.RVector) ? chk_scalar(risk_free) : risk_free
    (_isnum_el(rf1) || rf1 === missing) && chk_num1(rf1, fn, "risk_free")
    if1 = inflation isa Union{AbstractVector,Tuple} && !(inflation isa SimLev.RVector) ? chk_scalar(inflation) : inflation
    (_isnum_el(if1) || if1 === missing) && chk_num1(if1, fn, "inflation"; lo = -100, lo_open = true)
    order = String[]; ser = Dict{String,DASeries}()
    for (k, v) in zip(keys_, vals)
        s = _da_series(v, k)
        haskey(ser, k) || push!(order, k)
        ser[k] = s
    end
    bname = nothing; bser = nothing
    if benchmark !== nothing
        if benchmark isa AbstractString || (benchmark isa AbstractVector && !isempty(benchmark) && all(e -> e isa AbstractString, benchmark))
            bl = benchmark isa AbstractString ? [String(benchmark)] : String.(benchmark)
            (length(bl) != 1 || !haskey(ser, bl[1])) && _stop(chk_msg("c.m_result_analysis_4", join(order, ", ")))
            bname = bl[1]; bser = ser[bname]
        else
            bname = "Benchmark"
            haskey(ser, bname) && _stop(chk_msg("c.m_result_analysis_5"))
            bser = _da_series(benchmark, bname)
            ser[bname] = bser; push!(order, bname)
        end
    end
    for k in order
        s = ser[k]; nn = count(.!s.filled[2:end])
        nn < 2 && _stop(chk_msg("m.result_analysis", s.name, nn))
    end
    if inflation !== nothing
        for k in order
            ser[k] = _da_deflate(ser[k], inflation)
        end
        bname === nothing || (bser = ser[bname])
    end
    # seit 1.6.7 ohne Rückwärtsfüllen: risk_free gilt erst ab seinem ersten Datum (davor kein Wert, Kennzahlen mit Zins
    # dann NA; Hinweis einmal gegen das erste Datum aller Reihen; bis 1.6.6 galt davor still der erste Wert)
    SimLev.Bonds._step_start_warn(SimLev.Backcast._pairs_as_named(risk_free),
                                  SimLev.RFrame("date" => _dates([minimum(Float64(ser[k].date[1]) for k in order)])), fn,
                                  "risk_free"; vorher = false)
    rf_of(s) = _f64(SimLev.Backcast._resolve_series(risk_free, SimLev.RFrame("date" => _dates(s.date)), "risk_free";
                                                     vorher = false))
    # Perioden je Jahr: echte Renditen je Jahr der Spanne (seit 1.6.7 sl_kal_ppy, Regel 1)
    ppy_of(s) = SimLev.SLib.kal_ppy(Vector{Float64}(s.date), Cint[i == 1 || s.filled[i] ? 0 : 1 for i in eachindex(s.filled)], 1)
    rfs = Dict(k => rf_of(ser[k]) for k in order)
    mets = [_da_metrics(ser[k], rfs[k], ppy_of(ser[k]), vlf) for k in order]
    mnames = mets[1][1]
    let ish = findfirst(==("sharpe"), mnames), iv = findfirst(==("volatility"), mnames)
        for (q, k) in enumerate(order)          # seit 1.6.5: Hinweis bei Sharpe ohne Schwankung
            # seit 1.6.7 nicht, wenn risk_free für die Reihe fehlt (dann ist die Überrendite unbestimmt)
            (isnan(mets[q][2][ish]) && !isnan(mets[q][2][iv]) && !any(isnan, rfs[k])) && _message(chk_msg("c.da_sharpe", k))
        end
    end
    met = SimLev.NamedMat(reduce(hcat, [m[2] for m in mets]); rownames = mnames, colnames = order)
    bm = nothing
    if bser !== nothing
        others = [k for k in order if k != bname]
        ic = findfirst(==("cagr"), mnames)
        cb = met.data[ic, findfirst(==(bname), order)]
        cols = [_da_benchmark(ser[nm], bser, rfs[nm], ppy_of(ser[nm]), met.data[ic, findfirst(==(nm), order)], cb) for nm in others]
        B = isempty(cols) ? zeros(14, 0) : reduce(hcat, cols)
        bm = SimLev.NamedMat(B; rownames = _BM_ROWS, colnames = isempty(others) ? nothing : others)
    end
    monthly = SimLev.RList()
    for k in order
        monthly[k] = _da_monthly_table(ser[k])
    end
    yrs_all = sort(unique(vcat([monthly[k].rownames for k in order]...)))
    A = fill(_NA, length(yrs_all), length(order))
    for (j, k) in enumerate(order)
        M = monthly[k]; ii = _match(yrs_all, M.rownames)
        for (i, r) in enumerate(ii)
            r > 0 && (A[i, j] = M.data[r, 13])
        end
    end
    annual = SimLev.NamedMat(A; rownames = yrs_all, colnames = order)
    # colMeans(M[, 1:12], na.rm = TRUE) seit 1.6.7 im Kern (research_vec op 59 Art 3)
    seas = reduce(hcat, [_da_rv(3, vec(monthly[k].data[:, 1:12]), [size(monthly[k].data, 1)], 12) for k in order])
    seasonality = SimLev.NamedMat(seas; rownames = _MONTH_ABB, colnames = order)
    dds = SimLev.RList()
    for k in order
        dds[k] = _da_drawdowns(ser[k].date, ser[k].value, top_drawdowns)
    end
    w = Int(_rround(12 * Float64(ryv[1])))
    rolling = SimLev.RList()
    for k in order
        s = ser[k]
        rolling[k] = _da_rolling(s, (bser !== nothing && s !== bser) ? bser : nothing, w,
                                 _da_rf(s.date, rfs[k], 1, s.defl)["cum"])
    end
    # Korrelationen der Tages- und Monatsrenditen auf den gemeinsamen Tagen aller Reihen (bei mehr als einer Reihe und
    # mehr als 30 gemeinsamen Tagen; seit 1.6.7 im Kern, sl_da_cor); Warnungen und Fehler wie cor() in R
    code, cd, cmx, sd0 = SimLev.SLib.da_cor(Int64[length(ser[k].date) for k in order],
                                            reduce(vcat, [Vector{Float64}(ser[k].date) for k in order]),
                                            reduce(vcat, [_f64(ser[k].value) for k in order]);
                                            # seit 1.6.7: Tagesrenditen nur von echtem zu echtem gemeinsamen Tag
                                            handel = reduce(vcat, [Cint[f ? 0 : 1 for f in ser[k].filled] for k in order]))
    cor_d = nothing; cor_m = nothing
    if code != 1
        _da_cor_warn(sd0[1])
        cor_d = SimLev.NamedMat(cd; rownames = order, colnames = order)
        # vapply() liefert bei einer Monatsrendite einen Vektor: cor() wie R mit Fehler (seit 1.5.1)
        code == 2 && error("supply both 'x' and 'y' or a matrix-like 'x'")
        _da_cor_warn(sd0[2])
        cor_m = SimLev.NamedMat(cmx; rownames = order, colnames = order)
    end
    series = SimLev.RList()
    for k in order
        series[k] = SimLev.RFrame("date" => _dates(ser[k].date), "value" => copy(ser[k].value))
    end
    SimLev.RList("metrics" => met, "benchmark_metrics" => bm, "benchmark" => bname, "annual" => annual,
                 "monthly" => monthly, "seasonality" => seasonality, "drawdowns" => dds, "rolling" => rolling,
                 "rolling_years" => rolling_years,
                 "correlation" => SimLev.RList("daily" => cor_d, "monthly" => cor_m),
                 "series" => series, "risk_free" => risk_free, "var_levels" => var_levels,
                 "real" => inflation !== nothing; class = ["SimLevAnalysis"])
end

# ═══════════════════════════════════════════════════════════════════════════
# Ausgabe
# ═══════════════════════════════════════════════════════════════════════════

const _PCT = Set(["total_return", "cagr", "mwrr", "volatility", "max_drawdown", "avg_drawdown", "ulcer_index",
                  "required_to_recover", "best_day", "worst_day", "best_month", "worst_month", "best_year", "worst_year",
                  "positive_months", "avg_gain", "avg_loss", "alpha", "active_return", "tracking_error", "m2", "treynor"])

const _LABELS = Dict(
    "total_return" => "Gesamtrendite", "cagr" => "CAGR (TWR)", "mwrr" => "MWRR (geldgewichtet)",
    "volatility" => "Volatilität p. a.", "sharpe" => "Sharpe", "sortino" => "Sortino", "calmar" => "Calmar",
    "max_drawdown" => "Max. Drawdown", "avg_drawdown" => "Mittl. Drawdown je Phase", "ulcer_index" => "Ulcer Index",
    "upi" => "Ulcer Performance Index", "longest_drawdown_days" => "Längster DD, Hoch bis Hoch",
    "recovery_factor" => "Recovery Factor", "best_year" => "Bestes Jahr", "worst_year" => "Schlechtestes Jahr",
    "worst_month" => "Schlechtester Monat", "positive_months" => "Positive Monate", "var_daily_5" => "VaR 5 % (Tag)",
    "cvar_daily_5" => "CVaR 5 % (Tag)", "var_monthly_5" => "VaR 5 % (Monat)", "cvar_monthly_5" => "CVaR 5 % (Monat)",
    "taxes" => "Steuern", "alpha" => "Alpha p. a.", "beta" => "Beta", "correlation" => "Korrelation",
    "r_squared" => "R²", "up_capture" => "Up-Capture", "down_capture" => "Down-Capture",
    "capture_spread" => "Capture Spread", "active_return" => "CAGR-Differenz p. a.",
    "tracking_error" => "Tracking Error", "information_ratio" => "Information Ratio",
    "m2" => "M² (Modigliani)", "treynor" => "Treynor")

const _SHOW = ["total_return", "cagr", "mwrr", "volatility", "sharpe", "sortino", "calmar", "max_drawdown",
               "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days", "best_year", "worst_year",
               "worst_month", "positive_months", "var_daily_5", "cvar_daily_5", "var_monthly_5",
               "cvar_monthly_5", "taxes"]

const _BAR = "═"^62

function _da_fmt(k::AbstractString, v::Float64)
    isnan(v) && return "–"
    (k in _PCT || startswith(k, "var_") || startswith(k, "cvar_")) && return _sp("%.2f %%", 100 * v)
    k in ("start_value", "end_value", "taxes") && return _str1(SimLev.RFmt.formatC(v; format = "f", digits = 0, big_mark = " "))
    k == "longest_drawdown_days" && return _sp("%.0f T.", v)
    _sp("%.3f", v)
end

"`format(s, width = w)` für Zeichenketten (Auffüllen nach Zeichen)."
_fmt_width(s::AbstractString, w::Int) = _str1(SimLev.RFmt.r_format(String(s); width = w))

function _rows_text(io::IO, M::SimLev.NamedMat, keys, w)
    for k in keys
        i = findfirst(==(k), M.rownames)
        cells = [_da_fmt(k, Float64(v)) for v in M.data[i, :]]
        print(io, "  ", _fmt_width(_LABELS[k], 26), _fmtc_w(cells, w), "\n")
    end
end

"`print.SimLevAnalysis`."
function _print_analysis(io::IO, x)
    M = x["metrics"]
    show_ = [k for k in _SHOW if k in M.rownames]
    cn = M.colnames
    w = max(12, maximum(_nchar.(cn)) + 1)
    print(io, "\n", _BAR, "\n")
    print(io, "                    SimLev Detailanalyse                       \n")
    print(io, _BAR, "\n")
    # seit 1.6.7: bei verschiedenen Zeiträumen eine Zeile je Reihe (bis 1.6.6 nur der Zeitraum der ersten Reihe)
    real = get(x, "real", false) === true ? ", real (Kaufkraft zu Beginn)" : ""
    ser = collect(values(x["series"]))
    spannen = [(_rmin(_days(s["date"])), _rmax(_days(s["date"]))) for s in ser]
    iy = findfirst(==("years"), M.rownames)
    if length(unique(spannen)) <= 1
        print(io, _sp("  Zeitraum: %s bis %s (%.1f Jahre)%s\n\n", _fmt_date1(spannen[1][1]), _fmt_date1(spannen[1][2]),
                      M.data[iy, 1], real))
    else
        print(io, "  Zeiträume je Reihe", real, ":\n")
        for (j, (a, b)) in enumerate(spannen)
            print(io, _sp("    %s: %s bis %s (%.1f Jahre)\n", cn[j], _fmt_date1(a), _fmt_date1(b), M.data[iy, j]))
        end
        print(io, "\n")
    end
    print(io, _sp("  %-26s%s\n", "", _fmtc_w(cn, w)))
    _rows_text(io, M, show_, w)
    B = get(x, "benchmark_metrics", nothing)
    if B !== nothing
        print(io, "\n  Gegen Benchmark '", x["benchmark"], "'\n")
        print(io, _sp("  %-26s%s\n", "", _fmtc_w(B.colnames === nothing ? String[] : B.colnames, w)))
        _rows_text(io, B, ["alpha", "beta", "correlation", "r_squared", "up_capture", "down_capture",
                           "capture_spread", "active_return", "tracking_error", "information_ratio", "m2"], w)
    end
    print(io, _BAR, "\n")
    nothing
end

"`summary.SimLevAnalysis`: druckt Kennzahlen, Jahresrenditen (%) und je Reihe die fünf größten Drawdowns."
function _summary_analysis(object; io::IO = stdout)
    _print_analysis(io, object)
    print(io, "\n  Jahresrenditen (%)\n")
    A = object["annual"]
    _print_matrix(io, SimLev.NamedMat(map(v -> _rround(100 * v, 2), A.data); rownames = A.rownames, colnames = A.colnames))
    for (nm, d) in object["drawdowns"]
        print(io, _sp("\n  Größte Drawdowns: %s\n", nm))
        if SimLev.nrow(d) == 0                 # seit 1.6.5 statt der leeren Tabelle
            print(io, "  (keine Drawdowns)\n")
            continue
        end
        d2 = SimLev.rows(d, 1:min(5, SimLev.nrow(d)))
        d2["depth"] = String[_sp("%.2f %%", 100 * v) for v in d2["depth"]]
        _print_df(io, d2; row_names = false)
    end
    SimLev.RList("metrics" => object["metrics"], "benchmark" => get(object, "benchmark_metrics", nothing),
                 "annual" => object["annual"], "drawdowns" => object["drawdowns"])
end

# ── Grafik (SVG ohne externe Pakete; Bausteine `_ana_*` in svg.jl) ─────────────

const _COLS = ["#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C", "#4A4A4A"]

"""
`plot.SimLevAnalysis` (SVG): Wertentwicklung, Drawdowns, rollierend, Jahresrenditen oder Monats-Heatmap.

Liefert `(svg, data)`; `data` je gezeichnetem Panel: `growth` (`series`, `date`, `growth` = Wert /
Startwert), `drawdown` (`series`, `date`, `drawdown` als Anteil), `rolling` (`series`, `date`,
`<metric>`), `annual` (`year` und je Reihe eine Spalte, Anteile) bzw. `monthly` (`year`, `month`,
`return`; gezeichnete Zellen).
"""
function _plot_analysis(x; type = ["overview", "growth", "drawdown", "rolling", "annual", "monthly"], series = 1,
                        metric = "cagr")
    type = _match_arg(type, ["overview", "growth", "drawdown", "rolling", "annual", "monthly"]; fn = "plot.SimLevAnalysis", arg = "type")
    nms = collect(keys(x["monthly"]))
    if type == "monthly"
        # seit 1.6.5: genau ein Name oder eine ganze Zahl 1..k (R plot.SimLevAnalysis)
        sv = series isa AbstractVector ? (length(series) == 1 ? series[1] : nothing) : series
        bad = if sv isa AbstractString
            !(sv in nms)
        elseif sv isa Real && !(sv isa Bool)
            !(isfinite(Float64(sv)) && Float64(sv) == floor(Float64(sv)) && 1 <= sv <= length(nms))
        else
            true
        end
        bad && _stop(chk_msg("c.m_plot_simlevanalysis", join(nms, ", ")))
    end
    if type in ("overview", "rolling") && !(metric in _ROLL_COLS)
        _stop(chk_msg("c.m_plot_simlevanalysis_2"))
    end
    snames = collect(keys(x["series"]))
    cols = [_COLS[mod1(i, 6)] for i in eachindex(snames)]
    pct = !(metric in ("beta", "sharpe"))
    data = SimLev.RList()
    _rep(ks, vs) = String[k for (k, v) in zip(ks, vs) for _ in eachindex(v)]
    _cdates(fr) = vcat([collect(Date, f["date"]) for f in fr]...)
    # Jahresmarken je Feld einmal (seit 1.6.4; yt in der Reihenfolge der Argumente, bis 1.6.3 zweimal gerechnet)
    function p_growth(s, x0, y0, w, h)
        ys = [x["series"][k]["value"] ./ x["series"][k]["value"][1] for k in snames]
        ds = [_days(x["series"][k]["date"]) for k in snames]
        allv = filter(isfinite, vcat(ys...)); alld = vcat(ds...)
        p = _ana_panel(s, x0, y0, w, h, (minimum(alld), maximum(alld)), (minimum(allv), maximum(allv)); logy = true,
                       title = "Wertentwicklung (TWR, Start = 1)", ylab = "Wachstum (log)", xticks = (yt = _ana_year_ticks(alld))[1],
                       xlabels = yt[2])
        for i in eachindex(snames)
            _ana_lines(s, p, ds[i], ys[i]; col = cols[i], lwd = 1.3)
        end
        _ana_legend(s, p, snames, cols)
        data["growth"] = SimLev.RFrame("series" => _rep(snames, ys), "date" => _cdates([x["series"][k] for k in snames]),
                                       "growth" => vcat(ys...))
    end
    function p_dd(s, x0, y0, w, h)
        dd = [(v = x["series"][k]["value"]; _da_rv(4, v, Float64[], length(v))) for k in snames]   # v / cummax(v) - 1 im Kern
        ys = [100 .* d for d in dd]
        ds = [_days(x["series"][k]["date"]) for k in snames]
        alld = vcat(ds...)
        p = _ana_panel(s, x0, y0, w, h, (minimum(alld), maximum(alld)), (minimum(vcat(ys...)), 0.0);
                       title = "Drawdowns", ylab = "Drawdown (%)", xticks = (yt = _ana_year_ticks(alld))[1], xlabels = yt[2])
        for i in eachindex(snames)
            _ana_lines(s, p, ds[i], ys[i]; col = cols[i], lwd = 1)
        end
        data["drawdown"] = SimLev.RFrame("series" => _rep(snames, dd), "date" => _cdates([x["series"][k] for k in snames]),
                                         "drawdown" => vcat(dd...))
    end
    function p_roll(s, x0, y0, w, h)
        rl = [(k, r) for (k, r) in x["rolling"] if r !== nothing]
        if isempty(rl)
            _ana_panel(s, x0, y0, w, h, (0, 1), (0, 1); title = "Rollierend: Zeitraum zu kurz", box = false, xticks = [], yticks = [])
            data["rolling"] = SimLev.RFrame("series" => String[], "date" => Date[], metric => Float64[])
            return
        end
        f = pct ? 100 : 1
        raw = [collect(Float64, r[metric]) for (_, r) in rl]
        ys = [f .* v for v in raw]; ds = [_days(r["date"]) for (_, r) in rl]
        allv = filter(isfinite, vcat(ys...)); alld = vcat(ds...)
        p = _ana_panel(s, x0, y0, w, h, (minimum(alld), maximum(alld)), isempty(allv) ? (0.0, 1.0) : (minimum(allv), maximum(allv));
                       title = _sp("Rollierend %g J.: %s", Float64(_first(x["rolling_years"])), metric),
                       ylab = pct ? metric * " (%)" : metric, xticks = (yt = _ana_year_ticks(alld))[1], xlabels = yt[2])
        for (i, (k, _)) in enumerate(rl)
            _ana_lines(s, p, ds[i], ys[i]; col = cols[findfirst(==(k), snames)], lwd = 1.2)
        end
        _ana_hline(s, p, 0.0)
        data["rolling"] = SimLev.RFrame("series" => _rep([k for (k, _) in rl], raw), "date" => _cdates([r for (_, r) in rl]),
                                        metric => vcat(raw...))
    end
    function p_annual(s, x0, y0, w, h)
        A = 100 .* x["annual"].data; A[isnan.(A)] .= 0
        ny, k = size(A)
        p = _ana_panel(s, x0, y0, w, h, (0.5, ny + 0.5), (min(0.0, minimum(A)), max(0.0, maximum(A)));
                       title = "Jahresrenditen", ylab = "Rendite (%)", xticks = collect(1:ny), xlabels = x["annual"].rownames)
        bw = 0.8 / k
        for i in 1:ny, j in 1:k
            xl = i - 0.4 + (j - 1) * bw
            _ana_rect(s, p, xl, 0.0, xl + bw, A[i, j]; fill = cols[j])
        end
        _ana_hline(s, p, 0.0; col = "grey", dash = "")
        An = x["annual"]
        data["annual"] = SimLev.RFrame("year" => Int[parse(Int, r) for r in An.rownames],
                                       (String(c) => An.data[:, j] for (j, c) in enumerate(An.colnames))...)
    end
    function p_monthly(s, x0, y0, w, h)
        sv = series isa AbstractVector ? series[1] : series
        nm = sv isa AbstractString ? String(sv) : nms[Int(sv)]
        M = 100 .* x["monthly"][nm].data[:, 1:12]
        fin = filter(isfinite, M); lim = isempty(fin) ? 1.0 : maximum(abs.(fin))
        lim == 0 && (lim = 1.0)                # seit 1.6.5: ohne Monatsänderung wie ohne Werte
        pal = _ana_ramp(["#B5562B", "#F7F3EE", "#2C6E9B"], 41)
        ny = size(M, 1)
        raw = x["monthly"][nm].data[:, 1:12]; rn = x["monthly"][nm].rownames
        yy = Int[]; mm = Int[]; vv = Float64[]
        p = _ana_panel(s, x0, y0, w, h, (0.5, 12.5), (0.5, ny + 0.5); title = "Monatsrenditen: $nm",
                       xticks = collect(1:12), xlabels = _MONATE_KURZ, yticks = collect(1:ny), ylabels = x["monthly"][nm].rownames)
        for i in 1:ny, j in 1:12
            v = M[i, j]; isfinite(v) || continue
            c = pal[clamp(round(Int, (v + lim) / (2 * lim) * 40) + 1, 1, 41)]
            _ana_rect(s, p, j - 0.5, i - 0.5, j + 0.5, i + 0.5; fill = c)
            ny <= 30 && _ana_text(s, p, j, i, _sp("%.1f", v); size = 7)
            push!(yy, parse(Int, rn[i])); push!(mm, j); push!(vv, raw[i, j])
        end
        data["monthly"] = SimLev.RFrame("year" => yy, "month" => mm, "return" => vv)
    end
    s = _AnaSvg(type == "overview" ? 1100 : 900, type == "overview" ? 760 : 520)
    if type == "overview"
        p_growth(s, 0, 0, 550, 380); p_dd(s, 550, 0, 550, 380)
        p_roll(s, 0, 380, 550, 380); p_annual(s, 550, 380, 550, 380)
    else
        Dict("growth" => p_growth, "drawdown" => p_dd, "rolling" => p_roll, "annual" => p_annual,
             "monthly" => p_monthly)[type](s, 0, 0, 900, 520)
    end
    return (_ana_svg_done(s), data)
end

function __init__()
    SimLev.register_print!("SimLevAnalysis", _print_analysis)
    SimLev.register_summary!("SimLevAnalysis", (x, args...; kw...) -> _summary_analysis(x; kw...))
    SimLev.register_plot!("SimLevAnalysis", SimLev._plot_method(_plot_analysis, "SimLevAnalysis"))
end

end # module
