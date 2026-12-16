# b_gnu.jl – Bindung GNU der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_gnu.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gnu.cpp (R), python/src/_ext_gnu.cpp (Python).

function simlev_c_gnu_moments(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_moments, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_pow1m(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_pow1m, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_cagr_q(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_cagr_q, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_log1mr2(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_log1mr2, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_geo_ret(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_geo_ret, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_geo_ann(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_geo_ann, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_near_eq(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_gnu_near_eq, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_gnu_werktage(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_gnu_werktage, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_gnu_weekend(x1, x2, x3, x4)
    ccall((:simlev_c_gnu_weekend, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
