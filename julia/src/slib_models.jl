# SLib – Hüllen der Modelle der C-Bibliothek slc über ccall: GARCH/GJR(1,1), GPD,
# DCC(1,1), MS-GARCH und univariates HMM, Bootstrap-Kerne.
#
# Gegenstück zu r/R/slc_models.R und python/simlev/_lib_models.py. Die Rechnung steht in
# deps/core/slc_{garch,gpd,dcc,msgarch,boot}.cpp (Kopien von core/), gebaut von deps/build.jl in
# libslc. Fehlertexte und Warnungen kommen aus dem Kern. Ergebnisse als RList (Reihenfolge wie R).
# Die Bootstrap-Kerne ziehen aus einem Stream bzw. dem globalen Zustand (_draw).
#
# Seit 1.0.0/b rufen die Ports diese Hüllen an denselben Stellen wie R. Eingebunden am Ende von
# slib.jl (Modul SLib); RList steht im übergeordneten Modul (_P aus slib_opt.jl).

const _GARCH_METHODS = ("konstant", "ml", "momente", "konstant")   # seit 1.6.7 Code 3: Randlösung
# SL_MSGARCH_MAXSTART in slc_models.h: 20 (bis 1.0.0 12)

_fv(x) = vec(collect(Float64, x))      # seit 1.6.4 eine Kopie (bis 1.6.3 zwei), neues Feld wie bisher
_iv(x) = Vector{Int32}(vec(collect(x)))
function _fm(x)
    m = x isa AbstractMatrix ? Matrix{Float64}(x) : reshape(_fv(x), :, 1)
    m
end

# ── GARCH(1,1) / GJR-GARCH(1,1) ─────────────────────────────────────────────

"Filter wie der frühere `.garch_filter`: s2[1] = s2_init, Untergrenze 1e-14."
function garch11_filter(eps, omega, alpha, beta, gamma, s2_init)
    e = _fv(eps); out = similar(e)
    cx = _ctx()
    st = ccall((:sl_garch11_filter, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Float64, Float64, Float64, Float64, Float64, Ptr{Float64}),
               cx, Cint(length(e)), e, Float64(omega), Float64(alpha), Float64(beta), Float64(gamma), Float64(s2_init), out)
    _finish(cx, st)
    out
end

"NLL an par = (mu, omega, alpha, beta[, gamma]); s2_init `nothing`: Stichprobenvarianz."
function garch11_nll(e, par; gjr = false, s2_init = nothing)
    p = zeros(5); pv = _fv(par)
    length(pv) in (4, 5) || error("garch11_nll: par muss 4 oder 5 Werte haben (mu, omega, alpha, beta[, gamma]).")   # seit 1.6.4 wie R
    p[1:length(pv)] = pv
    ev = _fv(e); v = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_garch11_nll, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}, Float64, Ref{Float64}),
               cx, Cint(length(ev)), ev, Cint(gjr), p, s2_init === nothing ? NaN : Float64(s2_init), v)
    _finish(cx, st)
    v[]
end

"""GJR-NLL und analytischer Gradient an `theta` = (mu, log omega, a, g, b) (Vorwärtsrekursion der Ableitungen
von s2, wie im Fit); RList(value, gradient), nicht endlich: value = Inf, gradient = NaN.
auch sGARCH (`gjr = false`, `theta` = (mu, log omega, a, b))."""
function garch11_grad(theta, e; gjr = true, s2_init = nothing)
    ev = _fv(e); th = _fv(theta); v = Ref{Float64}(0.0); np = gjr ? 5 : 4
    length(th) == np || error("interner Fehler: theta hat die falsche Länge")
    gr = Vector{Float64}(undef, np)
    cx = _ctx()
    st = ccall((:sl_garch11_grad, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}, Float64, Ref{Float64}, Ptr{Float64}),
               cx, Cint(length(ev)), ev, Cint(gjr), th, s2_init === nothing ? NaN : Float64(s2_init), v, gr)
    _finish(cx, st)
    _P.RList("value" => v[], "gradient" => gr)
end

"ML-Punktschätzer; RList(mu, omega, alpha, beta, gamma, loglik, convergence, method)."
function garch11_fit(e; gjr = false)
    ev = _fv(e); p = zeros(5); ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_garch11_fit, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Cvoid}, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Cint(length(ev)), ev, Cint(gjr), C_NULL, p, ll, code)
    _finish(cx, st)
    _P.RList("mu" => p[1], "omega" => p[2], "alpha" => p[3], "beta" => p[4], "gamma" => p[5],
             "loglik" => ll[], "convergence" => Int(code[]), "method" => "ml")
end

"GARCH(1,1) / GJR-GARCH(1,1) wie `_fit_garch11` (ML -> Momente)."
function fit_garch11(e; gjr = false, quiet = false)
    ev = _fv(e); n = length(ev)
    p = zeros(5); s2 = Vector{Float64}(undef, n); z = Vector{Float64}(undef, n)
    ll = Ref{Float64}(0.0); code = Ref{Cint}(0); meth = Ref{Cint}(0); s2i = Ref{Float64}(0.0); pers = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_garch11_estimate, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint}, Ptr{Float64}, Ptr{Float64},
                Ref{Float64}, Ref{Float64}), cx, Cint(n), ev, Cint(gjr), p, ll, code, meth, s2, z, s2i, pers)
    _finish(cx, st)
    method = _GARCH_METHODS[meth[] + 1]
    # seit 1.6.7 Code 3: Randlösung, Rückfall auf konstante Schwankung mit Hinweis
    meth[] == 3 && SimLev.Bootstrap._message(SimLev.chk_msg("m.garch_rand"))
    # seit 1.6.7 mit persistence = 0 (bis 1.6.6 fehlte das Feld: Fehler "argument is of length zero" im Bootstrap)
    if method == "konstant"
        return _P.RList("mu" => p[1], "omega" => p[2], "alpha" => 0.0, "beta" => 0.0, "gamma" => 0.0, "s2" => s2, "z" => z,
                        "method" => "konstant", "persistence" => 0.0, "s2_init" => s2i[])
    end
    method == "momente" && !quiet && @warn SimLev.chk_msg("m.garch_momente")
    _P.RList("mu" => p[1], "omega" => p[2], "alpha" => p[3], "beta" => p[4], "gamma" => p[5], "s2" => s2, "z" => z,
             "method" => method, "persistence" => pers[], "s2_init" => s2i[])
end

# ── Verallgemeinerte Pareto-Verteilung ──────────────────────────────────────

function gpd_nll(x, scale, shape)
    v = _fv(x); r = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_gpd_nll, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Float64, Float64, Ref{Float64}),
               cx, Cint(length(v)), v, Float64(scale), Float64(shape), r)
    _finish(cx, st)
    r[]
end

function gpd_pwm(x)
    v = _fv(x); a = Ref{Float64}(0.0); b = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_gpd_pwm, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Ref{Float64}, Ref{Float64}), cx, Cint(length(v)), v, a, b)
    _finish(cx, st)
    _P.RList("scale" => a[], "shape" => b[])
end

"ML der Überschreitungen (>= 0); RList(scale, shape, loglik, convergence)."
function gpd_fit(x)
    v = _fv(x); a = Ref{Float64}(0.0); b = Ref{Float64}(0.0); ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_gpd_fit, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Cvoid}, Ref{Float64}, Ref{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Cint(length(v)), v, C_NULL, a, b, ll, code)
    _finish(cx, st)
    _P.RList("scale" => a[], "shape" => b[], "loglik" => ll[], "convergence" => Int(code[]))
end

# ── DCC(1,1) ────────────────────────────────────────────────────────────────

"wie `dcc_filter`: RList(nll, R, ok)."
function dcc_filter(Z, a, b, Qbar, keep)
    z = _fm(Z); q = _fm(Qbar); n, k = size(z)
    size(q) == (k, k) || error("interner Fehler: Qbar muss k x k sein")
    np = k * (k - 1) ÷ 2
    R = keep ? Matrix{Float64}(undef, n, np) : Matrix{Float64}(undef, 0, 0)
    nll = Ref{Float64}(0.0); ok = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_dcc_filter, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Float64, Float64, Ptr{Float64}, Cint, Ref{Float64}, Ptr{Float64}, Ref{Cint}),
               cx, Cint(n), Cint(k), z, Float64(a), Float64(b), q, Cint(keep), nll, keep ? pointer(R) : Ptr{Float64}(C_NULL), ok)
    _finish(cx, st)
    _P.RList("nll" => nll[], "R" => R, "ok" => ok[] != 0)
end

"Schätzung von (a, b) ganz in C; RList(a, b, nll, convergence, par)."
function dcc_fit(Z, Qbar)
    z = _fm(Z); q = _fm(Qbar); n, k = size(z)
    size(q) == (k, k) || error("interner Fehler: Qbar muss k x k sein")
    a = Ref{Float64}(0.0); b = Ref{Float64}(0.0); nll = Ref{Float64}(0.0); code = Ref{Cint}(0); th = zeros(2)
    cx = _ctx()
    st = ccall((:sl_dcc_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Cvoid}, Ref{Float64}, Ref{Float64}, Ref{Float64}, Ref{Cint}, Ptr{Float64}),
               cx, Cint(n), Cint(k), z, q, C_NULL, a, b, nll, code, th)
    _finish(cx, st)
    _P.RList("a" => a[], "b" => b[], "nll" => nll[], "convergence" => Int(code[]), "par" => th)
end

# ── Backcast ───────────────────────────────────────────────────────────

# prob = (x oder nothing, c1, c2 oder nothing, lev, sp, dr, pos (1-basiert), logp, (objective, loss, horizon), hw)
function _bc_args(prob)
    x, c1, c2, lev, sp, dr, pos, logp, opt, hw = prob
    c1v = _fv(c1)
    (x === nothing ? nothing : _fv(x), c1v, c2 === nothing ? nothing : _fv(c2), Float64(lev), _fv(sp), _fv(dr),
     Int32[Int32(p) for p in pos], _fv(logp), Cint(opt[1]), Cint(opt[2]), Cint(opt[3]), Float64(hw))
end
_bcptr(v) = v === nothing ? Ptr{Float64}(C_NULL) : pointer(v)

"Zielfunktion von backcast_fit in C (`.sl_backcast_obj`); RList(value, gradient)."
function backcast_obj(prob, par, fit; grad = false)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    pv = _fv(par); fv = Int32[Int32(k) for k in fit]; f = Ref{Float64}(0.0); g = zeros(length(fv))
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_obj, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Int32}, Ptr{Float64},
                Cint, Cint, Cint, Float64, Cint, Ptr{Float64}, Cint, Ptr{Int32}, Ref{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}),
               cx, Cint(length(c1)), _bcptr(x), c1, _bcptr(c2), lev, sp, dr, Cint(length(pos)), pos, logp,
               ob, lo, ho, hw, Cint(0), pv, Cint(length(fv)), fv, f, grad ? pointer(g) : Ptr{Float64}(C_NULL), Ptr{Float64}(C_NULL), Ptr{Float64}(C_NULL))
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
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Int32},
                Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Ptr{Float64}, Cint, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Cvoid}, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint}),
               cx, Cint(length(c1)), _bcptr(x), c1, _bcptr(c2), lev, sp, dr, Cint(length(pos)), pos, logp,
               ob, lo, ho, hw, Cint(0), pv, Cint(length(fv)), fv, lw, up, C_NULL, out, v, code, rd)
    _finish(cx, st)
    rand && return _P.RList("par" => out, "value" => v[], "convergence" => Int(code[]), "rand" => Int(rd[]))
    _P.RList("par" => out, "value" => v[], "convergence" => Int(code[]))
end

# seit 1.6.7: Rechenteile von backcast_fit und backcast im Kern (core/slc_backcast.cpp), eine Zielfunktion für alle
# Suchwege; Positionen 1-basiert

"Zielwert mit Fehlervektoren (`.sl_backcast_err`); (value, level, ret)."
function backcast_err(prob, par)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    pv = _fv(par); f = Ref{Float64}(0.0); no = length(pos)
    el = zeros(no); er = zeros(max(no - Int(ho), 0))
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_obj, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Int32},
                Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Ptr{Float64}, Cint, Ptr{Int32}, Ref{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}),
               cx, Cint(length(c1)), _bcptr(x), c1, _bcptr(c2), lev, sp, dr, Cint(no), pos, logp, ob, lo, ho, hw, Cint(0),
               pv, Cint(0), Ptr{Int32}(C_NULL), f, Ptr{Float64}(C_NULL), el, er)
    _finish(cx, st)
    (value = f[], level = el, ret = er)
end

function backcast_loss(e, loss)
    ev = _fv(e); v = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_backcast_loss, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Float64}), cx, length(ev), ev, Cint(loss), v)
    _finish(cx, st)
    v[]
end

"Gitter (`.sl_backcast_grid`); (vals, best (1-basiert), value, metrics (6 Indizes oder nothing), rand)."
function backcast_grid(prob, par0, which, grid, metrics::Bool)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    g = _fv(grid); vals = zeros(length(g)); ib = Ref{Int64}(0); vmin = Ref{Float64}(0.0); mb = zeros(Int32, 6); rd = Ref{Cint}(0)
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_grid, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Int32},
                Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Cint, Ptr{Float64}, Ref{Int64}, Ref{Float64}, Ptr{Int32}, Ref{Cint}),
               cx, Cint(length(c1)), _bcptr(x), c1, _bcptr(c2), lev, sp, dr, Cint(length(pos)), pos, logp, ob, lo, ho, hw,
               Cint(0), _fv(par0), Cint(which), length(g), g, Cint(metrics), vals, ib, vmin, mb, rd)
    _finish(cx, st)
    (vals = vals, best = Int(ib[]), value = vmin[], metrics = metrics ? Int.(mb) : nothing, rand = rd[] != 0)
end

"Brent (`.sl_backcast_fit1`); (par, value, nbad, rand)."
function backcast_fit1(prob, par0, which, lower, upper, tol)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    t = Ref{Float64}(0.0); v = Ref{Float64}(0.0); nb = Ref{Int64}(0); rd = Ref{Cint}(0)
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_fit1, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Int32},
                Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Ptr{Float64}, Cint, Float64, Float64, Float64, Ref{Float64}, Ref{Float64}, Ref{Int64}, Ref{Cint}),
               cx, Cint(length(c1)), _bcptr(x), c1, _bcptr(c2), lev, sp, dr, Cint(length(pos)), pos, logp, ob, lo, ho, hw,
               Cint(0), _fv(par0), Cint(which), Float64(lower), Float64(upper), Float64(tol), t, v, nb, rd)
    _finish(cx, st)
    (par = t[], value = v[], nbad = Int(nb[]), rand = rd[] != 0)
end

"Beste Spalte je Kennzahl (1-basiert) einer Fehlermatrix (Zeilen = Beobachtungen)."
function backcast_metric_table(err::AbstractMatrix)
    e = Matrix{Float64}(err); b = zeros(Int32, 6)
    cx = _ctx()
    st = ccall((:sl_backcast_metric_table, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}),
               cx, size(e, 1), size(e, 2), e, b, Ptr{Float64}(C_NULL))
    _finish(cx, st)
    Int.(b)
end

"Diagnosen (`.sl_backcast_diag`); (out (9), rel, flags)."
function backcast_diag(r, pos, logp, day)
    rv = _fv(r); ps = Int32[Int32(p) for p in pos]; out = zeros(9); rel = zeros(length(ps)); fl = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_diag, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Cint}),
               cx, Cint(length(rv)), rv, Cint(length(ps)), ps, _fv(logp), _fv(day), out, rel, fl)
    _finish(cx, st)
    (out = out, rel = rel, flags = Int(fl[]))
end

"Rechenteil von `.bc_prepare` (`.sl_backcast_prep`); (x, dd, ter_cost, fin, sp_unit, dr_unit)."
function backcast_prep(idx, day, ter, rate, leverage, geometric::Bool, ter_basis, rate_basis, lag)
    iv = _fv(idx); n = length(iv); o = [zeros(n) for _ in 1:6]
    cx = _ctx()
    st = ccall((:sl_backcast_prep, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Cint, Float64, Float64, Int64,
                Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}),
               cx, n, iv, _fv(day), _fv(ter), _fv(rate), Float64(leverage), Cint(geometric), Float64(ter_basis),
               Float64(rate_basis), Int64(lag), o[1], o[2], o[3], o[4], o[5], o[6])
    _finish(cx, st)
    (x = o[1], dd = o[2], ter_cost = o[3], fin = o[4], sp_unit = o[5], dr_unit = o[6])
end

"Modellrenditen (`.sl_backcast_mr`; modell 0 Struktur, 1 linear, 2 Basis c1)."
function backcast_mr(modell, x, c1, c2, leverage, ab, sp, dr, par)
    s = _fv(sp); out = zeros(length(s))
    xv = x === nothing ? nothing : _fv(x); c1v = c1 === nothing ? nothing : _fv(c1); c2v = c2 === nothing ? nothing : _fv(c2)
    abv = ab === nothing ? nothing : _fv(ab)
    cx = _ctx()
    st = GC.@preserve xv c1v c2v abv ccall((:sl_backcast_mr, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                Ptr{Float64}, Ptr{Float64}),
               cx, length(s), Cint(modell), _bcptr(xv), _bcptr(c1v), _bcptr(c2v), Float64(leverage), _bcptr(abv), s, _fv(dr),
               _fv(par), out)
    _finish(cx, st)
    out
end

"Lag-Suche (`.sl_backcast_lag`); (cors, sd0, lag, code)."
function backcast_lag(x, prod, leverage)
    xv = _fv(x); cors = zeros(5); sd0 = zeros(Cint, 5); lag = Ref{Cint}(0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_lag, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Cint}, Ref{Cint}, Ref{Cint}),
               cx, length(xv), xv, _fv(prod), Float64(leverage), cors, sd0, lag, code)
    _finish(cx, st)
    (cors = cors, sd0 = Int.(sd0), lag = Int(lag[]), code = Int(code[]))
end

"Fit-Fenster (`.sl_backcast_window`); (w0, w1, pos (relativ, 1-basiert), logp, code)."
function backcast_window(prod, idx, day, start, end_, lo = 0, hi = 0)
    p = _fv(prod); n = length(p); ps = zeros(Int32, n); lp = zeros(n)
    w0 = Ref{Int64}(0); w1 = Ref{Int64}(0); no = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_window, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Ptr{Cint}, Int64, Int64, Ref{Int64},
                Ref{Int64}, Ptr{Int32}, Ptr{Float64}, Ref{Int64}, Ref{Cint}),
               cx, n, p, _fv(idx), _fv(day), Float64(start), Float64(end_), Ptr{Cint}(C_NULL), Int64(lo), Int64(hi), w0, w1, ps, lp, no, code)
    _finish(cx, st)
    (w0 = Int(w0[]), w1 = Int(w1[]), pos = Int.(ps[1:no[]]), logp = lp[1:no[]], code = Int(code[]))
end

"Regressionspaare (`.sl_backcast_regpairs`); (y, x)."
function backcast_regpairs(prod, x, dd, pos, lo)
    ps = Int32[Int32(p) for p in pos]; y = zeros(length(ps)); xx = zeros(length(ps)); dz = zeros(length(ps))
    k = Ref{Int64}(0); pv = _fv(prod)
    cx = _ctx()
    st = ccall((:sl_backcast_regpairs, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64},
                Ptr{Float64}, Ptr{Float64}, Ref{Int64}),
               cx, length(pv), pv, _fv(x), _fv(dd), length(ps), ps, Int64(lo), y, xx, dz, k)
    _finish(cx, st)
    (y = y[1:k[]], x = xx[1:k[]], dd = dz[1:k[]])
end

"Gefittete Parameter (`.sl_backcast_fitset`); (fit, codes)."
function backcast_fitset(modell, leverage, fit)
    fv = Int32[Int32(k) for k in fit]; o = zeros(Int32, 3); no = Ref{Cint}(0); codes = zeros(Cint, 3); nc = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_fitset, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Cint, Float64, Cint, Ptr{Int32}, Ptr{Int32}, Ref{Cint}, Ptr{Cint}, Ref{Cint}),
               cx, Cint(0), Cint(modell), Float64(leverage), Cint(length(fv)), fv, o, no, codes, nc)
    _finish(cx, st)
    (fit = Int.(o[1:no[]]), codes = Int.(codes[1:nc[]]))
end

"Verkettungszeile (`.sl_backcast_k0`); (k0, last_obs, code)."
function backcast_k0(prod, day, modus, sday)
    p = _fv(prod); k0 = Ref{Int64}(0); last = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_k0, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Cint, Float64, Ref{Int64}, Ref{Int64}, Ref{Cint}),
               cx, length(p), p, _fv(day), Cint(modus), Float64(sday), k0, last, code)
    _finish(cx, st)
    (k0 = Int(k0[]), last_obs = Int(last[]), code = Int(code[]))
end

"Reststreuung (`.sl_backcast_resid`, seit 1.6.7); (pool_n, back_n, out)."
function backcast_resid(prod, r_mod, lo, hi, k0, draws = nothing)
    p = _fv(prod); n = length(p); np_ = Ref{Int64}(0); nb = Ref{Int64}(0)
    dr = draws === nothing ? nothing : Int32[Int32(d) for d in draws]
    out = draws === nothing ? Float64[] : zeros(n)
    cx = _ctx()
    st = ccall((:sl_backcast_resid, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Int64, Int64, Ptr{Int32}, Ref{Int64}, Ref{Int64},
                Ptr{Float64}),
               cx, n, p, _fv(r_mod), Int64(lo), Int64(hi), Int64(k0), dr === nothing ? Ptr{Int32}(C_NULL) : dr, np_, nb,
               draws === nothing ? Ptr{Float64}(C_NULL) : out)
    _finish(cx, st)
    (pool_n = Int(np_[]), back_n = Int(nb[]), out = out)
end

"Verkettung (`.sl_backcast_chain`); (value, ret, model, source (0/1/2), last_obs, f0); seit 1.6.7 mit handel und resid."
function backcast_chain(prod, idx, r_mod, k0, fill, rebase; handel = nothing, resid = nothing)
    p = _fv(prod); hd = handel === nothing ? nothing : Cint[h ? 1 : 0 for h in handel]
    n = hd === nothing ? length(p) : length(hd); v = zeros(n); rt = zeros(n); md = zeros(n); src = zeros(Cint, n)
    last = Ref{Int64}(0); f0 = Ref{Int64}(0)
    cx = _ctx()
    st = ccall((:sl_backcast_chain, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Ptr{Float64}, Int64, Cint, Float64,
                Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Ref{Int64}, Ref{Int64}),
               cx, n, p, _fv(idx), _fv(r_mod), hd === nothing ? Ptr{Cint}(C_NULL) : hd,
               resid === nothing ? Ptr{Float64}(C_NULL) : _fv(resid), Int64(k0),
               Cint(fill), Float64(rebase), v, rt, md, src, last, f0)
    _finish(cx, st)
    (value = v, ret = rt, model = md, source = Int.(src), last_obs = Int(last[]), f0 = Int(f0[]))
end

# ── MS-GARCH und HMM ────────────────────────────────────────────────────────

function _gjr(model)
    model in ("sGARCH", "gjrGARCH") || error("interner Fehler: model muss \"sGARCH\" oder \"gjrGARCH\" sein")
    model == "gjrGARCH"
end
_h1(h1) = h1 === nothing ? NaN : Float64(h1)
_npar(K, gjr) = Int(ccall((:sl_msgarch_npar, LIBSLC), Cint, (Cint, Cint), Cint(K), Cint(gjr)))

"wie `ms_garch_filter`: RList(loglik, h, pred, filt, lB)."
function ms_garch_filter(y, omega, alpha, beta, gamma, P, xi0, h1)
    yv = _fv(y); om = _fv(omega); K = length(om); n = length(yv)
    1 <= K <= 1000 || error("ms_garch_filter: 'omega' muss 1 bis 1000 Werte haben (einen je Regime).")
    al = _fv(alpha); be = _fv(beta); ga = _fv(gamma); Pm = _fv(P); xi = _fv(xi0)
    (length(al) == K && length(be) == K && length(ga) == K && length(Pm) == K * K && length(xi) == K) ||
        error("interner Fehler: Längen der Regimeparameter")
    h = Matrix{Float64}(undef, n, K); pr = similar(h); fl = similar(h); lb = similar(h); ll = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_msgarch_filter, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Float64}),
               cx, Cint(n), yv, Cint(K), om, al, be, ga, Pm, xi, Float64(h1), h, pr, fl, lb, ll)
    _finish(cx, st)
    _P.RList("loglik" => ll[], "h" => h, "pred" => pr, "filt" => fl, "lB" => lb)
end

function ms_garch_nll(theta, y, K, model; h1 = nothing)
    g = _gjr(model); yv = _fv(y); th = _fv(theta); v = Ref{Float64}(0.0)
    1 <= K <= 1000 || error("interner Fehler: K")
    length(th) == _npar(K, g) || error("interner Fehler: theta hat die falsche Länge")
    cx = _ctx()
    st = ccall((:sl_msgarch_nll, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Ptr{Float64}, Float64, Ref{Float64}),
               cx, Cint(length(yv)), yv, Cint(K), Cint(g), th, _h1(h1), v)
    _finish(cx, st)
    v[]
end

"NLL und analytischer Gradient an `theta` (vorwärts mitdifferenzierter Hamilton-Filter); RList(value, gradient)."
function ms_garch_grad(theta, y, K, model; h1 = nothing)
    g = _gjr(model); yv = _fv(y); th = _fv(theta); v = Ref{Float64}(0.0)
    1 <= K <= 64 || error("interner Fehler: K")
    length(th) == _npar(K, g) || error("interner Fehler: theta hat die falsche Länge")
    gr = Vector{Float64}(undef, _npar(K, g))
    cx = _ctx()
    st = ccall((:sl_msgarch_grad, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Ptr{Float64}, Float64, Ref{Float64}, Ptr{Float64}),
               cx, Cint(length(yv)), yv, Cint(K), Cint(g), th, _h1(h1), v, gr)
    _finish(cx, st)
    _P.RList("value" => v[], "gradient" => gr)
end

"Startpunkte wie `_ms_garch_fit` (Spalten: HMM-Start, falls gelungen, dann Rang-Start); `all`: danach die übrigen Rasterpunkte."
function ms_garch_starts(y, K, model; h1 = nothing, all = false)
    g = _gjr(model); yv = _fv(y)
    2 <= K <= 64 || error("MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: $(K))")
    # Puffer npar x SL_MSGARCH_MAXSTART; die Grenze fragt Julia seit 1.6.4 beim Kern ab (wie Python)
    np = _npar(K, g); out = Vector{Float64}(undef, Int(ccall((:sl_msgarch_maxstart, LIBSLC), Cint, ())) * np); ns = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_msgarch_starts, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Float64, Cint, Ref{Cint}, Ptr{Float64}),
               cx, Cint(length(yv)), yv, Cint(K), Cint(g), _h1(h1), Cint(all), ns, out)
    _finish(cx, st)
    reshape(out[1:np * ns[]], np, Int(ns[]))
end

function ms_garch_fitstarts(y, K, model, starts; h1 = nothing)
    g = _gjr(model); yv = _fv(y); s = _fm(starts); np = _npar(K, g)
    size(s, 1) == np || error("interner Fehler: starts muss $(np) Zeilen haben")
    th = Vector{Float64}(undef, np); v = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_msgarch_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Cint, Ptr{Float64}, Float64, Ptr{Cvoid}, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Cint(length(yv)), yv, Cint(K), Cint(g), Cint(size(s, 2)), s, _h1(h1), C_NULL, th, v, code)
    _finish(cx, st)
    _P.RList("par" => th, "value" => v[], "convergence" => Int(code[]))
end

# Zahl der Threads aus cores wie `.sl_threads` (ganze Zahl; ungültig oder < 1 -> 1)
function _threads(cores)
    cores isa AbstractString && cores == "auto" && return auto_threads()   # seit 1.6.4: wie außerhalb paralleler Einheiten
    c = cores isa AbstractVector || cores isa Tuple ? (isempty(cores) ? NaN : first(cores)) : cores
    v = try Float64(c) catch; NaN end
    (isfinite(v) && abs(v) < 2.0^31) || return 1
    nt = trunc(Int, v)
    nt >= 1 ? nt : 1
end

"MS-GARCH-Modell wie `_ms_garch_fit`, ganz in C (Starts, BFGS, Sortierung, Viterbi); Starts auf bis zu `cores` Threads (Ergebnis unabhängig davon)."
function ms_garch_fit(y, K, model; cores = 1)
    _P.MsGarch._ms_garch_check(K, model)
    K = Int(K); yv = _fv(y); n = length(yv)
    om = Vector{Float64}(undef, K); al = similar(om); be = similar(om); ga = similar(om)
    P = Matrix{Float64}(undef, K, K); reg = Vector{Int32}(undef, n); s2 = Vector{Float64}(undef, n)
    ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_msgarch_estimate_mt, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                Ptr{Int32}, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Cint),
               cx, Cint(n), yv, Cint(K), Cint(model == "gjrGARCH"), om, al, be, ga, P, reg, s2, ll, code, Cint(_threads(cores)))
    _finish(cx, st)
    _P.RList("omega" => om, "alpha" => al, "beta" => be, "gamma" => ga, "P" => P, "regimes" => reg, "s2" => s2,
             "loglik" => ll[], "convergence" => Int(code[]))
end

function hmm_em_univ(x, K; win = 21, max_iter = 300, tol = 1e-7)
    2 <= K <= 64 || error("HMM: Anzahl Zustände muss zwischen 2 und 64 liegen (erhalten: $(K))")
    xv = _fv(x); mu = Vector{Float64}(undef, K); S = similar(mu); A = Matrix{Float64}(undef, K, K)
    ll = Ref{Float64}(0.0); it = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_hmm_em_univ, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Cint, Cint, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Cint(length(xv)), xv, Cint(K), Cint(win), Cint(max_iter), Float64(tol), mu, S, A, ll, it)
    _finish(cx, st)
    _P.RList("mu" => mu, "S" => S, "A" => A, "ll" => ll[], "iter" => Int(it[]))
end

function hmm_viterbi(lB, lA, lp0)
    b = _fm(lB); a = _fm(lA); n, K = size(b); p = _fv(lp0)
    size(a) == (K, K) || error("interner Fehler: lA muss K x K sein")
    length(p) == K || error("interner Fehler: lp0 muss die Länge K haben")   # seit 1.6.4 (bis 1.6.3 ungeprüft)
    out = Vector{Int32}(undef, n)
    cx = _ctx()
    st = ccall((:sl_hmm_viterbi, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}),
               cx, Cint(n), Cint(K), b, a, p, out)
    _finish(cx, st)
    out
end

# ── Bootstrap-Kerne (Zufall aus stream bzw. dem globalen Zustand) ───────────

function _nout(v)
    v < 0 && error("n_out muss >= 0 sein")
    Int(v)
end

function boot_idx_iid(n_src, n_out; stream = nothing)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_iid, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Ptr{Int32}), cx, st, Cint(n_src), Cint(length(out)), out)
        _finish(cx, s); out
    end
end

function boot_idx_block(n_src, n_out, block_length, circular; stream = nothing)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_block, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Cint, Cint, Ptr{Int32}),
                  cx, st, Cint(n_src), Cint(length(out)), Cint(block_length), Cint(circular), out)
        _finish(cx, s); out
    end
end

function boot_idx_stationary(n_src, n_out, L; stream = nothing)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_stationary, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Float64, Ptr{Int32}),
                  cx, st, Cint(n_src), Cint(length(out)), Float64(L), out)
        _finish(cx, s); out
    end
end

function boot_idx_regime(regimes, trans, n_out; stream = nothing)
    rg = _iv(regimes); tr = _fm(trans); K = size(tr, 1)
    size(tr, 2) == K || error("interner Fehler: trans muss quadratisch sein")
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_regime, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Ptr{Int32}, Cint, Ptr{Float64}, Cint, Ptr{Int32}),
                  cx, st, Cint(length(rg)), rg, Cint(K), tr, Cint(length(out)), out)
        _finish(cx, s); out
    end
end

function boot_idx_tails(n_out, p_l, p_r, bulk_idx, left_idx, right_idx; stream = nothing)
    b = _iv(bulk_idx); l = _iv(left_idx); r = _iv(right_idx)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_tails, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Cint, Float64, Float64, Cint, Ptr{Int32}, Cint, Ptr{Int32}, Cint, Ptr{Int32}, Ptr{Int32}),
                  cx, st, Cint(length(out)), Float64(p_l), Float64(p_r), Cint(length(b)), b, Cint(length(l)), l, Cint(length(r)), r, out)
        _finish(cx, s); out
    end
end

function boot_wild(returns, type; stream = nothing)
    x = _fm(returns); n, k = size(x); out = similar(x)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_wild, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Ptr{Float64}, Cint, Ptr{Float64}),
                  cx, st, Cint(n), Cint(k), x, Cint(type), out)
        _finish(cx, s); out
    end
end

function boot_reset(returns, p_break; stream = nothing)
    x = _fm(returns); n, k = size(x); out = similar(x)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_reset, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Ptr{Float64}, Float64, Ptr{Float64}),
                  cx, st, Cint(n), Cint(k), x, Float64(p_break), out)
        _finish(cx, s); out
    end
end

function boot_evt(returns, base, n_out, p_l, thresh_l, scale_l, shape_l, pool_l,
                  p_r, thresh_r, scale_r, shape_r, pool_r, bulk_idx; stream = nothing, joint = false)
    x = _fm(returns); n, k = size(x); no = _nout(n_out)
    pl = _iv(pool_l); pr = _iv(pool_r); bk = _iv(bulk_idx)
    out = Matrix{Float64}(undef, no, k); idx = Vector{Int32}(undef, no)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_evt, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Ptr{Float64}, Cint, Cint, Cint, Float64, Float64, Float64, Float64, Cint, Ptr{Int32},
                   Float64, Float64, Float64, Float64, Cint, Ptr{Int32}, Cint, Ptr{Int32}, Ptr{Float64}, Ptr{Int32}),
                  cx, st, Cint(n), Cint(k), x, Cint(base), Cint(joint ? 1 : 0), Cint(no), Float64(p_l), Float64(thresh_l), Float64(scale_l), Float64(shape_l),
                  Cint(length(pl)), pl, Float64(p_r), Float64(thresh_r), Float64(scale_r), Float64(shape_r), Cint(length(pr)), pr,
                  Cint(length(bk)), bk, out, idx)
        _finish(cx, s)
        _P.RList("ret" => out, "idx" => idx)
    end
end

function _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)
    cols = _iv(cross_cols)
    z = isempty(cols) ? zeros(0) : _fv(_fm(z_cross))
    (cols, _fv(cmu), _fv(com), _fv(cal), _fv(cbe), Vector{Int32}([Bool(v) ? 1 : 0 for v in cratio]), _fv(cs2), z)
end

function boot_garch(n_out, base, k, mu, omega, alpha, beta, gamma, s2_init, z_base, valid,
                    cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross; stream = nothing)
    no = _nout(n_out); zb = _fv(z_base); vl = _iv(valid)
    c = _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)
    m = length(c[1])
    all(length(c[i]) == m for i in 2:7) && length(c[8]) == m * length(zb) || error("interner Fehler: Längen der Kopplung")
    out = Matrix{Float64}(undef, no, Int(k)); idx = Vector{Int32}(undef, no)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_garch, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Cint, Float64, Float64, Float64, Float64, Float64, Float64, Cint, Ptr{Float64},
                   Cint, Ptr{Int32}, Cint, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64},
                   Ptr{Float64}, Ptr{Float64}, Ptr{Int32}),
                  cx, st, Cint(no), Cint(base), Cint(k), Float64(mu), Float64(omega), Float64(alpha), Float64(beta), Float64(gamma),
                  Float64(s2_init), Cint(length(zb)), zb, Cint(length(vl)), vl, Cint(m), c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8],
                  out, idx)
        _finish(cx, s)
        _P.RList("ret" => out, "idx" => idx)
    end
end

function boot_ms_garch(n_out, base, k, K, mu, omega, alpha, beta, gamma, phi, lambda,
                       trans, delta, unc_var, stat_prob, pools, z_base, cross_cols,
                       cmu, com, cal, cbe, cratio, cs2, z_cross; stream = nothing)
    no = _nout(n_out); K = Int(K); zb = _fv(z_base)
    pl = [_iv(p) for p in pools]
    length(pl) == K || error("interner Fehler: pools muss K Einträge haben")
    off = Int32[0; cumsum(Int32[length(p) for p in pl])]
    pidx = isempty(pl) ? Int32[] : reduce(vcat, pl; init = Int32[])
    v = [_fv(mu), _fv(omega), _fv(alpha), _fv(beta), _fv(gamma), _fv(phi), _fv(lambda), _fv(_fm(trans)), _fv(_fm(delta)),
         _fv(unc_var), _fv(stat_prob)]
    all(length(v[i]) == ((i == 8 || i == 9) ? K * K : K) for i in 1:11) || error("interner Fehler: Längen der Regimeparameter")
    c = _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)
    m = length(c[1])
    all(length(c[i]) == m for i in 2:7) && length(c[8]) == m * length(zb) || error("interner Fehler: Längen der Kopplung")
    out = Matrix{Float64}(undef, no, Int(k)); idx = Vector{Int32}(undef, no); reg = Vector{Int32}(undef, no)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_ms_garch, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Cint, Cint, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                   Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}, Cint,
                   Ptr{Float64}, Cint, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64},
                   Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}),
                  cx, st, Cint(no), Cint(base), Cint(k), Cint(K), v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11],
                  off, pidx, Cint(length(zb)), zb, Cint(m), c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], out, idx, reg)
        _finish(cx, s)
        _P.RList("ret" => out, "idx" => idx, "regime" => reg)
    end
end

# ── ohne Zufall ─────────────────────────────────────────────────────────────

function rolling_vol(x, window)
    v = _fv(x); out = similar(v)
    cx = _ctx()
    st = ccall((:sl_rolling_vol, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}), cx, Cint(length(v)), v, Cint(window), out)
    _finish(cx, st)
    out
end

# seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend)
function rolling_vol_days(x, day, days)
    v = _fv(x); d = _fv(day); out = similar(v)
    length(d) == length(v) || error("interner Fehler: day hat die falsche Länge")
    cx = _ctx()
    st = ccall((:sl_rolling_vol_days, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Float64, Ptr{Float64}),
               cx, Cint(length(v)), v, d, Float64(days), out)
    _finish(cx, st)
    out
end

# seit 1.6.5: stationäre Verteilung wie im Kern (direkt gelöst)
function msgarch_stat(P)
    M = Matrix{Float64}(P); K = size(M, 1)
    out = Vector{Float64}(undef, K)
    ccall((:sl_msgarch_stat, LIBSLC), Cvoid, (Cint, Ptr{Float64}, Ptr{Float64}), Cint(K), M, out)
    out
end

function assign_regimes(vol, thresh)
    v = _fv(vol); t = _fv(thresh); out = Vector{Int32}(undef, length(v))
    cx = _ctx()
    st = ccall((:sl_assign_regimes, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Cint, Ptr{Float64}, Ptr{Int32}),
               cx, Cint(length(v)), v, Cint(length(t)), t, out)
    _finish(cx, st)
    out
end

function estimate_trans_mat(regimes, K, alpha = 0.1)
    K >= 1 || error("K muss >= 1 sein")
    rg = _iv(regimes); out = Matrix{Float64}(undef, K, K)
    cx = _ctx()
    st = ccall((:sl_estimate_trans_mat, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Int32}, Cint, Float64, Ptr{Float64}),
               cx, Cint(length(rg)), rg, Cint(K), Float64(alpha), out)
    _finish(cx, st)
    out
end
