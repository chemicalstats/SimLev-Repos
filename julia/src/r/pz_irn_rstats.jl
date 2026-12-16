# julia/src/r/pz_irn_rstats.jl – Prüfzugang IRN im Modul RStats: Einheiten, die nur die Tests erreichen (aus stats.jl, stats_sort.jl, stats_cor.jl, stats_smooth.jl, stats_optim.jl, stats_models.jl, stats_cluster.jl).

const _DBL_MAX = 1.7976931348623157e308

# Teil:               _names_of, _warn1!, _rmean, seq_len_out, seq_out, _keys, order, r_sort, r_rank, rle, diff_int, tabulate, findInterval (aus stats_sort.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/main/sort.c, qsort-body.c, seq.c; nachgebildet nach
#                     R 4.3.3, src/library/base/R/sort.R, rle.R, cut.R, findInt.R;
#                     src/library/stats/R/quantile.R, median.R, weighted.mean.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); qsort-body.c nach R. C. Singleton,
#                     CACM-Algorithmus 347 (1969)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Ordnung, Rang, partielle Sortierung und Quantile
#                     rechnet der C-Kern core/slc_gnu_rbase_sort.cpp.
_names_of(x::RVector) = x.names
_names_of(x) = nothing

"Warnung nur einmal je Aufruf (R zählt sie, die Referenz vergleicht eindeutige Texte)."
_warn1!(seen::Set{String}, msg::String) = (msg in seen || (push!(seen, msg); @warn msg); nothing)

"mean() für Doubles (long double, zweiter Korrekturdurchlauf; C-Kern)."
_rmean(a) = SimLev._rb_mean(SimLev._rbv(a))

"`seq.int(from, to, length.out = n)` (Werte wie R; seit 1.6.4 wie R aufgerundet und geprüft)."
function seq_len_out(frm, to, length_out)
    lo = length_out === missing ? NaN : Float64(length_out)
    (isnan(lo) || lo < 0) && error("'length.out' must be a non-negative number")
    n = ceil(Int, lo)
    frm = Float64(frm); to = Float64(to)
    isfinite(frm) || error("'from' must be a finite number")
    isfinite(to) || error("'to' must be a finite number")
    n <= 0 && return Float64[]
    return SimLev._rb_seq_len(frm, to, n)   # C-Kern sl_r_seq_len (seit 1.6.0)
end

"""`seq.default(from, to, length.out = n)` (seit 1.7.0 C-Kern `sl_r_seq_out`; gleiche Enden ergeben n-mal `from`,
bei überlaufender Differenz Viertelung wie R, anders als `seq.int`); immer ein Vektor."""
function seq_out(frm, to, length_out)
    frm, to = _seq_ends(frm, to)
    lo = Float64(length_out)
    lo = isfinite(lo) ? ceil(lo) : lo
    (isnan(lo) || lo < 0 || isinf(lo)) && error("'length.out' must be a non-negative number")
    SimLev._rb_seq_out(frm, to, Int(lo))
end

"Werte für die Sortierung: (Werte, NA-Maske, ist_Zeichenkette)."
function _keys(x)
    if x isa SimLev.RFmt.RFactor
        v = Float64[c == 0 ? NA : Float64(c) for c in x.codes]
        return v, isnan.(v), false
    end
    a = x isa RVector ? x.values : x isa Tuple ? collect(x) : x isa AbstractArray ? vec(x) : [x]
    T = Base.nonmissingtype(eltype(a))
    if T <: AbstractString || (T === Any && any(v -> v isa AbstractString, a))
        na = Bool[v === missing || v === nothing || (v isa AbstractFloat && isnan(v)) for v in a]
        return Any[v for v in a], na, true
    end
    v = Float64[_fl(t) for t in a]
    return v, isnan.(v), false
end

"""
    order(args...; na_last = true, decreasing = false)

`order(..., na.last, decreasing)` (stabil wie method = "radix"); 1-basierte
Indizes. `na_last`: true, false oder nothing (= NA: entfernen).
"""
function order(args...; na_last = true, decreasing = false)
    keys = [_keys(a) for a in args]
    n = length(keys[1][1])
    for k in keys
        length(k[1]) != n && error("argument lengths differ")
    end
    dv = decreasing isa AbstractVector || decreasing isa Tuple ? collect(decreasing) : [decreasing]
    # seit 1.6.4 wie R: mit Textschlüsseln (method "shell") höchstens ein Wert, sonst (radix) rep_len auf die
    # Zahl der Schlüssel; ein leerer Vektor ergibt NA (bis 1.6.3 las der Kern bei zu kurzem decreasing dahinter)
    any(k -> k[3], keys) && length(dv) > 1 && error("'decreasing' of length > 1 is only for method = \"radix\"")
    (isempty(dv) || any(d -> d === missing || d === nothing || (d isa AbstractFloat && isnan(d)), dv)) &&
        error("'decreasing' elements must be TRUE or FALSE")
    dec = Bool[Bool(dv[mod1(i, length(dv))]) for i in 1:length(keys)]
    if !any(k -> k[3], keys)       # nur Zahlenschlüssel -> C-Kern sl_r_order
        nl = na_last === nothing ? -1 : (na_last === true ? 1 : 0)
        return SimLev._rb_order(Vector{Float64}[Vector{Float64}(k[1]) for k in keys], dec, nl)
    end
    idx = collect(1:n)
    for kk in length(keys):-1:1
        v, na, isstr = keys[kk]
        d = dec[kk]
        vv = v[idx]
        nn = na[idx]
        ok = findall(.!nn)
        bad = findall(nn)
        sub = _stable_argsort(vv[ok], isstr, d)
        okp = ok[sub]
        new = na_last === nothing ? okp : (na_last === true ? vcat(okp, bad) : vcat(bad, okp))
        idx = idx[new]
    end
    if na_last === nothing
        anyna = falses(n)
        for (v, na, _) in keys
            anyna .|= na
        end
        idx = idx[.!anyna[idx]]
    end
    return idx
end

"`sort(x, decreasing, na.last = NA)`; Namen bleiben erhalten."
function r_sort(x; decreasing::Bool = false, na_last = nothing)
    names = _names_of(x)
    vals = x isa RVector ? x.values : x isa AbstractArray ? vec(x) : [x]
    if names === nothing && !(x isa SimLev.RFmt.RFactor)
        _, na, isstr = _keys(x)
        if isstr
            # sort.int(method = "shell") ohne Namen: .Internal(sort()) = ssort2
            y = _ssort2(vals[.!na], decreasing)
            nas = collect(Any, vals[na])
            out = (na_last === nothing || isempty(nas)) ? y : na_last === true ? vcat(y, nas) : vcat(nas, y)
            return _vec_out(collect(eltype(vals), out))
        end
    end
    o = order(x; na_last = na_last, decreasing = decreasing)
    out = vals[o]
    names !== nothing && return RVector(out; names = names[o])
    return _vec_out(out)
end

"""
    r_rank(x; na_last = true, ties_method = "average")

`rank(x, na.last, ties.method)`; `ties_method` "average" (double), "first",
"last", "min", "max" (integer). `na_last`: true, false, nothing (= NA) oder "keep".
"""
function r_rank(x; na_last = true, ties_method::AbstractString = "average")
    # seit 1.6.4 wie R match.arg (RP; bis 1.6.3 nur volle Namen); "random" braucht R's Zufallszahlen
    ties_method = SimLev.RFmt._r_match_arg(ties_method, ("average", "first", "last", "random", "max", "min"))
    ties_method == "random" && error(SimLev.chk_msg("rp.rank_random"))
    names = _names_of(x)
    v, nas, isstr = _keys(x)
    xs = v[.!nas]
    m = length(xs)
    if !isstr && haskey(SimLev._RB_TIES, ties_method)    # C-Kern sl_r_rank
        yd = SimLev._rb_rank(Float64[Float64(t) for t in xs], ties_method)
        y = ties_method == "average" ? yd : Int[Int(t) for t in yd]
    elseif ties_method in ("average", "min", "max")
        o = _stable_argsort(xs, isstr, false)
        y = ties_method == "average" ? Vector{Float64}(undef, m) : Vector{Int}(undef, m)
        sv = xs[o]
        _eq = isstr ? ((a, b) -> str_collate(String(a), String(b)) == 0) : (==)   # R's equal(): Scollate == 0
        i = 1
        while i <= m
            j = i
            while j < m && _eq(sv[j], sv[j+1])
                j += 1
            end
            for t in i:j
                if ties_method == "average"
                    y[o[t]] = (Float64(i - 1) + (j - 1) + 2) / 2.0
                elseif ties_method == "max"
                    y[o[t]] = j
                else
                    y[o[t]] = i
                end
            end
            i = j + 1
        end
    elseif ties_method == "first"
        o = order(xs)
        y = invperm(o)
    elseif ties_method == "last"
        o1 = order(xs; decreasing = true)
        y = order(Float64.(reverse(o1)))
    else
        error("ties.method \"$ties_method\" is not supported")
    end
    if na_last !== nothing && any(nas)
        keep = na_last == "keep"
        N = length(v)
        if eltype(y) <: AbstractFloat
            yy = fill(NA, N)
        elseif keep
            yy = Vector{Union{Missing,Int}}(missing, N)
        else
            yy = zeros(Int, N)
        end
        if keep || na_last === true
            yy[.!nas] = y
            keep || (yy[nas] = (m+1):N)
        else
            ln = count(nas)
            yy[.!nas] = y .+ ln
            yy[nas] = 1:ln
        end
        names !== nothing && return RVector(yy; names = names)
        return _vec_out(yy)
    end
    names !== nothing && return RVector(y; names = names[.!nas])
    return _vec_out(y)
end

"`rle(x)`: RList (Klasse \"rle\") mit `lengths` (Int) und `values`."
function rle(x)
    # seit 1.6.4 wie R: Matrix, Faktor und Liste sind keine Vektoren eines Grundtyps
    (x isa AbstractArray && ndims(x) > 1) || x isa SimLev.RFmt.RFactor || x isa SimLev.RList ||
        (x isa AbstractVector && any(v -> v isa Union{AbstractArray,AbstractDict,NamedTuple}, x)) ?
        error("'x' must be a vector of an atomic type") : nothing
    a = x isa RVector ? x.values : x isa AbstractArray ? vec(x) : [x]
    n = length(a)
    n == 0 && return RList("lengths" => Int[], "values" => a; class = "rle")
    brk = Int[]
    for i in 2:n
        p = a[i]; q = a[i-1]
        diff = if p === missing || q === missing
            true
        elseif p isa AbstractFloat || q isa AbstractFloat
            isnan(p) || isnan(q) || p != q
        else
            p != q
        end
        diff && push!(brk, i - 1)
    end
    ends = vcat(brk, n)
    lens = diff_int(vcat(0, ends))
    vals = a[ends]
    return RList("lengths" => (length(lens) == 1 ? lens[1] : lens), "values" => (length(vals) == 1 ? vals[1] : collect(vals)); class = "rle")
end
diff_int(v) = [v[i+1] - v[i] for i in 1:length(v)-1]

"`tabulate(bin, nbins = max(1, bin, na.rm = TRUE))` (C-Kern)."
function tabulate(bin; nbins = nothing)
    b = _v(bin)
    if nbins !== nothing   # seit 1.6.4 wie R: Prüfung und Meldungen von tabulate()
        nb = nbins isa Union{AbstractVector,Tuple} && length(nbins) == 1 ? first(nbins) : nbins
        (nb isa Real && !(nb isa Bool)) || error("invalid 'nbin' argument")
        isnan(Float64(nb)) && error("missing value where TRUE/FALSE needed")
        abs(Float64(nb)) >= 2147483648 && error("attempt to make a table with >= 2^31 elements")
        nbins = trunc(Int, Float64(nb))
        nbins < 0 && error("invalid 'nbin' argument")
    end
    if nbins === nothing
        bb = Float64[trunc(t) for t in b if !isnan(t)]
        nbins = trunc(Int, max(1.0, isempty(bb) ? 1.0 : maximum(bb)))
    end
    return _vec_out(SimLev._rb_tabulate(b, Int(nbins)))
end

"`findInterval(x, vec, rightmost.closed, all.inside, left.open)` (C-Kern)."
function findInterval(x, vec; rightmost_closed::Bool = false, all_inside::Bool = false, left_open::Bool = false)
    v = _v(vec)
    xx = _v(x)
    if any(isnan, v) || any(i -> v[i+1] < v[i], 1:length(v)-1)
        error("'vec' must be sorted non-decreasingly and not contain NAs")
    end
    r = SimLev._rb_findinterval(v, xx, rightmost_closed, all_inside, left_open)
    any(isnan, r) && return _vec_out(Union{Missing,Int}[isnan(t) ? missing : Int(t) for t in r])
    return _vec_out(Int[Int(t) for t in r])
end

# Teil:               scale (aus stats_cor.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/cov.c; nachgebildet nach R 4.3.3,
#                     src/library/stats/R/cor.R; src/library/base/R/scale.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Kovarianz und Korrelation rechnet der C-Kern
#                     core/slc_gnu_rbase_cov.cpp.
"""
    scale(x; center = true, scale = true)

`scale.default(x, center, scale)`: NamedMat mit den Attributen
"scaled:center" und "scaled:scale" (`attrs(m)`).
"""
function scale(x; center = true, scale = true)
    X, _, cn = _as_cov_input(x)
    X = copy(X)
    rn = x isa NamedMat ? x.rownames : x isa RFrame ? x.rownames : x isa RVector ? x.names : nothing
    nc = size(X, 2)
    cen = nothing; sc = nothing
    cm = center isa Bool ? Int(center) : 2
    if cm == 2
        cen = collect(Float64, _v(center))
        length(cen) != nc && error("length of 'center' must equal the number of columns of 'x'")
    end
    sm = scale isa Bool ? Int(scale) : 2
    if sm == 2
        sc = collect(Float64, _v(scale))
        length(sc) != nc && error("length of 'scale' must equal the number of columns of 'x'")
    end
    cm == 1 && (cen = zeros(nc))
    sm == 1 && (sc = zeros(nc))
    X = Matrix{Float64}(X)
    SimLev._rb_scale!(X, cm, cen === nothing ? zeros(nc) : cen, sm, sc === nothing ? zeros(nc) : sc)   # C-Kern (seit 1.6.0)
    at = Dict{String,Any}()
    cen === nothing || (at["scaled:center"] = _vec_out(cen, cn))
    sc === nothing || (at["scaled:scale"] = _vec_out(sc, cn))
    return NamedMat(X; rownames = rn, colnames = cn, attrs = at)
end

# Teil:               _regularize, _seq_int, _approx_core, _approx_setup, _ax_len, _ax_one, _approx_test, approx, F::ApproxFun, attrs, approxfun, _as_int1, _as_lgl1, r_filter (aus stats_smooth.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/approx.c, filter.c; nachgebildet
#                     nach R 4.3.3, src/library/stats/R/approx.R, filter.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang; seit 1.6.0 rechnen regularize.values und filter im C-Kern
#                     core/slc_gnu_rbase_smooth.cpp (sl_r_regularize, sl_r_filter_conv, sl_r_filter_rec).
"regularize.values (C-Kern sl_r_regularize, seit 1.6.0: NA-Paare, Sortierung, Gruppen gleicher x, mean je Gruppe)."
function _regularize(x, y, ties, warn_collapsing::Bool, na_rm::Bool)
    xv = _v(x)
    if y === nothing
        yv = xv
        xv = Float64.(1:length(yv))
    else
        yv = _v(y)
    end
    length(xv) != length(yv) && error("'x' and 'y' lengths differ")
    if ties isa AbstractString && ties == "ordered"
        mode = 2; fun = nothing
    elseif ties isa Tuple && length(ties) == 2 && ties[2] isa Function
        mode = ties[1] == "ordered" ? 1 : 0; fun = ties[2]
    else
        mode = 0; fun = ties
    end
    mean = fun === nothing || fun === _rmean || fun == "mean"
    xo, yo, grp, m, nout, collapsed, kept_na = SimLev._rb_regularize(Vector{Float64}(xv), Vector{Float64}(yv), na_rm,
                                                                    mode, mean)
    if collapsed
        warn_collapsing && @warn "collapsing to unique 'x' values"
        if !mean
            ys = yo[1:m]; g = grp[1:m]
            yo = Float64[Float64(first(_v(fun(ys[g .== k])))) for k in 0:nout-1]
        end
    end
    # notNA wie R: ohne Zusammenfassen die Maske der Eingabe (vor dem Sortieren), sonst !is.na(x)
    ok = !kept_na ? nothing : collapsed ? .!isnan.(xo[1:nout]) : .!(isnan.(xv) .| isnan.(yv))
    return xo[1:nout], yo[1:nout], kept_na, ok
end

"""`seq.int(from, to, length.out = n)` in `approx`: Grenzen endlich (sonst Fehler wie R); sind from, to und Schritt
ganzzahlig, liefert R ganze Zahlen (aus -0 wird 0)."""
function _seq_int(frm, to, n)
    frm = Float64(frm); to = Float64(to)
    isfinite(frm) || error("'from' must be a finite number")
    isfinite(to) || error("'to' must be a finite number")
    out = seq_len_out(frm, to, n)
    n = ceil(Int, Float64(n))   # seit 1.6.4 wie R aufgerundet
    rby = 0.0
    if n > 2
        nint = Float64(n - 1)
        rby = to - frm
        rby = isfinite(rby) ? rby / nint : to / nint - frm / nint
    end
    lim = 2147483647.0
    if -lim - 1 <= frm <= lim && -lim - 1 <= to <= lim && frm == trunc(frm) && (n <= 1 || to == trunc(to)) &&
       (n <= 2 || rby == trunc(rby))
        out = out .+ 0.0
    end
    out
end

"R_approxfun: Interpolation je Punkt im C-Kern `sl_r_approx` (core/slc_gla_rbase.cpp, seit 1.5.0)."
_approx_core(x::Vector{Float64}, y::Vector{Float64}, v::Vector{Float64}, method::Int, yleft::Float64, yright::Float64,
             f::Float64) = SimLev._rb_approx(x, y, v, method, yleft, yright, f)

function _approx_setup(x, y, method, yleft, yright, rule, f, ties, na_rm::Bool, ties_missing::Bool)
    meths = [("linear", 1), ("constant", 2)]
    m = isempty(method) ? Int[] : [v for (k, v) in meths if startswith(k, method)]
    length(m) != 1 && error("invalid interpolation method")
    method = m[1]
    # seit 1.6.4 wie R stopifnot(is.numeric(rule), (lenR <- length(rule)) >= 1L, lenR <= 2L)
    rv = rule isa Union{AbstractVector,Tuple} ? collect(rule) : [rule]
    (all(v -> v isa Real && !(v isa Bool), rv) && !(!isempty(rv) && all(ismissing, rv))) ||
        error("is.numeric(rule) is not TRUE")
    isempty(rv) && error("(lenR <- length(rule)) >= 1L is not TRUE")
    length(rv) > 2 && error("lenR <= 2L is not TRUE")
    rule = Float64.(rv)
    length(rule) == 1 && (rule = [rule[1], rule[1]])
    xv, yv, kept_na, notna = _regularize(x, y, ties, ties_missing, na_rm)
    nona = na_rm || !kept_na
    nx = nona ? length(xv) : count(notna)
    if nx <= 1
        method == 1 && error("need at least two non-NA values to interpolate")
        nx == 0 && error("zero non-NA points")
    end
    yleft === nothing && isnan(rule[1]) && error("missing value where TRUE/FALSE needed")
    yleft === nothing && (yleft = rule[1] == 1 ? NA : yv[1])
    yright === nothing && isnan(rule[2]) && error("missing value where TRUE/FALSE needed")
    yright === nothing && (yright = rule[2] == 1 ? NA : yv[end])
    # seit 1.6.4 wie R stopifnot(length(yleft) == 1L, length(yright) == 1L, length(f) == 1L) (bis dahin
    # MethodError/TypeError); die f- und NA-Prüfung (C_ApproxTest) folgt in approx erst nach n und xout
    _ax_len(yleft) == 1 || error("length(yleft) == 1L is not TRUE")
    _ax_len(yright) == 1 || error("length(yright) == 1L is not TRUE")
    _ax_len(f) == 1 || error("length(f) == 1L is not TRUE")
    return xv, yv, method, _ax_one(yleft), _ax_one(yright), nona, notna, nx, _ax_one(f)
end

"`length(v)` für ein Argument (nothing = NULL, Einzelwert 1, sonst Zahl der Elemente)."
_ax_len(v) = v === nothing ? 0 : v isa Union{AbstractArray,Tuple} ? length(v) : 1
"Wert eines Arguments der Länge 1 als Float64."
_ax_one(v) = v isa Union{AbstractArray,Tuple} ? Float64(first(v)) : Float64(v)

"R's C_ApproxTest: f bei method \"constant\", dann NA in x (und y bei na.rm)."
function _approx_test(xv, yv, method::Int, f::Float64, na_rm::Bool)
    if method == 2
        (!isfinite(f) || f < 0 || f > 1) && error("approx(): invalid f value")
    end
    if na_rm
        (any(isnan, xv) || any(isnan, yv)) && error("approx(): attempted to interpolate NA values")
    else
        any(isnan, xv) && error("approx(x,y, .., na.rm=FALSE): NA values in x are not allowed")
    end
    return nothing
end

"""
    approx(x, y = nothing; xout = nothing, method = "linear", n = 50, yleft, yright, rule = 1, f = 0, ties = nothing, na_rm = true)

`approx(...)`; `ties = nothing` entspricht R's Voreinstellung `mean` (mit
Warnung beim Zusammenfassen); auch "ordered", eine Funktion oder
`("ordered", fun)`. Ergebnis: RList mit `x` und `y`.
"""
function approx(x, y = nothing; xout = nothing, method::AbstractString = "linear", n = 50, yleft = nothing,
                yright = nothing, rule = 1, f = 0, ties = nothing, na_rm::Bool = true)
    ties_missing = ties === nothing
    # Reihenfolge der Prüfungen seit 1.6.4 wie stats::approx 4.3.3: method, rule, Werte, yleft/yright/f-Längen,
    # n und xout, dann f und NA (C_ApproxTest)
    xv, yv, meth, yl, yr, nona, notna, nx, fv = _approx_setup(x, y, method, yleft, yright, rule, f,
                                                             ties === nothing ? _rmean : ties, na_rm, ties_missing)
    if xout === nothing
        n === nothing && error("argument is of length zero")
        (n isa Real && isnan(n)) && error("missing value where TRUE/FALSE needed")
        n <= 0 && error("'approx' requires n >= 1")
        if nona
            xo = _seq_int(xv[1], xv[nx], n)
        else
            xs = xv[notna]
            xo = _seq_int(xs[1], xs[end], n)
        end
    end
    _approx_test(xv, yv, meth, fv, na_rm)
    xout === nothing || (xo = _v(xout))
    yo = _approx_core(xv, yv, xo, meth, yl, yr, fv)
    xres = xout === nothing ? _vec_out(xo) : (xout isa Real ? Float64(xout) : xout)
    return RList("x" => xres, "y" => (xout isa Real ? yo[1] : _vec_out(yo)))
end

function (F::ApproxFun)(v)
    out = _approx_core(F.x, F.y, _v(v), F.method, F.yleft, F.yright, F.f)
    v isa Real && return out[1]
    return _vec_out(out)
end
SimLev.attrs(F::ApproxFun) = F.attrs

"`approxfun(...)`: liefert eine aufrufbare Funktion `v -> y` (ApproxFun mit x, y)."
function approxfun(x, y = nothing; method::AbstractString = "linear", yleft = nothing, yright = nothing, rule = 1,
                   f = 0, ties = nothing, na_rm::Bool = true)
    ties_missing = ties === nothing
    xv, yv, meth, yl, yr, nona, notna, nx, fv = _approx_setup(x, y, method, yleft, yright, rule, f,
                                                             ties === nothing ? _rmean : ties, na_rm, ties_missing)
    _approx_test(xv, yv, meth, fv, na_rm)
    return ApproxFun(xv, yv, meth, yl, yr, fv, Dict{String,Any}())
end

"`as.integer(v)[1]` für einen Wert (abgeschnitten; NA, Text ohne Zahl, ±Inf → `nothing`)."
function _as_int1(v)
    v isa Union{AbstractVector,Tuple} && (v = isempty(v) ? nothing : first(v))
    (v === nothing || v === missing) && return nothing
    if v isa AbstractString
        f = tryparse(Float64, strip(v))
        f === nothing && return nothing
        v = f
    end
    v isa Real || return nothing
    f = Float64(v)
    (isnan(f) || !(-2147483648.0 < f < 2147483648.0)) && return nothing
    return trunc(Int, f)
end

"`as.logical(v)[1]` für einen Wert (Text \"TRUE\"/\"true\"/\"T\"/\"True\" bzw. \"FALSE\"/…; Zahl != 0; sonst `nothing`)."
function _as_lgl1(v)
    v isa Union{AbstractVector,Tuple} && (v = isempty(v) ? nothing : first(v))
    (v === nothing || v === missing) && return nothing
    v isa Bool && return v
    v isa AbstractString && return v in ("TRUE", "true", "T", "True") ? true :
                                  v in ("FALSE", "false", "F", "False") ? false : nothing
    v isa Real || return nothing
    return isnan(Float64(v)) ? nothing : v != 0
end

"`filter(x, filter, method, sides, circular, init)` (ohne ts-Attribute)."
function r_filter(x, filter; method::AbstractString = "convolution", sides = 2, circular = false,
                  init = nothing)
    meth = [m for m in ("convolution", "recursive") if startswith(m, method)]
    length(meth) != 1 && error("'arg' should be one of “convolution”, “recursive”")
    method = meth[1]
    is_mat = x isa AbstractMatrix || x isa RFrame
    X = is_mat ? _as_cov_input(x)[1] : reshape(_v(x), :, 1)
    n, nser = size(X)
    n == 0 && error("'ts' object must have one or more observations")   # seit 1.6.4 wie R as.ts(x)
    fv = _v(filter)
    nf = length(fv)
    any(isnan, fv) && error("missing values in 'filter'")
    Y = Matrix{Float64}(undef, n, nser)
    if method == "convolution"
        nf > n && error("'filter' is longer than time series")
        sv = _as_int1(sides)   # seit 1.6.4 wie R as.integer(sides), NA mit Meldung
        (sv === nothing || !(sv in (1, 2))) && error("argument 'sides' must be 1 or 2")
        sides = sv
        cv = _as_lgl1(circular)
        cv === nothing && error("'circular' must be logical and not NA")
        circular = cv
        ini = zeros(0, nser)
    elseif init === nothing
        ini = zeros(nf, nser)
    else
        ia = init isa AbstractMatrix ? _fmat(init isa NamedMat ? init.data : init) : reshape(_v(init), :, 1)
        size(ia, 1) != nf && error("length of 'init' must equal length of 'filter'")
        ncol = size(ia, 2)
        if ncol != 1 && ncol != nser
            nser == 1 && error("'init' must have $nser column")
            error("'init' must have 1 or $nser columns")
        end
        if ncol == 1 && nser > 1   # wie R (seit 1.6.0): dim(init) <- c(nf, nser) bzw. init[, 2]
            init isa AbstractMatrix && error("subscript out of bounds")
            error("dims [product $(nf * nser)] do not match the length of object [$nf]")
        end
        ini = ia
    end
    for s in 1:nser   # C-Kerne sl_r_filter_conv, sl_r_filter_rec (seit 1.6.0)
        Y[:, s] = SimLev._rb_filter(Vector{Float64}(X[:, s]), Vector{Float64}(fv), method == "recursive",
                                    method == "recursive" ? 2 : Int(sides), circular === true,
                                    Vector{Float64}(ini[:, s]))
    end
    is_mat && return Y
    return _vec_out(Y[:, 1])
end

# Teil:               _num1, optimize (aus stats_optim.jl)
# Herkunft:           nachgebildet nach R 4.3.3, src/library/stats/R/optimize.R und src/library/stats/src/optimize.c
#                     (do_fmin, fcn1); Brent_fmin seit 1.6.0 im Kern (core/slc_gop_opt_fmin.cpp, bis 1.5.2 _optim.jl)
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); Verfahren R. P. Brent, Algorithms for
#                     Minimization without Derivatives (1973), über Netlib go/fmin.f (ohne Urheber-
#                     und Lizenzvermerk)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang.
"Rückgabe einer Zielfunktion als double-Vektor (coerceVector)."
_num1(v) = v isa Number || v === missing ? Float64[_fl(v)] : _v(v)

"""
    optimize(f, interval = nothing, args...; lower, upper, maximum = false, tol = .Machine\$double.eps^0.25, kwargs...)

`optimize(f, interval, ..., lower, upper, maximum, tol)` (Brent fmin): RList
mit `minimum` (bzw. `maximum`) und `objective`.
"""
function optimize(f, interval = nothing, args...; lower = nothing, upper = nothing, maximum::Bool = false,
                  tol::Real = 0.0001220703125, kwargs...)
    lower === nothing && (lower = Base.minimum(_v(interval)))
    upper === nothing && (upper = Base.maximum(_v(interval)))
    lower = Float64(lower); upper = Float64(upper)
    seen = Set{String}()
    function fcn1(x)
        a = _num1(f(x, args...; kwargs...))
        length(a) != 1 && error("invalid function value in 'optimize'")
        v = maximum ? -a[1] : a[1]
        if !isfinite(v)
            _warn1!(seen, "NA/Inf replaced by maximum positive value")
            return _DBL_MAX
        end
        return v
    end
    isfinite(lower) || error("invalid 'xmin' value")
    isfinite(upper) || error("invalid 'xmax' value")
    lower >= upper && error("'xmin' not less than 'xmax'")
    tol = Float64(tol)
    (!isfinite(tol) || tol <= 0.0) && error("invalid 'tol' value")
    # Brent fmin seit 1.6.0 im Kern (core/slc_gop_opt_fmin.cpp, Frage/Antwort; bis 1.5.2 r/_optim.jl)
    ws = Vector{Float64}(undef, 24)                       # SL_FMIN_WS
    SimLev.SLib.fmin_init!(ws, lower, upper, tol)
    need, val = SimLev.SLib.fmin_ask!(ws)
    while need
        SimLev.SLib.fmin_tell!(ws, fcn1(val))
        need, val = SimLev.SLib.fmin_ask!(ws)
    end
    obj = f(val, args...; kwargs...)
    a = _num1(obj)
    return RList((maximum ? "maximum" : "minimum") => val, "objective" => (length(a) == 1 ? a[1] : obj))
end

# Teil:               _PADJ, _PADJ_CODE, _r_alloc_msg, p_adjust, ecdf, _gkey, _isna_el, _grpvals, ave, _bypairs, aggregate (aus stats_models.jl)
# Herkunft:           nachgebildet nach R 4.3.3, src/library/stats/R/lm.R (Zugriffe), p.adjust.R,
#                     ecdf.R, ave.R, aggregate.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang; seit 1.6.0 rechnen p.adjust und ecdf im C-Kern
#                     core/slc_gmo_rbase_models.cpp (sl_r_p_adjust, sl_r_ecdf).
const _PADJ = ["holm", "hochberg", "hommel", "bonferroni", "BH", "BY", "fdr", "none"]

const _PADJ_CODE = Dict("holm" => 0, "hochberg" => 1, "hommel" => 2, "bonferroni" => 3, "BH" => 4, "BY" => 5, "none" => 6)

"Meldung von R, wenn ein Vektor von nbytes Bytes nicht angelegt werden kann (memory.c, allocVector)."
function _r_alloc_msg(nbytes::Float64)
    kb = nbytes / 1024.0
    kb > 1024.0 * 1024.0 && return @sprintf("cannot allocate vector of size %0.1f Gb", kb / 1024.0 / 1024.0)
    kb > 1024.0 && return @sprintf("cannot allocate vector of size %0.1f Mb", kb / 1024.0)
    return @sprintf("cannot allocate vector of size %0.f Kb", kb)
end

"`p.adjust(p, method, n)`."
function p_adjust(p, method::AbstractString = "holm"; n = nothing)
    hits = [m for m in _PADJ if startswith(m, method)]
    method in _PADJ && (hits = [method])
    length(hits) != 1 && error("'arg' should be one of " * join(["“$(m)”" for m in _PADJ], ", "))
    method = hits[1]
    method == "fdr" && (method = "BH")
    pv, nm = _vec(p)
    p0 = copy(pv)
    nna = .!isnan.(pv)
    pp = pv[nna]
    lp = length(pp)
    n === nothing && (n = lp)
    n >= lp || error("n >= lp is not TRUE")
    n <= 1 && return _vec_out(p0, nm)
    # seit 1.6.4 wie R: hommel und BY brauchen n Werte (rep.int(1, n - lp) bzw. 1/(1L:n)); n = Inf ist dort
    # ein Fehler, ohne Speicher die Meldung von R (bis 1.6.3 undefinierte Umwandlung, Absturz bzw. ganzer Speicher)
    if method in ("hommel", "BY") && !(method == "hommel" && n == 2) && !isfinite(n)
        error(method == "hommel" ? "invalid 'times' value" : "result would be too long a vector")
    end
    r = try
        SimLev._rb_p_adjust(Vector{Float64}(pp), Float64(n), _PADJ_CODE[method])   # C-Kern sl_r_p_adjust (seit 1.6.0)
    catch e
        e isa OutOfMemoryError || rethrow()
        error(_r_alloc_msg(floor(method == "hommel" ? n - lp : n) * 8.0))
    end
    p0[nna] = r
    return _vec_out(p0, nm)
end

"`ecdf(x)`: aufrufbare Treppenfunktion (ApproxFun, attrs nobs)."
function ecdf(x)
    vals, yv, n = SimLev._rb_ecdf(Vector{Float64}(_v(x)))   # C-Kern sl_r_ecdf (seit 1.6.0)
    return ApproxFun(vals, yv, 2, 0.0, 1.0, 0.0, Dict{String,Any}("nobs" => n, "class" => ["ecdf", "stepfun", "function"]))
end

_gkey(v) = v isa AbstractFloat ? _z0(Float64(v)) : v
const _isna_el = SimLev._isna   # gnu_util.jl (seit 1.6.3)
_grpvals(g) = g isa RVector ? g.values : g isa AbstractArray ? vec(g) : [g]

"`ave(x, ..., FUN = mean)`; FUN erhält einen Vector."
function ave(x, groups...; FUN = nothing)
    xv, nm = _vec(x)
    FUN === nothing && (FUN = _rmean)
    out = copy(xv)
    if isempty(groups)
        r = _v(FUN(xv))
        for i in eachindex(out)
            out[i] = r[(i - 1) % length(r) + 1]
        end
        return _vec_out(out, nm)
    end
    gs = [_grpvals(g) for g in groups]
    d = Dict{Any,Vector{Int}}()
    keys_ = Any[]
    for i in eachindex(xv)
        k = Tuple(_gkey(g[i]) for g in gs)
        any(_isna_el, k) && continue
        haskey(d, k) || (d[k] = Int[]; push!(keys_, k))
        push!(d[k], i)
    end
    # Gruppen in der Reihenfolge von interaction(...): Stufen wie factor()
    # (Zahlen numerisch, Zeichenketten nach R's Kollation), erste Variable
    # läuft am schnellsten
    pos = Dict{Any,Int}[]
    for g in gs
        ok = [!_isna_el(v) for v in g]
        lv = any(ok) ? r_sort(unique(_gkey.(g[ok]))) : Any[]
        lv isa AbstractVector || (lv = [lv])
        push!(pos, Dict{Any,Int}(_gkey(v) => i for (i, v) in enumerate(lv)))
    end
    sort!(keys_; by = k -> Tuple(pos[j][k[j]] for j in length(k):-1:1))
    for k in keys_
        ix = d[k]
        r = _v(FUN(xv[ix]))
        for (t, i) in enumerate(ix)
            out[i] = r[(t - 1) % length(r) + 1]
        end
    end
    return _vec_out(out, nm)
end

_bypairs(by::AbstractDict) = [(string(k), v) for (k, v) in by]
_bypairs(by::NamedTuple) = [(string(k), v) for (k, v) in pairs(by)]
_bypairs(by::AbstractVector{<:Pair}) = [(string(p.first), p.second) for p in by]

"`aggregate(x, by = list(name = g, ...), FUN)` für einen Vektor x: RFrame mit den Gruppenspalten und x."
function aggregate(x, by, FUN)
    xv = _v(x)
    bp = _bypairs(by)
    names_ = [b[1] for b in bp]
    levels = Vector{Any}[]
    codes = Vector{Int}[]
    for (_, g0) in bp
        g = _grpvals(g0)
        ok = [!_isna_el(v) for v in g]
        lv = collect(r_sort(unique(_gkey.(g[ok]))) |> (t -> t isa AbstractVector ? t : [t]))
        push!(levels, lv)
        pos = Dict{Any,Int}(_gkey(v) => i for (i, v) in enumerate(lv))
        push!(codes, [ok[i] ? get(pos, _gkey(g[i]), 0) : 0 for i in eachindex(g)])
    end
    combos = Dict{Vector{Int},Vector{Int}}()
    for i in eachindex(xv)
        key = [c[i] for c in codes]
        any(==(0), key) && continue
        push!(get!(combos, key, Int[]), i)
    end
    function grp(key)
        g = 0; mult = 1
        for (k, lv) in zip(key, levels)
            g += (k - 1) * mult
            mult *= length(lv)
        end
        g
    end
    ks = sort(collect(keys(combos)); by = grp)
    cols = Pair{String,Any}[]
    for (j, nm) in enumerate(names_)
        push!(cols, nm => [levels[j][k[j]] for k in ks])
    end
    push!(cols, "x" => Float64[first(_v(FUN(xv[combos[k]]))) for k in ks])
    return RFrame(cols...)
end

# Teil:               _DIST_METHODS, _mkdist, dist, _is_dist, as_dist, _HC_METHODS, hclust (aus stats_cluster.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/distance.c, hclust.f;
#                     nachgebildet nach R 4.3.3, src/library/stats/R/dist.R, hclust.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); hclust.f: F. Murtagh (1986), Änderungen Ross
#                     Ihaka, Fritz Leisch, Martin Maechler (ohne eigenen Lizenzvermerk)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang; seit 1.6.0 rechnen Abstände und Clusterbaum im Kern
#                     core/slc_gnu_rbase_clust.cpp (sl_r_dist, sl_r_hclust), hier bleiben Argumente und Rückgabe.
const _DIST_METHODS = ["euclidean", "maximum", "manhattan", "canberra", "binary", "minkowski"]

_mkdist(v, size, labels, diag, upper, method) =
    RVector(collect(Float64, v); attrs = Dict{String,Any}("Size" => size, "Labels" => labels, "Diag" => diag,
                                                         "Upper" => upper, "method" => method, "class" => ["dist"]))

"`dist(x, method, diag, upper, p)`: RVector (Klasse \"dist\", Attribute Size, Labels, Diag, Upper, method)."
function dist(x; method::AbstractString = "euclidean", diag::Bool = false, upper::Bool = false, p::Real = 2)
    (!isempty(method) && startswith("euclidian", method)) && (method = "euclidean")
    # pmatch: exakt vor eindeutig partiell; mehrdeutig oder leer ist NA ("invalid", seit 1.6.0 wie R)
    hits = method in _DIST_METHODS ? [findfirst(==(method), _DIST_METHODS)] :
           [i for (i, m) in enumerate(_DIST_METHODS) if !isempty(method) && startswith(m, method)]
    length(hits) == 1 || error("invalid distance method")
    mi = hits[1]
    X, _, _ = _as_cov_input(x)
    rn = x isa NamedMat ? x.rownames : x isa RFrame ? x.rownames : x isa RVector ? x.names : nothing
    nr = size(X, 1)
    p = Float64(p)
    (mi == 6 && (!isfinite(p) || p <= 0)) && error("distance(): invalid p")
    out, warned = SimLev._rb_dist(Matrix{Float64}(X), mi, p)   # C-Kern sl_r_dist (seit 1.6.0)
    warned && @warn "treating non-finite values as NA"
    return _mkdist(out, nr, rn, diag, upper, _DIST_METHODS[mi])
end

_is_dist(d) = d isa RVector && "dist" in SimLev.r_class(d)

"`as.dist(m)`: unteres Dreieck einer Matrix als dist-Objekt."
function as_dist(m; diag::Bool = false, upper::Bool = false)
    _is_dist(m) && return m
    A, _, cn = _as_cov_input(m)
    rn = m isa NamedMat ? m.rownames : m isa RFrame ? m.rownames : nothing
    p = size(A, 1)
    size(A, 2) != p && @warn "non-square matrix"
    vals = Float64[A[i, j] for j in 1:size(A, 2) for i in 1:size(A, 1) if i > j]
    return _mkdist(vals, p, rn !== nothing ? rn : cn, diag, upper, nothing)
end

const _HC_METHODS = ["ward.D", "single", "complete", "average", "mcquitty", "median", "centroid", "ward.D2"]

"`hclust(d, method, members)` (Fortran hclust/hcass2): RList (Klasse \"hclust\")."
function hclust(d, method::AbstractString = "complete"; members = nothing)
    if method == "ward"
        println(SimLev.RParallel.r_stderr(), "The \"ward\" method has been renamed to \"ward.D\"; note new \"ward.D2\"")
        method = "ward.D"
    end
    hits = [i for (i, m) in enumerate(_HC_METHODS) if !isempty(method) && startswith(m, method)]
    method in _HC_METHODS && (hits = [findfirst(==(method), _HC_METHODS)])
    # pmatch: mehrdeutig oder leer ist NA ("invalid", seit 1.6.0 wie R)
    length(hits) == 1 || error("invalid clustering method " * method)
    iopt = hits[1]
    _is_dist(d) || error("invalid dissimilarities")
    n = Int(d.attrs["Size"])
    n > 65536 && error("size cannot be NA nor exceed 65536")
    n < 2 && error("must have n >= 2 objects to cluster")
    ln = n * (n - 1) ÷ 2
    if length(d.values) != ln
        length(d.values) < ln && error("dissimilarities of improper length")
        @warn "dissimilarities of improper length"
    end
    membr = members === nothing ? ones(n) : _v(members)
    length(membr) != n && error("invalid length of members")
    # seit 1.6.4 wie R .Fortran: nicht endliche Gewichte (Argument 7) bzw. Abstände
    # (Argument 10) sind ein Fehler; bis 1.6.3 rechnete der Kern still falsch oder schrieb außerhalb des Speichers
    all(t -> t !== missing && isfinite(Float64(t)), membr) || error("NA/NaN/Inf in foreign function call (arg 7)")
    all(t -> t !== missing && isfinite(Float64(t)), d.values) || error("NA/NaN/Inf in foreign function call (arg 10)")
    diss = collect(Float64, view(d.values, 1:ln))
    merge, crit, order = SimLev._rb_hclust(n, iopt, collect(Float64, membr), diss)   # C-Kern sl_r_hclust (seit 1.6.0)
    return RList("merge" => merge, "height" => _vec_out(crit),
                 "order" => order, "labels" => d.attrs["Labels"], "method" => _HC_METHODS[iopt],
                 "call" => nothing, "dist.method" => d.attrs["method"]; class = "hclust")
end
