# b_dsh.jl – Bindung DSH der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_dsh.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_dsh.cpp (R), python/src/_ext_dsh.cpp (Python).

function simlev_c_dsh_flows_tag(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_dsh_flows_tag, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_dsh_total_return(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_dsh_total_return, LIBSLC), Cint, (Float64, Float64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_dsh_ann_vol(x1, x2, x3, x4)
    ccall((:simlev_c_dsh_ann_vol, LIBSLC), Cint, (Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_dsh_max_r(x1, x2, x3, x4)
    ccall((:simlev_c_dsh_max_r, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_dsh_start_capital(x1, x2, x3, x4, x5)
    ccall((:simlev_c_dsh_start_capital, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_dsh_rolling(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_dsh_rolling, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_dsh_monthly(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_dsh_monthly, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_dsh_rolling_cor(x1, x2, x3, x4, x5)
    ccall((:simlev_c_dsh_rolling_cor, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_dsh_daily_pct(x1, x2, x3, x4, x5)
    ccall((:simlev_c_dsh_daily_pct, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_dsh_distribution(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_dsh_distribution, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_dsh_amount(x1, x2, x3, x4, x5)
    ccall((:simlev_c_dsh_amount, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end

function simlev_c_dsh_compare(x1, x2, x3, x4)
    ccall((:simlev_c_dsh_compare, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_dsh_sign_lines(x1, x2, x3, x4, x5)
    ccall((:simlev_c_dsh_sign_lines, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_dsh_flows_ok(x1, x2, x3, x4)
    ccall((:simlev_c_dsh_flows_ok, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
