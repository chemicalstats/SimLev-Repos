# b_sim.jl – Bindung SIM der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_sim.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_sim.cpp (R), python/src/_ext_sim.cpp (Python).

function simlev_c_dates_flags(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_dates_flags, LIBSLC), Cint, (Int64, Ptr{Float64}, Ptr{Int32}, Float64, Int64, Ptr{Float64},
          Ptr{Int32}, Int32, Ptr{Int32}), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end

function simlev_c_engine_counts(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11)
    ccall((:simlev_c_engine_counts, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Ptr{Int64},
          Ptr{Int64}, Ptr{Int32}, Ptr{Int64}, Ptr{Float64}, Ptr{Int32}, Ref{Float64}), x1, x2, x3, x4, x5, x6, x7, x8,
          x9, x10, x11)
end

function simlev_c_engine_events(x1, x2, x3, x4, x5)
    ccall((:simlev_c_engine_events, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}),
          x1, x2, x3, x4, x5)
end

function simlev_c_engine_free(x1)
    ccall((:simlev_c_engine_free, LIBSLC), Cvoid, (Ptr{Cvoid},), x1)
end

function simlev_c_engine_lots(x1, x2, x3)
    ccall((:simlev_c_engine_lots, LIBSLC), Cvoid, (Ptr{Cvoid}, Int64, Ptr{Float64}), x1, x2, x3)
end

function simlev_c_engine_new()
    ccall((:simlev_c_engine_new, LIBSLC), Ptr{Cvoid}, ())
end

function simlev_c_engine_prices(x1, x2, x3)
    ccall((:simlev_c_engine_prices, LIBSLC), Cvoid, (Ptr{Cvoid}, Int64, Ptr{Float64}), x1, x2, x3)
end

function simlev_c_engine_rows(x1, x2, x3)
    ccall((:simlev_c_engine_rows, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Ptr{Float64}), x1, x2, x3)
end

function simlev_c_engine_run(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19, x20,
                             x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31, x32)
    ccall((:simlev_c_engine_run, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Ptr{Float64}},
          Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Int32}, Ptr{Float64},
          Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
          Ptr{Ptr{Float64}}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}, Int64, Ptr{Float64},
          Ptr{Int32}, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12,
          x13, x14, x15, x16, x17, x18, x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31, x32)
end

function simlev_c_engine_sells(x1, x2, x3)
    ccall((:simlev_c_engine_sells, LIBSLC), Cvoid, (Ptr{Cvoid}, Int64, Ptr{Float64}), x1, x2, x3)
end

function simlev_c_engine_taxes(x1, x2, x3)
    ccall((:simlev_c_engine_taxes, LIBSLC), Cvoid, (Ptr{Cvoid}, Int64, Ptr{Float64}), x1, x2, x3)
end

function simlev_c_eval_free(x1)
    ccall((:simlev_c_eval_free, LIBSLC), Cvoid, (Ptr{Cvoid},), x1)
end

function simlev_c_eval_get(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17)
    ccall((:simlev_c_eval_get, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
          Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32},
          Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13,
          x14, x15, x16, x17)
end

function simlev_c_eval_new()
    ccall((:simlev_c_eval_new, LIBSLC), Ptr{Cvoid}, ())
end

function simlev_c_eval_run(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18)
    ccall((:simlev_c_eval_run, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}},
          Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64},
          Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Int32, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10,
          x11, x12, x13, x14, x15, x16, x17, x18)
end

function simlev_c_run_prepared(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18, x19,
                               x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31, x32, x33, x34, x35, x36, x37,
                               x38, x39, x40)
    ccall((:simlev_c_run_prepared, LIBSLC), Cint, (Ptr{Cvoid}, Ptr{Cvoid}, Int64, Int64, Ptr{Float64},
          Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Ptr{Float64}}, Ptr{Int32},
          Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
          Ptr{Ptr{Float64}}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}, Int64, Ptr{Float64},
          Ptr{Int32}, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64},
          Int64, Int32, Ptr{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17, x18,
          x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, x31, x32, x33, x34, x35, x36, x37, x38, x39, x40)
end

function simlev_c_wd_tariff_check(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_wd_tariff_check, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}),
          x1, x2, x3, x4, x5, x6)
end

function simlev_c_wrapper_nav(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_wrapper_nav, LIBSLC), Cint, (Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Float64, Float64,
          Float64, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
          Ref{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
end

function simlev_c_xirr(x1, x2, x3, x4, x5, x6, x7, x8, x9)
    ccall((:simlev_c_xirr, LIBSLC), Cint, (Int64, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Ref{Float64},
          Ptr{Int32}, Int64, Ref{Int64}), x1, x2, x3, x4, x5, x6, x7, x8, x9)
end
