# b_iho.jl – Bindung IHO der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_iho.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.

# Hilfen der Bindungen für ccall-Argumente (Länge bzw. Zeiger eines wahlweisen Felds); gerufen von den
# Bindungsfunktionen in gre_slib_ret.jl, boo_slib_prep.jl, idx_slib_idx.jl, kon_slib_models.jl, pz_kon_slib.jl,
# pz_gop.jl und pz_prn.jl.

"Länge eines Felds für den Kern (Zeiger C_NULL: 0)."
_feldlaenge(p) = p isa Ptr ? Int64(0) : Int64(length(p))

"Länge eines Felds für den Kern (`nothing`: 0)."
_bp_len(x) = x === nothing ? Int64(0) : Int64(length(x))

# Länge eines übergebenen Felds für den Kern (nothing: 0)
_idx_len(v) = v === nothing ? Int64(0) : Int64(length(v))

_bcptr(v) = v === nothing ? Ptr{Float64}(C_NULL) : pointer(v)
# Länge eines übergebenen Felds für den Kern (nothing: 0)
_bclen(v) = v === nothing ? Int64(0) : Int64(length(v))

# Länge eines wahlweisen Felds (nothing: 0) für die Längenargumente des Kerns
_opt_len(v) = v === nothing ? Int64(0) : Int64(length(v))

function simlev_c_last_error()
    ccall((:simlev_c_last_error, LIBSLC), Cstring, ())
end
