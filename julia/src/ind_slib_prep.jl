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
    nback = Int64(n * length(lb))   # Rückblicke n x nlb (Teil von back)
    s = ccall((:sl_mom_back, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Int64}),
              cx, n, d, Cint(length(lb)), lb, nback, back)
    s == 0 && (s = ccall((:sl_mom_score, LIBSLC), Cint,
                         (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Int64}, Cint, Int64,
                          Ptr{Float64}),
                         cx, n, size(X, 2), Int64(length(X)), X, Cint(length(lb)), nback, back, Cint(w13612),
                         Int64(length(S)), S))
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
                  (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Cint}, Cint, Ptr{Cint}, Cint, Int64,
                   Ptr{Float64}, Int64, Ptr{Float64}),
                  cx, n, size(X, 2), Int64(length(X)), X, Int64(length(mask)), mask, Cint(length(lb)), lb, ty,
                  Int64(w === nothing ? 0 : length(w)), w === nothing ? C_NULL : w, Int64(length(S)), S)
        _finish(cx, s)
        return S
    end
    back = Vector{Int64}(undef, max(n, 1) * max(length(lb), 1))
    nback = Int64(n * length(lb))   # Rückblicke n x nlb (Teil von back)
    s = ccall((:sl_mom_back, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Int64}),
              cx, n, d, Cint(length(lb)), lb, nback, back)
    if s == 0
        if w === nothing
            s = ccall((:sl_mom_score, LIBSLC), Cint,
                      (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Int64}, Cint, Int64,
                       Ptr{Float64}),
                      cx, n, size(X, 2), Int64(length(X)), X, Cint(length(lb)), nback, back, Cint(w13612),
                      Int64(length(S)), S)
        else
            s = ccall((:sl_mom_score_w, LIBSLC), Cint,
                      (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Int64}, Int64, Ptr{Float64},
                       Int64, Ptr{Float64}),
                      cx, n, size(X, 2), Int64(length(X)), X, Cint(length(lb)), nback, back, Int64(length(w)), w,
                      Int64(length(S)), S)
        end
    end
    _finish(cx, s)
    return S
end
