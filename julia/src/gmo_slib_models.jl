# SLib – Hüllen der Modelle der C-Bibliothek slc über ccall: GARCH/GJR(1,1), GPD,
# DCC(1,1), MS-GARCH und univariates HMM, Bootstrap-Kerne.
#
# Gegenstück zu r/R/kon_slc_models.R und python/simlev/_kon_lib_models.py. Die Rechnung steht in
# deps/core/slc_{gmo_garch,gmo_gpd,abh_dcc,gfe_msgarch,gmo_msgarch,boo_boot,gfe_boot}.cpp (Kopien von core/), gebaut von deps/build.jl in
# libslc. Fehlertexte und Warnungen kommen aus dem Kern. Ergebnisse als RList (Reihenfolge wie R).
# Die Bootstrap-Kerne ziehen aus einem Stream bzw. dem globalen Zustand (_draw).
#
# Seit 1.0.0/b rufen die Ports diese Hüllen an denselben Stellen wie R. Eingebunden am Ende von
# slib.jl (Modul SLib); RList steht im übergeordneten Modul (_P aus gop_slib_opt.jl).

const _GARCH_METHODS = ("konstant", "ml", "momente", "konstant")   # seit 1.7.0 Code 3: Randlösung
# SL_MSGARCH_MAXSTART in slc_models.h: 20 (bis 1.0.0 12)

_fv(x) = vec(collect(Float64, x))      # seit 1.6.4 eine Kopie (bis 1.6.3 zwei), neues Feld wie bisher

# ── GARCH(1,1) / GJR-GARCH(1,1) ─────────────────────────────────────────────

"GARCH(1,1) / GJR-GARCH(1,1) wie `_fit_garch11` (ML -> Momente)."
function fit_garch11(e; gjr = false, quiet = false, raw = false)
    ev = _fv(e); n = length(ev)
    p = zeros(5); s2 = Vector{Float64}(undef, n); z = Vector{Float64}(undef, n)
    ll = Ref{Float64}(0.0); code = Ref{Cint}(0); meth = Ref{Cint}(0); s2i = Ref{Float64}(0.0); pers = Ref{Float64}(0.0)
    wn = Ref{Cint}(0); lvr = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_garch11_estimate, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint},
                Ptr{Float64}, Ptr{Float64}, Ref{Float64}, Ref{Float64}, Ref{Cint}, Ref{Float64}),
               cx, Int64(n), ev, Cint(gjr), Cint(raw), Int64(length(p)), p, ll, code, meth, s2, z, s2i, pers, wn, lvr)
    _finish(cx, st)
    method = _GARCH_METHODS[meth[] + 1]
    # seit 1.7.0 Code 3: Randlösung, Rückfall auf konstante Schwankung mit Hinweis
    meth[] == 3 && SimLev.Bootstrap._message(SimLev.chk_msg("m.garch_rand"))
    # seit 1.7.0 mit persistence = 0 (bis 1.6.6 fehlte das Feld: Fehler "argument is of length zero" im Bootstrap)
    if method == "konstant"
        return _P.RList("mu" => p[1], "omega" => p[2], "alpha" => 0.0, "beta" => 0.0, "gamma" => 0.0, "s2" => s2, "z" => z,
                        "method" => "konstant", "persistence" => 0.0, "s2_init" => s2i[], "warn" => Int(wn[]), "lv_ratio" => lvr[])
    end
    method == "momente" && !quiet && @warn SimLev.chk_msg("m.garch_momente")
    _P.RList("mu" => p[1], "omega" => p[2], "alpha" => p[3], "beta" => p[4], "gamma" => p[5], "s2" => s2, "z" => z,
             "method" => method, "persistence" => pers[], "s2_init" => s2i[], "warn" => Int(wn[]), "lv_ratio" => lvr[])
end

# ── Verallgemeinerte Pareto-Verteilung ──────────────────────────────────────

# ── MS-GARCH und HMM ────────────────────────────────────────────────────────

# Zahl der Threads aus cores wie `.sl_threads` (ganze Zahl; ungültig oder < 1 -> 1)
function _threads(cores)
    cores isa AbstractString && cores == "auto" && return auto_threads()   # seit 1.6.4: wie außerhalb paralleler Einheiten
    c = cores isa AbstractVector || cores isa Tuple ? (isempty(cores) ? NaN : first(cores)) : cores
    v = try Float64(c) catch; NaN end
    (isfinite(v) && abs(v) < 2.0^31) || return 1
    nt = trunc(Int, v)
    nt >= 1 ? nt : 1
end

"MS-GARCH-Modell wie `_ms_garch_fit`, ganz in C (Starts, BFGS, Sortierung, Viterbi); Starts auf bis zu `cores` Threads (Ergebnis unabhängig davon)."
function ms_garch_fit(y, K, model; cores = 1)
    _P.MsGarch._ms_garch_check(K, model)
    K = Int(K); yv = _fv(y); n = length(yv)
    om = Vector{Float64}(undef, K); al = similar(om); be = similar(om); ga = similar(om)
    P = Matrix{Float64}(undef, K, K); reg = Vector{Int32}(undef, n); s2 = Vector{Float64}(undef, n)
    ll = Ref{Float64}(0.0); code = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_msgarch_estimate_mt, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
                Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Cint),
               cx, Int64(n), yv, Cint(K), Cint(model == "gjrGARCH"), om, al, be, ga, Int64(length(P)), P, reg, s2, ll,
               code, Cint(_threads(cores)))
    _finish(cx, st)
    _P.RList("omega" => om, "alpha" => al, "beta" => be, "gamma" => ga, "P" => P, "regimes" => reg, "s2" => s2,
             "loglik" => ll[], "convergence" => Int(code[]))
end
