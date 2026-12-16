# b_kon.jl – Bindung KON der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_kon.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_kon.cpp (R), python/src/_ext_kon.cpp (Python).

function simlev_c_kon_ls_summary(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_kon_ls_summary, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_kon_order_stable(x1, x2, x3, x4)
    ccall((:simlev_c_kon_order_stable, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_kon_align_period(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_kon_align_period, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_kon_deflate_ref(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_kon_deflate_ref, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_kon_index_before(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_kon_index_before, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_kon_share_true(x1, x2, x3, x4, x5)
    ccall((:simlev_c_kon_share_true, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_kon_mul(x1, x2, x3, x4, x5)
    ccall((:simlev_c_kon_mul, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end

function simlev_c_kon_nonpos_na(x1, x2, x3, x4)
    ccall((:simlev_c_kon_nonpos_na, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_kon_r_squared(x1, x2, x3, x4, x5)
    ccall((:simlev_c_kon_r_squared, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_kon_drag_day(x1, x2, x3, x4)
    ccall((:simlev_c_kon_drag_day, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_kon_first_valid(x1, x2, x3, x4)
    ccall((:simlev_c_kon_first_valid, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
