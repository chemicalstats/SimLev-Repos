# julia/src/kon_slib_idx.jl – gehebelte Reihe (idx_leverage; seit 1.7.0; core/slc_kon_idx.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): gehebelte Reihe aus einer Indexreihe (idx_leverage); Aufrufer
# kon_sensitivity.jl. Gegenstücke: r/src/b_kon.cpp, python/src/_ext_kon.cpp. Die Aufrufer prüfen die Eingaben und setzen
# die Meldungen.

"Gehebelte Reihe (Lücken des Index füllt der Kern; `handel` Handelstage des Index oder `nothing`) (`sl_idx_leverage`)."
function idx_leverage(idx::Vector{Float64}, day::Vector{Float64}, rt::Vector{Float64}, handel::Union{Nothing,Vector{Int32}},
                      leverage::Float64, expense::Float64, spread::Float64, start::Float64)
    n = length(idx)
    (length(day) == n && length(rt) == n && (handel === nothing || length(handel) == n)) ||
        error("interner Fehler: idx_leverage: Längen")
    out = Vector{Float64}(undef, n)
    hp = handel === nothing ? Ptr{Int32}(C_NULL) : pointer(handel)
    cx = _ctx()
    nh = handel === nothing ? Int64(0) : Int64(length(handel))
    s = GC.@preserve handel ccall((:sl_idx_leverage, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Float64,
               Float64, Float64, Float64, Ptr{Float64}),
              cx, n, idx, Int64(length(day)), day, Int64(length(rt)), rt, nh, hp, leverage, expense, spread, start, out)
    _finish(cx, s)
    return out
end
