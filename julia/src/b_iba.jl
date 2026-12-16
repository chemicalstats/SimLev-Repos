# b_iba.jl – Bindung IBA der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_iba.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_iba.cpp (R), python/src/_ext_iba.cpp (Python).

function simlev_c_research_vec(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_research_vec, LIBSLC), Cint, (Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
          Ptr{Cvoid}), x1, x2, x3, x4, x5, x6, x7, x8)
end
