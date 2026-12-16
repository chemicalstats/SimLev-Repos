# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.7.0 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/slk_por_research.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_ueb_dependence_core.py.

"""
    pbo_cscv(Bs, Ts, combos, half, metric, S, N) -> (lambda, is_best, oos_best, oos_median)

Aufteilungen der CSCV von `overfit_pbo()` (R: `.pbo_cscv`, seit 1.5.0); `Bs` fünf Blocksummen S × N, `Ts` deren
Spaltensummen, `combos` Vektor der Aufteilungen (je S/2 Blöcke, 1-basiert) oder Matrix S/2 × C (`Int32`, seit 1.5.1).
"""
function pbo_cscv(Bs, Ts, combos, half, metric, S, N)
    Bv = reduce(vcat, [vec(_fmat(B)) for B in Bs]); Tv = reduce(vcat, [Float64.(collect(t)) for t in Ts])
    H = S ÷ 2
    if combos isa AbstractMatrix
        size(combos, 1) == H || chk_stop("c.m_pbo_cscv")
        C = size(combos, 2); cb = combos isa Matrix{Int32} ? vec(combos) : Int32.(vec(combos))
    else
        C = length(combos)
        cb = Vector{Int32}(undef, H * C)
        for (c, cmb) in enumerate(combos), (q, b) in enumerate(cmb)
            cb[(c - 1) * H + q] = Int32(b)
        end
    end
    (length(Bv) == 5 * S * N && length(Tv) == 5 * N) || chk_stop("c.m_pbo_cscv")
    out = ntuple(_ -> Vector{Float64}(undef, C), 4)
    m = findfirst(==(String(metric)), ["sharpe", "sortino", "geometric", "mean"]) - 1
    CAbi.check(SimLev.SLib.simlev_c_pbo_cscv(
                     Bv, Int64(length(Bv)), Tv, Int64(length(Tv)), cb, Int64(length(cb)), C, Float64(half), m, S, N,
                     out[1], out[2], out[3], out[4]))
    return out
end


"""
    wf_windows(R, day, cols, nb_ptr, nb_idx, par) -> (rows, sel, val, n_flat, n_val, tl, code, wo)

Fenster von `overfit_walk_forward()` (seit 1.7.0; core/slk_por_research.h `wf_windows`): `R` n × N, `day` n Tage,
`cols` Zeilen in `x["results"]`, Nachbarn als CSR (`nb_ptr` 0-basiert, `nb_idx` 1-basiert) oder `nothing`, `par` 10 wie R.
`rows` nw × 3 und `sel` 1-basiert, `val` nw × 8.
"""
function wf_windows(R::Matrix{Float64}, day::Vector{Float64}, cols::Vector{Int32}, nb_ptr, nb_idx, par::Vector{Float64})
    n, N = size(R)
    pp = nb_ptr === nothing ? C_NULL : nb_ptr
    ip = nb_idx === nothing ? C_NULL : nb_idx
    npp = Int64(nb_ptr === nothing ? 0 : length(nb_ptr)); nip = Int64(nb_idx === nothing ? 0 : length(nb_idx))
    info = zeros(5)
    _cabi_ctx() do cx
        SimLev.SLib.simlev_c_wf_windows( R, Int64(length(R)), n, N, day, Int64(length(day)), cols, Int64(length(cols)),
              pp, npp, ip, nip, par, Int64(length(par)), C_NULL, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0), C_NULL,
              info, Int64(length(info)), cx)
    end
    cap = Int(info[1])
    rows = zeros(Int32, cap, 3); sel = zeros(Int32, cap); val = zeros(cap, 8); tl = zeros(Int32, N)
    fill!(info, 0.0)
    if cap > 0
        info[1] = cap
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_wf_windows( R, Int64(length(R)), n, N, day, Int64(length(day)), cols,
                  Int64(length(cols)), pp, npp, ip, nip, par, Int64(length(par)), rows, Int64(length(rows)), sel,
                  Int64(length(sel)), val, Int64(length(val)), tl, info, Int64(length(info)), cx)
        end
    end
    nw = Int(info[1])
    return rows[1:nw, :], sel[1:nw], val[1:nw, :], Int(info[2]), Int(info[3]), tl, Int(info[4]), Int(info[5])
end

"Reihen und Zusammenfassung von `overfit_walk_forward()` (seit 1.7.0; `wf_series`): `(trow, series m × 3, hind, cagr 3, yrs, smry 5)`."
function wf_series(R::Matrix{Float64}, day::Vector{Float64}, rows::Matrix{Int32}, sel::Vector{Int32}, val::Matrix{Float64})
    n, N = size(R)
    tr = zeros(Int32, n); se = zeros(3 * n); out = zeros(11)
    _cabi_ctx() do cx
        SimLev.SLib.simlev_c_wf_series(
              R, Int64(length(R)), n, N, day, Int64(length(day)), length(sel), rows, Int64(length(rows)), sel,
              Int64(length(sel)), val, Int64(length(val)), tr, se, Int64(length(se)), out, Int64(length(out)), cx)
    end
    m = Int(out[1])
    return tr[1:m], reshape(se[1:3m], m, 3), Int(out[2]), out[3:5], out[6], out[7:11]
end

"sharpe_test bis vor die Ziehungen: `(out 9, aux 4, info 4 = block, fertig, code, flags)` (wie R `C_sharpe_delta`)."
function sharpe_delta(ra::Vector{Float64}, rb::Vector{Float64}, day::Vector{Float64}, par::Vector{Float64})
    out = Vector{Float64}(undef, 9); aux = Vector{Float64}(undef, 4); info = Vector{Float64}(undef, 4)
    _cabi_ctx() do cx
        SimLev.SLib.simlev_c_sharpe_delta(ra, rb, Int64(length(rb)), length(ra), day, length(day), par,
                                          Int64(length(par)), out, Int64(length(out)), aux, Int64(length(aux)), info,
                                          Int64(length(info)), cx)
    end
    return out, aux, info
end

"Wiederholungen von sharpe_test aus `stream`: 10 Werte (9 Ergebnisse, Zahl der Stichproben ohne Schwankung)."
function sharpe_boot(ra::Vector{Float64}, rb::Vector{Float64}, par::Vector{Float64}, stream)
    out = Vector{Float64}(undef, 10)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_sharpe_boot(
                  st, ra, rb, Int64(length(rb)), length(ra), par, Int64(length(par)), out, Int64(length(out)), cx)
        end
    end
    return out
end

"overfit_reality_check aus `stream`: `(fbar, out 6 = p_rc, p_spa, p_spa_lower, p_spa_upper, best, block)`."
function reality_check(R::Matrix{Float64}, b::Vector{Float64}, block::Float64, B::Integer, stream)
    T, K = size(R)
    fbar = Vector{Float64}(undef, K); out = Vector{Float64}(undef, 6)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_reality_check(st, R, Int64(length(R)), T, K, b, Int64(length(b)), block, Int64(B),
                                               fbar, out, Int64(length(out)), cx)
        end
    end
    return fbar, out
end

# ── seit 1.7.0: sharpe_test, overfit_reality_check, Bootstrap von tail_regression (core/slk_por_research.h) ──
# Zufallszustand über SLib._draw (Rechnung auf einer Kopie, Rückschreiben nur bei Erfolg); Warnungen des Kontexts nach der
# Rechnung (SLib._finish).
function _cabi_ctx(f)
    cx = SimLev.SLib._ctx()
    st = try
        f(cx)
    catch
        SimLev.SLib.sl_ctx_free(cx); rethrow()
    end
    st == 0 || SimLev.SLib.sl_ctx_free(cx)
    CAbi.check(st)
    SimLev.SLib._finish(cx, Cint(0))
    nothing
end
