# julia/src/pz_gmo.jl – Prüfzugang GMO im Modul SLib: Einheiten, die nur die Tests erreichen (aus gmo_slib_models.jl).

"Filter wie der frühere `.garch_filter`: s2[1] = s2_init, Untergrenze 1e-14."
function garch11_filter(eps, omega, alpha, beta, gamma, s2_init)
    e = _fv(eps); out = similar(e)
    cx = _ctx()
    st = ccall((:sl_garch11_filter, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Float64, Float64, Float64, Float64, Ptr{Float64}),
               cx, Int64(length(e)), e, Float64(omega), Float64(alpha), Float64(beta), Float64(gamma), Float64(s2_init),
               out)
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
    st = ccall((:sl_garch11_nll, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Float64, Ref{Float64}),
               cx, Int64(length(ev)), ev, Cint(gjr), Int64(length(p)), p,
               s2_init === nothing ? NaN : Float64(s2_init), v)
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
    st = ccall((:sl_garch11_grad, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Float64, Ref{Float64}, Int64, Ptr{Float64}),
               cx, Int64(length(ev)), ev, Cint(gjr), Int64(length(th)), th,
               s2_init === nothing ? NaN : Float64(s2_init), v, Int64(length(gr)), gr)
    _finish(cx, st)
    _P.RList("value" => v[], "gradient" => gr)
end

"ML-Punktschätzer; RList(mu, omega, alpha, beta, gamma, loglik, convergence, method)."
function garch11_fit(e; gjr = false)
    ev = _fv(e); p = zeros(5); ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_garch11_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cvoid}, Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Int64(length(ev)), ev, Cint(gjr), Int64(0), C_NULL, Int64(length(p)), p, ll, code)
    _finish(cx, st)
    _P.RList("mu" => p[1], "omega" => p[2], "alpha" => p[3], "beta" => p[4], "gamma" => p[5],
             "loglik" => ll[], "convergence" => Int(code[]), "method" => "ml")
end

function gpd_nll(x, scale, shape)
    v = _fv(x); r = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_gpd_nll, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Float64, Ref{Float64}),
               cx, Int64(length(v)), v, Float64(scale), Float64(shape), r)
    _finish(cx, st)
    r[]
end

function gpd_pwm(x)
    v = _fv(x); a = Ref{Float64}(0.0); b = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_gpd_pwm, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ref{Float64}, Ref{Float64}),
               cx, Int64(length(v)), v, a, b)
    _finish(cx, st)
    _P.RList("scale" => a[], "shape" => b[])
end

"ML der Überschreitungen (>= 0); RList(scale, shape, loglik, convergence)."
function gpd_fit(x)
    v = _fv(x); a = Ref{Float64}(0.0); b = Ref{Float64}(0.0); ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_gpd_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Cvoid}, Ref{Float64}, Ref{Float64}, Ref{Float64},
                Ref{Cint}),
               cx, Int64(length(v)), v, Int64(0), C_NULL, a, b, ll, code)
    _finish(cx, st)
    _P.RList("scale" => a[], "shape" => b[], "loglik" => ll[], "convergence" => Int(code[]))
end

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
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Float64}),
               cx, Int64(n), yv, Cint(K), om, Int64(length(al)), al, Int64(length(be)), be, Int64(length(ga)), ga,
               Int64(length(Pm)), Pm, Int64(length(xi)), xi, Float64(h1), Int64(length(h)), h, Int64(length(pr)), pr,
               Int64(length(fl)), fl, Int64(length(lb)), lb, ll)
    _finish(cx, st)
    _P.RList("loglik" => ll[], "h" => h, "pred" => pr, "filt" => fl, "lB" => lb)
end

function ms_garch_nll(theta, y, K, model; h1 = nothing)
    g = _gjr(model); yv = _fv(y); th = _fv(theta); v = Ref{Float64}(0.0)
    1 <= K <= 1000 || error("interner Fehler: K")
    length(th) == _npar(K, g) || error("interner Fehler: theta hat die falsche Länge")
    cx = _ctx()
    st = ccall((:sl_msgarch_nll, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Int64, Ptr{Float64}, Float64, Ref{Float64}),
               cx, Int64(length(yv)), yv, Cint(K), Cint(g), Int64(length(th)), th, _h1(h1), v)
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
    st = ccall((:sl_msgarch_grad, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Int64, Ptr{Float64}, Float64, Ref{Float64}, Int64,
                Ptr{Float64}),
               cx, Int64(length(yv)), yv, Cint(K), Cint(g), Int64(length(th)), th, _h1(h1), v, Int64(length(gr)), gr)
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
    st = ccall((:sl_msgarch_starts, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Float64, Cint, Ref{Cint}, Int64, Ptr{Float64}),
               cx, Int64(length(yv)), yv, Cint(K), Cint(g), _h1(h1), Cint(all), ns, Int64(length(out)), out)
    _finish(cx, st)
    reshape(out[1:np * ns[]], np, Int(ns[]))
end

function ms_garch_fitstarts(y, K, model, starts; h1 = nothing)
    g = _gjr(model); yv = _fv(y); s = _fm(starts); np = _npar(K, g)
    size(s, 1) == np || error("interner Fehler: starts muss $(np) Zeilen haben")
    th = Vector{Float64}(undef, np); v = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_msgarch_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Cint, Int64, Ptr{Float64}, Float64, Int64, Ptr{Cvoid},
                Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Int64(length(yv)), yv, Cint(K), Cint(g), Cint(size(s, 2)), Int64(length(s)), s, _h1(h1), Int64(0),
               C_NULL, Int64(length(th)), th, v, code)
    _finish(cx, st)
    _P.RList("par" => th, "value" => v[], "convergence" => Int(code[]))
end

function hmm_em_univ(x, K; win = 21, max_iter = 300, tol = 1e-7)
    2 <= K <= 64 || error("HMM: Anzahl Zustände muss zwischen 2 und 64 liegen (erhalten: $(K))")
    xv = _fv(x); mu = Vector{Float64}(undef, K); S = similar(mu); A = Matrix{Float64}(undef, K, K)
    ll = Ref{Float64}(0.0); it = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_hmm_em_univ, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Ptr{Float64}, Ptr{Float64}, Int64,
                Ptr{Float64}, Ref{Float64}, Ref{Cint}),
               cx, Int64(length(xv)), xv, Cint(K), Cint(win), Cint(max_iter), Float64(tol), mu, S, Int64(length(A)), A,
               ll, it)
    _finish(cx, st)
    _P.RList("mu" => mu, "S" => S, "A" => A, "ll" => ll[], "iter" => Int(it[]))
end

function hmm_viterbi(lB, lA, lp0)
    b = _fm(lB); a = _fm(lA); n, K = size(b); p = _fv(lp0)
    size(a) == (K, K) || error("interner Fehler: lA muss K x K sein")
    length(p) == K || error("interner Fehler: lp0 muss die Länge K haben")   # seit 1.6.4 (bis 1.6.3 ungeprüft)
    out = Vector{Int32}(undef, n)
    cx = _ctx()
    st = ccall((:sl_hmm_viterbi, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}),
               cx, Int64(n), Cint(K), Int64(length(b)), b, Int64(length(a)), a, p, out)
    _finish(cx, st)
    out
end
