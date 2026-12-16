# b_tak.jl – Bindung TAK der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_tak.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_tak.cpp (R), python/src/_ext_tak.cpp (Python).

function simlev_c_tak_equal_shares(x1, x2, x3)
    ccall((:simlev_c_tak_equal_shares, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end
