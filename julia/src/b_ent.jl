# b_ent.jl – Bindung ENT der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_ent.cpp; Rechenarten
# des Bereichs am Ende: core/cabi_ent_research.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_ent.cpp und r/src/b_ent_research.cpp (R), python/src/_ext_ent.cpp und
# python/src/_ext_ent_research.cpp (Python).

function simlev_c_wd_lots(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                          x21, x22)
    ccall((:simlev_c_wd_lots, LIBSLC), Cint, (Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Ptr{Float64}, Int64, Float64, Float64, Ptr{UInt8}, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ref{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13,
          x14, x15, x16, x17, x18, x19, x20, x21, x22)
end

function simlev_c_wd_metrics(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
    ccall((:simlev_c_wd_metrics, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Int64, Ptr{Cint}, Int64, Float64,
          Float64, Ptr{Ptr{Float64}}, Int64, Int64), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12)
end

function simlev_c_wd_pwr(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11)
    ccall((:simlev_c_wd_pwr, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Float64, Ptr{Cint}, Int64, Ptr{Float64},
          Int64, Ptr{Int32}, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11)
end

function simlev_c_wd_simulate(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                              x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31, x32, x33, x34, x35, x36)
    ccall((:simlev_c_wd_simulate, LIBSLC), Cint, (Ptr{Ptr{Float64}}, Ptr{Int64}, Int64, Int64, Ptr{Float64}, Int64,
          Cint, Float64, Ptr{Float64}, Int64, Cint, Float64, Float64, Float64, Cint, Float64, Float64, Float64, Cint,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cint}, Int64, Float64, Cint, Ptr{Float64},
          Int64, Ptr{Float64}, Int64, Ptr{Ptr{Float64}}, Ptr{Int64}, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9,
          x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31,
          x32, x33, x34, x35, x36)
end

function simlev_c_wd_tariff_compact(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_wd_tariff_compact, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Int64, Ptr{Float64}, Int64),
          x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_wd_tariff_count(x1, x2, x3)
    ccall((:simlev_c_wd_tariff_count, LIBSLC), Int64, (Ptr{Float64}, Int64, Int64), x1, x2, x3)
end

function simlev_c_ent_wquantile(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_ent_wquantile, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_ent_wmean(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ent_wmean, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5, x6)
end

function simlev_c_ent_exp_return_std(x1, x2, x3)
    ccall((:simlev_c_ent_exp_return_std, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end

function simlev_c_ent_cost_lots(x1, x2, x3, x4, x5, x6, x7, x8)
    ccall((:simlev_c_ent_cost_lots, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64), x1, x2, x3, x4, x5, x6, x7, x8)
end

function simlev_c_ent_cost_flows(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ent_cost_flows, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_ent_all_equal(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ent_all_equal, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4,
          x5)
end

function simlev_c_ent_saver_allowance(x1, x2, x3, x4)
    ccall((:simlev_c_ent_saver_allowance, LIBSLC), Cint, (Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ent_infl_period(x1, x2, x3, x4)
    ccall((:simlev_c_ent_infl_period, LIBSLC), Cint, (Float64, Float64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ent_income_year(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_ent_income_year, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

function simlev_c_ent_exhaust_year(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_ent_exhaust_year, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_ent_bisect_step(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ent_bisect_step, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_ent_horizon_from(x1, x2, x3, x4, x5)
    ccall((:simlev_c_ent_horizon_from, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64), x1, x2, x3,
          x4, x5)
end

function simlev_c_ent_min_narm(x1, x2, x3, x4)
    ccall((:simlev_c_ent_min_narm, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ent_draw_stats(x1, x2, x3, x4)
    ccall((:simlev_c_ent_draw_stats, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end

function simlev_c_ent_church_share(x1, x2, x3)
    ccall((:simlev_c_ent_church_share, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end

function simlev_c_ent_real_returns(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_ent_real_returns, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Float64, Ptr{Float64},
          Int64), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_ent_consumption_rows(x1, x2, x3)
    ccall((:simlev_c_ent_consumption_rows, LIBSLC), Cint, (Float64, Ptr{Float64}, Int64), x1, x2, x3)
end
