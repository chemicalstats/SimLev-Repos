# julia/src/boo_slib_prep.jl – Pfadaufbau im Bootstrap (boot_path, boot_path_src; seit 1.7.0)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Pfadaufbau aus den gezogenen Indizes (boot_path, boot_path_src) mit
# Prüfung der Rückgabe (_bp_check); Aufrufer boo_bootstrap.jl. Gegenstücke: r/src/b_boo.cpp, python/src/_ext_boo.cpp.
# Die Aufrufer prüfen die Eingaben und bauen die Ergebnisobjekte.

"Hebelprodukt für `sl_boot_path` (Aufbau wie `sl_letf` in core/slc_gpa_prep.h; `days_col` -2: Kalendertage der gezogenen Zeile aus `tage`, seit 1.7.0)."
struct Letf
    base::Cint
    L::Float64
    rate_col::Cint
    rate::Float64
    days_col::Cint
    days::Float64
    rate_basis::Float64
    ter_basis::Float64
    expense::Float64
    spread::Float64
end

# seit 1.6.4: Längen der Hilfsreihen wie die Python-Hülle (bis 1.6.3 las der Kern bei zu kurzen Feldern dahinter)
function _bp_check(aux, aux_ratio, aux_start, level, na)
    na == 0 && return nothing
    ok = (aux_ratio === nothing || size(aux_ratio) == size(aux)) && (aux_start === nothing || length(aux_start) == na) &&
         length(level) == na
    ok || error("interner Fehler: boot_path Laengen")
    nothing
end

"""Bootstrap-Pfad (`sl_boot_path`): ret n_out × k, idx 1-basiert, aux/aux_ratio n_aux × na oder `nothing`;
Ergebnis `(P, lv)` (lv `nothing` ohne aux_ratio) oder `nothing` (ungültiger Pfad)."""
function boot_path(ret::Matrix{Float64}, idx::Vector{Int64}, aux, aux_ratio, aux_start, level::Vector{Cint},
                   letf::Vector{Letf}, start::Float64,
                   tage::Union{Nothing,Vector{Float64}} = nothing)
    n_out, k = size(ret)
    na = aux === nothing ? 0 : size(aux, 2)
    n_aux = aux === nothing ? 0 : size(aux, 1)
    nL = length(letf)
    length(idx) == n_out || error("interner Fehler: boot_path Laengen")   # seit 1.6.4 (wie Python)
    _bp_check(aux, aux_ratio, aux_start, level, na)
    P = Matrix{Float64}(undef, n_out + 1, k + nL + na)
    lv = aux_ratio === nothing || na == 0 ? nothing : Matrix{Float64}(undef, n_out + 1, na)
    cx = _ctx()
    s = ccall((:sl_boot_path, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Ptr{Int64}, Int64, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Cint}, Cint, Ptr{Letf}, Int64, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}),
              cx, n_out, Cint(k), ret, idx, n_aux, Cint(na), aux === nothing ? C_NULL : aux,
              lv === nothing ? C_NULL : aux_ratio, aux_start === nothing || na == 0 ? C_NULL : aux_start,
              na == 0 ? C_NULL : level, Cint(nL), nL == 0 ? C_NULL : letf,
              tage === nothing ? 0 : length(tage), tage === nothing ? C_NULL : tage, start, P, lv === nothing ? C_NULL : lv)
    _finish(cx, s < 0 ? -s : Cint(0))
    return s == 1 ? (P, lv) : nothing
end

"""Bootstrap-Pfad aus Zeilen der Quelle (`sl_boot_path_src`, seit 1.6.3): wie `boot_path(src[idx, :], idx, …)`,
ohne die Zeilenkopie; `src` n_src × k spaltenweise, `idx` 1-basiert (1 … n_src)."""
function boot_path_src(src::Matrix{Float64}, idx::Vector{Int64}, aux, aux_ratio, aux_start, level::Vector{Cint},
                       letf::Vector{Letf}, start::Float64,
                   tage::Union{Nothing,Vector{Float64}} = nothing)
    n_src, k = size(src); n_out = length(idx)
    na = aux === nothing ? 0 : size(aux, 2)
    n_aux = aux === nothing ? 0 : size(aux, 1)
    nL = length(letf)
    _bp_check(aux, aux_ratio, aux_start, level, na)   # seit 1.6.4 (wie Python)
    P = Matrix{Float64}(undef, n_out + 1, k + nL + na)
    lv = aux_ratio === nothing || na == 0 ? nothing : Matrix{Float64}(undef, n_out + 1, na)
    cx = _ctx()
    s = ccall((:sl_boot_path_src, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Int64, Int64, Int64, Ptr{Int64}, Int64, Cint, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Cint, Ptr{Letf}, Int64, Ptr{Float64}, Float64, Ptr{Float64}, Ptr{Float64}),
              cx, n_out, Cint(k), src, n_src, 1, n_src, idx, n_aux, Cint(na), aux === nothing ? C_NULL : aux,
              lv === nothing ? C_NULL : aux_ratio, aux_start === nothing || na == 0 ? C_NULL : aux_start,
              na == 0 ? C_NULL : level, Cint(nL), nL == 0 ? C_NULL : letf,
              tage === nothing ? 0 : length(tage), tage === nothing ? C_NULL : tage, start, P, lv === nothing ? C_NULL : lv)
    _finish(cx, s < 0 ? -s : Cint(0))
    return s == 1 ? (P, lv) : nothing
end
