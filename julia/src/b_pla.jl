# b_pla.jl – Bindung PLA der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_pla.cpp; Rechenarten
# des Bereichs am Ende: core/cabi_pla_research.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_pla.cpp und r/src/b_pla_research.cpp (R), python/src/_ext_pla.cpp und
# python/src/_ext_pla_research.cpp (Python).

function simlev_c_goal_dp(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                          x21)
    ccall((:simlev_c_goal_dp, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Float64, Float64, Float64, Float64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Int32}, Int64, Ptr{Float64},
          Int64, Ptr{Float64}, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17,
          x18, x19, x20, x21)
end

function simlev_c_goal_forward(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19,
                               x20, x21, x22, x23, x24)
    ccall((:simlev_c_goal_forward, LIBSLC), Cint, (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Int64, Int64, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Float64, Float64, Float64, Int64, Float64,
          Ptr{Float64}, Ptr{Int32}, Int64, Ptr{Int32}, Ptr{Float64}, Int64, Ptr{Int32}, Ptr{Cvoid}), x1, x2, x3, x4, x5,
          x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21, x22, x23, x24)
end

function simlev_c_pla_goal_grid(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11)
    ccall((:simlev_c_pla_goal_grid, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Float64, Float64,
          Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11)
end

function simlev_c_pla_goal_keep(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_pla_goal_keep, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_pla_ls_dca_end(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_pla_ls_dca_end, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_pla_ratio(x1, x2, x3, x4, x5)
    ccall((:simlev_c_pla_ratio, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4, x5)
end

function simlev_c_pla_ls_start_dates(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_pla_ls_start_dates, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_pla_ls_open_interest(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_pla_ls_open_interest, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end
