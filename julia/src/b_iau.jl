# b_iau.jl – Bindung IAU der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_iau.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: python/src/_ext_iau.cpp (Python); R ohne Gegenstück (base::pretty).

function simlev_c_iau_r_pretty(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_iau_r_pretty, LIBSLC), Cint, (Float64, Float64, Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5, x6)
end
