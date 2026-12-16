# julia/src/gpa_slib.jl – Plan des parallelen Pfads (nprocs, par_test, mem_avail, mem_self, par_probe, load_running, par_plan)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: Zahl der nutzbaren Prozessoren, Prüfschalter SIMLEV_TEST_PARALLEL (par_test), Speicher und Last sowie
# Messung und Plan der Aufgaben im Kern (par_probe, par_plan) und die Zahl der Kern-Threads (nthreads, _THREADS_HINT).
# Gegenstück: python/simlev/_gpa_lib.py.

"""Höchstwert für Parallelität (seit 1.6.4; `cores` und Kern-Threads): Zahl der nutzbaren Prozessoren,
mindestens 1, aus dem Kern (`sl_nprocs`; eine Quelle für R, Python und Julia; unter Linux seit 1.7.0 höchstens die dem
Prozess erlaubten: Affinität und aufgerundetes CPU-Kontingent der cgroup)."""
nprocs() = Int(ccall((:sl_nprocs, LIBSLC), Cint, ()))

"Prüfschalter `SIMLEV_TEST_PARALLEL` (nur für Tests; Kern `sl_par_test`): p >= 1 mit festem Plan des parallelen Pfads, sonst 0."
par_test() = Int(ccall((:sl_par_test, LIBSLC), Cint, ()))

"Freier Arbeitsspeicher in Bytes laut System (-1 unbekannt; Kern `sl_mem_avail`, seit 1.6.4)."
mem_avail() = ccall((:sl_mem_avail, LIBSLC), Float64, ())

"Arbeitsspeicher des eigenen Prozesses in Bytes (-1 unbekannt; Kern `sl_mem_self`, seit 1.6.4)."
mem_self() = ccall((:sl_mem_self, LIBSLC), Float64, ())

"Messzeit vor dem Plan (Kern `sl_par_probe`): Start eines weiteren Laufs des Systems in Sekunden (seit 1.6.4)."
par_probe(sys = 2, self_bytes = mem_self()) = ccall((:sl_par_probe, LIBSLC), Float64, (Cint, Float64), Cint(sys), Float64(self_bytes))

"Laufende Prozesse laut System einschließlich des eigenen (-1 unbekannt; Kern `sl_load_running`, seit 1.6.4)."
load_running() = ccall((:sl_load_running, LIBSLC), Float64, ())

"""
    par_plan(n, unit_s, unit_bytes = 0.0; sys = 2, np = nprocs(), max_runs = np, env = REnv.threads(), mem = mem_avail(),
             self_bytes = mem_self(), running = load_running())

Planer für `cores = "auto"` (seit 1.6.4, Kern `sl_par_plan`; gleiche Regel wie R `.sl_par_plan`): `(Läufe, Kern-Threads
je Lauf)` für `n` weitere Einheiten mit Rechenzeit `unit_s` (Sekunden) und Ergebnisgröße `unit_bytes` je Einheit.
`sys` 2 = Julia (Task); `np` (Zahl der Prozessoren), `mem`, `self_bytes`, `running` (laufende Prozesse)
und `env` lassen sich für Proben der Regel vorgeben (Testschalter für andere Rechnergrößen und Fremdlast, nicht
öffentlich).
"""
function par_plan(n, unit_s, unit_bytes = 0.0; sys = 2, np::Integer = nprocs(), max_runs::Integer = np,
                  env::Integer = parentmodule(@__MODULE__).REnv.threads(), mem::Real = mem_avail(),
                  self_bytes::Real = mem_self(), running::Real = load_running())
    th = Ref{Cint}(1)
    c = ccall((:sl_par_plan, LIBSLC), Cint,
              (Cint, Cint, Cint, Cint, Int64, Float64, Float64, Float64, Float64, Float64, Ref{Cint}),
              Cint(sys), Cint(np), Cint(max_runs), Cint(env), Int64(n), Float64(unit_s), Float64(unit_bytes),
              Float64(mem), Float64(self_bytes), Float64(running), th)
    return (Int(c), Int(th[]))
end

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
