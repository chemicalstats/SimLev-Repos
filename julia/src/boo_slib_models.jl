# julia/src/boo_slib_models.jl – Ziehende Bootstrap-Kerne (boot_idx_*, boot_wild, boot_reset, boot_evt, boot_garch, boot_ms_garch)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Indexziehungen (boot_idx_iid, boot_idx_block, boot_idx_stationary,
# boot_idx_regime, boot_idx_tails), wilder Bootstrap und Rücksetzen (boot_wild, boot_reset), EVT-, GARCH- und
# MS-GARCH-Pfade (boot_evt, boot_garch, boot_ms_garch) mit den Hilfen _iv, _fm, _nout und _cross. Die Rechnung steht in
# deps/core/slc_{boo_boot,gfe_boot,gmo_garch,gfe_msgarch,gmo_msgarch}.cpp; die Kerne ziehen aus einem Stream bzw. dem
# globalen Zustand (_draw in boo_slib.jl); Ergebnisse als RList wie in R. Gegenstücke: r/R/boo_slc_models.R,
# python/simlev/_boo_lib_models.py.

_iv(x) = Vector{Int32}(vec(collect(x)))
function _fm(x)
    m = x isa AbstractMatrix ? Matrix{Float64}(x) : reshape(_fv(x), :, 1)
    m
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
        s = ccall((:sl_boot_idx_iid, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Ptr{Int32}),
                  cx, st, Int64(n_src), Int64(length(out)), out)
        _finish(cx, s); out
    end
end

function boot_idx_block(n_src, n_out, block_length, circular; stream = nothing)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_block, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Cint, Cint, Ptr{Int32}),
                  cx, st, Int64(n_src), Int64(length(out)), Cint(block_length), Cint(circular), out)
        _finish(cx, s); out
    end
end

function boot_idx_stationary(n_src, n_out, L; stream = nothing)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_stationary, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Float64, Ptr{Int32}),
                  cx, st, Int64(n_src), Int64(length(out)), Float64(L), out)
        _finish(cx, s); out
    end
end

function boot_idx_regime(regimes, trans, n_out; stream = nothing)
    rg = _iv(regimes); tr = _fm(trans); K = size(tr, 1)
    size(tr, 2) == K || error("interner Fehler: trans muss quadratisch sein")
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_regime, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Ptr{Int32}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Int32}),
                  cx, st, Int64(length(rg)), rg, Cint(K), Int64(length(tr)), tr, Int64(length(out)), out)
        _finish(cx, s); out
    end
end

function boot_idx_tails(n_out, p_l, p_r, bulk_idx, left_idx, right_idx; stream = nothing)
    b = _iv(bulk_idx); l = _iv(left_idx); r = _iv(right_idx)
    out = Vector{Int32}(undef, _nout(n_out))
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_idx_tails, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Float64, Float64, Int64, Ptr{Int32}, Int64, Ptr{Int32}, Int64,
                   Ptr{Int32}, Ptr{Int32}),
                  cx, st, Int64(length(out)), Float64(p_l), Float64(p_r), Int64(length(b)), b, Int64(length(l)), l,
                  Int64(length(r)), r, out)
        _finish(cx, s); out
    end
end

function boot_wild(returns, type; stream = nothing)
    x = _fm(returns); n, k = size(x); out = similar(x)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_wild, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}),
                  cx, st, Int64(n), Cint(k), Int64(length(x)), x, Cint(type), Int64(length(out)), out)
        _finish(cx, s); out
    end
end

function boot_reset(returns, p_break; stream = nothing)
    x = _fm(returns); n, k = size(x); out = similar(x)
    _draw(stream) do st
        cx = _ctx()
        s = ccall((:sl_boot_reset, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}),
                  cx, st, Int64(n), Cint(k), Int64(length(x)), x, Float64(p_break), Int64(length(out)), out)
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
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Int64, Ptr{Float64}, Cint, Cint, Int64, Float64, Float64,
                   Float64, Float64, Int64, Ptr{Int32}, Float64, Float64, Float64, Float64, Int64, Ptr{Int32}, Int64,
                   Ptr{Int32}, Int64, Ptr{Float64}, Ptr{Int32}),
                  cx, st, Int64(n), Cint(k), Int64(length(x)), x, Cint(base), Cint(joint ? 1 : 0), Int64(no),
                  Float64(p_l), Float64(thresh_l), Float64(scale_l), Float64(shape_l), Int64(length(pl)), pl,
                  Float64(p_r), Float64(thresh_r), Float64(scale_r), Float64(shape_r), Int64(length(pr)), pr,
                  Int64(length(bk)), bk, Int64(length(out)), out, idx)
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
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Cint, Float64, Float64, Float64, Float64, Float64, Float64,
                   Int64, Ptr{Float64}, Int64, Ptr{Int32}, Cint, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
                   Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64,
                   Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Int32}),
                  cx, st, Int64(no), Cint(base), Cint(k), Float64(mu), Float64(omega), Float64(alpha), Float64(beta),
                  Float64(gamma), Float64(s2_init), Int64(length(zb)), zb, Int64(length(vl)), vl, Cint(m), c[1],
                  Int64(length(c[2])), c[2], Int64(length(c[3])), c[3], Int64(length(c[4])), c[4], Int64(length(c[5])),
                  c[5], Int64(length(c[6])), c[6], Int64(length(c[7])), c[7], Int64(length(c[8])), c[8],
                  Int64(length(out)), out, idx)
        _finish(cx, s)
        _P.RList("ret" => out, "idx" => idx)
    end
end

# seit 1.7.1: h_start (K x K, Start der Varianzpfade je Start-Regime; nothing = stationärer Zustand des Modells wie bis
# 1.7.0), vref (Stichprobenvarianz; 0 = ohne Prüfung); Ergebnis zusätzlich hoch
function boot_ms_garch(n_out, base, k, K, mu, omega, alpha, beta, gamma, phi, lambda,
                       trans, delta, unc_var, stat_prob, pools, z_base, cross_cols,
                       cmu, com, cal, cbe, cratio, cs2, z_cross; h_start = nothing, vref = 0.0, stream = nothing)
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
    hs = h_start === nothing ? nothing : _fv(_fm(h_start))
    hs === nothing || length(hs) == K * K || error("interner Fehler: h_start muss K x K sein")
    hp = hs === nothing ? Ptr{Float64}(C_NULL) : pointer(hs)
    ho = Int32[0]
    _draw(stream) do st
        cx = _ctx()
        s = GC.@preserve hs ccall((:sl_boot_ms_garch, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Cint, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
                   Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Float64}, Cdouble, Int64, Ptr{Int32}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Ptr{Int32},
                   Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Int32},
                   Ptr{Int32}),
                  cx, st, Int64(no), Cint(base), Cint(k), Cint(K), v[1], Int64(length(v[2])), v[2], Int64(length(v[3])),
                  v[3], Int64(length(v[4])), v[4], Int64(length(v[5])), v[5], Int64(length(v[6])), v[6],
                  Int64(length(v[7])), v[7], Int64(length(v[8])), v[8], Int64(length(v[9])), v[9], Int64(length(v[10])),
                  v[10], Int64(length(v[11])), v[11], Int64(hs === nothing ? 0 : length(hs)), hp, Float64(vref),
                  Int64(length(off)), off, Int64(length(pidx)), pidx, Int64(length(zb)), zb, Cint(m), c[1],
                  Int64(length(c[2])), c[2], Int64(length(c[3])), c[3], Int64(length(c[4])), c[4], Int64(length(c[5])),
                  c[5], Int64(length(c[6])), c[6], Int64(length(c[7])), c[7], Int64(length(c[8])), c[8],
                  Int64(length(out)), out, idx, reg, ho)
        _finish(cx, s)
        _P.RList("ret" => out, "idx" => idx, "regime" => reg, "hoch" => ho[1] != 0)
    end
end
