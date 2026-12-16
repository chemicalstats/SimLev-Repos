# b_boo.jl – Bindung BOO der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_boo_research.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_boo_research.cpp (R), python/src/_ext_boo_research.cpp (Python).

function simlev_c_boo_block_length(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_boo_block_length, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_boo_wprob(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_boo_wprob, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_boo_wprob_paired(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_boo_wprob_paired, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_boo_ess(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_boo_ess, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_boo_weights(x1, x2, x3, x4)
    ccall((:simlev_c_boo_weights, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_boo_tries(x1, x2, x3, x4, x5)
    ccall((:simlev_c_boo_tries, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end

function simlev_c_boo_mode_len(x1, x2, x3, x4)
    ccall((:simlev_c_boo_mode_len, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_boo_auto_block(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_boo_auto_block, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_boo_mean_sample(x1, x2, x3, x4)
    ccall((:simlev_c_boo_mean_sample, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_boo_reset_check(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_boo_reset_check, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_boo_pooled_setup(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_boo_pooled_setup, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end
