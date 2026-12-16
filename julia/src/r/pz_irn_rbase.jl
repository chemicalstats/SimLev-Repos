# julia/src/r/pz_irn_rbase.jl – Prüfzugang IRN im Modul RBase: Einheiten, die nur die Tests erreichen (aus base.jl).

# Teil:               _mat, _fmat, _named, _margins, colSums, colMeans, rowSums, rowMeans, r_cumprod, r_cummax, r_cummin, mean (aus base.jl)
# Herkunft:           übersetzt aus R 4.3.3, src/main/summary.c, cum.c, array.c, arithmetic.c;
#                     src/library/stats/src/zeroin.c (R_zeroin2); nachgebildet nach R 4.3.3,
#                     src/library/stats/R/nlm.R (uniroot)
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); Verfahren R. P. Brent, Algorithms for
#                     Minimization without Derivatives (1973), über Netlib go/fmin.f (ohne Urheber-
#                     und Lizenzvermerk) bzw. c/brent.shar (Kopf nicht geprüft); zeroin.c:
#                     Ergänzungen von Peter Dalgaard
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Summen und Kumulationen rechnen die C-Kerne
#                     core/slc_g*_rbase*.
"→ (Werte n×p als Matrix{Float64}, Zeilennamen, Spaltennamen)."
function _mat(x)
    if x isa RFrame
        n = SimLev.nrow(x)
        cols = getfield(x, :cols)
        m = Matrix{Float64}(undef, n, length(cols))
        for (j, c) in enumerate(cols)
            for i in 1:n
                v = c[i]
                m[i, j] = v === missing ? NA : Float64(v)
            end
        end
        return m, getfield(x, :rownames), copy(getfield(x, :names))
    elseif x isa NamedMat
        return _fmat(x.data), x.rownames, x.colnames
    elseif x isa AbstractMatrix
        return _fmat(x), nothing, nothing
    end
    error("'x' must be an array of at least two dimensions")
end
_fmat(m::AbstractMatrix) = Float64[v === missing ? NA : Float64(v) for v in m]

_named(v::Vector{Float64}, nms) = nms === nothing ? v : RVector(v; names = nms)

# Spalten- und Zeilensummen über den C-Kern (core/slc_gnu_rbase.cpp, long double wie R); seit 1.6.1 eine Hülle
function _margins(x, na_rm::Bool, mean::Bool, rows::Bool)
    a, rn, cn = _mat(x)
    return _named(SimLev._rb_margsums(vec(a), size(a, 1), size(a, 2), na_rm, mean, rows), rows ? rn : cn)
end
"`colSums(x, na.rm)` (long double je Spalte)."
colSums(x; na_rm::Bool = false) = _margins(x, na_rm, false, false)
"`colMeans(x, na.rm)` (long-double-Summe / Anzahl)."
colMeans(x; na_rm::Bool = false) = _margins(x, na_rm, true, false)
"`rowSums(x, na.rm)` (spaltenweise in long double akkumuliert)."
rowSums(x; na_rm::Bool = false) = _margins(x, na_rm, false, true)
"`rowMeans(x, na.rm)`."
rowMeans(x; na_rm::Bool = false) = _margins(x, na_rm, true, true)

"`cumprod(x)` (long-double-Produkt wie R, NA/NaN über `handleNaN`; C-Kern)."
r_cumprod(x) = ((v, nm) = _vec(x); _named(SimLev._rb_cumprod(v), nm))

"`cummax(x)` (double, `(max > x) ? max : x`; NA/NaN über `handleNaN`; C-Kern)."
r_cummax(x) = ((v, nm) = _vec(x); _named(SimLev._rb_cummax(v), nm))
"`cummin(x)` (C-Kern)."
r_cummin(x) = ((v, nm) = _vec(x); _named(SimLev._rb_cummin(v), nm))

"`mean(x)` auch für Matrizen/data.frames (alle Elemente spaltenweise), Integer wie R."
function mean(x; na_rm::Bool = false)
    # seit 1.6.4 wie R mean.default: data.frame, Faktor, Text und NULL ergeben NA mit Warnung
    xx = x isa RVector ? x.values : x isa NamedMat ? x.data : x
    if x isa RFrame || x === nothing || x isa SimLev.RFmt.RFactor || xx isa AbstractString ||
       (xx isa AbstractArray && !isempty(xx) && !all(v -> v === missing || (v isa Real), xx))
        @warn "argument is not numeric or logical: returning NA"
        return NA
    end
    if (xx isa AbstractArray && eltype(xx) <: Union{Integer,Bool}) || xx isa Integer || xx isa Bool
        return r_mean_int(vec(collect(xx)))
    end
    v, _ = _vec(xx)
    return r_mean(v; na_rm = na_rm)
end
