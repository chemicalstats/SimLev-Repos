# b_ueb.jl – Bindung UEB der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_ueb.cpp; Rechenarten
# des Bereichs am Ende: core/cabi_ueb_research.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_ueb.cpp und r/src/b_ueb_research.cpp (R), python/src/_ext_ueb.cpp und
# python/src/_ext_ueb_research.cpp (Python).

function simlev_c_pbo_cscv(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_pbo_cscv, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Int64,
          Float64, Int64, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}), x1, x2, x3, x4, x5, x6,
          x7, x8, x9, x10, x11, x12, x13, x14, x15)
end

function simlev_c_reality_check(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13)
    ccall((:simlev_c_reality_check, LIBSLC), Cint, (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Int64, Int64, Int64,
          Ptr{Float64}, Int64, Float64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6,
          x7, x8, x9, x10, x11, x12, x13)
end

function simlev_c_sharpe_boot(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_sharpe_boot, LIBSLC), Cint, (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_sharpe_delta(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_sharpe_delta, LIBSLC), Cint, (Ptr{Float64}, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3,
          x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
end

function simlev_c_wf_series(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19)
    ccall((:simlev_c_wf_series, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Int64,
          Ptr{Int32}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19)
end

function simlev_c_wf_windows(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                             x21, x22, x23, x24)
    ccall((:simlev_c_wf_windows, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int32},
          Int64, Ptr{Int64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Int32}, Int64,
          Ptr{Float64}, Int64, Ptr{Int32}, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10,
          x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21, x22, x23, x24)
end

function simlev_c_ueb_sharpe_psr(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_ueb_sharpe_psr, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_ueb_sharpe_min_track(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_ueb_sharpe_min_track, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_ueb_col_metric(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_ueb_col_metric, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_ueb_of_metric(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_ueb_of_metric, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_ueb_col_sd(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ueb_col_sd, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_ueb_sharpe_deflated(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_ueb_sharpe_deflated, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Float64, Float64, Float64, Float64, Float64, Float64, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5,
          x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
end

function simlev_c_ueb_sharpe_haircut(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_ueb_sharpe_haircut, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Float64, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_ueb_param_plateau(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_ueb_param_plateau, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_ueb_pbo_blocks(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_ueb_pbo_blocks, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_ueb_best_line(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ueb_best_line, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_ueb_ratio_m1(x1, x2, x3, x4)
    ccall((:simlev_c_ueb_ratio_m1, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ueb_ppy_dates(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ueb_ppy_dates, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_ueb_finite_cols(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ueb_finite_cols, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_ueb_excess(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ueb_excess, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_ueb_pbo_stats(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ueb_pbo_stats, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_ueb_pbo_print(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_ueb_pbo_print, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_ueb_logit_hist(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ueb_logit_hist, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_ueb_sort(x1, x2, x3, x4)
    ccall((:simlev_c_ueb_sort, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ueb_order(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ueb_order, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5, x6)
end

function simlev_c_ueb_dsr_rho(x1, x2, x3)
    ccall((:simlev_c_ueb_dsr_rho, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end
