# Julia gegen R: alle Fälle von Bereichsdateien nachrechnen (Gleichlauf; bis 1.4.0 compare_reference.jl und
# compare_golden.jl).
#
# Aufruf:  julia --project=julia tests/werkzeuge/gleichlauf/vergleich.jl [--erwartet TSV] [--protokoll P]
#                <datei.jsonl.gz | ordner> ... [-k muster] [-v] [--lax]   (--lax ohne Wirkung: fehlend = fehlend immer)
#
# Ohne Pfad der Katalog tests/<gruppe>/faelle. Vergleich wie die Tests (tests/lib/faelle.jl, mit der Toleranzstufe aus
# tests/lib/toleranz.tsv seit 1.6.4), fehlende Werte als
# ein Zustand (beide fehlend = gleich). Ausgabe je Modul "<modul> <ok>/<n> bitgleich" und "Gesamt: <ok>/<n>"; Ende 1 bei
# einer Abweichung. Die Fälle werden einzeln gelesen und geprüft (seit 1.6.3; bis 1.6.2 alle einer Datei zugleich).
#
# --protokoll P (seit 1.6.3) gilt für den folgenden Pfad: dessen Ausgabe (FAIL-Zeilen, Modulzeilen, "Gesamt: <ok>/<n>")
# geht nach P, genau wie bei einem eigenen Aufruf nur mit diesem Pfad; auf die Konsole kommt dann je Datei
# "Datei <pfad>: <ok>/<n> (<s> s)" bzw. "Datei <pfad>: FEHLER (…)". So prüft ein Prozess mehrere Dateien (die
# Übersetzung gemeinsamer Teile fällt nur einmal an; tests/werkzeuge/gleichlauf/run.py). Ende 1, wenn eine dieser Dateien
# abweicht oder keinen Fall hat, oder wenn die Dateien ohne Protokoll zusammen abweichen.
#
# --erwartet TSV (seit 1.7.0; tests/werkzeuge/gleichlauf/erwartet.tsv, Format dort): erwartete Abweichungen gegen R je
# Familie mit Begründung, wie vergleich.py (Zeilen für jl): ein abweichender Fall, den eine Zeile trifft, wird mit deren
# Regeln noch einmal verglichen; ist er dann gleich, zählt er als erwartet ("ERWARTET <fall>: <regel>" mit der ersten
# Abweichung, Modulzeile "<ok>/<n> bitgleich, <e> erwartet") und weicht nicht ab.
using SimLev
include(joinpath(@__DIR__, "..", "..", "lib", "faelle.jl"))

const ERWARTET = Tuple{Regex,Regex,Float64,String,Bool}[]   # Fall, Pfad, Toleranz, Regel, ganzer Fall
const KLASSEN = ("stellen", "fehlwert", "diskret")

"erwartet.tsv lesen: Zeilen für `sprache` als (Fall-Muster, Pfad-Muster, Toleranz, Regel, ganzer Fall)."
function lies_erwartet(path, sprache)
    out = Tuple{Regex,Regex,Float64,String,Bool}[]; kopf = true
    for (nr, ln) in enumerate(eachline(path))
        (isempty(strip(ln)) || startswith(ln, "#")) && continue
        f = split(ln, '\t')
        if kopf
            f == ["fall", "pfad", "sprachen", "klasse", "max_rel", "regel", "begruendung"] ||
                error("$path: Kopfzeile fall, pfad, sprachen, klasse, max_rel, regel, begruendung erwartet")
            kopf = false; continue
        end
        (length(f) == 7 && f[4] in KLASSEN && !isempty(f[6]) && !isempty(f[7])) ||
            error("$path, Zeile $nr: sieben Spalten, Klasse aus $(KLASSEN), Regel und Begründung erwartet")
        spr = split(f[3], ',')
        all(x -> x in ("py", "jl"), spr) || error("$path, Zeile $nr: sprachen py, jl oder py,jl")
        if f[4] == "stellen"
            tol = isempty(f[5]) ? 1e-12 : parse(Float64, f[5])
            0 < tol < 1e-6 || error("$path, Zeile $nr: max_rel $(f[5]) außerhalb (0, 1e-6)")
        else
            isempty(f[5]) || error("$path, Zeile $nr: max_rel nur für die Klasse stellen")
            tol = f[4] == "fehlwert" ? FEHLWERT : Inf
        end
        sprache in spr && push!(out, (_muster(f[1]), _muster(f[2]), tol, String(f[6]), f[2] == "*" && f[4] == "diskret"))
    end
    out
end

"Regel(n) der Zeilen, unter denen der abweichende Fall gleich ist, sonst nothing."
function erwartet_regel(c, store, key, strict)
    zeilen = [z for z in ERWARTET if occursin(z[1], key)]
    isempty(zeilen) && return nothing
    ganz = [z for z in zeilen if z[5]]   # Klasse diskret mit Pfad *: der ganze Fall (auch Fehler gegen Ergebnis)
    isempty(ganz) || return join(sort(unique([z[4] for z in ganz])), ", ")
    append!(ZUSATZ, [(z[1], z[2], z[3]) for z in zeilen])
    errs = try
        pruefe_fall(c, store; strict_na = strict)
    catch
        ["Werkzeugfehler"]
    finally
        empty!(ZUSATZ)
    end
    isempty(errs) ? join(sort(unique([z[4] for z in zeilen])), ", ") : nothing
end

"""Eingabespeicher, der seine Werte erst bei Bedarf liest: Zeile 1 der Bereichsdatei bleibt als Text, je Schlüssel von
`inputs` der Bytebereich des Werts. `store[k]` liest den Wert mit `parse_json` (derselbe Baum wie aus der ganzen Zeile,
der erste Eintrag eines doppelten Schlüssels gilt wie bei `JObj`); so liegt nie der ganze Speicher als Baum vor."""
struct Speicher
    text::String
    wert::Dict{String,UnitRange{Int}}
end
Base.haskey(s::Speicher, k::AbstractString) = haskey(s.wert, k)
Base.getindex(s::Speicher, k::AbstractString) = (r = s.wert[k]; parse_json(SubString(s.text, first(r), last(r))))

"Letztes Byte des JSON-Werts, der an Byte `i` von `cu` beginnt."
function _wert_ende(cu, i)
    b = cu[i]
    if b == UInt8('"')
        j = i + 1
        while cu[j] != UInt8('"')
            j += cu[j] == UInt8('\\') ? 2 : 1
        end
        return j
    elseif b == UInt8('{') || b == UInt8('[')
        tiefe = 0; j = i
        while true
            c = cu[j]
            if c == UInt8('"')
                j = _wert_ende(cu, j)
            elseif c == UInt8('{') || c == UInt8('[')
                tiefe += 1
            elseif c == UInt8('}') || c == UInt8(']')
                tiefe -= 1
                tiefe == 0 && return j
            end
            j += 1
        end
    end
    j = i                                  # Zahl, true, false, null
    while j < length(cu) && !(cu[j + 1] in (UInt8(','), UInt8('}'), UInt8(']'), UInt8(' '), UInt8('\n'), UInt8('\r'), UInt8('\t')))
        j += 1
    end
    return j
end

"Speicher aus dem Text der Kopfzeile: Bytebereiche der Werte unter `inputs` (erstes Vorkommen des Schlüssels)."
function speicher(text::String)
    cu = codeunits(text); p = _P(text, 1); wert = Dict{String,UnitRange{Int}}(); gefunden = false
    _ws(p); cu[p.i] == UInt8('{') || error("Kopfzeile ist kein JSON-Objekt")
    p.i += 1
    while true
        _ws(p)
        cu[p.i] == UInt8('}') && break
        k = _str(p); _ws(p); p.i += 1; _ws(p)            # Schlüssel und ':'
        if k == "inputs" && !gefunden && cu[p.i] == UInt8('{')
            gefunden = true; p.i += 1
            while true
                _ws(p)
                cu[p.i] == UInt8('}') && (p.i += 1; break)
                kk = _str(p); _ws(p); p.i += 1; _ws(p)
                e = _wert_ende(cu, p.i)
                haskey(wert, kk) || (wert[kk] = p.i:e)
                p.i = e + 1; _ws(p)
                cu[p.i] == UInt8(',') && (p.i += 1)
            end
        else
            k == "inputs" && !gefunden && error("inputs ist kein JSON-Objekt")
            p.i = _wert_ende(cu, p.i) + 1
        end
        _ws(p)
        cu[p.i] == UInt8(',') && (p.i += 1)
    end
    gefunden || throw(KeyError("inputs"))
    Speicher(text, wert)
end

"""Wie `je_fall` (tests/lib/faelle.jl): `f(store, fall)` je Fall, einer nach dem anderen, aber mit `Speicher` statt
des ganzen Eingabespeichers als Baum. Die Kopfzeile geht beim Entpacken in eine Zwischendatei und wird von dort in
einem Stück gelesen (keine wachsende Kopie im Speicher); die übrigen Zeilen wie in `gz_zeilen`."""
function je_fall_speicher(f, path)
    fh = ccall((:gzopen, Zlib_jll.libz), Ptr{Cvoid}, (Cstring, Cstring), path, "rb")
    fh == C_NULL && error("kann $path nicht öffnen")
    tmp, kio = mktemp()
    store = nothing; acc = UInt8[]; buf = Vector{UInt8}(undef, 1 << 16)
    try
        while true
            n = ccall((:gzread, Zlib_jll.libz), Cint, (Ptr{Cvoid}, Ptr{UInt8}, Cuint), fh, buf, length(buf))
            n < 0 && error("gzread-Fehler in $path")
            n == 0 && break
            s = 1
            if store === nothing                   # Kopfzeile: erste nicht leere Zeile
                while store === nothing && s <= n
                    j = findnext(==(0x0a), view(buf, 1:n), s)
                    j === nothing && (write(kio, view(buf, s:n)); s = n + 1; break)
                    write(kio, view(buf, s:j-1)); s = j + 1
                    if position(kio) > 0
                        close(kio); store = speicher(read(tmp, String))
                    end
                end
                s > n && continue
            end
            i = length(acc) + 1
            append!(acc, view(buf, s:n)); s = 1
            while (j = findnext(==(0x0a), acc, i)) !== nothing
                j > s && f(store, parse_json(String(acc[s:j-1])))
                s = i = j + 1
            end
            s > 1 && deleteat!(acc, 1:s-1)
        end
        if store === nothing && isopen(kio) && position(kio) > 0   # nur die Kopfzeile, ohne Zeilenende
            close(kio); store = speicher(read(tmp, String))
        end
        isempty(acc) || f(store, parse_json(String(acc)))
    finally
        ccall((:gzclose, Zlib_jll.libz), Cint, (Ptr{Cvoid},), fh)
        isopen(kio) && close(kio)
        rm(tmp; force = true)
    end
    store === nothing && error("$path: leer (ohne Kopfzeile)")
    store
end

"Fälle der Datei f prüfen, Ausgabe nach io; (ok, n)."
function pruefe_datei(io, f, k, verbose, strict)
    stat = Dict{String,Vector{Int}}(); order = String[]   # je Modul: bitgleich, Fälle, erwartet
    zeit = Dict{String,Vector{Float64}}()
    zf = get(ENV, "SIMLEV_ZEITEN", "")   # seit 1.6.5: Laufzeit je Fall, Zeilen „jl<TAB>Kennung<TAB>Sekunden“
    zh = isempty(zf) ? nothing : open(zf, "a")
    je_fall_speicher(f) do store, c
        key = kennung(c)
        k !== nothing && !occursin(k, key) && return
        m = split(key, "/")[1]
        haskey(stat, m) || (stat[m] = [0, 0, 0]; push!(order, m); zeit[m] = Float64[])
        t0 = time()
        errs = try
            pruefe_fall(c, store; strict_na = strict)
        catch e
            ["Werkzeugfehler: " * sprint(showerror, e)]
        end
        dt = time() - t0
        push!(zeit[m], dt)
        zh === nothing || println(zh, "jl\t", key, "\t", round(dt; digits = 6))
        stat[m][2] += 1
        regel = !isempty(errs) && !isempty(ERWARTET) ? erwartet_regel(c, store, key, strict) : nothing
        if isempty(errs)
            stat[m][1] += 1
        elseif regel !== nothing
            stat[m][3] += 1
            println(io, "ERWARTET $key: $regel")
            println(io, "    ", first(replace(errs[1], "\n" => "\n    "), 600))
        else
            println(io, "FAIL $key")
            for e in (verbose ? errs : errs[1:min(end, 4)])
                println(io, "    ", first(replace(e, "\n" => "\n    "), verbose ? 20000 : 600))
            end
        end
    end
    zh === nothing || close(zh)
    ok = n = 0
    for m in order
        println(io, rpad(m, 16), " $(stat[m][1])/$(stat[m][2]) bitgleich", stat[m][3] > 0 ? ", $(stat[m][3]) erwartet" : "")
        ok += stat[m][1] + stat[m][3]; n += stat[m][2]
    end
    for m in order   # seit 1.6.5: Laufzeit je Modul
        ts = sort(zeit[m])
        println(io, "zeit ", rpad(m, 16), " n=$(length(ts)) median=", round(1000 * ts[length(ts) ÷ 2 + 1]; digits = 3),
                " ms summe=", round(sum(ts); digits = 3), " s")
    end
    GC.gc()   # seit 1.6.5: Speicher je Datei freigeben (Speicher je Prozess unter 2 GB)
    return ok, n
end

function main(args)
    paths = Tuple{String,Union{Nothing,String}}[]; k = nothing; verbose = false; strict = true; prot = nothing
    i = 1
    while i <= length(args)
        a = args[i]
        if a == "-k"; k = args[i + 1]; i += 1
        elseif a == "-v"; verbose = true
        elseif a == "--lax"; strict = false
        elseif a == "--protokoll"; prot = args[i + 1]; i += 1
        elseif a == "--erwartet"; append!(ERWARTET, lies_erwartet(args[i + 1], "jl")); i += 1
        else push!(paths, (a, prot)); prot = nothing end
        i += 1
    end
    isempty(paths) && append!(paths, [(faelle_dir(g), nothing) for g in GRUPPEN])
    tot = tot_ok = 0          # alle Dateien (Zeile "Gesamt" auf der Konsole)
    o_n = o_ok = 0; ohne = false; eigen_ok = true
    for (p, pr) in paths
        if pr === nothing                     # Ausgabe auf die Konsole
            ohne = true
            for f in (isdir(p) ? bereiche(p) : [p])
                ok, n = pruefe_datei(stdout, f, k, verbose, strict)
                o_ok += ok; o_n += n
            end
            continue
        end
        isdir(p) && error("--protokoll gilt für eine Datei, nicht für den Ordner $p")
        t0 = time()
        ok, n = try
            open(pr, "w") do io
                r = pruefe_datei(io, p, k, verbose, strict)
                println(io, "Gesamt: $(r[1])/$(r[2])")
                r
            end
        catch e
            open(io -> println(io, "Werkzeugfehler: ", sprint(showerror, e)), pr, "a")
            println("Datei $p: FEHLER (", first(sprint(showerror, e), 300), ")"); flush(stdout)
            eigen_ok = false
            continue
        end
        println("Datei $p: $ok/$n ($(round(Int, time() - t0)) s)"); flush(stdout)
        eigen_ok &= ok == n && n > 0
        tot_ok += ok; tot += n
    end
    tot_ok += o_ok; tot += o_n
    println("Gesamt: $tot_ok/$tot")
    return eigen_ok && (!ohne || (o_ok == o_n && o_n > 0)) ? 0 : 1
end

exit(main(ARGS))
