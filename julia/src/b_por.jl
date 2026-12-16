# b_por.jl – Bindung POR der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_por.cpp; Rechenarten
# des Bereichs am Ende: core/cabi_por_research.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_por.cpp und r/src/b_por_research.cpp (R), python/src/_ext_por.cpp und
# python/src/_ext_por_research.cpp (Python).

function simlev_c_frontier(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                           x21, x22, x23)
    ccall((:simlev_c_frontier, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64},
          Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5,
          x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21, x22, x23)
end

function simlev_c_opt_weights(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19,
                              x20, x21, x22)
    ccall((:simlev_c_opt_weights, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13,
          x14, x15, x16, x17, x18, x19, x20, x21, x22)
end

function simlev_c_por_p_adjust(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_por_p_adjust, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_por_rank_tol(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_por_rank_tol, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_por_cvar_hist(x1, x2, x3, x4, x5)
    ccall((:simlev_c_por_cvar_hist, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_por_cdar_hist(x1, x2, x3, x4, x5)
    ccall((:simlev_c_por_cdar_hist, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_por_opt_summary(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_por_opt_summary, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_por_risk_contrib(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_por_risk_contrib, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_por_cpcv_metrics(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_por_cpcv_metrics, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_por_cpcv_summary(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_por_cpcv_summary, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_por_front_best(x1, x2, x3, x4, x5)
    ccall((:simlev_c_por_front_best, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_por_opt_flat(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_por_opt_flat, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_por_block_std(x1, x2, x3)
    ccall((:simlev_c_por_block_std, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end

function simlev_c_por_which_minmax(x1, x2, x3, x4, x5)
    ccall((:simlev_c_por_which_minmax, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_por_resample_mean(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_por_resample_mean, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_por_rolling_dates(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_por_rolling_dates, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_por_rolling_weights(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_por_rolling_weights, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6)
end

function simlev_c_por_sq_dev(x1, x2, x3, x4, x5)
    ccall((:simlev_c_por_sq_dev, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end
