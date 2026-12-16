# SLib – Hüllen der C-Bibliothek slc über ccall: lineare Algebra, Matrixprodukt,
# kleinste Quadrate und Logit-IRLS, Stineman-Interpolation, Glättungsspline, Kerndichte.
#
# Wird innerhalb von `module SLib` (slib.jl) eingebunden und nutzt dessen Kontext (_ctx/_finish)
# und LIBSLC. Gegenstück zu r/R/kon_slc_linalg.R (R) und python/simlev/_gla_lib_linalg.py (Python). Die
# Rechnung steht in deps/core/slc_{gla_linalg,gla_matmul,gla_lsq,gla_stine,gla_spline,gmo_kde}.cpp (Kopien von core/).
# Fehlertexte und Warnungen kommen aus dem Kern. Matrizen sind AbstractMatrix (spaltenweise wie
# in C), Vektoren AbstractVector bzw. Zahlen. Benannte Ergebnisse als Dict{String,Any}.
#
# Seit 1.0.0 rufen die Ports diese Hüllen an denselben Stellen wie R.

# ── Kerndichte ─────────────────────────────────────────────────────────────

"Bandbreite nach Silvermans Faustregel (wie bw.nrd0)."
function bw_silverman(x)
    xv = _la_vec(x)
    bw = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_kde_bw, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ref{Float64}), cx, length(xv), xv, bw)
    _finish(cx, s)
    bw[]
end

"density(x): Gauß-Kern, n Gitterpunkte von min(x) - cut bw bis max(x) + cut bw."
function kde(x; bw = nothing, n = 512, from = nothing, to = nothing, cut = 3, weights = nothing)
    xv = _la_vec(x)
    h = bw === nothing ? bw_silverman(xv) : Float64(bw)
    # Bereich min(x) - cut bw bis max(x) + cut bw, ohne Werte oder mit nicht endlichem Wert 0 bis 1 (dann meldet der
    # Kern den Fehler); seit 1.7.0 im Kern (research_vec op 63 Art 13)
    ft = (from === nothing || to === nothing) ? bcs_rv(13, xv, Float64[cut, h], 2) : Float64[]
    f = from === nothing ? ft[1] : Float64(from)
    t = to === nothing ? ft[2] : Float64(to)
    ng = Int(n)
    ng >= 2 || error("density: mindestens 2 Gitterpunkte")
    wv = weights === nothing ? nothing : _la_vec(weights)
    # seit 1.6.4: weights so lang wie x wie die R- und Python-Hülle (bis 1.6.3 las der Kern dahinter); Meldung
    # aus core/meldungen.tsv, in allen drei Sprachen gleich
    wv === nothing || length(wv) == length(xv) || parentmodule(@__MODULE__).chk_stop("ut4.kde_weights", "density")
    gx = Vector{Float64}(undef, ng); gy = Vector{Float64}(undef, ng)
    cx = _ctx()
    s = ccall((:sl_kde, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Float64, Cint, Float64, Float64, Ptr{Float64}, Ptr{Float64}),
              cx, length(xv), xv, wv === nothing ? Ptr{Float64}(C_NULL) : wv, h, ng, f, t, gx, gy)
    _finish(cx, s)
    Dict{String,Any}("x" => gx, "y" => gy, "bw" => h, "n" => length(xv))
end
