# b_abh.jl – Bindung ABH der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_abh.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_abh.cpp (R), python/src/_ext_abh.cpp (Python).

function simlev_c_kendall_tau_core(x1, x2, x3, x4, x5)
    ccall((:simlev_c_kendall_tau_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ref{Float64}), x1, x2,
          x3, x4, x5)
end

function simlev_c_quantile_reg_core(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14)
    ccall((:simlev_c_quantile_reg_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64, Int64, Float64,
          Ptr{Float64}, Int64, Float64, Float64, Int64, Ptr{Float64}, Ref{Cint}), x1, x2, x3, x4, x5, x6, x7, x8, x9,
          x10, x11, x12, x13, x14)
end

function simlev_c_tail_covar_boot(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_tail_covar_boot, LIBSLC), Cint, (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Int64,
          Int64, Ptr{Float64}, Int64, Int64, Float64, Float64, Int64, Ptr{Float64}, Int64, Ptr{Cvoid}), x1, x2, x3, x4,
          x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
end

function simlev_c_tail_reg_boot(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19,
                                x20)
    ccall((:simlev_c_tail_reg_boot, LIBSLC), Cint, (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Int64,
          Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Float64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ref{Int64}, Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14,
          x15, x16, x17, x18, x19, x20)
end

# Rechenarten des Bereichs (core/cabi_abh.cpp, Kern core/slk_abh_research.h), je
# Rechenart bzw. Unterform eine Funktion mit benannten Argumenten.

function simlev_c_abh_qr_scale(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_abh_qr_scale, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_abh_qr_unscale(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_abh_qr_unscale, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_abh_dep_rollcor(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_abh_dep_rollcor, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_abh_dep_block(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_abh_dep_block, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_abh_tail_covar(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_abh_tail_covar, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_abh_pobs(x1, x2, x3, x4)
    ccall((:simlev_c_abh_pobs, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_abh_threshold(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_abh_threshold, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_abh_cut_code(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_abh_cut_code, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_abh_class_rows(x1, x2, x3, x4, x5)
    ccall((:simlev_c_abh_class_rows, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_abh_qr_sd(x1, x2, x3, x4)
    ccall((:simlev_c_abh_qr_sd, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_abh_tail_block(x1, x2, x3, x4)
    ccall((:simlev_c_abh_tail_block, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_abh_log_diff(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_abh_log_diff, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_abh_vine_ic(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_abh_vine_ic, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_abh_bic_aic_order(x1, x2, x3, x4, x5)
    ccall((:simlev_c_abh_bic_aic_order, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_abh_pct_returns(x1, x2, x3, x4)
    ccall((:simlev_c_abh_pct_returns, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_abh_equal_w(x1, x2, x3)
    ccall((:simlev_c_abh_equal_w, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end

function simlev_c_abh_tau_cor(x1, x2, x3, x4)
    ccall((:simlev_c_abh_tau_cor, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
