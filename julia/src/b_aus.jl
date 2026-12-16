# b_aus.jl – Bindung AUS der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_aus.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_aus.cpp (R), python/src/_ext_aus.cpp (Python).

function simlev_c_aus_twr(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_aus_twr, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_aus_da_deflate(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_aus_da_deflate, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_aus_da_mwrr(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_aus_da_mwrr, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_aus_da_trades(x1, x2, x3, x4, x5)
    ccall((:simlev_c_aus_da_trades, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_aus_season_means(x1, x2, x3, x4, x5)
    ccall((:simlev_c_aus_season_means, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_aus_dd_line(x1, x2, x3, x4)
    ccall((:simlev_c_aus_dd_line, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_aus_heatmap_ends(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_aus_heatmap_ends, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_aus_heatmap_matrix(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_aus_heatmap_matrix, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end
