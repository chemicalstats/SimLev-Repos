# b_reg.jl – Bindung REG der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_reg.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_reg.cpp (R), python/src/_ext_reg.cpp (Python).

function simlev_c_hmm_em(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                         x21, x22, x23, x24, x25, x26, x27)
    ccall((:simlev_c_hmm_em, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Int64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64, Float64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Ptr{Float64}, Ptr{Int64},
          Ptr{Int32}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21,
          x22, x23, x24, x25, x26, x27)
end

# Rechenarten des Bereichs (core/cabi_reg.cpp, Kern core/slk_reg_research.h), je
# Rechenart bzw. Unterform eine Funktion mit benannten Argumenten.

function simlev_c_reg_regime_pick(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
    ccall((:simlev_c_reg_regime_pick, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10)
end

function simlev_c_reg_hmm_mindest(x1, x2, x3, x4, x5)
    ccall((:simlev_c_reg_hmm_mindest, LIBSLC), Cint, (Float64, Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_reg_hmm_prep(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_reg_hmm_prep, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_reg_hmm_order(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_reg_hmm_order, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_reg_hmm_init(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_reg_hmm_init, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_reg_runs(x1, x2, x3, x4, x5)
    ccall((:simlev_c_reg_runs, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end

function simlev_c_reg_viterbi(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_reg_viterbi, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6)
end

function simlev_c_reg_which_max(x1, x2, x3, x4)
    ccall((:simlev_c_reg_which_max, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
