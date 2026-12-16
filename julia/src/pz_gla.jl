# julia/src/pz_gla.jl – Prüfzugang GLA im Modul SLib: Einheiten, die nur die Tests erreichen (aus gla_slib_linalg.jl).

"chol(x): obere Dreiecksmatrix R mit R'R = x (gelesen wird das obere Dreieck)."
function chol(x)
    a = _la_mat(x); n = size(a, 1)
    size(a, 2) == n || error("chol: Matrix nicht quadratisch")
    out = Matrix{Float64}(undef, n, n)
    cx = _ctx()
    s = ccall((:sl_chol, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Int64(n), Int64(length(a)), a, Int64(length(out)), out)
    _finish(cx, s)
    out
end

"Band-Cholesky (Prüfung): ab = (kd + 1) x n, unteres Band spaltenweise."
function chol_band(ab, kd)
    out = _la_mat(ab)
    size(out, 1) == Int(kd) + 1 || error("interner Fehler: ab muss kd + 1 Zeilen haben")
    cx = _ctx()
    s = ccall((:sl_chol_band, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}),
              cx, Int64(size(out, 2)), Int(kd), Int64(length(out)), out)
    _finish(cx, s)
    out
end

"backsolve(r, x, upper.tri, transpose) mit k = ncol(r); Vektor bleibt Vektor."
function backsolve(r, x; upper_tri = true, transpose = false)
    ra = _la_mat(r); n = size(ra, 1)
    vecx = !_la_ismat(x)
    b = _la_mat(x)
    (size(ra, 2) == n && size(b, 1) == n) || error("backsolve: Dimensionen passen nicht")
    cx = _ctx()
    s = ccall((:sl_trisolve, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Cint, Int64, Ptr{Float64}),
              cx, Int64(n), Int64(size(b, 2)), Int64(length(ra)), ra, Cint(Bool(upper_tri)), Cint(Bool(transpose)),
              Int64(length(b)), b)
    _finish(cx, s)
    vecx ? vec(b) : b
end

"solve(a, b) für symmetrisch positiv definites a (oberes Dreieck gelesen); ohne b die Inverse."
function solve_spd(a, b = nothing)
    aa = _la_mat(a); n = size(aa, 1)
    size(aa, 2) == n || error("solve: Matrix nicht quadratisch")
    vecb = b !== nothing && !_la_ismat(b)
    bb = b === nothing ? Matrix{Float64}([i == j ? 1.0 : 0.0 for i in 1:n, j in 1:n]) : _la_mat(b)
    size(bb, 1) == n || error("solve: Dimensionen von a und b passen nicht")
    cx = _ctx()
    s = ccall((:sl_solve_spd, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, Int64(n), Int64(size(bb, 2)), Int64(length(aa)), aa, Int64(length(bb)), bb, C_NULL)
    _finish(cx, s)
    vecb ? vec(bb) : bb
end

"log det a für symmetrisch positiv definites a (ersetzt determinant(a)\$modulus)."
function logdet_spd(a)
    aa = _la_mat(a); n = size(aa, 1)
    size(aa, 2) == n || error("determinant: Matrix nicht quadratisch")
    ld = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_logdet_spd, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ref{Float64}),
              cx, Int64(n), Int64(length(aa)), aa, ld)
    _finish(cx, s)
    ld[]
end

"eigen(x, symmetric = TRUE): absteigend, gelesen wird das untere Dreieck."
function eigen_sym(x; only_values = false)
    a = _la_mat(x); n = size(a, 1)
    size(a, 2) == n || error("eigen: Matrix nicht quadratisch")
    val = Vector{Float64}(undef, n)
    vecs = only_values ? nothing : Matrix{Float64}(undef, n, n)
    cx = _ctx()
    s = ccall((:sl_eigen_sym, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Int64(n), Int64(length(a)), a, Cint(!only_values), val,
              vecs === nothing ? Int64(0) : Int64(length(vecs)), vecs === nothing ? Ptr{Float64}(C_NULL) : vecs)
    _finish(cx, s)
    Dict{String,Any}("values" => val, "vectors" => vecs)
end

"crossprod(x, y) = t(x) %*% y; Vektoren als Spaltenmatrix."
function crossprod(x, y = nothing)
    X = _la_mat(x); Y = y === nothing ? X : _la_mat(y)
    size(X, 1) == size(Y, 1) || error("crossprod: nicht passende Argumente")
    m, k = size(X); n = size(Y, 2)
    C = Matrix{Float64}(undef, k, n)
    cx = _ctx()
    s = ccall((:sl_crossprod, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Int64(m), Int64(k), Int64(n), Int64(length(X)), X, Int64(length(Y)), Y, Int64(length(C)), C)
    _finish(cx, s)
    C
end

"tcrossprod(x, y) = x %*% t(y)."
function tcrossprod(x, y = nothing)
    X = _la_mat(x); Y = y === nothing ? X : _la_mat(y)
    size(X, 2) == size(Y, 2) || error("tcrossprod: nicht passende Argumente")
    m, k = size(X); n = size(Y, 1)
    C = Matrix{Float64}(undef, m, n)
    cx = _ctx()
    s = ccall((:sl_tcrossprod, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Int64(m), Int64(k), Int64(n), Int64(length(X)), X, Int64(length(Y)), Y, Int64(length(C)), C)
    _finish(cx, s)
    C
end

"glm(y ~ x, family = binomial()): Koeffizienten per IRLS (x mit Achsenabschnittsspalte)."
function logit_irls(x, y; maxit = 25, tol = 1e-8)
    X = _la_mat(x); m, n = size(X)
    yv = _la_vec(y)
    length(yv) == m || error("glm: Längen von x und y passen nicht")
    coef = Vector{Float64}(undef, n); conv = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_logit_irls, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Float64, Ptr{Float64},
               Ref{Cint}),
              cx, Int64(m), n, Int64(length(X)), X, Int64(length(yv)), yv, Int(maxit), Float64(tol), coef, conv)
    _finish(cx, s)
    Dict{String,Any}("coefficients" => coef, "converged" => conv[] != 0)
end

"stinterp(x, y, xout) (skaliert); NA außerhalb [x_1, x_n]."
function stineman(x, y, xout)
    xv, yv, xo = _la_vec(x), _la_vec(y), _la_vec(xout)
    length(xv) == length(yv) || error("stinterp: x und y ungleich lang")
    out = Vector{Float64}(undef, length(xo))
    cx = _ctx()
    s = ccall((:sl_stineman, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, Int64(length(xv)), xv, Int64(length(yv)), yv, Int64(length(xo)), xo, out)
    _finish(cx, s)
    out
end

function stineman_slopes(x, y; scale = true)
    xv, yv = _la_vec(x), _la_vec(y)
    length(xv) == length(yv) || error("stinterp: x und y ungleich lang")
    out = Vector{Float64}(undef, length(xv))
    cx = _ctx()
    s = ccall((:sl_stineman_slopes, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Ptr{Float64}),
              cx, Int64(length(xv)), xv, Int64(length(yv)), yv, Cint(Bool(scale)), out)
    _finish(cx, s)
    out
end

function stineman_eval(x, y, yp, xout)
    xv, yv, pv, xo = _la_vec(x), _la_vec(y), _la_vec(yp), _la_vec(xout)
    (length(xv) == length(yv) && length(xv) == length(pv)) || error("stinterp: x, y und yp ungleich lang")
    out = Vector{Float64}(undef, length(xo))
    cx = _ctx()
    s = ccall((:sl_stineman_eval, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
               Ptr{Float64}),
              cx, Int64(length(xv)), xv, Int64(length(yv)), yv, Int64(length(pv)), pv, Int64(length(xo)), xo, out)
    _finish(cx, s)
    out
end
