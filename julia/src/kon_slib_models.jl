# SLib – Hüllen der Modelle der C-Bibliothek slc über ccall: GARCH/GJR(1,1), GPD,
# DCC(1,1), MS-GARCH und univariates HMM, Bootstrap-Kerne.
#
# Gegenstück zu r/R/kon_slc_models.R und python/simlev/_kon_lib_models.py. Die Rechnung steht in
# deps/core/slc_{gmo_garch,gmo_gpd,abh_dcc,gfe_msgarch,gmo_msgarch,boo_boot,gfe_boot}.cpp (Kopien von core/), gebaut von deps/build.jl in
# libslc. Fehlertexte und Warnungen kommen aus dem Kern. Ergebnisse als RList (Reihenfolge wie R).
# Die Bootstrap-Kerne ziehen aus einem Stream bzw. dem globalen Zustand (_draw).
#
# Seit 1.0.0/b rufen die Ports diese Hüllen an denselben Stellen wie R. Eingebunden am Ende von
# slib.jl (Modul SLib); RList steht im übergeordneten Modul (_P aus gop_slib_opt.jl).

# ── Backcast ───────────────────────────────────────────────────────────

# prob = (x oder nothing, c1, c2 oder nothing, lev, sp, dr, pos (1-basiert), logp, (objective, loss, horizon), hw)
function _bc_args(prob)
    x, c1, c2, lev, sp, dr, pos, logp, opt, hw = prob
    c1v = _fv(c1)
    (x === nothing ? nothing : _fv(x), c1v, c2 === nothing ? nothing : _fv(c2), Float64(lev), _fv(sp), _fv(dr),
     Int32[Int32(p) for p in pos], _fv(logp), Cint(opt[1]), Cint(opt[2]), Cint(opt[3]), Float64(hw))
end
_bcptr(v) = v === nothing ? Ptr{Float64}(C_NULL) : pointer(v)
# Länge eines übergebenen Felds für den Kern (nothing: 0)
_bclen(v) = v === nothing ? Int64(0) : Int64(length(v))

"Zielfunktion von backcast_fit in C (`.sl_backcast_obj`); RList(value, gradient)."
function backcast_obj(prob, par, fit; grad = false)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    pv = _fv(par); fv = Int32[Int32(k) for k in fit]; f = Ref{Float64}(0.0); g = zeros(length(fv))
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_obj, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Int64,
                Ptr{Float64}, Cint, Ptr{Int32}, Ref{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}),
               cx, Int64(length(c1)), _bclen(x), _bcptr(x), c1, _bclen(c2), _bcptr(c2), lev, _bclen(sp), sp, _bclen(dr),
               dr, Int64(length(pos)), pos, _bclen(logp), logp, ob, lo, ho, hw, Cint(0), _bclen(pv), pv,
               Cint(length(fv)), fv, f, grad ? pointer(g) : Ptr{Float64}(C_NULL), Ptr{Float64}(C_NULL), Int64(0),
               Ptr{Float64}(C_NULL))
    _finish(cx, st)
    _P.RList("value" => f[], "gradient" => grad ? g : nothing)
end

"Fit mehrerer Parameter von backcast_fit ganz in C (`.sl_backcast_fit`); RList(par, value, convergence), mit `rand = true` zusätzlich rand (Bit k: Parameter k am Rand)."
function backcast_fit(prob, par0, fit, lower, upper; rand::Bool = false)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    pv = _fv(par0); fv = Int32[Int32(k) for k in fit]; lw = _fv(lower); up = _fv(upper)
    out = zeros(length(fv)); v = Ref{Float64}(0.0); code = Ref{Cint}(0); rd = Ref{Cint}(0)
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Int64,
                Ptr{Float64}, Cint, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cvoid},
                Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint}),
               cx, Int64(length(c1)), _bclen(x), _bcptr(x), c1, _bclen(c2), _bcptr(c2), lev, _bclen(sp), sp, _bclen(dr),
               dr, Int64(length(pos)), pos, _bclen(logp), logp, ob, lo, ho, hw, Cint(0), _bclen(pv), pv,
               Cint(length(fv)), fv, _bclen(lw), lw, _bclen(up), up, Int64(0), C_NULL, out, v, code, rd)
    _finish(cx, st)
    rand && return _P.RList("par" => out, "value" => v[], "convergence" => Int(code[]), "rand" => Int(rd[]))
    _P.RList("par" => out, "value" => v[], "convergence" => Int(code[]))
end

# seit 1.7.0: Rechenteile von backcast_fit und backcast im Kern (core/slc_kon_backcast.cpp), eine Zielfunktion für alle
# Suchwege; Positionen 1-basiert

"Gitter (`.sl_backcast_grid`); (vals, best (1-basiert), value, metrics (6 Indizes oder nothing), rand)."
function backcast_grid(prob, par0, which, grid, metrics::Bool)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    g = _fv(grid); vals = zeros(length(g)); ib = Ref{Int64}(0); vmin = Ref{Float64}(0.0); mb = zeros(Int32, 6); rd = Ref{Cint}(0)
    pv = _fv(par0)
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_grid, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Int64,
                Ptr{Float64}, Cint, Int64, Ptr{Float64}, Cint, Ptr{Float64}, Ref{Int64}, Ref{Float64}, Int64,
                Ptr{Int32}, Ref{Cint}),
               cx, Int64(length(c1)), _bclen(x), _bcptr(x), c1, _bclen(c2), _bcptr(c2), lev, _bclen(sp), sp, _bclen(dr),
               dr, Int64(length(pos)), pos, _bclen(logp), logp, ob, lo, ho, hw, Cint(0), _bclen(pv), pv, Cint(which),
               length(g), g, Cint(metrics), vals, ib, vmin, _bclen(mb), mb, rd)
    _finish(cx, st)
    (vals = vals, best = Int(ib[]), value = vmin[], metrics = metrics ? Int.(mb) : nothing, rand = rd[] != 0)
end

"Brent (`.sl_backcast_fit1`); (par, value, nbad, rand)."
function backcast_fit1(prob, par0, which, lower, upper, tol)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    t = Ref{Float64}(0.0); v = Ref{Float64}(0.0); nb = Ref{Int64}(0); rd = Ref{Cint}(0)
    pv = _fv(par0)
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_fit1, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Int64,
                Ptr{Float64}, Cint, Float64, Float64, Float64, Ref{Float64}, Ref{Float64}, Ref{Int64}, Ref{Cint}),
               cx, Int64(length(c1)), _bclen(x), _bcptr(x), c1, _bclen(c2), _bcptr(c2), lev, _bclen(sp), sp, _bclen(dr),
               dr, Int64(length(pos)), pos, _bclen(logp), logp, ob, lo, ho, hw, Cint(0), _bclen(pv), pv, Cint(which),
               Float64(lower), Float64(upper), Float64(tol), t, v, nb, rd)
    _finish(cx, st)
    (par = t[], value = v[], nbad = Int(nb[]), rand = rd[] != 0)
end

"Diagnosen (`.sl_backcast_diag`); (out (9), rel, flags)."
function backcast_diag(r, pos, logp, day)
    rv = _fv(r); ps = Int32[Int32(p) for p in pos]; out = zeros(9); rel = zeros(length(ps)); fl = Ref{Cint}(0)
    lp = _fv(logp); dv = _fv(day)
    cx = _ctx()
    st = ccall((:sl_backcast_diag, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                Ptr{Float64}, Ptr{Float64}, Ref{Cint}),
               cx, Int64(length(rv)), rv, Int64(length(ps)), ps, _bclen(lp), lp, _bclen(dv), dv, _bclen(out), out, rel,
               fl)
    _finish(cx, st)
    (out = out, rel = rel, flags = Int(fl[]))
end

"Rechenteil von `.bc_prepare` (`.sl_backcast_prep`); (x, dd, ter_cost, fin, sp_unit, dr_unit)."
function backcast_prep(idx, day, ter, rate, leverage, geometric::Bool, ter_basis, rate_basis, lag)
    iv = _fv(idx); n = length(iv); o = [zeros(n) for _ in 1:6]
    dv = _fv(day); tv = _fv(ter); rv = _fv(rate)
    cx = _ctx()
    st = ccall((:sl_backcast_prep, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64,
                Cint, Float64, Float64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                Ptr{Float64}),
               cx, n, iv, _bclen(dv), dv, _bclen(tv), tv, _bclen(rv), rv, Float64(leverage), Cint(geometric),
               Float64(ter_basis), Float64(rate_basis), Int64(lag), o[1], o[2], o[3], o[4], o[5], o[6])
    _finish(cx, st)
    (x = o[1], dd = o[2], ter_cost = o[3], fin = o[4], sp_unit = o[5], dr_unit = o[6])
end

"Modellrenditen (`.sl_backcast_mr`; modell 0 Struktur, 1 linear, 2 Basis c1)."
function backcast_mr(modell, x, c1, c2, leverage, ab, sp, dr, par)
    s = _fv(sp); out = zeros(length(s))
    xv = x === nothing ? nothing : _fv(x); c1v = c1 === nothing ? nothing : _fv(c1); c2v = c2 === nothing ? nothing : _fv(c2)
    abv = ab === nothing ? nothing : _fv(ab)
    drv = _fv(dr); pv = _fv(par)
    cx = _ctx()
    st = GC.@preserve xv c1v c2v abv ccall((:sl_backcast_mr, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64,
                Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}),
               cx, length(s), Cint(modell), _bclen(xv), _bcptr(xv), _bclen(c1v), _bcptr(c1v), _bclen(c2v), _bcptr(c2v),
               Float64(leverage), _bclen(abv), _bcptr(abv), s, _bclen(drv), drv, _bclen(pv), pv, out)
    _finish(cx, st)
    out
end

"Lag-Suche (`.sl_backcast_lag`); (cors, sd0, lag, code)."
function backcast_lag(x, prod, leverage)
    xv = _fv(x); cors = zeros(5); sd0 = zeros(Cint, 5); lag = Ref{Cint}(0); code = Ref{Cint}(0)
    pv = _fv(prod)
    cx = _ctx()
    st = ccall((:sl_backcast_lag, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}, Int64, Ptr{Cint},
                Ref{Cint}, Ref{Cint}),
               cx, length(xv), xv, _bclen(pv), pv, Float64(leverage), _bclen(cors), cors, _bclen(sd0), sd0, lag, code)
    _finish(cx, st)
    (cors = cors, sd0 = Int.(sd0), lag = Int(lag[]), code = Int(code[]))
end

"Fit-Fenster (`.sl_backcast_window`); (w0, w1, pos (relativ, 1-basiert), logp, code)."
function backcast_window(prod, idx, day, start, end_, lo = 0, hi = 0)
    p = _fv(prod); n = length(p); ps = zeros(Int32, n); lp = zeros(n)
    w0 = Ref{Int64}(0); w1 = Ref{Int64}(0); no = Ref{Int64}(0); code = Ref{Cint}(0)
    iv = _fv(idx); dv = _fv(day)
    cx = _ctx()
    st = ccall((:sl_backcast_window, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Float64, Int64,
                Ptr{Cint}, Int64, Int64, Ref{Int64}, Ref{Int64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Ref{Int64},
                Ref{Cint}),
               cx, n, p, _bclen(iv), iv, _bclen(dv), dv, Float64(start), Float64(end_), Int64(0), Ptr{Cint}(C_NULL),
               Int64(lo), Int64(hi), w0, w1, _bclen(ps), ps, _bclen(lp), lp, no, code)
    _finish(cx, st)
    (w0 = Int(w0[]), w1 = Int(w1[]), pos = Int.(ps[1:no[]]), logp = lp[1:no[]], code = Int(code[]))
end

"Regressionspaare (`.sl_backcast_regpairs`); (y, x)."
function backcast_regpairs(prod, x, dd, pos, lo)
    ps = Int32[Int32(p) for p in pos]; y = zeros(length(ps)); xx = zeros(length(ps)); dz = zeros(length(ps))
    k = Ref{Int64}(0); pv = _fv(prod); xv = _fv(x); ddv = _fv(dd)
    cx = _ctx()
    st = ccall((:sl_backcast_regpairs, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64,
                Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Int64}),
               cx, length(pv), pv, _bclen(xv), xv, _bclen(ddv), ddv, length(ps), ps, Int64(lo), y, xx, dz, k)
    _finish(cx, st)
    (y = y[1:k[]], x = xx[1:k[]], dd = dz[1:k[]])
end

"Gefittete Parameter (`.sl_backcast_fitset`); (fit, codes)."
function backcast_fitset(modell, leverage, fit)
    fv = Int32[Int32(k) for k in fit]; o = zeros(Int32, 3); no = Ref{Cint}(0); codes = zeros(Cint, 3); nc = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_fitset, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Cint, Float64, Cint, Ptr{Int32}, Int64, Ptr{Int32}, Ref{Cint}, Int64, Ptr{Cint},
                Ref{Cint}),
               cx, Cint(0), Cint(modell), Float64(leverage), Cint(length(fv)), fv, _bclen(o), o, no, _bclen(codes),
               codes, nc)
    _finish(cx, st)
    (fit = Int.(o[1:no[]]), codes = Int.(codes[1:nc[]]))
end

"Verkettungszeile (`.sl_backcast_k0`); (k0, last_obs, code)."
function backcast_k0(prod, day, modus, sday)
    p = _fv(prod); k0 = Ref{Int64}(0); last = Ref{Int64}(0); code = Ref{Cint}(0)
    dv = _fv(day)
    cx = _ctx()
    st = ccall((:sl_backcast_k0, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Float64, Ref{Int64}, Ref{Int64}, Ref{Cint}),
               cx, length(p), p, _bclen(dv), dv, Cint(modus), Float64(sday), k0, last, code)
    _finish(cx, st)
    (k0 = Int(k0[]), last_obs = Int(last[]), code = Int(code[]))
end

"Reststreuung (`.sl_backcast_resid`, seit 1.7.0); (pool_n, back_n, out)."
function backcast_resid(prod, r_mod, lo, hi, k0, draws = nothing)
    p = _fv(prod); n = length(p); np_ = Ref{Int64}(0); nb = Ref{Int64}(0)
    dr = draws === nothing ? nothing : Int32[Int32(d) for d in draws]
    out = draws === nothing ? Float64[] : zeros(n)
    rm = _fv(r_mod)
    cx = _ctx()
    st = ccall((:sl_backcast_resid, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64, Int64, Int64, Ptr{Int32},
                Ref{Int64}, Ref{Int64}, Ptr{Float64}),
               cx, n, p, _bclen(rm), rm, Int64(lo), Int64(hi), Int64(k0), _bclen(dr),
               dr === nothing ? Ptr{Int32}(C_NULL) : dr, np_, nb, draws === nothing ? Ptr{Float64}(C_NULL) : out)
    _finish(cx, st)
    (pool_n = Int(np_[]), back_n = Int(nb[]), out = out)
end

"Verkettung (`.sl_backcast_chain`); (value, ret, model, source (0/1/2), last_obs, f0); seit 1.7.0 mit handel und resid."
function backcast_chain(prod, idx, r_mod, k0, fill, rebase; handel = nothing, resid = nothing)
    p = _fv(prod); hd = handel === nothing ? nothing : Cint[h ? 1 : 0 for h in handel]
    n = hd === nothing ? length(p) : length(hd); v = zeros(n); rt = zeros(n); md = zeros(n); src = zeros(Cint, n)
    last = Ref{Int64}(0); f0 = Ref{Int64}(0)
    iv = _fv(idx); rm = _fv(r_mod); rs = resid === nothing ? nothing : _fv(resid)
    cx = _ctx()
    st = GC.@preserve rs ccall((:sl_backcast_chain, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Cint}, Int64,
                Ptr{Float64}, Int64, Cint, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Ref{Int64},
                Ref{Int64}),
               cx, n, _bclen(p), p, _bclen(iv), iv, _bclen(rm), rm, hd === nothing ? Ptr{Cint}(C_NULL) : hd, _bclen(rs),
               _bcptr(rs), Int64(k0), Cint(fill), Float64(rebase), v, rt, md, src, last, f0)
    _finish(cx, st)
    (value = v, ret = rt, model = md, source = Int.(src), last_obs = Int(last[]), f0 = Int(f0[]))
end
