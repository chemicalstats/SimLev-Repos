# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.7.0 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/slk_por_research.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_ueb_dependence_core.py.

"""
    hmm_em(X, k, mu, S, A, n_iter, tol, ridge)

Baum-Welch-EM aus einem Startwert (R: `.hmm_em_core`, seit 1.5.0): `nothing` bei Fehler, sonst NamedTuple
`(mu, S, A, p0, ll, filtered, smoothed, lB, iter, abbruch)` (S Vektor von k Matrizen; seit 1.7.0 `abbruch` = 1, wenn
die Schleife an der Abbruchschranke endete).
"""
function hmm_em(X, k, mu, S, A, n_iter, tol, ridge)
    Xm = _fmat(X); Tn, d = size(Xm); k = Int(k)
    mum = copy(_fmat(mu)); Am = copy(_fmat(A)); rid = _fmat(ridge)
    (size(mum) == (k, d) && size(Am) == (k, k) && size(rid) == (d, d) && length(S) == k) ||
        chk_stop("c.m_hmm_em")
    Sv = Vector{Float64}(undef, d * d * k)
    for j in 1:k
        Sj = _fmat(S[j]); size(Sj) == (d, d) || chk_stop("c.m_hmm_em")
        Sv[(j - 1) * d * d + 1:j * d * d] = vec(Sj)
    end
    p0 = Vector{Float64}(undef, k)
    f = Matrix{Float64}(undef, Tn, k); sm = Matrix{Float64}(undef, Tn, k); lB = Matrix{Float64}(undef, Tn, k)
    st = Ref{Int32}(0); ll = Ref{Float64}(0.0); it = Ref{Int64}(0); ab = Ref{Int32}(0)
    CAbi.check(SimLev.SLib.simlev_c_hmm_em(
                     Xm, Int64(length(Xm)), Tn, d, k, mum, Int64(length(mum)), Sv, Int64(length(Sv)), Am,
                     Int64(length(Am)), p0, Int64(length(p0)), Int(n_iter), Float64(tol), rid, Int64(length(rid)), f,
                     Int64(length(f)), sm, Int64(length(sm)), lB, Int64(length(lB)), st, ll, it, ab))
    st[] == 0 || return nothing
    Sl = [reshape(Sv[(j - 1) * d * d + 1:j * d * d], d, d) for j in 1:k]
    return (mu = mum, S = Sl, A = Am, p0 = p0, ll = ll[], filtered = f, smoothed = sm, lB = lB, iter = Int(it[]),
            abbruch = Int(ab[]))
end
