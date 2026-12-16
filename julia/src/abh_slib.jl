# julia/src/abh_slib.jl – Rahmen des Moduls SLib: Pfad der Bibliothek, Abbruchhaken, Startwert und Kern-Threads
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: der Pfad zu deps/deps.jl (_DEPS), der Abbruchhaken der C-ABI (_intr_cb), die Auflösung eines Startwerts
# zu Hauptstrom und Folgestartwert (resolve_seed, main_stream) und die Zahl der Kern-Threads (nthreads, _THREADS_HINT).
# Gegenstücke: r/R/abh_slc.R, python/simlev/_abh_lib.py.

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

"`nothing` → `next_seed()`, sonst geprüft (G bleibt unberührt)."
resolve_seed(seed, fn::AbstractString = "simlev_seed") = seed === nothing ? next_seed() : check_seed(seed, fn)

"Hauptstrom einer zufälligen Funktion: `Stream(resolve_seed(seed, fn))` (`fn` für die Meldung eines ungültigen `seed`)."
main_stream(seed, fn::AbstractString = "simlev_seed") = Stream(resolve_seed(seed, fn))

# ── Verteilungen (Parameter skalar; Form des Arguments bleibt) ─────────────

const _THREADS_HINT = Ref(false)

"""Threads der elementweisen Kerne (seit 1.6.0; `SIMLEV_THREADS`, gelesen in REnv): 0 = Höchstwert (Zahl der Prozessoren;
bis 1.6.3 höchstens 8). Seit 1.6.4 wird mehr als der Höchstwert mit einem Hinweis
(einmal je Sitzung) begrenzt; wie `.sl_nthreads` in R. Seit 1.6.4 zusätzlich je
`par_lapply`-Aufgabe höchstens `RParallel.thread_cap()` Threads, auch bei gesetztem `SIMLEV_THREADS`."""
function nthreads()
    S = parentmodule(@__MODULE__)
    n = S.REnv.threads()
    mx = nprocs()
    if n > mx
        if S.RParallel.defer_hint()      # cores = "auto": Hinweis bei der Wiedergabe wie nacheinander (seit 1.6.4)
        elseif !_THREADS_HINT[]
            _THREADS_HINT[] = true
            println(S.RParallel.r_stderr(), S.chk_msg("hinweis.prozessoren", "SIMLEV_THREADS", mx))
        end
        n = mx
    end
    cap = S.RParallel.thread_cap()
    cap === nothing || (n = n == 0 ? cap : min(n, cap))
    return n
end
