# julia/src/gka_slib_kal.jl – Kalenderbausteine (seit 1.7.0; core/slc_gka_kal.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Periodenenden (kal_period_last), Monatsfolge (kal_seq_month), Jahrestage
# (kal_anniv_ends), as-of und Halten (kal_asof, kal_hold), Füllen (kal_spalte), Handelstage je Jahr (kal_ppy), Pfadtage
# (kal_pfadtage), Termine (kal_termin), Kalender und Raster der Datenaufbereitung (kal_kalender, kal_raster). Einheiten
# wie SL_KAL_* (_KAL_EINHEIT, _KAL_KALENDER). Gegenstücke: r/src/b_gka.cpp, python/src/_ext_gka.cpp. Die Aufrufer prüfen
# die Eingaben und bauen die Ergebnisobjekte.

const _KAL_EINHEIT = Dict("day" => 0, "week" => 1, "month" => 2, "quarter" => 3, "year" => 4)

"Letzte Zeile je Periode (1-basiert; `sl_kal_period_last`); `\"day\"`: alle Zeilen."
function kal_period_last(day::Vector{Float64}, unit::AbstractString)
    idx = Vector{Int64}(undef, length(day)); m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_period_last, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Ref{Int64}),
              cx, length(day), day, Cint(_KAL_EINHEIT[unit]), idx, m)
    _finish(cx, s)
    return Int[Int(idx[i]) for i in 1:m[]]
end

"Zweites Element von `seq.Date(Tag, by = \"k months|years\", length.out = 2)` je Tag (`sl_kal_seq_month`, seit 1.7.0)."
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
    # seit 1.7.0 mit zus: dazu die Zahl der Ziele, die auf eine schon belegte Zeile fielen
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
    s = ccall((:sl_kal_hold, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, n, length(rows), rows, size(M, 1), size(M, 2), Int64(length(M)), M, Int64(length(out)), out)
    _finish(cx, s)
    return out
end

"Spalte füllen (`sl_kal_spalte`; `fuell` wie SL_FUELL_*, Rolle seit 1.7.0 nur durchgereicht)."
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
    s = ccall((:sl_kal_ppy, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Cint}, Cint, Ref{Float64}),
              cx, length(day), day, zaehlt === nothing ? Int64(0) : Int64(length(zaehlt)),
              zaehlt === nothing ? C_NULL : zaehlt, Cint(regel), ppy)
    _finish(cx, s)
    return ppy[]
end

"Tage der Pfade ab `start` (`sl_kal_pfadtage`; seit 1.7.0 eine Zeile je Handelstag: Abstände der Tage `daten` der Daten, ohne sie Montag bis Freitag)."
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
Ausführungszeilen (`sl_kal_termin`, seit 1.7.0): `handel` Handelstage n × k (0/1) oder `nothing` (alle Zeilen), `rows`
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
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Cint}, Int64, Ptr{Int64}, Int64, Int64, Ptr{Int64}),
              cx, n, k, h === nothing ? Int64(0) : Int64(length(h)), h === nothing ? C_NULL : h, m,
              r === nothing ? C_NULL : r, lag, Int64(length(eff)), eff)
    _finish(cx, s)
    return eff
end

# ── Datenaufbereitung (seit 1.7.0; data_prep.jl) ──

const _KAL_KALENDER = Dict("day" => 0, "union" => 1, "intersect" => 2)

"Kalender von `series_align` (`sl_kal_kalender`; art day/union/intersect) aus den Tagen je Quelle, auf [lo, hi]."
function kal_kalender(art::AbstractString, tage::Vector{Vector{Float64}}, lo::Real, hi::Real)
    ln = Int64[length(t) for t in tage]
    tt = isempty(tage) ? Float64[] : reduce(vcat, tage)
    a = Cint(_KAL_KALENDER[art])
    m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_kal_kalender, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Int64}, Int64, Ptr{Float64}, Float64,
              Float64, Int64, Ptr{Float64}, Ref{Int64}), cx, a, length(ln), ln, Int64(length(tt)), tt, Float64(lo),
              Float64(hi), Int64(0), C_NULL, m)
    _finish(cx, s)
    out = Vector{Float64}(undef, m[])
    cx = _ctx()
    s = ccall((:sl_kal_kalender, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Int64}, Int64, Ptr{Float64}, Float64,
              Float64, Int64, Ptr{Float64}, Ref{Int64}), cx, a, length(ln), ln, Int64(length(tt)), tt, Float64(lo),
              Float64(hi), Int64(length(out)), out, m)
    _finish(cx, s)
    return resize!(out, m[])
end

"""
Kalenderraster einer Stufenreihe im Kern (`sl_kal_raster`, seit 1.7.0): Zeilentage `day`, Spalten `X` (je Vektor der
Länge n) -> `(zeile, XG, tage)` mit der Rasterposition je Zeile (1-basiert), den Werten je Spalte auf dem Raster (LOCF
ohne Rückwärtsfüllen) und den Rastertagen; `nothing`, wenn die Tage nicht streng steigen oder das Raster zu lang wäre.
"""
function kal_raster(day::Vector{Float64}, X::Vector{Vector{Float64}})
    n = length(day); k = length(X)
    all(x -> length(x) == n, X) || error("interner Fehler: kal_raster X")
    g = Ref{Int64}(0)
    zl = Vector{Int64}(undef, n)
    cx = _ctx()
    s = ccall((:sl_kal_raster, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ref{Int64},
              Ptr{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx, n, day, k, Int64(0), C_NULL, g, zl, Int64(0),
              C_NULL, Int64(0), C_NULL)
    _finish(cx, s)
    signbit(g[]) && return nothing
    Xm = isempty(X) ? Float64[] : reduce(vcat, X)
    XG = Matrix{Float64}(undef, g[], k)
    tage = Vector{Float64}(undef, g[])
    cx = _ctx()
    s = ccall((:sl_kal_raster, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ref{Int64},
              Ptr{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx, n, day, k, Int64(length(Xm)), Xm, g, C_NULL,
              Int64(length(XG)), XG, Int64(length(tage)), tage)
    _finish(cx, s)
    return (Int.(zl), [Vector{Float64}(c) for c in eachcol(XG)], tage)
end
