# julia/src/r/pz_irn_simlev.jl – Prüfzugang IRN im Modul SimLev: Einheiten, die nur die Tests erreichen (aus rbase_c.jl, rbase_c2.jl, rnum.jl).

_rb_prod(x::Vector{Float64}, narm::Bool) = ccall((:sl_r_prod, LIBSLC), Float64, (Int64, Ptr{Float64}, Cint), length(x), x, narm)

_rb_var(x::Vector{Float64}) = ccall((:sl_r_var, LIBSLC), Float64, (Int64, Ptr{Float64}), length(x), x)

const _RB_TIES = Dict("average" => 0, "first" => 1, "last" => 2, "min" => 3, "max" => 4)
"rank(x, ties.method) für Zahlen ohne NA (Float64-Ergebnis)."
function _rb_rank(x::Vector{Float64}, ties::AbstractString)
    out = Vector{Float64}(undef, length(x))
    st = ccall((:sl_r_rank, LIBSLC), Cint, (Int64, Ptr{Float64}, Cint, Ptr{Float64}), length(x), x, _RB_TIES[ties], out)
    st == 0 || throw(OutOfMemoryError())
    out
end

function _rb_tabulate(bin::Vector{Float64}, nbins::Int)
    out = zeros(Int64, max(nbins, 0))
    ccall((:sl_r_tabulate, LIBSLC), Cvoid, (Int64, Ptr{Float64}, Int64, Ptr{Int64}), length(bin), bin, length(out), out)
    out
end

function _rb_findinterval(vec::Vector{Float64}, x::Vector{Float64}, rc::Bool, ai::Bool, lo::Bool)
    out = Vector{Float64}(undef, length(x))
    ccall((:sl_r_findinterval, LIBSLC), Cvoid, (Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint, Cint, Ptr{Float64}),
          length(vec), vec, length(x), x, rc, ai, lo, out)
    out
end

"approx-Kern (R_approxfun): x aufsteigend ohne NA, y gleich lang; Interpolation je Punkt von v (seit 1.5.0)."
function _rb_approx(x::Vector{Float64}, y::Vector{Float64}, v::Vector{Float64}, method::Int, yleft::Float64,
                    yright::Float64, f::Float64)
    length(y) == length(x) || error("_rb_approx: x und y verschieden lang")
    out = Vector{Float64}(undef, length(v))
    cx = SimLev.SLib._ctx()
    st = ccall((:sl_r_approx, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Float64, Float64,
                Float64, Ptr{Float64}),
               cx, length(x), x, Int64(length(y)), y, length(v), v, method, yleft, yright, f, out)
    SimLev.SLib._finish(cx, st)
    out
end

"cov/cor-Kern: x n × ncx, y n × ncy oder nothing (spaltenweise); → (ncx × ncy-Matrix, sd0)."
function _rb_cov(x::Vector{Float64}, n::Int, ncx::Int, y::Union{Nothing,Vector{Float64}}, ncy::Int,
                 use::Int, kendall::Bool, cor::Bool)
    y === nothing && (ncy = ncx)
    ans = Vector{Float64}(undef, ncx * ncy)
    sd0 = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_cov, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Cint, Cint, Cint, Int64,
                Ptr{Float64}, Ref{Cint}),
               cx, n, ncx, Int64(length(x)), x, ncy, y === nothing ? Int64(0) : Int64(length(y)),
               y === nothing ? Ptr{Float64}(C_NULL) : y, use, kendall, cor, Int64(length(ans)), ans, sd0)
    SLib._finish(cx, st)
    return reshape(ans, ncx, ncy), sd0[] != 0
end

"dist: Zeilenabstände der nr × nc-Matrix X; method 1–6 wie `_DIST_METHODS` → (Werte, Warnung)."
function _rb_dist(X::Matrix{Float64}, method::Int, p::Float64)
    nr, nc = size(X)
    out = Vector{Float64}(undef, nr * (nr - 1) ÷ 2)
    warn = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_dist, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Float64, Int64, Ptr{Float64}, Ref{Cint}),
               cx, nr, nc, Int64(length(X)), X, method, p, Int64(length(out)), out, warn)
    SLib._finish(cx, st)
    out, warn[] != 0
end

"hclust: n Objekte, Verfahren iopt 1–8, Gewichte und Abstände → (merge (n-1) × 2, height, order)."
function _rb_hclust(n::Int, iopt::Int, membr::Vector{Float64}, diss::Vector{Float64})
    merge = Matrix{Int64}(undef, n - 1, 2)
    height = Vector{Float64}(undef, n - 1)
    order = Vector{Int64}(undef, n)
    cx = SLib._ctx()
    st = ccall((:sl_r_hclust, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int64}, Int64, Ptr{Float64},
                Ptr{Int64}),
               cx, n, iopt, membr, Int64(length(diss)), diss, Int64(length(merge)), merge, Int64(length(height)),
               height, order)
    _rb_finish(cx, st)
    merge, height, order
end

"`seq.int(from, to, length.out = n)` wie R."
function _rb_seq_len(from::Float64, to::Float64, n::Int)
    out = Vector{Float64}(undef, max(n, 0))
    ccall((:sl_r_seq_len, LIBSLC), Cvoid, (Float64, Float64, Int64, Ptr{Float64}), from, to, n, out)
    out
end

"`seq.default(from, to, length.out = n)` wie R (seit 1.7.0; from, to endlich)."
function _rb_seq_out(from::Float64, to::Float64, n::Int)
    out = Vector{Float64}(undef, max(n, 0))
    ccall((:sl_r_seq_out, LIBSLC), Cvoid, (Float64, Float64, Int64, Ptr{Float64}), from, to, n, out)
    out
end

"scale an Ort und Stelle: center/scale 0 nein, 1 berechnen (nach cen/sc), 2 vorgegeben."
function _rb_scale!(X::Matrix{Float64}, center::Int, cen::Vector{Float64}, scale::Int, sc::Vector{Float64})
    cx = SLib._ctx()
    st = ccall((:sl_r_scale, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}),
               cx, size(X, 1), size(X, 2), Int64(length(X)), X, center, Int64(length(cen)), cen, scale,
               Int64(length(sc)), sc)
    _rb_finish(cx, st)
    X
end

"regularize.values: mode 0 sortieren und zusammenfassen, 1 nur zusammenfassen, 2 nichts; mean: Gruppenmittel im Kern
→ (xo, yo, grp, m, nout, collapsed, kept_na)."
function _rb_regularize(x::Vector{Float64}, y::Vector{Float64}, narm::Bool, mode::Int, mean::Bool)
    n = length(x)
    xo = Vector{Float64}(undef, n); yo = Vector{Float64}(undef, n); grp = Vector{Int64}(undef, n)
    m = Ref{Int64}(0); nout = Ref{Int64}(0); col = Ref{Cint}(0); kna = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_regularize, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint, Cint, Ptr{Float64}, Ptr{Float64},
                Ptr{Int64}, Ref{Int64}, Ref{Int64}, Ref{Cint}, Ref{Cint}),
               cx, n, x, Int64(length(y)), y, narm, mode, mean, xo, yo, grp, m, nout, col, kna)
    _rb_finish(cx, st)
    xo, yo, grp, Int(m[]), Int(nout[]), col[] != 0, kna[] != 0
end

"filter einer Reihe: Faltung (sides, circular) oder rekursiv mit Startwerten init."
function _rb_filter(x::Vector{Float64}, f::Vector{Float64}, recursive::Bool, sides::Int, circular::Bool,
                    init::Vector{Float64})
    out = Vector{Float64}(undef, length(x))
    if recursive
        cx = SLib._ctx()
        st = ccall((:sl_r_filter_rec, LIBSLC), Cint,
                   (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}),
                   cx, length(x), x, length(f), f, Int64(length(init)), init, out)
        _rb_finish(cx, st)
    else
        ccall((:sl_r_filter_conv, LIBSLC), Cvoid, (Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint, Ptr{Float64}),
              length(x), x, length(f), f, sides, circular, out)
    end
    out
end

"p.adjust für lp Werte ohne NA, n >= lp > 1, Verfahren 0 holm … 6 none (core/slc_gnu_rbase2.h SL_PADJ_*)."
function _rb_p_adjust(p::Vector{Float64}, n::Float64, method::Int)
    out = Vector{Float64}(undef, length(p))
    st = ccall((:sl_r_p_adjust, LIBSLC), Cint, (Int64, Ptr{Float64}, Float64, Cint, Ptr{Float64}),
               length(p), p, n, method, out)
    st == 1 && error("interner Fehler: n ungültig")   # seit 1.6.4 (SL_EARG)
    st == 0 || throw(OutOfMemoryError())
    out
end

"ecdf: (Sprungstellen, Höhen, Zahl der Werte ohne NA); Fehler ohne Wert."
function _rb_ecdf(x::Vector{Float64})
    vals = Vector{Float64}(undef, length(x)); y = Vector{Float64}(undef, length(x)); nv = Ref{Int64}(0)
    st = ccall((:sl_r_ecdf, LIBSLC), Cint, (Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Int64}),
               length(x), x, vals, y, nv)
    st == 1 && error("'x' must have 1 or more non-missing values")
    st == 0 || throw(OutOfMemoryError())
    resize!(vals, nv[]), resize!(y, nv[]), count(!isnan, x)
end

# Teil:               r_sqrt (aus rnum.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/main/summary.c, cum.c, array.c, arithmetic.c
#                     (R_zeroin2/uniroot aus zeroin.c bzw. nlm.R entfallen, XIRR im Kern)
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Summen und Kumulationen rechnen die C-Kerne
#                     core/slc_g*_rbase*.
"`sqrt` mit R-Semantik (negativ → NaN statt Fehler)."
r_sqrt(x::Float64) = x < 0 ? NaN : sqrt(x)
