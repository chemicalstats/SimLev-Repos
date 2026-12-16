# b_gfe.jl – Bindung GFE der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_gfe.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gfe.cpp (R), python/src/_ext_gfe.cpp (Python).

function simlev_c_roll_max_core(x1, x2, x3, x4, x5)
    ccall((:simlev_c_roll_max_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Cint, Ptr{Float64}), x1, x2, x3, x4, x5)
end
