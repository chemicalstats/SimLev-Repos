# julia/src/tak_slib_tac.jl – Rechnungen der Taktik (seit 1.7.0; core/slc_tak_tac.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Gewichte (tac_weights; _as_weights_m), Regelauswahl (tac_regime;
# tactical_rules), Rotation (tac_rotation), Risiko des Portfolios (tac_risk_vol; _risk_vol), Exposure der beiden
# Volatilitätssteuerungen (tac_exposure_tv, tac_exposure_cv), Risikoteil (tac_risk_weights), Mischung (tac_blend),
# Glidepath (tac_glide) und Gewichte und Termine von tactical_simulation (tac_lag), alle in tak_tactical.jl. Einheiten wie
# SL_KAL_* (_KAL_EINHEIT). Gegenstücke: r/src/b_tak.cpp, python/src/_ext_tak.cpp. Die Aufrufer prüfen die Eingaben,
# geben die Meldungen aus und bauen die Ergebnisobjekte.

"Gewichte (`sl_tac_weights`): (W normiert, Zahl der Zeilen ohne positive Summe); bei Zeilen ohne Summe W unverändert."
function tac_weights(W::Matrix{Float64})
    n, k = size(W)
    out = Matrix{Float64}(undef, n, k); nb = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_tac_weights, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Ref{Int64}), cx, n, k, Int64(length(W)), W, Int64(length(out)), out, nb)
    _finish(cx, s)
    return out, nb[]
end

"Regelauswahl (`sl_tac_regime`): cond n × nr (1, 0, NA), P (nr + 1) × k; (regime, W n × k)."
function tac_regime(cond::Matrix{Float64}, P::Matrix{Float64})
    n, nr = size(cond); k = size(P, 2)
    size(P, 1) == nr + 1 || error("interner Fehler: tac_regime P")
    rg = Vector{Cint}(undef, n); W = Matrix{Float64}(undef, n, k)
    cx = _ctx()
    s = ccall((:sl_tac_regime, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Int64,
              Ptr{Float64}, Ptr{Cint}, Int64, Ptr{Float64}), cx, n, nr, Int64(length(cond)), cond, k, Int64(length(P)),
              P, rg, Int64(length(W)), W)
    _finish(cx, s)
    return Int.(rg), W
end

"Handelstage (seit 1.7.0): n Wahrheitswerte -> Cint-Feld, nothing -> C_NULL."
function _tac_handel(handel, n)
    handel === nothing && return Ptr{Cint}(C_NULL)
    length(handel) == n || error("interner Fehler: handel")
    return Cint[h ? 1 : 0 for h in handel]
end

"""Rotation (`sl_tac_rotation`): Spaltenindizes 1-basiert; vol n × na oder `nothing`; `handel` (seit 1.7.0, n
Wahrheitswerte oder nothing): Termin am letzten Handelstag der Periode. Ergebnis (H n × nout, rows, code, aus_n, aus_row,
aus_asset, los_asset, can_n, can_row) mit Anlagenindizes 1-basiert in ja; can_n, can_row (seit 1.7.0): Termine mit einer
Kanarie ohne Score und die Zeile des ersten."""
function tac_rotation(day::Vector{Float64}, unit::AbstractString, S::Matrix{Float64}, ja, sj, cj, top::Integer,
                      absolute::Bool, breadth::Float64, vol::Union{Nothing,Matrix{Float64}}, oa, so, nout::Integer;
                      handel = nothing)
    n, nall = size(S)
    jv = Cint.(ja); sv = Cint.(sj); cv = Cint.(cj); ov = Cint.(oa); xv = Cint.(so)
    H = Matrix{Float64}(undef, n, nout); rows = Vector{Int64}(undef, max(n, 1))
    nrows = Ref{Int64}(0); code = Ref{Cint}(0); aus_n = Ref{Int64}(0); aus_row = Ref{Int64}(0)
    aus_a = Ref{Cint}(0); los_a = Ref{Cint}(0); can_n = Ref{Int64}(0); can_row = Ref{Int64}(0)
    hd = _tac_handel(handel, n)
    cx = _ctx()
    s = ccall((:sl_tac_rotation, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cint}, Int64,
              Int64, Ptr{Float64}, Cint, Ptr{Cint}, Cint, Ptr{Cint}, Cint, Ptr{Cint}, Cint, Cint, Float64, Int64,
              Ptr{Float64}, Cint, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Float64, Int64, Ptr{Float64}, Ptr{Int64},
              Ref{Int64}, Ref{Cint}, Ref{Int64}, Ref{Int64}, Ref{Cint}, Ref{Cint}, Ref{Int64}, Ref{Int64}), cx, n,
              Int64(length(day)), day, Cint(_KAL_EINHEIT[unit]), Int64(hd isa Vector ? length(hd) : 0), hd, nall,
              Int64(length(S)), S, Cint(length(jv)), jv, Cint(length(sv)), sv, Cint(length(cv)), cv, Cint(top),
              Cint(absolute ? 1 : 0), breadth, Int64(vol === nothing ? 0 : length(vol)), vol === nothing ? C_NULL : vol,
              Cint(nout), Int64(length(ov)), ov, Int64(length(xv)), xv, 0.0, Int64(length(H)), H, rows, nrows, code,
              aus_n, aus_row, aus_a, los_a, can_n, can_row)
    _finish(cx, s)
    return H, rows[1:nrows[]], Int(code[]), Int(aus_n[]), Int(aus_row[]), Int(aus_a[]) + 1, Int(los_a[]) + 1, Int(can_n[]),
           Int(can_row[])
end

"""Risiko des Portfolios (`sl_tac_risk_vol`): kurs k rohe Spalten, Wr n × k; ppy_mode 0 Wert, 1 aus Bewegungstagen
(seit 1.7.0 mit `handel` aus den Handelstagen der Risikoanlagen), 2 rolling. Ergebnis (rs, pr, move (Int: 1, 0, typemin(Cint) = NA), ppy, vol, vol_move, code)."""
function tac_risk_vol(kurs::Vector{Vector{Float64}}, Wr::Matrix{Float64}, day::Vector{Float64}, window::Integer,
                      ppy_mode::Integer, ppy_in::Float64, measure::Integer, q::Float64, alpha::Float64, est::Integer,
                      lambda::Float64; handel::Union{Nothing,Vector{Cint}} = nothing)
    n, k = size(Wr)
    length(kurs) == k || error("interner Fehler: tac_risk_vol kurs")
    (handel === nothing || length(handel) == n) || error("interner Fehler: tac_risk_vol handel")
    hp = handel === nothing ? Ptr{Cint}(C_NULL) : pointer(handel)
    rs = Vector{Float64}(undef, n); pr = Vector{Float64}(undef, n); mv = Vector{Cint}(undef, n)
    vol = Vector{Float64}(undef, n); vm = Vector{Float64}(undef, n); ppy = Ref{Float64}(0.0); code = Ref{Cint}(0)
    kp = Ptr{Float64}[pointer(c) for c in kurs]; kl = Int64[length(c) for c in kurs]
    cx = _ctx()
    s = GC.@preserve kurs handel ccall((:sl_tac_risk_vol, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Int64},
              Ptr{Ptr{Float64}}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cint}, Int64, Cint, Float64, Cint,
              Float64, Float64, Cint, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Ref{Float64}, Ptr{Float64},
              Ptr{Float64}, Ref{Cint}), cx, n, k, Int64(length(kurs)), kl, kp, Int64(length(Wr)), Wr,
              Int64(length(day)), day, Int64(handel === nothing ? 0 : length(handel)), hp, Int64(window),
              Cint(ppy_mode), ppy_in, Cint(measure), q, alpha, Cint(est), lambda, rs, pr, mv, ppy, vol, vm, code)
    _finish(cx, s)
    return rs, pr, mv, ppy[], vol, vm, Int(code[])
end

"""Exposure der Zielvolatilität (`sl_tac_exposure_tv`): reference 0 fest, 1 Median; cushion NaN = ohne,
risk_floor NaN = ohne; `handel` wie tac_rotation. Ergebnis (expo, ref, cm oder `nothing`, code)."""
function tac_exposure_tv(day::Vector{Float64}, unit::AbstractString, vol::Vector{Float64}, reference::Integer,
                         target::Float64, pr::Vector{Float64}, cushion::Float64, cushion_window::Integer,
                         max_exposure::Float64, min_exposure::Float64, exponent::Float64, risk_floor::Float64;
                         handel = nothing)
    n = length(day)
    expo = Vector{Float64}(undef, n); ref = Vector{Float64}(undef, n)
    cm = isnan(cushion) ? nothing : Vector{Float64}(undef, n); code = Ref{Cint}(0)
    hd = _tac_handel(handel, n)
    cx = _ctx()
    s = ccall((:sl_tac_exposure_tv, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cint}, Int64,
              Ptr{Float64}, Cint, Float64, Int64, Ptr{Float64}, Float64, Int64, Float64, Float64, Float64, Float64,
              Int64, Ptr{Float64}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Cint}), cx, n, day,
              Cint(_KAL_EINHEIT[unit]), Int64(hd isa Vector ? length(hd) : 0), hd, Int64(length(vol)), vol,
              Cint(reference), target, Int64(length(pr)), pr, cushion, Int64(cushion_window), max_exposure,
              min_exposure, exponent, risk_floor, Int64(0), C_NULL, Cint(0), expo, ref, cm === nothing ? C_NULL : cm,
              code)
    _finish(cx, s)
    return expo, ref, cm, Int(code[])
end

"""Exposure der bedingten Steuerung (`sl_tac_exposure_cv`): par = (base, upper, lower, target, min_history,
min_exposure, max_exposure, high_exposure, low_exposure, 0), NaN = ohne. Ergebnis (grid, th ng × 3, state, expo, code,
jahre); `handel` wie tac_rotation."""
function tac_exposure_cv(day::Vector{Float64}, unit::AbstractString, vol::Vector{Float64}, vol_move::Vector{Float64},
                         par::Vector{Float64}, fixed::Bool; handel = nothing)
    n = length(day)
    length(par) == 10 || error("interner Fehler: tac_exposure_cv par")
    grid = Vector{Int64}(undef, max(n, 1)); ng = Ref{Int64}(0); th = Vector{Float64}(undef, max(3n, 1))
    st = Vector{Cint}(undef, n); expo = Vector{Float64}(undef, n); code = Ref{Cint}(0); jahre = Ref{Float64}(0.0)
    hd = _tac_handel(handel, n)
    cx = _ctx()
    s = ccall((:sl_tac_exposure_cv, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cint}, Int64,
              Ptr{Float64}, Int64, Ptr{Float64}, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Cint,
              Float64, Float64, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Ref{Int64}, Int64, Ptr{Float64}, Ptr{Cint},
              Ptr{Float64}, Ref{Cint}, Ref{Float64}), cx, n, day, Cint(_KAL_EINHEIT[unit]),
              Int64(hd isa Vector ? length(hd) : 0), hd, Int64(length(vol)), vol, Int64(length(vol_move)), vol_move,
              par[1], par[2], par[3], par[4], par[5], par[6], par[7], Cint(fixed ? 1 : 0), par[8], par[9], Int64(0),
              C_NULL, Cint(0), grid, ng, Int64(length(th)), th, st, expo, code, jahre)
    _finish(cx, s)
    m = Int(ng[])
    return grid[1:m], permutedims(reshape(th[1:3m], 3, m)), Int.(st), expo, Int(code[]), jahre[]
end

"Risikoteil skalieren (`sl_tac_risk_weights`): W n × (k + 1); regel (seit 1.7.0) 0 Ziel für den Risikoteil, 1 für das Depot."
function tac_risk_weights(Wr::Matrix{Float64}, rs::Vector{Float64}, expo::Vector{Float64}; regel::Integer = 0)
    n, k = size(Wr)
    W = Matrix{Float64}(undef, n, k + 1)
    cx = _ctx()
    s = ccall((:sl_tac_risk_weights, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}), cx, n, k, Int64(length(Wr)), Wr, Int64(length(rs)), rs,
              Int64(length(expo)), expo, Cint(regel), Int64(length(W)), W)
    _finish(cx, s)
    return W
end

"Mischung (`sl_tac_blend`): Summanden w (je n Werte) mit Zielspalte col (1-basiert) und Anteil share; W n × nout."
function tac_blend(n::Integer, nout::Integer, col::Vector{Int}, share::Vector{Float64}, w::Vector{Vector{Float64}})
    W = Matrix{Float64}(undef, n, nout)
    cv = Cint.(col); wp = Ptr{Float64}[pointer(c) for c in w]; wl = Int64[length(c) for c in w]
    cx = _ctx()
    s = GC.@preserve w ccall((:sl_tac_blend, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Cint}, Int64,
              Ptr{Float64}, Int64, Ptr{Int64}, Ptr{Ptr{Float64}}, Int64, Ptr{Float64}), cx, n, nout, length(w), cv,
              Int64(length(share)), share, Int64(length(w)), wl, wp, Int64(length(W)), W)
    _finish(cx, s)
    return W
end

"Glidepath (`sl_tac_glide`): W n × k; `handel` wie tac_rotation."
function tac_glide(day::Vector{Float64}, unit::AbstractString, f::Vector{Float64}, t::Vector{Float64}, s0::Float64,
                   e0::Float64; handel = nothing)
    n = length(day); k = length(f)
    W = Matrix{Float64}(undef, n, k)
    hd = _tac_handel(handel, n)
    cx = _ctx()
    s = ccall((:sl_tac_glide, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cint}, Int64,
              Ptr{Float64}, Int64, Ptr{Float64}, Float64, Float64, Int64, Ptr{Float64}), cx, n, day,
              Cint(_KAL_EINHEIT[unit]), Int64(hd isa Vector ? length(hd) : 0), hd, k, f, Int64(length(t)), t, s0, e0,
              Int64(length(W)), W)
    _finish(cx, s)
    return W
end

"""Gewichte und Termine von tactical_simulation (`sl_tac_lag`): Wall nw × k, handel n × kh (oder `nothing`),
rebal_unit `nothing` = nur Wechsel, dca_day Kalendertage (oder `nothing`); regel 0 (1.6.6) oder 1 (seit 1.7.0). Ergebnis
(W, change, ev, switches, w0)."""
function tac_lag(day::Vector{Float64}, wday::Vector{Float64}, Wall::Matrix{Float64}, handel, lag::Integer,
                 rebal_unit::Union{Nothing,AbstractString}, dca_day::Union{Nothing,Vector{Float64}}; regel::Integer = 0)
    n = length(day); k = size(Wall, 2)
    h = handel === nothing ? nothing : Cint[v != 0 ? 1 : 0 for v in handel]
    kh = h === nothing ? 1 : div(length(h), max(n, 1))
    W = Matrix{Float64}(undef, n, k); ch = Vector{Cint}(undef, n); ev = Vector{Cint}(undef, n)
    w0 = Vector{Float64}(undef, k); sw = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_tac_lag, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64,
              Ptr{Float64}, Int64, Int64, Ptr{Cint}, Int64, Cint, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64},
              Ptr{Cint}, Ptr{Cint}, Ref{Int64}, Ptr{Float64}, Ptr{Int64}), cx, n, day, length(wday), wday, k,
              Int64(length(Wall)), Wall, kh, Int64(h === nothing ? 0 : length(h)), h === nothing ? C_NULL : h,
              Int64(lag), Cint(rebal_unit === nothing ? -1 : _KAL_EINHEIT[rebal_unit]),
              dca_day === nothing ? 0 : length(dca_day), Int64(dca_day === nothing ? 0 : length(dca_day)),
              dca_day === nothing ? C_NULL : dca_day, Cint(regel), Int64(length(W)), W, ch, ev, sw, w0, C_NULL)
    _finish(cx, s)
    return W, ch, ev, sw[], w0
end
