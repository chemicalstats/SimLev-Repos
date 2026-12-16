# b_gmo.jl – Bindung GMO der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_gmo.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gmo.cpp (R), python/src/_ext_gmo.cpp (Python).

function simlev_c_gmo_kde_range(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_gmo_kde_range, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end
