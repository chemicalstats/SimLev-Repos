# b_iho.jl – Bindung IHO der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_iho.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.

function simlev_c_flat_layout(x1)
    ccall((:simlev_c_flat_layout, LIBSLC), Int64, (Int64,), x1)
end

function simlev_c_last_error()
    ccall((:simlev_c_last_error, LIBSLC), Cstring, ())
end
