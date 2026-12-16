# b_ind.jl – Bindung IND der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_ind.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_ind.cpp (R), python/src/_ext_ind.cpp (Python).

function simlev_c_ind_rotvol(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ind_rotvol, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Cint}, Cint, Ptr{Float64}, Ptr{Int64}), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_indicator(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
    ccall((:simlev_c_indicator, LIBSLC), Cint, (Cint, Cint, Ptr{Float64}, Int64, Cint, Ptr{Cint}, Ptr{Float64},
          Ptr{Float64}, Cint, Ptr{Float64}, Cint, Ptr{Float64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
end

function simlev_c_sig_cond(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
    ccall((:simlev_c_sig_cond, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Cint}, Cint, Float64, Float64, Float64, Int64,
          Float64, Ptr{Cint}, Ptr{Cint}, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
end
