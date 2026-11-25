# SLib – Hüllen der C-Bibliothek slc (SimLev core) über ccall: Zufallszustand,
# simlev_seed(), interne Ziehungen und Verteilungen.
#
# Gegenstück zu r/R/slc.R (R) und python/simlev/_lib.py (Python). Die Rechnung steht in
# deps/core/slc*.cpp (Kopien von core/), gebaut von deps/build.jl (Pkg.build) nach
# deps/usr/lib/libslc.<dlext>; deps/deps.jl nennt den Pfad (const LIBSLC). Warnungen und
# Fehlertexte kommen aus dem Kern und sind in allen drei Sprachen gleich (Warnung: @warn ohne
# Quellangabe; Fehler: error(msg)). Der Kontext sl_ctx ist für Julia undurchsichtig
# (sl_ctx_alloc/sl_ctx_free und Zugriffsfunktionen); ein Benutzerabbruch ist nur zwischen zwei
# Aufrufen möglich (interrupted = NULL), seit 1.6.5 in der t-Copula auch während des Kerns (_ctx_intr), seit 1.6.7
# in den geteilten Kernen der C-ABI mit Abbruchprüfung (Haken simlev_c_set_interrupt, gesetzt in __init__).
#
# Zufallszustand: globaler Zustand G prozessweit mit ReentrantLock (nicht je
# Task), gesetzt beim Laden (__init__) und mit simlev_seed(nothing) aus Uhrzeit, Prozessnummer
# und Zähler; Strom-Objekt Stream (32 Byte). Die Hüllen rechnen auf einer Kopie des Zustands und
# schreiben ihn nur bei Erfolg zurück. Innerhalb einer parallelen Einheit (in_unit) darf G nicht
# benutzt werden (Merker je Task). Kindprozess (seit 1.6.7): G merkt sich die Prozessnummer, unter der er gesetzt
# wurde, und ob er aus einem festen Startwert stammt (simlev_seed(s)); wird G in einem anderen Prozess benutzt und
# stammt er nicht aus einem festen Startwert, setzt _global_check dort zuerst einen neuen Zustand wie
# simlev_seed(nothing) (wie R und Python; Julia selbst forkt nicht, Distributed startet neue Prozesse).
#
# Seit 1.0.0 ziehen alle zufälligen Exporte hierüber: seed = nothing zieht genau
# einmal k = next_seed() aus G und verfährt dann wie mit seed = k; seed = s lässt G unberührt, der
# Hauptstrom ist Stream(s) (main_stream); Einheiten mit cores bekommen ihre Ströme U_i = J^i(S_0) aus
# streams() vor der Verteilung (RParallel.par_lapply setzt in jeder Aufgabe den Merker in_unit). Die
# Nachbildung von R's Zufall (RRng, Export set_seed) ist seit 1.0.0 entfallen.
module SLib

import ..SimLev   # chk_stop (Meldung ut1.seed; erst zur Laufzeit gebraucht)
const _DEPS = joinpath(@__DIR__, "..", "deps", "deps.jl")
isfile(_DEPS) || error("SimLev: C-Bibliothek fehlt – Pkg.build(\"SimLev\") mit C-Compiler ausführen")
include(_DEPS)
include_dependency(_DEPS)
isfile(LIBSLC) || error("SimLev: C-Bibliothek fehlt – Pkg.build(\"SimLev\") mit C-Compiler ausführen")
include_dependency(LIBSLC)

"Zufallsstrom (Zustand xoshiro256**, 32 Byte; Layout wie `sl_rng`)."
mutable struct Stream
    s::NTuple{4,UInt64}
end

const _G = Stream((0x0, 0x0, 0x0, 0x0))
const _LOCK = ReentrantLock()
const _COUNTER = Ref{UInt64}(0)
const _PID = Ref{Int}(-1)        # Prozessnummer, unter der G gesetzt wurde (seit 1.6.7)
const _FEST = Ref{Bool}(false)   # G aus einem festen Startwert (simlev_seed(s))

function _entropy!(st::Stream)
    _COUNTER[] += 1
    pid = getpid()
    if st === _G
        _PID[] = Int(pid)
        _FEST[] = false
    end
    ccall((:sl_rng_seed_entropy, LIBSLC), Cvoid, (Ref{Stream}, UInt64, UInt64, UInt64),
          st, time_ns(), UInt64(pid), _COUNTER[])
    st
end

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
const _INTR_CB = Ref{Ptr{Cvoid}}(C_NULL)

"Kontext mit Abbruchhaken; die Hülle muss Rückgabecode 6 (SL_EINTR) mit `_throw_intr` behandeln."
function _ctx_intr()
    cx = _ctx()
    ccall((:sl_ctx_set_interrupt, LIBSLC), Cvoid, (Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}), cx, _INTR_CB[], C_NULL)
    cx
end
const _SL_EINTR = Cint(6)
_throw_intr(s::Cint) = s == _SL_EINTR && throw(InterruptException())

function __init__()
    _INTR_CB[] = @cfunction(_intr_cb, Cint, (Ptr{Cvoid},))
    # seit 1.6.7: derselbe Haken für die geteilten Kerne der C-ABI (SIMLEV_CHECK_INTERRUPT; Code 2, CAbi.check)
    ccall((:simlev_c_set_interrupt, LIBSLC), Cvoid, (Ptr{Cvoid},), _INTR_CB[])
    lock(() -> _entropy!(_G), _LOCK)
    nothing
end

# ── Kontext ────────────────────────────────────────────────────────────────

function _ctx()
    cx = ccall((:sl_ctx_alloc, LIBSLC), Ptr{Cvoid}, ())
    cx == C_NULL && error("SimLev: kein Speicher für den Kontext der C-Bibliothek")
    cx
end

# Warnungen in Reihenfolge ausgeben, bei Fehler error(msg); gibt den Kontext frei
function _finish(cx::Ptr{Cvoid}, st::Cint)
    try
        nw = ccall((:sl_ctx_nwarn, LIBSLC), Cint, (Ptr{Cvoid},), cx)
        for i in 0:(nw - 1)
            msg = unsafe_string(ccall((:sl_ctx_warn, LIBSLC), Cstring, (Ptr{Cvoid}, Cint), cx, i))
            @warn msg
        end
        st == 0 || error(unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)))
    finally
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
    end
    nothing
end

# ── Seed, Ströme ───────────────────────────────────────────────

"""Seed prüfen: ganze Zahl mit |seed| < 2^53 wie R (`Integer` oder ganzzahlige Gleitkommazahl, kein `Bool`; Länge 1
wie Einzelwert). Seit 1.6.4 ohne Eingabewert in der Meldung und wie R auch `42.0` (bis
1.6.3 nur `Integer`); mit dem Namen `fn` der Funktion (Baustein `ut1.seed`; bis dahin "seed: ganze
Zahl erwartet")."""
function check_seed(seed, fn::AbstractString = "simlev_seed")
    (seed isa Union{AbstractArray,Tuple} && length(seed) == 1) && (seed = first(seed))
    ok = seed isa Real && !(seed isa Bool) && (seed isa Integer ? abs(big(seed)) < big(2)^53 :
         (isfinite(Float64(seed)) && Float64(seed) == trunc(Float64(seed)) && abs(Float64(seed)) < 2.0^53))
    ok || SimLev.chk_stop("ut1.seed", fn)
    Int64(seed)
end

"""
    simlev_seed(seed = nothing)

Zufallszustand von SimLev setzen.

Setzt den globalen Zufallszustand der C-Bibliothek von SimLev. Mit einer ganzen Zahl entsteht ein
reproduzierbarer Zustand; ohne Argument (oder mit `nothing`) ein neuer Zustand aus Uhrzeit, Prozessnummer und
einem Zähler, der nicht reproduzierbar ist (wie R ohne `set.seed()`). Beim Laden des Pakets geschieht
dasselbe.

# Argumente
- `seed`: ganze Zahl mit |seed| < 2^53 oder `nothing` (neuer, nicht reproduzierbarer Zustand).

# Rückgabe
`seed`, unsichtbar.

# Details
Der Zufallszustand von SimLev ist unabhängig von `set.seed()` und `.Random.seed`; er wird in R, Python und
Julia gleich gesetzt und liefert dort bei gleichem `seed` und gleicher Aufruffolge bitgleiche Ziehungen.
Generator ist xoshiro256** (Blackman, Vigna 2021) mit SplitMix64-Seeding (Steele, Lea, Flood 2014);
unabhängige Ströme je Einheit entstehen durch Sprünge um 2^128 Schritte.

Die zufälligen Funktionen von SimLev (Argument `seed`, z. B. `bootstrap()`, `bootstrap_study()`,
`scenario_copula()`, `regime_hmm()`) ziehen aus diesem Zustand:

- Mit `seed = nothing` zieht ein Aufruf **genau einmal** einen Startwert k aus dem globalen Zustand (ganze
  Zahl von 0 bis 2^31 - 1) und rechnet dann wie mit `seed = k`. `bootstrap()` und `bootstrap_study()` legen k
  unter `\$seed` ab; damit lässt sich das Ergebnis wiederholen. Nach `simlev_seed(s)` ist daher auch eine Folge
  von Aufrufen mit `seed = nothing` reproduzierbar.
- Mit `seed = s` bleibt der globale Zustand unberührt.
- Funktionen mit `cores` geben jedem Pfad einen eigenen Strom (Sprung um 2^128 je Pfad); das Ergebnis hängt
  nicht von `cores` oder `chunk_size` ab.
- `set.seed()`, `RNGkind()` und `.Random.seed` wirken auf SimLev nicht; SimLev liest, setzt und löscht
  `.Random.seed` nie.
- Kindprozesse (seit 1.7.0): Wird der Prozess nach dem Setzen des Zustands geteilt (Fork), erkennt SimLev das Kind
  an der Prozessnummer: Stammt der Zustand vom Laden des Pakets oder aus `simlev_seed()` ohne Argument, setzt das Kind
  vor dem ersten Zug einen eigenen neuen Zustand; nach `simlev_seed(s)` bleiben alle Kinder gleich und wiederholbar
  (wie R und Python). Prozesse von `Distributed` (`addprocs`) laden SimLev neu und haben einen eigenen Zustand aus
  Uhrzeit, Prozessnummer und Zähler, auch nach `simlev_seed(s)` im Hauptprozess. Verschiedene und wiederholbare
  Läufe: im i-ten Prozess `seed = Basis + i` übergeben oder zu Beginn `simlev_seed(Basis + i)` rufen. Serielle Läufe
  ändert das nicht.

# Literatur
Blackman, D., Vigna, S. (2021). Scrambled linear pseudorandom number generators. *ACM Transactions on
Mathematical Software* 47(4), Art. 36.

Steele, G. L., Lea, D., Flood, C. H. (2014). Fast splittable pseudorandom number generators. *Proceedings
OOPSLA 2014*, 453–472.

# Beispiel
```julia
using SimLev
x = [0.010, -0.020, 0.015, 0.003, -0.007, 0.012, -0.004, 0.009, 0.002, -0.011, 0.006, 0.001]
y = [0.004, -0.006, 0.011, -0.002, 0.001, 0.008, -0.009, 0.005, 0.003, -0.004, 0.002, 0.000]
simlev_seed(42); s1 = sharpe_test(x, y; method = "bootstrap", B = 50, ppy = 52)
simlev_seed(42); s2 = sharpe_test(x, y; method = "bootstrap", B = 50, ppy = 52)
println(isequal(s1, s2))   # true: dieselbe Aufruffolge nach demselben simlev_seed()
```
"""
function simlev_seed(seed = nothing)
    if seed === nothing
        lock(() -> _entropy!(_G), _LOCK)
    else
        s = check_seed(seed)
        lock(_LOCK) do
            ccall((:sl_rng_seed, LIBSLC), Cvoid, (Ref{Stream}, Int64), _G, s)
            _PID[] = Int(getpid())
            _FEST[] = true
        end
    end
    seed
end

"Neuer Strom aus einem Seed."
function Stream(seed::Integer)
    st = Stream((0x0, 0x0, 0x0, 0x0))
    ccall((:sl_rng_seed, LIBSLC), Cvoid, (Ref{Stream}, Int64), st, check_seed(seed))
    st
end

_in_unit() = get(task_local_storage(), :simlev_in_unit, false)::Bool

"`f()` als parallele Einheit ausführen: G ist darin gesperrt."
in_unit(f) = task_local_storage(f, :simlev_in_unit, true)

function _global_check()
    _in_unit() && error("interner Fehler: globaler Zufallszustand in paralleler Einheit")
    # seit 1.6.7: Kindprozess ohne festen Startwert
    if !_FEST[] && _PID[] != Int(getpid())
        lock(_LOCK) do
            (!_FEST[] && _PID[] != Int(getpid())) && _entropy!(_G)
        end
    end
    nothing
end

"Nächster Startwert aus G (0 … 2^31 - 1); G rückt um eine Ausgabe vor."
function next_seed()
    _global_check()
    lock(_LOCK) do
        Int(ccall((:sl_rng_seed31, LIBSLC), Int32, (Ref{Stream},), _G))
    end
end

"`nothing` → `next_seed()`, sonst geprüft (G bleibt unberührt)."
resolve_seed(seed, fn::AbstractString = "simlev_seed") = seed === nothing ? next_seed() : check_seed(seed, fn)

"Hauptstrom einer zufälligen Funktion: `Stream(resolve_seed(seed, fn))` (`fn` für die Meldung eines ungültigen `seed`)."
main_stream(seed, fn::AbstractString = "simlev_seed") = Stream(resolve_seed(seed, fn))

"Ströme je Einheit U_i = J^i(S_0), i = 1 … n."
function streams(stream, n::Integer)
    base = stream isa Stream ? stream : Stream(stream)
    n < 0 && error("Ströme: Anzahl negativ")
    out = [Stream((0x0, 0x0, 0x0, 0x0)) for _ in 1:n]
    buf = Vector{NTuple{4,UInt64}}(undef, n)
    cx = _ctx()
    st = ccall((:sl_rng_streams, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Ptr{NTuple{4,UInt64}}),
               cx, Stream(base.s), Int64(n), buf)
    _finish(cx, st)
    for i in 1:n
        out[i].s = buf[i]
    end
    out
end

"Zustand als 4 Hex-Wörter (Gleichlauf, Prüfung)."
function state_hex(stream = nothing)
    s = if stream === nothing
        _global_check()
        lock(() -> _G.s, _LOCK)
    else
        stream.s
    end
    [string(v; base = 16, pad = 16) for v in s]
end

# Ziehung auf einer Kopie des Zustands; bei Erfolg zurückschreiben
function _draw(f, stream, args...)
    if stream === nothing
        _global_check()
        lock(_LOCK) do
            tmp = Stream(_G.s)
            r = f(tmp, args...)
            _G.s = tmp.s
            r
        end
    else
        tmp = Stream(stream.s)
        r = f(tmp, args...)
        stream.s = tmp.s
        r
    end
end

function _count(n)
    (n isa Integer && !(n isa Bool) && 0 <= n <= 2^52) || error("interner Fehler: n muss eine ganze Zahl >= 0 sein")
    Int64(n)
end

"rohe 64-Bit-Ausgaben als Hex (Testvektoren)."
function u64(n; stream = nothing)
    v = _draw(stream) do st
        [ccall((:sl_rng_next, LIBSLC), UInt64, (Ref{Stream},), st) for _ in 1:_count(n)]
    end
    [string(x; base = 16, pad = 16) for x in v]
end

for (jl, c) in ((:runif, :sl_runif), (:rnorm, :sl_rnorm), (:rgamma, :sl_rgamma))
    @eval function $(Symbol("_", jl))(st::Stream, n::Int64, a::Float64, b::Float64)
        out = Vector{Float64}(undef, n)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Float64, Float64, Ptr{Float64}),
                  cx, st, n, a, b, out)
        _finish(cx, s)
        out
    end
end
for (jl, c) in ((:rexp, :sl_rexp), (:rgeom, :sl_rgeom), (:rchisq, :sl_rchisq))
    @eval function $(Symbol("_", jl))(st::Stream, n::Int64, a::Float64)
        out = Vector{Float64}(undef, n)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Float64, Ptr{Float64}),
                  cx, st, n, a, out)
        _finish(cx, s)
        out
    end
end

runif(n, min = 0.0, max = 1.0; stream = nothing) = _draw(_runif, stream, _count(n), Float64(min), Float64(max))
rnorm(n, mean = 0.0, sd = 1.0; stream = nothing) = _draw(_rnorm, stream, _count(n), Float64(mean), Float64(sd))
rgamma(n, shape, scale = 1.0; stream = nothing) = _draw(_rgamma, stream, _count(n), Float64(shape), Float64(scale))
rexp(n, rate = 1.0; stream = nothing) = _draw(_rexp, stream, _count(n), Float64(rate))
rgeom(n, prob; stream = nothing) = _draw(_rgeom, stream, _count(n), Float64(prob))
rchisq(n, df; stream = nothing) = _draw(_rchisq, stream, _count(n), Float64(df))

"""Länderblöcke von `bootstrap_pooled` im Kern (seit 1.6.5; `sl_pooled_draw`): Land und Zeile je
Periode und Pfad als `Matrix{Int}` (nper x n), dieselben Züge wie die Schleife bis 1.6.4."""
function pooled_draw(nr, cw, L, nper, n; stream = nothing)
    rows = Int64[Int64(x) for x in nr]; w = Vector{Float64}(cw); np = Int(nper); nn = Int(n)
    _draw(stream) do st
        c = Matrix{Int32}(undef, np, nn); r = Matrix{Int32}(undef, np, nn)
        cx = _ctx()
        s = ccall((:sl_pooled_draw, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Ptr{Int64}, Ptr{Float64}, Float64, Int64, Int64, Ptr{Int32}, Ptr{Int32}),
                  cx, st, length(rows), rows, w, Float64(L), np, nn, c, r)
        _finish(cx, s)
        (Matrix{Int}(c), Matrix{Int}(r))
    end
end

"Stichprobe aus 1 … n (wie R's `sample.int`); Ergebnis `Vector{Int32}`."
function sample(n, size = n; replace = false, prob = nothing, stream = nothing)
    nn = _count(n); sz = _count(size)
    pr = prob === nothing ? nothing : Vector{Float64}(prob)
    pr === nothing || length(pr) == nn || error("sample: Länge von prob passt nicht zu n")
    _draw(stream) do st
        out = Vector{Int32}(undef, sz)
        cx = _ctx()
        pp = pr === nothing ? Ptr{Float64}(C_NULL) : pr
        s = ccall((:sl_sample, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Cint, Ptr{Float64}, Ptr{Int32}),
                  cx, st, nn, sz, Cint(replace), pp, out)
        _finish(cx, s)
        out
    end
end

# ── Verteilungen (Parameter skalar; Form des Arguments bleibt) ─────────────

_vec(x) = x isa AbstractArray ? Array{Float64}(x) : Float64[x]
_shape(x, out) = x isa AbstractArray ? reshape(out, size(x)) : out[1]

for (jl, c) in ((:erfc, :sl_erfc_v), (:lgamma, :sl_lgamma), (:plogis, :sl_plogis), (:qlogis, :sl_qlogis))
    @eval function $jl(x)
        v = _vec(x); out = similar(v)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}), cx, length(v), v, out)
        _finish(cx, s)
        _shape(x, out)
    end
end
for (jl, c) in ((:_pnorm, :sl_pnorm), (:_qnorm, :sl_qnorm), (:_dnorm, :sl_dnorm), (:_pbeta, :sl_pbeta))
    @eval function $jl(x, a::Float64, b::Float64, flag::Bool)
        v = _vec(x); out = similar(v)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Float64, Cint, Ptr{Float64}),
                  cx, length(v), v, a, b, Cint(flag), out)
        _finish(cx, s)
        _shape(x, out)
    end
end
# pt/qt seit 1.6.0 elementweise auf mehreren Threads (Kern sl_pt_mt/sl_qt_mt, Ergebnis unabhängig davon)
for (jl, c) in ((:_pt, :sl_pt_mt), (:_qt, :sl_qt_mt))
    @eval function $jl(x, df::Float64, flag::Bool)
        v = _vec(x); out = similar(v)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Cint, Ptr{Float64}, Cint),
                  cx, length(v), v, df, Cint(flag), out, Cint(nthreads()))
        _finish(cx, s)
        _shape(x, out)
    end
end

"""Höchstwert für Parallelität (seit 1.6.4; `cores` und Kern-Threads): Zahl der nutzbaren Prozessoren,
mindestens 1, aus dem Kern (`sl_nprocs`; eine Quelle für R, Python und Julia; unter Linux seit 1.6.7 höchstens die dem
Prozess erlaubten: Affinität und aufgerundetes CPU-Kontingent der cgroup)."""
nprocs() = Int(ccall((:sl_nprocs, LIBSLC), Cint, ()))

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

"""Kern-Threads außerhalb paralleler Einheiten als Zahl ≥ 1 (`cores = "auto"` für die Starts des MS-GARCH-Fits, seit
1.6.4): `nthreads()`, 0 = Zahl der Prozessoren (R `.sl_auto_threads`)."""
auto_threads() = (v = nthreads(); v == 0 ? nprocs() : v)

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

pnorm(q, mean = 0.0, sd = 1.0; lower_tail = true) = _pnorm(q, Float64(mean), Float64(sd), Bool(lower_tail))
qnorm(p, mean = 0.0, sd = 1.0; lower_tail = true) = _qnorm(p, Float64(mean), Float64(sd), Bool(lower_tail))
dnorm(x, mean = 0.0, sd = 1.0; log = false) = _dnorm(x, Float64(mean), Float64(sd), Bool(log))
pbeta(q, shape1, shape2; lower_tail = true) = _pbeta(q, Float64(shape1), Float64(shape2), Bool(lower_tail))
pt(q, df; lower_tail = true) = _pt(q, Float64(df), Bool(lower_tail))
qt(p, df; lower_tail = true) = _qt(p, Float64(df), Bool(lower_tail))

# lineare Algebra, Matrixprodukt, kleinste Quadrate, Stineman, Spline, Kerndichte
include("slib_linalg.jl")
include("slib_opt.jl")   # Optimierer der C-Bibliothek slc (optim, Prüfhilfen)
include("slib_models.jl")   # Modelle (GARCH/GJR, GPD, DCC, MS-GARCH und HMM, Bootstrap-Kerne)
include("slib_prep.jl")     # seit 1.6.0: Kerne für Wirtsfunktionen (core/slc_prep.h), Brent fmin
include("slib_cop.jl")      # seit 1.6.6: bivariate Copula-Familien (core/slc_cop.h)
include("slib_kal.jl")      # seit 1.6.7: Kalender-, Füll- und Haltebausteine (core/slc_kal.h)
include("slib_sig.jl")      # seit 1.6.7: Signal-Bausteine (core/slc_sig.h)
include("slib_idx.jl")      # seit 1.6.7: Indexreihen (core/slc_idx.h)
include("slib_pf.jl")       # seit 1.6.7: Portfolio-Schätzer (core/slc_pf.h)
include("slib_bst.jl")      # seit 1.6.7: Hilfsrechnungen des Bootstraps (core/slc_bst.h)
include("slib_ps.jl")       # seit 1.6.7: Parametersuche (core/slc_ps.h)
include("slib_da.jl")       # seit 1.6.7: Auswertung result_analysis (core/slc_da.h)
include("slib_chk.jl")      # seit 1.6.7: Auslöser und Prüfung von Kursreihen (core/slc_chk.h)
include("slib_wd.jl")       # seit 1.6.7: Laufzeiten der Entnahme (core/slc_wd.h)
include("slib_ana.jl")      # seit 1.6.7: Signal-Analyse und Periodenrenditen (core/slc_ana.h)
include("slib_dep.jl")      # seit 1.6.7: Kennzahlen von Abhängigkeit und Szenarien (core/slc_dep.h, slc_scen.h)
include("slib_ret.jl")      # seit 1.6.7: Renditen aus Kursreihen (core/slc_ret.h)
include("slib_tac.jl")      # seit 1.6.7: Taktik (core/slc_tac.h)

end # module SLib
