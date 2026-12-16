# julia/src/gkx_slib.jl – Kontext und Benutzerabbruch der Kerne (_ctx, _ctx_intr, _finish)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: Kontext sl_ctx für einen Kernaufruf (_ctx), mit Abbruchprüfung während des Kerns (_ctx_intr, Haken
# _INTR_CB), und die Auswertung von Rückgabecode, Meldungen und Freigabe (_finish).

const _INTR_CB = Ref{Ptr{Cvoid}}(C_NULL)

"Kontext mit Abbruchhaken; die Hülle muss Rückgabecode 6 (SL_EINTR) selbst behandeln: Kontext freigeben und InterruptException werfen."
function _ctx_intr()
    cx = _ctx()
    ccall((:sl_ctx_set_interrupt, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}), cx, _INTR_CB[], C_NULL)
    cx
end

# ── Kontext ────────────────────────────────────────────────────────────────

function _ctx()
    cx = ccall((:sl_ctx_alloc, LIBSLC), Ptr{Cvoid}, ())
    cx == C_NULL && error("SimLev: kein Speicher für den Kontext der C-Bibliothek")
    cx
end

# Warnungen in Reihenfolge ausgeben, bei Fehler error(msg); gibt den Kontext frei
function _finish(cx::Ptr{Cvoid}, st::Cint)
    try
        nw = ccall((:sl_ctx_nwarn, LIBSLC), Cint, (Ptr{Cvoid},), cx)
        for i in 0:(nw - 1)
            msg = unsafe_string(ccall((:sl_ctx_warn, LIBSLC), Cstring, (Ptr{Cvoid}, Cint), cx, i))
            @warn msg
        end
        st == 0 || error(unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)))
    finally
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
    end
    nothing
end
