# julia/src/abh_slib.jl – Rahmen des Moduls SLib: Pfad der Bibliothek und Abbruchhaken
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: der Pfad zu deps/deps.jl (_DEPS) und der Abbruchhaken der C-ABI (_intr_cb); Startwert und Hauptstrom
# (resolve_seed, main_stream) in gzu_slib.jl, Kern-Threads (nthreads, _THREADS_HINT) in gpa_slib.jl.
# Gegenstück: r/R/abh_slc.R.

const _DEPS = joinpath(@__DIR__, "..", "deps", "deps.jl")
isfile(_DEPS) || error("SimLev: C-Bibliothek fehlt – Pkg.build(\"SimLev\") mit C-Compiler ausführen")
include(_DEPS)
include_dependency(_DEPS)
isfile(LIBSLC) || error("SimLev: C-Bibliothek fehlt – Pkg.build(\"SimLev\") mit C-Compiler ausführen")
include_dependency(LIBSLC)

# Abbruchhaken (seit 1.6.5; bisher nur zwischen zwei Aufrufen): der Kern ruft ihn nur aus dem
# aufrufenden Thread. Eine anstehende Unterbrechung (Strg-C) wirft Julia an der nächsten Sicherungsstelle; sie wird hier
# im Rückruf selbst gefangen (kein Sprung durch C-Rahmen), der Kern bricht mit SL_EINTR ab und die Hülle wirft danach
# InterruptException. Nur für Hüllen, die SL_EINTR so behandeln (_ctx_intr).
function _intr_cb(::Ptr{Cvoid})::Cint
    Threads.threadid() == 1 || return Cint(0)   # Signale behandelt Julia im ersten Thread
    try
        GC.safepoint()
    catch e
        e isa InterruptException && return Cint(1)
    end
    return Cint(0)
end

# ── Verteilungen (Parameter skalar; Form des Arguments bleibt) ─────────────
