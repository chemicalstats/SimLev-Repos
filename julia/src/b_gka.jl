# b_gka.jl – Bindung GKA der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_gka.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gka.cpp (R), python/src/_ext_gka.cpp (Python).

function simlev_c_gka_mask(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
    ccall((:simlev_c_gka_mask, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Cint, Cint,
          Ptr{Cint}, Ptr{Float64}, Int64, Ptr{Float64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
end

function simlev_c_gka_mask_gemeinsam(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13)
    ccall((:simlev_c_gka_mask_gemeinsam, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Cint}, Int64, Ptr{Cint},
          Int64, Ptr{Float64}, Int64, Cint, Cint, Ptr{Cint}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13)
end
