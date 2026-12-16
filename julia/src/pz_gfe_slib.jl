# julia/src/pz_gfe_slib.jl – Prüfzugang GFE im Modul SLib: Einheiten, die nur die Tests erreichen (aus gfe_slib_models.jl).

function rolling_vol(x, window)
    v = _fv(x); out = similar(v)
    cx = _ctx()
    st = ccall((:sl_rolling_vol, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Float64}),
               cx, Int64(length(v)), v, Cint(window), out)
    _finish(cx, st)
    out
end

function simlev_c_roll_cov_core(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_roll_cov_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Ptr{Float64}), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_roll_mean_core(x1, x2, x3, x4)
    ccall((:simlev_c_roll_mean_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Cint, Ptr{Float64}), x1, x2, x3, x4)
end
