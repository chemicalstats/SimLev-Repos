# b_por.jl – Bindung POR der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_por.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_por.cpp (R), python/src/_ext_por.cpp (Python).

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
