# julia/src/r/pz_irn_rfmt.jl – Prüfzugang IRN im Modul RFmt: Einheiten, die nur die Tests erreichen (aus _fmt_core.jl).

# Teil:               set_options, _paste_str1, paste, paste0 (aus _fmt_core.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/main/format.c, printutils.c, printvector.c,
#                     printarray.c, print.c, paste.c, sprintf.c, util.c; src/nmath/fround.c,
#                     fprec.c; nachgebildet nach R 4.3.3, src/library/base/R/format.R, dataframe.R,
#                     factor.R, dates.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); fprec.c: Übersetzung einer Fortran-Routine von
#                     W. Fullerton (Los Alamos); sprintf.c: ursprünglich Jonathan Rougier
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Datumsformat und -lesen rechnet der C-Kern
#                     core/slc_gka_rbase_date.cpp.
"""
    set_options(; digits, scipen, width, OutDec, digits_secs)

Wie `options()`; `digits_secs` ist R's `digits.secs` (Ziffern für `%OS` ohne Ziffer im
Datumsformat; `nothing` = nicht gesetzt wie in R). Liefert die alten Werte als `Dict`
(zurücksetzen mit `set_options(; alt...)`).
"""
function set_options(; kw...)
    old = Dict{Symbol,Any}()
    for (k, v) in kw
        haskey(_OPT, k) || throw(KeyError(k))
        k === :digits_secs && !(v === nothing || v isa Real) && throw(ArgumentError("digits_secs: nothing oder eine Zahl"))
        if k === :digits   # seit 1.6.4 wie R options(digits =)
            d = _r_as_int1(v)
            (d === nothing || d < 1 || d > 22) && error("invalid 'digits' parameter, allowed 1...22")
            v = d
        end
        old[k] = _OPT[k]
        _OPT[k] = v
    end
    return old
end

# sep/collapse wie R's do_paste (seit 1.6.4, RP): Text (erster Wert eines Textvektors), nicht NA
function _paste_str1(v, msg)
    if v isa AbstractVector || v isa Tuple
        vv = collect(v)
        (isempty(vv) || !all(t -> t isa AbstractString || t === missing || t === nothing, vv)) && error(msg)
        v = vv[1]
    end
    v isa AbstractString || error(msg)
    return String(v)
end

function paste(args...; sep = " ", collapse = nothing)
    sep = _paste_str1(sep, "invalid separator")
    collapse === nothing || (collapse = _paste_str1(collapse, "invalid 'collapse' argument"))
    vecs = Vector{Vector{String}}()
    allscalar = true
    for a in args
        v = _as_v(a)
        # seit 1.6.5 wie R ein leerer Vektor ("" neben anderen; bis 1.6.4 übergangen)
        v.type === :NULL && (push!(vecs, String[]); continue)
        v.scalar || (allscalar = false)
        push!(vecs, String[q === nothing ? "NA" : q for q in _as_character_list(v)])
    end
    isempty(vecs) && return collapse !== nothing ? "" : String[]
    n = maximum(length.(vecs))
    if n == 0
        res = String[]
    else
        vecs = [isempty(s) ? [""] : s for s in vecs]
        res = String[join((s[mod1(i, length(s))] for s in vecs), sep) for i in 1:n]
    end
    collapse !== nothing && return join(res, collapse)
    n == 1 && allscalar && return res[1]
    return res
end

"`paste0(..., collapse)`."
paste0(args...; collapse = nothing) = paste(args...; sep = "", collapse = collapse)
