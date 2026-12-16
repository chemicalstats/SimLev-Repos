# julia/src/kon_slib_kal.jl – Ausrichten, Makroreihen, Verketten und Umrechnen (seit 1.7.0; core/slc_kon_kal.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Ausrichten einer Spalte (kal_align_col), Makroreihen auf den Kalender
# (kal_macro), Verketten (kal_splice) und Währungsumrechnung (kal_umrechnen) mit den Codes _KAL_FUELL_ALIGN und
# _KAL_TRANSFORM; Aufrufer kon_data_prep.jl. Gegenstücke: r/src/b_kon.cpp, python/src/_ext_kon.cpp. Die Aufrufer prüfen
# die Eingaben und bauen die Ergebnisobjekte.

const _KAL_FUELL_ALIGN = Dict("none" => 0, "locf" => 2, "linear" => 4)
const _KAL_TRANSFORM = Dict("level" => 0, "yoy" => 1, "mom" => 2, "diff" => 3, "yoy_diff" => 4)

"Spaltenschritt von `series_align` (`sl_kal_align_col`): (Werte, filled, Zahl der langen Lücken)."
function kal_align_col(dates::Vector{Float64}, fdates::Vector{Float64}, fvals::Vector{Float64}, fill::AbstractString,
                       von::Real, bis::Real, max_gap::Real; rolle::Integer = 0)
    length(fvals) == length(fdates) || error("interner Fehler: kal_align_col fvals")
    n = length(dates)
    out = Vector{Float64}(undef, n)
    fl = Vector{Cint}(undef, n)
    nl = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_align_col, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Cint, Cint, Float64, Float64, Float64, Cint, Ptr{Float64}, Ptr{Cint}, Ref{Int64}),
              cx, n, dates, length(fdates), fdates, Int64(length(fvals)), fvals, Cint(rolle),
              Cint(_KAL_FUELL_ALIGN[fill]), Float64(von), Float64(bis), Float64(max_gap), Cint(1), out, fl, nl)
              # seit 1.7.0 Regel 1: per Datum
    _finish(cx, s)
    return out, Bool[v != 0 for v in fl], nl[]
end

"`series_align_macro` im Kern (`sl_kal_macro`; periods 0 = aus den Datumsabständen)."
function kal_macro(md::Vector{Float64}, v::Vector{Float64}, periods::Integer, transform::AbstractString, lag::Real,
                   lag_unit::AbstractString, dates::Vector{Float64}; avail = nothing)
    length(v) == length(md) || error("interner Fehler: kal_macro v")
    # seit 1.7.0 avail: Veröffentlichungstage je Wert (series_align_macro(release =)) oder nothing
    av = avail === nothing ? C_NULL : Vector{Float64}(avail)
    avail === nothing || length(av) == length(md) || error("interner Fehler: kal_macro avail")
    out = Vector{Float64}(undef, length(dates))
    po = Ref{Int64}(0)
    cx = _ctx()
    nav = avail === nothing ? Int64(0) : Int64(length(av))
    s = ccall((:sl_kal_macro, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Int64,
              Ptr{Float64}, Float64, Cint, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Ptr{Float64}, Ref{Int64}),
              cx, length(md), md, Int64(length(v)), v, Int64(periods), Cint(_KAL_TRANSFORM[transform]), nav, av,
              Float64(lag), Cint(lag_unit == "day" ? 0 : 2), length(dates), dates, out, C_NULL, C_NULL, po)
    _finish(cx, s)
    return out
end

"`series_splice` im Kern (`sl_kal_splice`): Spalten V (je Vektor der Länge n), Fl (Bool je Spalte) oder `nothing`."
function kal_splice(V::Vector{Vector{Float64}}, Fl::Union{Nothing,AbstractVector})
    n = length(V[1]); nc = length(V)
    Vm = reduce(vcat, V)
    F = Fl === nothing ? nothing : Cint[b ? 1 : 0 for f in Fl for b in f]
    length(Vm) == n * nc && (F === nothing || length(F) == n * nc) || error("interner Fehler: kal_splice")
    lv = Vector{Float64}(undef, n)
    src = Vector{Cint}(undef, n)
    a = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_splice, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Cint},
              Ptr{Float64}, Ptr{Cint}, Ref{Int64}), cx, n, nc, Int64(length(Vm)), Vm,
              F === nothing ? Int64(0) : Int64(length(F)), F === nothing ? C_NULL : F, lv, src, a)
    _finish(cx, s)
    return lv, Int.(src), a[]
end

"Reihe mit Reihe umrechnen (`sl_kal_umrechnen`; modus 0 teilen, 1 malnehmen, 2 (x / f) * fb; linke NaN-Regel wie R)."
function kal_umrechnen(x::Vector{Float64}, f::Vector{Float64}, modus::Integer, fb::Real = 0.0)
    length(f) == length(x) || error("interner Fehler: kal_umrechnen f")
    out = Vector{Float64}(undef, length(x))
    cx = _ctx()
    s = ccall((:sl_kal_umrechnen, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Float64,
              Ptr{Float64}), cx, length(x), x, Int64(length(f)), f, Cint(modus), Float64(fb), out)
    _finish(cx, s)
    return out
end
