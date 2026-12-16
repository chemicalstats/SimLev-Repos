# julia/src/pz_gka.jl – Prüfzugang GKA im Modul SLib: Einheiten, die nur die Tests erreichen (aus gka_slib_kal.jl).

"Tage + k Kalendermonate auf das Monatsende begrenzt (`sl_kal_add_months`; Recycling, NA bei NA)."
function kal_add_months(day::Vector{Float64}, k::Vector{Float64})
    no = (isempty(day) || isempty(k)) ? 0 : max(length(day), length(k))
    out = Vector{Float64}(undef, no)
    cx = _ctx()
    s = ccall((:sl_kal_add_months, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, length(day), day, length(k), k, no, out)
    _finish(cx, s)
    return out
end
