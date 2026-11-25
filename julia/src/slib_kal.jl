# julia/src/slib_kal.jl – Kalender-, Füll- und Haltebausteine (seit 1.6.7; core/slc_kal.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Periodenschlüssel und -enden (kal_key, kal_ym, kal_period_last;
# tactical.jl, withdrawal.jl, dependence.jl, analysis_tests.jl), Monatsaddition und Jahrestage (kal_add_months,
# kal_anniv_ends; data_prep.jl, withdrawal.jl), as-of, Halten, match (kal_asof, kal_hold, kal_match; backcast.jl,
# tactical.jl, data_prep.jl), Füllen (kal_spalte; backcast.jl) und die Kalenderhilfen kal_ppy, kal_fenster,
# kal_pfadtage, seit 1.6.7 die Datenaufbereitung (kal_kalender, kal_align_col, kal_macro, kal_splice, kal_umrechnen;
# data_prep.jl). Einheiten wie SL_KAL_* (0 Tag, 1 Woche, 2 Monat, 3 Quartal, 4 Jahr), Füllungen wie SL_FUELL_*.
# Gegenstücke: r/src/kal_r.cpp, python/src/_ext_slc_kal.cpp. Die Aufrufer prüfen die Eingaben und bauen die
# Ergebnisobjekte.

const _KAL_EINHEIT = Dict("day" => 0, "week" => 1, "month" => 2, "quarter" => 3, "year" => 4)

"Periodenschlüssel je Tag (`sl_kal_key`; gleich genau dann, wenn dieselbe Woche/Monat/Quartal/Jahr)."
function kal_key(day::Vector{Float64}, unit::AbstractString)
    key = Vector{Int64}(undef, length(day))
    cx = _ctx()
    s = ccall((:sl_kal_key, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Int64}),
              cx, length(day), day, Cint(_KAL_EINHEIT[unit]), key)
    _finish(cx, s)
    return key
end

"Jahr und Monat je Tag (`sl_kal_ym`)."
function kal_ym(day::Vector{Float64})
    y = Vector{Int64}(undef, length(day)); m = Vector{Cint}(undef, length(day))
    cx = _ctx()
    s = ccall((:sl_kal_ym, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Int64}, Ptr{Cint}),
              cx, length(day), day, y, m)
    _finish(cx, s)
    return y, Int.(m)
end

"Letzte Zeile je Periode (1-basiert; `sl_kal_period_last`); `\"day\"`: alle Zeilen."
function kal_period_last(day::Vector{Float64}, unit::AbstractString)
    idx = Vector{Int64}(undef, length(day)); m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_period_last, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Ref{Int64}),
              cx, length(day), day, Cint(_KAL_EINHEIT[unit]), idx, m)
    _finish(cx, s)
    return Int[Int(idx[i]) for i in 1:m[]]
end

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

"Zweites Element von `seq.Date(Tag, by = \"k months|years\", length.out = 2)` je Tag (`sl_kal_seq_month`, seit 1.6.7)."
function kal_seq_month(day::Vector{Float64}, k::Integer, unit::AbstractString)
    out = Vector{Float64}(undef, length(day))
    cx = _ctx()
    s = ccall((:sl_kal_seq_month, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Cint, Ptr{Float64}),
              cx, length(day), day, Int64(k), Cint(_KAL_EINHEIT[unit]), out)
    _finish(cx, s)
    return out
end

"Jahrestage ab dem ersten Tag, `step` Monate (`sl_kal_anniv_ends`; 1-basierte Zeilen)."
function kal_anniv_ends(day::Vector{Float64}, step::Integer; zus::Bool = false)
    idx = Vector{Int64}(undef, length(day)); m = Ref{Int64}(0); nz = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_anniv_ends, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Ref{Int64}, Ref{Int64}),
              cx, length(day), day, Cint(step), idx, m, nz)
    _finish(cx, s)
    out = Int[Int(idx[i]) for i in 1:m[]]
    # seit 1.6.7 mit zus: dazu die Zahl der Ziele, die auf eine schon belegte Zeile fielen
    return zus ? (out, Int(nz[]))  : out
end

"Zahl der `t <= x` je x (`sl_kal_asof`; `vor`: mindestens 1); x NA -> -1."
function kal_asof(t::Vector{Float64}, x::Vector{Float64}, vor::Bool)
    pos = Vector{Int64}(undef, length(x))
    cx = _ctx()
    s = ccall((:sl_kal_asof, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Ptr{Int64}),
              cx, length(t), t, length(x), x, Cint(vor), pos)
    _finish(cx, s)
    return pos
end

"Zeilen von `M` an den Entscheidungszeilen `rows` bis zur nächsten halten, davor NA (`sl_kal_hold`; n × ncol(M))."
function kal_hold(n::Integer, rows::Vector{Float64}, M::Matrix{Float64})
    out = Matrix{Float64}(undef, n, size(M, 2))
    cx = _ctx()
    s = ccall((:sl_kal_hold, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, n, length(rows), rows, size(M, 1), size(M, 2), M, out)
    _finish(cx, s)
    return out
end

"`match(x, table)` auf Tagen (`sl_kal_match`; erste Fundstelle, 0 = keine, NaN ohne Treffer)."
function kal_match(x::Vector{Float64}, table::Vector{Float64})
    pos = Vector{Int64}(undef, length(x))
    cx = _ctx()
    s = ccall((:sl_kal_match, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Int64}),
              cx, length(x), x, length(table), table, pos)
    _finish(cx, s)
    return pos
end

"Spalte füllen (`sl_kal_spalte`; `fuell` wie SL_FUELL_*, Rolle seit 1.6.7 nur durchgereicht)."
function kal_spalte(x::Vector{Float64}, fuell::Integer; rolle::Integer = 0)
    out = Vector{Float64}(undef, length(x))
    cx = _ctx()
    s = ccall((:sl_kal_spalte, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Ptr{Float64}, Ptr{Cint}),
              cx, length(x), x, Cint(rolle), Cint(fuell), out, C_NULL)
    _finish(cx, s)
    return out
end

"Perioden je Jahr (`sl_kal_ppy`; regel 0 (m - 1)/Spanne, 1 m/Spanne, 2 m/max(Spanne, 1e-9))."
function kal_ppy(day::Vector{Float64}, zaehlt::Union{Nothing,Vector{Cint}}, regel::Integer)
    zaehlt === nothing || length(zaehlt) == length(day) || error("interner Fehler: kal_ppy zaehlt")
    ppy = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_kal_ppy, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Cint}, Cint, Ref{Float64}),
              cx, length(day), day, zaehlt === nothing ? C_NULL : zaehlt, Cint(regel), ppy)
    _finish(cx, s)
    return ppy[]
end

"Erste Zeile (1-basiert) des Fensters je Zeile (`sl_kal_fenster`; modus 0 Zeilen, 1 Kalendertage)."
function kal_fenster(day::Vector{Float64}, modus::Integer, breite::Real)
    lo = Vector{Int64}(undef, length(day))
    cx = _ctx()
    s = ccall((:sl_kal_fenster, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Float64, Ptr{Int64}),
              cx, length(day), day, Cint(modus), Float64(breite), lo)
    _finish(cx, s)
    return lo
end

"Tage der Pfade ab `start` (`sl_kal_pfadtage`; seit 1.6.7 eine Zeile je Handelstag: Abstände der Tage `daten` der Daten, ohne sie Montag bis Freitag)."
function kal_pfadtage(n::Integer, start::Real, daten::Union{Nothing,Vector{Float64}} = nothing)
    out = Vector{Float64}(undef, n)
    nd = daten === nothing ? 0 : length(daten)
    dp = daten === nothing ? Ptr{Float64}(C_NULL) : pointer(daten)
    cx = _ctx()
    s = GC.@preserve daten ccall((:sl_kal_pfadtage, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Float64, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, n, Float64(start), nd, dp, out)
    _finish(cx, s)
    return out
end

"""
Ausführungszeilen (`sl_kal_termin`, seit 1.6.7): `handel` Handelstage n × k (0/1) oder `nothing` (alle Zeilen), `rows`
Zeilen 1 … n oder `nothing` (alle); lag ≥ 1 der lag-te Handelstag nach der Zeile, 0 der erste ab der Zeile; nach dem Ende
n + 1. Ergebnis `Vector{Int64}` (m × k, spaltenweise).
"""
function kal_termin(handel::Union{Nothing,AbstractVecOrMat}, n::Integer, k::Integer,
                    rows::Union{Nothing,AbstractVector}, lag::Integer)
    h = handel === nothing ? nothing : Cint[v != 0 ? 1 : 0 for v in handel]
    h === nothing || length(h) == n * k || error("interner Fehler: kal_termin handel")
    r = rows === nothing ? nothing : Int64[Int64(v) for v in rows]
    m = r === nothing ? Int64(n) : Int64(length(r))
    eff = Vector{Int64}(undef, m * k)
    cx = _ctx()
    s = ccall((:sl_kal_termin, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Ptr{Cint}, Int64, Ptr{Int64}, Int64, Ptr{Int64}),
              cx, n, k, h === nothing ? C_NULL : h, m, r === nothing ? C_NULL : r, lag, eff)
    _finish(cx, s)
    return eff
end

# ── Datenaufbereitung (seit 1.6.7; data_prep.jl) ──

const _KAL_KALENDER = Dict("day" => 0, "union" => 1, "intersect" => 2)
const _KAL_FUELL_ALIGN = Dict("none" => 0, "locf" => 2, "linear" => 4)
const _KAL_TRANSFORM = Dict("level" => 0, "yoy" => 1, "mom" => 2, "diff" => 3, "yoy_diff" => 4)

"Kalender von `series_align` (`sl_kal_kalender`; art day/union/intersect) aus den Tagen je Quelle, auf [lo, hi]."
function kal_kalender(art::AbstractString, tage::Vector{Vector{Float64}}, lo::Real, hi::Real)
    ln = Int64[length(t) for t in tage]
    tt = isempty(tage) ? Float64[] : reduce(vcat, tage)
    a = Cint(_KAL_KALENDER[art])
    m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_kalender, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Int64}, Ptr{Float64}, Float64, Float64,
              Ptr{Float64}, Ref{Int64}), cx, a, length(ln), ln, tt, Float64(lo), Float64(hi), C_NULL, m)
    _finish(cx, s)
    out = Vector{Float64}(undef, m[])
    cx = _ctx()
    s = ccall((:sl_kal_kalender, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Int64}, Ptr{Float64}, Float64, Float64,
              Ptr{Float64}, Ref{Int64}), cx, a, length(ln), ln, tt, Float64(lo), Float64(hi), out, m)
    _finish(cx, s)
    return resize!(out, m[])
end

"Spaltenschritt von `series_align` (`sl_kal_align_col`): (Werte, filled, Zahl der langen Lücken)."
function kal_align_col(dates::Vector{Float64}, fdates::Vector{Float64}, fvals::Vector{Float64}, fill::AbstractString,
                       von::Real, bis::Real, max_gap::Real; rolle::Integer = 0)
    length(fvals) == length(fdates) || error("interner Fehler: kal_align_col fvals")
    n = length(dates)
    out = Vector{Float64}(undef, n)
    fl = Vector{Cint}(undef, n)
    nl = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_align_col, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64},
              Cint, Cint, Float64, Float64, Float64, Cint, Ptr{Float64}, Ptr{Cint}, Ref{Int64}),
              cx, n, dates, length(fdates), fdates, fvals, Cint(rolle), Cint(_KAL_FUELL_ALIGN[fill]), Float64(von),
              Float64(bis), Float64(max_gap), Cint(1), out, fl, nl)   # seit 1.6.7 Regel 1: per Datum
    _finish(cx, s)
    return out, Bool[v != 0 for v in fl], nl[]
end

"""
Kalenderraster einer Stufenreihe im Kern (`sl_kal_raster`, seit 1.6.7): Zeilentage `day`, Spalten `X` (je Vektor der
Länge n) -> `(zeile, XG, tage)` mit der Rasterposition je Zeile (1-basiert), den Werten je Spalte auf dem Raster (LOCF
ohne Rückwärtsfüllen) und den Rastertagen; `nothing`, wenn die Tage nicht streng steigen oder das Raster zu lang wäre.
"""
function kal_raster(day::Vector{Float64}, X::Vector{Vector{Float64}})
    n = length(day); k = length(X)
    all(x -> length(x) == n, X) || error("interner Fehler: kal_raster X")
    g = Ref{Int64}(0)
    zl = Vector{Int64}(undef, n)
    cx = _ctx()
    s = ccall((:sl_kal_raster, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Int64},
              Ptr{Int64}, Ptr{Float64}, Ptr{Float64}), cx, n, day, k, C_NULL, g, zl, C_NULL, C_NULL)
    _finish(cx, s)
    signbit(g[]) && return nothing
    Xm = isempty(X) ? Float64[] : reduce(vcat, X)
    XG = Matrix{Float64}(undef, g[], k)
    tage = Vector{Float64}(undef, g[])
    cx = _ctx()
    s = ccall((:sl_kal_raster, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Int64},
              Ptr{Int64}, Ptr{Float64}, Ptr{Float64}), cx, n, day, k, Xm, g, C_NULL, XG, tage)
    _finish(cx, s)
    return (Int.(zl), [Vector{Float64}(c) for c in eachcol(XG)], tage)
end

"`series_align_macro` im Kern (`sl_kal_macro`; periods 0 = aus den Datumsabständen)."
function kal_macro(md::Vector{Float64}, v::Vector{Float64}, periods::Integer, transform::AbstractString, lag::Real,
                   lag_unit::AbstractString, dates::Vector{Float64}; avail = nothing)
    length(v) == length(md) || error("interner Fehler: kal_macro v")
    # seit 1.6.7 avail: Veröffentlichungstage je Wert (series_align_macro(release =)) oder nothing
    av = avail === nothing ? C_NULL : Vector{Float64}(avail)
    avail === nothing || length(av) == length(md) || error("interner Fehler: kal_macro avail")
    out = Vector{Float64}(undef, length(dates))
    po = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_macro, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Cint, Ptr{Float64},
              Float64, Cint, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Ptr{Float64}, Ref{Int64}),
              cx, length(md), md, v, Int64(periods), Cint(_KAL_TRANSFORM[transform]), av, Float64(lag),
              Cint(lag_unit == "day" ? 0 : 2), length(dates), dates, out, C_NULL, C_NULL, po)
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
    s = ccall((:sl_kal_splice, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Cint}, Ptr{Float64},
              Ptr{Cint}, Ref{Int64}), cx, n, nc, Vm, F === nothing ? C_NULL : F, lv, src, a)
    _finish(cx, s)
    return lv, Int.(src), a[]
end

"Reihe mit Reihe umrechnen (`sl_kal_umrechnen`; modus 0 teilen, 1 malnehmen, 2 (x / f) * fb; linke NaN-Regel wie R)."
function kal_umrechnen(x::Vector{Float64}, f::Vector{Float64}, modus::Integer, fb::Real = 0.0)
    length(f) == length(x) || error("interner Fehler: kal_umrechnen f")
    out = Vector{Float64}(undef, length(x))
    cx = _ctx()
    s = ccall((:sl_kal_umrechnen, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Cint, Float64,
              Ptr{Float64}), cx, length(x), x, f, Cint(modus), Float64(fb), out)
    _finish(cx, s)
    return out
end
