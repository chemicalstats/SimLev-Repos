# SLib – Hüllen der C-Bibliothek slc über ccall: Matrixprodukt, kleinste Quadrate und Glättungsspline (matmul,
# lsfit, smspline_fit, smspline_predict). Cholesky, Dreieckslöser, Eigenwerte, Kreuzprodukte, Logit-IRLS und
# Stineman-Interpolation stehen im Prüfzugang (pz_gla.jl), die Kerndichte in gmo_slib_linalg.jl.
#
# Wird innerhalb von `module SLib` (slib.jl) eingebunden und nutzt dessen Kontext (_ctx/_finish)
# und LIBSLC. Gegenstück zu r/R/kon_slc_linalg.R (R) und python/simlev/_gla_lib_linalg.py (Python). Die
# Rechnung steht in deps/core/slc_{gla_matmul,gla_lsq,gla_spline}.cpp (Kopien von core/).
# Fehlertexte und Warnungen kommen aus dem Kern. Matrizen sind AbstractMatrix (spaltenweise wie
# in C), Vektoren AbstractVector bzw. Zahlen. Benannte Ergebnisse als Dict{String,Any}.
#
# Seit 1.0.0 rufen die Ports diese Hüllen an denselben Stellen wie R.

_la_ismat(x) = x isa AbstractMatrix
_la_vec(x) = x isa Number ? Float64[x] : Vector{Float64}(vec(collect(x)))
_la_mat(x) = x isa AbstractMatrix ? Matrix{Float64}(x) : reshape(_la_vec(x), :, 1)

# ── lineare Algebra ────────────────────────────────────────────────────────

# ── Matrixprodukt ──────────────────────────────────────────────────────────

_mm_err() = error("%m%: nicht passende Argumente")

"x %*% y mit den Vektorregeln von %*% (AbstractVector bzw. Zahl = Vektor)."
function matmul(x, y)
    xm, ym = _la_ismat(x), _la_ismat(y)
    if !xm && !ym
        xv, yv = _la_vec(x), _la_vec(y)
        nx, ny = length(xv), length(yv)
        X, Y = nx == ny ? (reshape(xv, 1, nx), reshape(yv, ny, 1)) :
               nx == 1 ? (reshape(xv, 1, 1), reshape(yv, 1, ny)) :
               ny == 1 ? (reshape(xv, nx, 1), reshape(yv, 1, 1)) : _mm_err()
    elseif !xm
        Y = _la_mat(y); xv = _la_vec(x)
        X = length(xv) == size(Y, 1) ? reshape(xv, 1, :) : size(Y, 1) == 1 ? reshape(xv, :, 1) : _mm_err()
    elseif !ym
        X = _la_mat(x); yv = _la_vec(y)
        Y = length(yv) == size(X, 2) ? reshape(yv, :, 1) : size(X, 2) == 1 ? reshape(yv, 1, :) : _mm_err()
    else
        X, Y = _la_mat(x), _la_mat(y)
    end
    m, k = size(X); k2, n = size(Y)
    k == k2 || _mm_err()
    C = Matrix{Float64}(undef, m, n)
    cx = _ctx()
    s = ccall((:sl_matmul, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Int64(m), Int64(k), Int64(n), Int64(length(X)), X, Int64(length(Y)), Y, Int64(length(C)), C)
    _finish(cx, s)
    C
end

# ── kleinste Quadrate, Logit-IRLS ──────────────────────────────────────────

"""lm.fit/lm.wfit/qr.coef: Householder-QR mit begrenzter Spaltenpivotisierung; ausgefallene
Koeffizienten NA; pivot 1-basiert."""
function lsfit(x, y; w = nothing, tol = 1e-7, pivot = 1)
    X = _la_mat(x); m, n = size(X)
    yv = _la_vec(y)
    length(yv) == m || error("lm: Längen von x und y passen nicht")
    wv = w === nothing ? nothing : _la_vec(w)
    wv === nothing || length(wv) == m || error("lm: Längen von x und w passen nicht")
    coef = Vector{Float64}(undef, n); fit = Vector{Float64}(undef, m); perm = Vector{Int32}(undef, n)
    rank = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_lsfit, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Cint,
               Ptr{Float64}, Ptr{Float64}, Ref{Cint}, Ptr{Int32}),
              cx, Int64(m), n, Int64(length(X)), X, Int64(length(yv)), yv,
              wv === nothing ? Int64(0) : Int64(length(wv)), wv === nothing ? Ptr{Float64}(C_NULL) : wv, Float64(tol),
              Int(pivot), coef, fit, rank, perm)
    _finish(cx, s)
    # Residuen seit 1.7.0 im Kern (research_vec op 63 Art 12)
    Dict{String,Any}("coefficients" => coef, "fitted.values" => fit, "rank" => Int(rank[]), "pivot" => perm,
                     "residuals" => bcs_rv(12, vcat(yv, fit), Float64[], length(fit)))
end

# ── Stineman ───────────────────────────────────────────────────────────────

# ── Glättungsspline ────────────────────────────────────────────────────────

"smooth.spline(x, y, w, cv = FALSE): Knoten an allen verschiedenen x, lambda per GCV (nothing)."
function smspline_fit(x, y; w = nothing, lambda = nothing)
    xv, yv = _la_vec(x), _la_vec(y)
    n = length(xv)
    length(yv) == n || error("smooth.spline: x und y ungleich lang")
    wv = w === nothing ? nothing : _la_vec(w)
    wv === nothing || length(wv) == n || error("smooth.spline: x und w ungleich lang")
    kn = Vector{Float64}(undef, n); g = Vector{Float64}(undef, n); gam = Vector{Float64}(undef, n)
    nk = Ref{Int64}(0); lo = Ref{Float64}(0.0); df = Ref{Float64}(0.0); gcv = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_smspline_fit, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Ref{Int64},
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Float64}, Ref{Float64}, Ref{Float64}),
              cx, Int64(n), xv, Int64(length(yv)), yv, wv === nothing ? Int64(0) : Int64(length(wv)),
              wv === nothing ? Ptr{Float64}(C_NULL) : wv, lambda === nothing ? 0.0 : Float64(lambda), nk, kn, g, gam,
              lo, df, gcv)
    _finish(cx, s)
    k = Int(nk[])
    Dict{String,Any}("x" => kn[1:k], "y" => g[1:k], "gam" => gam[1:k], "lambda" => lo[], "df" => df[], "gcv" => gcv[])
end

"predict(fit, x)\$y; außerhalb der Knoten lineare Fortsetzung."
function smspline_predict(fit, x)
    kn, g, gam = _la_vec(fit["x"]), _la_vec(fit["y"]), _la_vec(fit["gam"])
    (length(g) == length(kn) && length(gam) == length(kn)) || error("predict.smooth.spline: ungültiges Splineobjekt")
    xo = _la_vec(x)
    out = Vector{Float64}(undef, length(xo))
    cx = _ctx()
    s = ccall((:sl_smspline_predict, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
               Ptr{Float64}),
              cx, Int64(length(kn)), kn, Int64(length(g)), g, Int64(length(gam)), gam, Int64(length(xo)), xo, out)
    _finish(cx, s)
    out
end

"""Rechnungen von backcast und scenarios und der Bindungshüllen im Kern (seit 1.7.0, `research_vec` op 63; Arten in
`core/slk_iba_verteiler.h` bei `research_vec`)."""
function bcs_rv(art, x, par = Float64[], nout = length(x))
    pv = Float64[Float64(art)]
    for p in par
        push!(pv, Float64(p))
    end
    xv = Float64[]
    for v in x
        push!(xv, Float64(v))
    end
    return parentmodule(@__MODULE__).SignalsCore.research_vec(63, xv, pv, nout)
end
