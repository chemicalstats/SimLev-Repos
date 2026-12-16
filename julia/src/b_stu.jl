# b_stu.jl – Bindung STU der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_stu.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_stu.cpp (R), python/src/_ext_stu.cpp (Python).

function simlev_c_stu_study_dq(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_stu_study_dq, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_stu_rate_level(x1, x2, x3, x4, x5)
    ccall((:simlev_c_stu_rate_level, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_stu_lev_best(x1, x2, x3, x4, x5)
    ccall((:simlev_c_stu_lev_best, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_stu_lev_series(x1, x2, x3, x4)
    ccall((:simlev_c_stu_lev_series, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
