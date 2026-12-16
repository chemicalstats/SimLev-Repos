# b_ueb.jl – Bindung UEB der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_ueb.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_ueb.cpp (R), python/src/_ext_ueb.cpp (Python).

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
