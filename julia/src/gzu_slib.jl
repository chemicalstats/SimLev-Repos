# julia/src/gzu_slib.jl – Zufallszustand und Ströme (simlev_seed, Stream, next_seed, streams) und Ziehungen
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: globaler Zustand G prozessweit mit ReentrantLock, gesetzt beim Laden (__init__) und mit
# simlev_seed(nothing) aus Uhrzeit, Prozessnummer und Zähler; Strom-Objekt Stream (32 Byte); Folgestartwert next_seed und
# Ströme U_i = J^i(S_0) für Einheiten mit cores (streams); Ziehungen rnorm, pooled_draw und sample; Prüfung eines
# Startwerts (check_seed), Hauptstrom (resolve_seed, main_stream), Zufallszustand im Kindprozess (_global_check) und
# Ziehung auf einer Kopie des Zustands (_draw). Gegenstücke: r/R/gzu_slc.R, python/simlev/_gzu_lib.py.

"Zufallsstrom (Zustand xoshiro256**, 32 Byte; Layout wie `sl_rng`)."
mutable struct Stream
    s::NTuple{4,UInt64}
end

const _G = Stream((0x0, 0x0, 0x0, 0x0))
const _LOCK = ReentrantLock()
const _COUNTER = Ref{UInt64}(0)
const _PID = Ref{Int}(-1)        # Prozessnummer, unter der G gesetzt wurde (seit 1.7.0)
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

function __init__()
    _INTR_CB[] = @cfunction(_intr_cb, Cint, (Ptr{Cvoid},))
    # seit 1.7.0: derselbe Haken für die geteilten Kerne der C-ABI (SIMLEV_CHECK_INTERRUPT; Code 2, CAbi.check)
    ccall((:simlev_c_set_interrupt, LIBSLC), Cvoid, (Ptr{Cvoid},), _INTR_CB[])
    lock(() -> _entropy!(_G), _LOCK)
    nothing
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
  von Aufrufen mit `seed = nothing` reproduzierbar. Ausnahmen: `regime_hmm()` mit `n_start < 2` und
  `param_search()` mit `method = "grid"` ziehen keinen Startwert; der globale Zustand bleibt dann unverändert.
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

"Nächster Startwert aus G (0 … 2^31 - 1); G rückt um eine Ausgabe vor."
function next_seed()
    _global_check()
    lock(_LOCK) do
        Int(ccall((:sl_rng_seed31, LIBSLC), Int32, (Ref{Stream},), _G))
    end
end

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

function _count(n)
    (n isa Integer && !(n isa Bool) && 0 <= n <= 2^52) || error("interner Fehler: n muss eine ganze Zahl >= 0 sein")
    Int64(n)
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

rnorm(n, mean = 0.0, sd = 1.0; stream = nothing) = _draw(_rnorm, stream, _count(n), Float64(mean), Float64(sd))

"""Länderblöcke von `bootstrap_pooled` im Kern (seit 1.6.5; `sl_pooled_draw`): Land und Zeile je
Periode und Pfad als `Matrix{Int}` (nper x n), dieselben Züge wie die Schleife bis 1.6.4."""
function pooled_draw(nr, cw, L, nper, n; stream = nothing)
    rows = Int64[Int64(x) for x in nr]; w = Vector{Float64}(cw); np = Int(nper); nn = Int(n)
    _draw(stream) do st
        c = Matrix{Int32}(undef, np, nn); r = Matrix{Int32}(undef, np, nn)
        cx = _ctx()
        s = ccall((:sl_pooled_draw, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Ptr{Int64}, Int64, Ptr{Float64}, Float64, Int64, Int64, Int64,
                   Ptr{Int32}, Int64, Ptr{Int32}),
                  cx, st, length(rows), rows, Int64(length(w)), w, Float64(L), np, nn, Int64(length(c)), c,
                  Int64(length(r)), r)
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
        s = ccall((:sl_sample, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Cint, Int64, Ptr{Float64}, Ptr{Int32}),
                  cx, st, nn, sz, Cint(replace), pr === nothing ? Int64(0) : Int64(length(pr)), pp, out)
        _finish(cx, s)
        out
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

"`nothing` → `next_seed()`, sonst geprüft (G bleibt unberührt)."
resolve_seed(seed, fn::AbstractString = "simlev_seed") = seed === nothing ? next_seed() : check_seed(seed, fn)

"Hauptstrom einer zufälligen Funktion: `Stream(resolve_seed(seed, fn))` (`fn` für die Meldung eines ungültigen `seed`)."
main_stream(seed, fn::AbstractString = "simlev_seed") = Stream(resolve_seed(seed, fn))

function _global_check()
    _in_unit() && error("interner Fehler: globaler Zufallszustand in paralleler Einheit")
    # seit 1.7.0: Kindprozess ohne festen Startwert
    if !_FEST[] && _PID[] != Int(getpid())
        lock(_LOCK) do
            (!_FEST[] && _PID[] != Int(getpid())) && _entropy!(_G)
        end
    end
    nothing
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
