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
