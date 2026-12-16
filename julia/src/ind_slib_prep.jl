# julia/src/ind_slib_prep.jl – Momentum-Scores (mom_score, mom_score2; seit 1.7.0)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Momentum-Scores der Taktik (mom_score, mom_score2); Aufrufer
# ind_tactical.jl. Gegenstücke: r/src/b_ind.cpp, python/src/_ext_ind.cpp. Die Aufrufer prüfen die Eingaben und bauen die
# Ergebnisobjekte.

"Momentum-Scores (`sl_mom_back`, `sl_mom_score`): d sortiert, lb ganze Monate, X Zeilen × Anlagen."
function mom_score(d::Vector{Float64}, lb::Vector{Cint}, X::Matrix{Float64}, w13612::Bool)
    n = length(d)
    size(X, 1) == n || error("interner Fehler: mom_score Längen")
    back = Vector{Int64}(undef, max(n, 1) * max(length(lb), 1))
    S = Matrix{Float64}(undef, n, size(X, 2))
    cx = _ctx()
    s = ccall((:sl_mom_back, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Ptr{Int64}),
              cx, n, d, Cint(length(lb)), lb, back)
    s == 0 && (s = ccall((:sl_mom_score, LIBSLC), Cint,
                         (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Cint, Ptr{Float64}),
                         cx, n, size(X, 2), X, Cint(length(lb)), back, Cint(w13612), S))
    _finish(cx, s)
    return S
end

"""
Seit 1.6.6: Momentum-Scores mit Gewichten je Rückblick (`w`, `sl_mom_score_w`) und/oder
Rückblicken in Handelstagen (`mask` = Handelstage Zeilen × Anlagen, `sl_mom_score_td`); ohne beides wie `mom_score`.
"""
function mom_score2(d::Vector{Float64}, lb::Vector{Cint}, X::Matrix{Float64}, w13612::Bool,
                    mask::Union{Nothing,Matrix{Cint}}, w::Union{Nothing,Vector{Float64}})
    n = length(d)
    size(X, 1) == n || error("interner Fehler: mom_score Längen")
    (w === nothing || length(w) == length(lb)) || error("interner Fehler: mom_score Gewichte")
    (mask === nothing || size(mask) == size(X)) || error("interner Fehler: mom_score Handelstage")
    S = Matrix{Float64}(undef, n, size(X, 2))
    cx = _ctx()
    ty = w !== nothing ? Cint(2) : Cint(w13612)
    if mask !== nothing
        s = ccall((:sl_mom_score_td, LIBSLC), Cint,
                  (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Cint}, Cint, Ptr{Cint}, Cint, Ptr{Float64}, Ptr{Float64}),
                  cx, n, size(X, 2), X, mask, Cint(length(lb)), lb, ty, w === nothing ? C_NULL : w, S)
        _finish(cx, s)
        return S
    end
    back = Vector{Int64}(undef, max(n, 1) * max(length(lb), 1))
    s = ccall((:sl_mom_back, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Ptr{Int64}),
              cx, n, d, Cint(length(lb)), lb, back)
    if s == 0
        if w === nothing
            s = ccall((:sl_mom_score, LIBSLC), Cint,
                      (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Cint, Ptr{Float64}),
                      cx, n, size(X, 2), X, Cint(length(lb)), back, Cint(w13612), S)
        else
            s = ccall((:sl_mom_score_w, LIBSLC), Cint,
                      (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Ptr{Float64}, Ptr{Float64}),
                      cx, n, size(X, 2), X, Cint(length(lb)), back, w, S)
        end
    end
    _finish(cx, s)
    return S
end
