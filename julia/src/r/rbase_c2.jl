# ─────────────────────────────────────────────────────────────────────────────
# Hüllen der Grundfunktionen mit R-Regeln, Teil 2 (seit 1.6.0), aus der C-Bibliothek slc (core/slc_gnu_rbase2.h:
# slc_gnu_rbase_clust.cpp, …). Python (simlev._ext, python/src/_ext_gfm.cpp, python/src/_ext_gmo.cpp, python/src/_ext_gnu.cpp) und Julia rechnen damit dieselbe
# Implementierung; bis 1.5.2 bildete jede Sprache die Funktionen selbst nach. Die R-Logik um die Kerne (Argumente,
# Namen, Meldungen) steht in den Modulen unter r/ (pz_irn_rstats.jl, …).
# ─────────────────────────────────────────────────────────────────────────────

"`.bincode`: Intervallnummern (1-basiert) der x in den aufsteigenden Grenzen b, 0 für NA."
function _rb_bincode(x::Vector{Float64}, b::Vector{Float64}, right::Bool, include_lowest::Bool)
    out = Vector{Float64}(undef, length(x))
    ccall((:sl_r_bincode, LIBSLC), Cvoid, (Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint, Ptr{Float64}),
          length(x), x, length(b), b, right, include_lowest, out)
    Int[isnan(t) ? 0 : Int(t) for t in out]
end

"`seq.default(from, to, by)` für Float64 wie R (seit 1.7.0): (Code, Werte)."
function _rb_seq_by(from::Float64, to::Float64, by::Float64)
    n = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_seq_by, LIBSLC), Cint,
               (Ptr{Cvoid}, Float64, Float64, Float64, Ref{Int64}, Int64, Ptr{Float64}, Ref{Cint}),
               cx, from, to, by, n, Int64(0), C_NULL, code)
    SLib._finish(cx, st)
    code[] != 0 && return Int(code[]), Float64[]
    out = Vector{Float64}(undef, n[])
    cx = SLib._ctx()
    st = ccall((:sl_r_seq_by, LIBSLC), Cint,
               (Ptr{Cvoid}, Float64, Float64, Float64, Ref{Int64}, Int64, Ptr{Float64}, Ref{Cint}),
               cx, from, to, by, n, Int64(length(out)), out, code)
    SLib._finish(cx, st)
    0, out
end

"`cut(x, nb - 1)` (Grenzen; seit 1.7.0): (Code wie `SL_CUT_*`, leer, Grenzen)."
function _rb_cut_n(x::Vector{Float64}, nb::Int, right::Bool, include_lowest::Bool)
    nb >= 3 || error("interner Fehler: cut_n: weniger als drei Grenzen")
    br = Vector{Float64}(undef, nb)
    leer = Ref{Cint}(0)
    st = ccall((:sl_r_cut_n, LIBSLC), Cint,
               (Int64, Ptr{Float64}, Int64, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ref{Cint}),
               length(x), x, nb, right, include_lowest, br, C_NULL, leer)
    Int(st), leer[] != 0, br
end

"`utils::combn(n, k)` als Matrix k × C (Int32, eine Kombination je Spalte; seit 1.7.0): `nothing` jenseits von
`.Machine\$integer.max` (R: Warnung und Fehler)."
function _rb_combn(n::Integer, k::Integer)
    nc = Ref{Int64}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_combn, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Int32}, Ref{Int64}),
               cx, n, k, Int64(0), C_NULL, nc)
    SLib._finish(cx, st)
    c = nc[]
    c < 0 && return nothing
    out = Matrix{Int32}(undef, k, c)
    if c > 0 && k > 0
        cx = SLib._ctx()
        st = ccall((:sl_r_combn, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Int32}, Ref{Int64}),
                   cx, n, k, Int64(length(out)), out, nc)
        SLib._finish(cx, st)
    end
    out
end

"`median(x, na.rm)` für Float64 (isint: ganzzahlige Eingabe) → Wert oder nothing (NA)."
function _rb_median(x::Vector{Float64}, narm::Bool, isint::Bool)
    r = Ref{Float64}(0.0)
    st = ccall((:sl_r_median, LIBSLC), Cint, (Int64, Ptr{Float64}, Cint, Cint, Ref{Float64}), length(x), x, narm, isint, r)
    st == _SL_ENOMEM && throw(OutOfMemoryError())   # rbase_c.jl (seit 1.6.4 benannt)
    st == 0 ? r[] : nothing
end

"cor/cov mit `use` 1–5 und method 0 pearson, 1 kendall, 2 spearman (Ränge und NA-Regeln im Kern) → (ans, sd0)."
function _rb_cor(x::Vector{Float64}, n::Int, ncx::Int, xmat::Bool, y::Union{Nothing,Vector{Float64}}, ncy::Int,
                 ymat::Bool, use::Int, method::Int, cor::Bool)
    y === nothing && (ncy = ncx)
    ans = Vector{Float64}(undef, ncx * ncy)
    sd0 = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_cor, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Int64, Ptr{Float64}, Cint, Cint, Cint, Cint,
                Int64, Ptr{Float64}, Ref{Cint}),
               cx, n, ncx, Int64(length(x)), x, xmat, ncy, y === nothing ? Int64(0) : Int64(length(y)),
               y === nothing ? Ptr{Float64}(C_NULL) : y, ymat, use, method, cor, Int64(length(ans)), ans, sd0)
    SLib._finish(cx, st)
    return reshape(ans, ncx, ncy), sd0[] != 0
end

"cov2cor einer p × p-Matrix → (Ergebnis, Warnung)."
function _rb_cov2cor(V::Matrix{Float64})
    p = size(V, 1)
    out = Matrix{Float64}(undef, p, p)
    warn = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_cov2cor, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Cint}),
               cx, p, Int64(length(V)), V, Int64(length(out)), out, warn)
    SLib._finish(cx, st)
    out, warn[] != 0
end

# ── Zahlformat und sprintf (core/slc_gfm_rbase_fmt.cpp, seit 1.6.0) ──────────────

_rb_fround(x::Float64, d::Float64) = ccall((:sl_r_fround, LIBSLC), Float64, (Float64, Float64), x, d)
_rb_fprec(x::Float64, d::Float64) = ccall((:sl_r_fprec, LIBSLC), Float64, (Float64, Float64), x, d)

"round (kind 0) bzw. signif (kind 1) mit Recycling: Länge max(nx, nd)."
function _rb_round_vec(kind::Int, x::Vector{Float64}, d::Vector{Float64})
    n = (isempty(x) || isempty(d)) ? 0 : max(length(x), length(d))
    out = Vector{Float64}(undef, n)
    cx = SLib._ctx()
    st = ccall((:sl_r_round_vec, LIBSLC), Cint,
               (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
               cx, kind, length(x), x, length(d), d, Int64(length(out)), out)
    SLib._finish(cx, st)
    out
end

"Texte des Kerns (Puffer und n + 1 Grenzen) als Vector{String}; gibt beide frei."
function _rb_strings(buf::Ptr{UInt8}, off::Ptr{Int64}, n::Int)
    out = Vector{String}(undef, n)
    try
        for i in 1:n
            a = unsafe_load(off, i); b = unsafe_load(off, i + 1)
            out[i] = unsafe_string(buf + a, b - a)
        end
    finally
        ccall((:sl_r_free, LIBSLC), Cvoid, (Ptr{Cvoid},), buf)
        ccall((:sl_r_free, LIBSLC), Cvoid, (Ptr{Cvoid},), off)
    end
    out
end

"formatReal: (w, d, e); na: Maske der NA (UInt8)."
function _rb_format_real(x::Vector{Float64}, na::Vector{UInt8}, digits::Int, nsmall::Int, scipen::Int)
    w = Ref{Cint}(0); d = Ref{Cint}(0); e = Ref{Cint}(0)
    cx = SLib._ctx()
    st = ccall((:sl_r_format_real, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{UInt8}, Cint, Cint, Cint, Ref{Cint}, Ref{Cint}, Ref{Cint}),
               cx, length(x), x, Int64(length(na)), na, digits, nsmall, scipen, w, d, e)
    SLib._finish(cx, st)
    Int(w[]), Int(d[]), Int(e[])
end

"encodeReal0 je Wert (NA nach Maske als nastr), drop0: Endnullen entfernen."
function _rb_encode_real(x::Vector{Float64}, na::Vector{UInt8}, w::Int, d::Int, e::Int, dec::AbstractString,
                         nastr::AbstractString, drop0::Bool)
    buf = Ref{Ptr{UInt8}}(C_NULL); off = Ref{Ptr{Int64}}(C_NULL)
    cx = SLib._ctx()
    st = ccall((:sl_r_encode_real, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{UInt8}, Cint, Cint, Cint, Cstring, Cstring, Cint,
                Ref{Ptr{UInt8}}, Ref{Ptr{Int64}}),
               cx, length(x), x, Int64(length(na)), na, w, d, e, String(dec), String(nastr), drop0, buf, off)
    _rb_finish(cx, st)
    _rb_strings(buf[], off[], length(x))
end

"as.character für Doubles (15 Stellen; NA als \"NA\")."
function _rb_as_character_real(x::Vector{Float64}, scipen::Int, dec::AbstractString)
    buf = Ref{Ptr{UInt8}}(C_NULL); off = Ref{Ptr{Int64}}(C_NULL)
    st = ccall((:sl_r_as_character_real, LIBSLC), Cint, (Int64, Ptr{Float64}, Cint, Cstring, Ref{Ptr{UInt8}}, Ref{Ptr{Int64}}),
               length(x), x, scipen, String(dec), buf, off)
    st == 0 || throw(OutOfMemoryError())
    _rb_strings(buf[], off[], length(x))
end

"formatC (str_signif): istrlen je Wert."
function _rb_str_signif(x::Vector{Float64}, isint::Bool, width::Int, digits::Int, format::AbstractString,
                        flag::AbstractString, istrlen::Vector{Int64})
    buf = Ref{Ptr{UInt8}}(C_NULL); off = Ref{Ptr{Int64}}(C_NULL)
    cx = SLib._ctx()
    st = ccall((:sl_r_str_signif, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Cint, Cstring, Cstring, Int64, Ptr{Int64}, Ref{Ptr{UInt8}},
                Ref{Ptr{Int64}}),
               cx, length(x), x, isint, width, digits, String(format), String(flag), Int64(length(istrlen)), istrlen,
               buf, off)
    SLib._finish(cx, st)
    _rb_strings(buf[], off[], length(x))
end

"Argument von sprintf für den Kern: Typ SL_RS_*, Daten (Double bzw. Int32 mit NA = typemin(Int32); das jeweils andere
Feld leer) und Texte (character: Pflicht; factor, Date: je Element; sonst nothing)."
struct _SpArg
    t::Cint
    d::Vector{Float64}
    i::Vector{Int32}
    s::Union{Nothing,Vector{Union{Nothing,String}}}
end
_SpArg(t::Integer, d::Vector{Float64}, s = nothing) = _SpArg(Cint(t), d, Int32[], s)
_SpArg(t::Integer, i::Vector{Int32}, s = nothing) = _SpArg(Cint(t), Float64[], i, s)
_SpArg(t::Integer, ::Nothing, s) = _SpArg(Cint(t), Float64[], Int32[], s)

"""sprintf über den Kern: Formate (nothing = NA) und Argumente → (Ergebnisse, Zahl nicht benutzter Argumente)."""
function _rb_sprintf(fmts::Vector{Union{Nothing,String}}, args::Vector{_SpArg}, scipen::Int, dec::String)
    na = length(args)
    types = Vector{Cint}(undef, na); lens = Vector{Int64}(undef, na)
    datas = Vector{Ptr{Cvoid}}(undef, na); strs = Vector{Ptr{Ptr{UInt8}}}(undef, na)
    sptr = Vector{Vector{Ptr{UInt8}}}(undef, na)
    fs = Ptr{UInt8}[f === nothing ? C_NULL : pointer(f) for f in fmts]
    buf = Ref{Ptr{UInt8}}(C_NULL); off = Ref{Ptr{Int64}}(C_NULL); nout = Ref{Int64}(0); nun = Ref{Cint}(0)
    GC.@preserve fmts args sptr begin
        for k in 1:na
            a = args[k]
            types[k] = a.t
            isd = a.t == 2 || a.t == 5
            dat = isd ? length(a.d) : length(a.i)
            datas[k] = a.t == 3 ? C_NULL : isd ? Ptr{Cvoid}(pointer(a.d)) : Ptr{Cvoid}(pointer(a.i))
            if a.s === nothing
                sptr[k] = Ptr{UInt8}[]
                strs[k] = C_NULL
                lens[k] = dat
            else
                sv = a.s
                sptr[k] = Ptr{UInt8}[x === nothing ? C_NULL : pointer(x) for x in sv]
                strs[k] = pointer(sptr[k])
                lens[k] = a.t == 3 ? length(sv) : dat
            end
        end
        cx = SLib._ctx()
        st = ccall((:sl_r_sprintf, LIBSLC), Cint,
                   (Ptr{Cvoid}, Int64, Ptr{Ptr{UInt8}}, Cint, Ptr{Cint}, Int64, Ptr{Int64}, Int64, Ptr{Ptr{Cvoid}},
                    Int64, Ptr{Ptr{Ptr{UInt8}}}, Cint, Cstring, Ref{Ptr{UInt8}}, Ref{Ptr{Int64}}, Ref{Int64},
                    Ref{Cint}),
                   cx, length(fmts), fs, na, types, Int64(length(lens)), lens, Int64(length(datas)), datas,
                   Int64(length(strs)), strs, scipen, dec, buf, off, nout, nun)
    end
    SLib._finish(cx, st)
    _rb_strings(buf[], off[], Int(nout[])), Int(nun[])
end
