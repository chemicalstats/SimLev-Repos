# b_gkx.jl – Bindung GKX der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/slc_gkx_ctx.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gkx.cpp (R).

function sl_ctx_free(x1)
    ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), x1)
end

function sl_ctx_msg(x1)
    ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), x1)
end
