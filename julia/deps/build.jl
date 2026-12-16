# julia/deps/build.jl – baut die Bibliothek slc (SimLev core) und die C-ABI-Hülle der
# geteilten Kerne mit dem System-Compiler (C++) in eine Bibliothek.
#
# Läuft bei Pkg.build("SimLev") bzw. Pkg.build() im Projekt und bei Pkg.add. Quellen sind die
# Kopien in deps/core/ der kanonischen Dateien in core/ (core/sync.py): slc*.{cpp,h}, die
# geteilten Kerne slk_iho_core.h und slk_*.h und ihre C-ABI-Hülle cabi_*.cpp; welche Dateien
# übersetzt werden, steht in der Bau-Tabelle deps/core/dateien.tsv (Kopie von core/dateien.tsv: Kerndateien
# .cpp mit Zielspalte ziel_jl, erst die Bibliothek nach Namen, dann die Bindung); seit 1.6.0
# alles C++ (bis 1.5.2 slc in C99). Compiler aus ENV["SIMLEV_CXX"] (darf Optionen enthalten), sonst
# c++, g++, clang++. Gleiche Gleitkomma-Schalter für alle Dateien wie R (r/src/Makevars) und
# Python (python/setup.py): -std=gnu++17 -O2 -ffp-contract=off -fno-fast-math mit
# SIMLEV_FP_CONTRACT_BY_FLAG (core/slk_iho_core.h: kein Zusammenziehen zu fma, kein -ffast-math);
# außer unter Windows mit Threads (-DSLC_THREADS -pthread) für die parallelen Starts des
# MS-GARCH-Fits, beim Binden ebenfalls -pthread. Die öffentliche Schnittstelle (slc*.h,
# cabi_*.cpp) hat C-Bindung (extern "C"); die ccall-Namen sind unverändert.
# Ergebnis: deps/usr/lib/libslc.<dlext> und deps/deps.jl (const LIBSLC).
# Geprüft nur unter Linux x86-64; unter macOS und Windows ist ein C++-Compiler nötig.
const dlext = Base.Libc.Libdl.dlext   # ohne Paketabhängigkeit (Libdl ist keine Abhängigkeit von SimLev)

const DEPS = @__DIR__
const SRC = joinpath(DEPS, "core")
const LIBDIR = joinpath(DEPS, "usr", "lib")
# alle Quellen (Bibliothek slc und C-ABI-Hülle der geteilten Kerne), Schalter wie python/setup.py
const CXXFLAGS = ["-std=gnu++17", "-O2", "-fPIC", "-ffp-contract=off", "-fno-fast-math",
                  "-DSIMLEV_FP_CONTRACT_BY_FLAG=1"]
const THREAD_FLAGS = Sys.iswindows() ? String[] : ["-DSLC_THREADS", "-pthread"]

# Quellen aus der Bau-Tabelle: Kerndateien .cpp mit ziel_jl, Bibliothek (bauart bib) nach Namen, danach Bindungen
function quellen()
    p = joinpath(SRC, "dateien.tsv")
    isfile(p) || error("SimLev: $p fehlt (core/sync.py --write ausführen)")
    zeilen = filter(!isempty, split(read(p, String), '\n'))
    kopf = split(zeilen[1], '\t')
    sp(n) = something(findfirst(==(n), kopf), 0)
    d, b, j = sp("datei"), sp("bauart"), sp("ziel_jl")
    (d > 0 && b > 0 && j > 0) || error("SimLev: $p ohne Spalten datei, bauart, ziel_jl")
    tab = [split(z, '\t') for z in zeilen[2:end]]
    wahl(art) = sort([basename(z[d]) for z in tab if startswith(z[d], "core/") && endswith(z[d], ".cpp") &&
                      z[j] == "1" && z[b] == art])
    return [wahl("bib"); wahl("bindung")]
end

function find_compiler(var, names, what)
    cc = strip(get(ENV, var, ""))
    isempty(cc) || return Base.shell_split(cc)
    for c in names
        Sys.which(c) === nothing || return [c]
    end
    error("SimLev: kein $what gefunden (ENV[\"$var\"] setzen oder $(join(names, "/")) installieren)")
end
find_cxx() = find_compiler("SIMLEV_CXX", ("c++", "g++", "clang++"), "C++-Compiler")

# Seit 1.6.1: Sprünge nicht über 32-Byte-Grenzen legen (GNU as; Intel-JCC-Erratum, sonst schwankt die Laufzeit
# der Kerne je nach Lage im Code um bis zu 30 %). Ändert nur die Auffüllung, nicht die Befehle; nur wenn der
# Assembler die Option kennt (wie python/setup.py).
const LAYOUT_FLAG = "-Wa,-mbranches-within-32B-boundaries"
function layout_flags(cxx)
    ok = mktempdir() do d
        src = joinpath(d, "probe.cpp")
        write(src, "int simlev_probe() { return 0; }\n")
        success(pipeline(Cmd([cxx..., LAYOUT_FLAG, "-Werror", "-c", src, "-o", joinpath(d, "probe.o")]);
                         stdout = devnull, stderr = devnull))
    end
    return ok ? [LAYOUT_FLAG] : String[]
end

function build()
    isempty(strip(get(ENV, "SIMLEV_CC", ""))) ||
        @warn "SimLev: SIMLEV_CC wird seit 1.6.0 nicht mehr gelesen (alle Quellen C++); den Compiler wählt SIMLEV_CXX"
    cxx = find_cxx()
    lay = layout_flags(cxx)
    srcs = [joinpath(SRC, f) for f in quellen()]
    isempty(srcs) && error("SimLev: keine Quellen in deps/core/dateien.tsv (core/sync.py --write ausführen)")
    for s in srcs
        isfile(s) || error("SimLev: $s fehlt (core/sync.py --write ausführen)")
    end
    mkpath(LIBDIR)
    lib = joinpath(LIBDIR, "libslc." * dlext)
    tmp = lib * ".neu"
    mktempdir() do dir
        @info "SimLev: übersetze $(length(srcs)) Quellen" cmd = Cmd([cxx..., CXXFLAGS..., lay..., THREAD_FLAGS..., "-c"])
        # seit 1.6.3 mehrere Übersetzer gleichzeitig (bis 1.6.2 nacheinander); Befehle und Bindereihenfolge wie bisher
        objs = [joinpath(dir, splitext(basename(s))[1] * ".o") for s in srcs]
        par = clamp(Sys.CPU_THREADS, 1, 8)
        for k in 1:par:length(srcs)
            ps = [run(Cmd([cxx..., CXXFLAGS..., lay..., THREAD_FLAGS..., "-c", srcs[i], "-o", objs[i]]); wait = false)
                  for i in k:min(k + par - 1, length(srcs))]
            foreach(wait, ps)
            for q in ps
                success(q) || error("SimLev: Übersetzen fehlgeschlagen: $(q.cmd)")
            end
        end
        cmd = Cmd([cxx..., "-shared", objs..., THREAD_FLAGS..., "-lm", "-o", tmp])
        @info "SimLev: baue die Bibliothek slc mit den geteilten Kernen" cmd
        run(cmd)
    end
    mv(tmp, lib; force = true)
    open(joinpath(DEPS, "deps.jl"), "w") do io
        println(io, "# erzeugt von deps/build.jl – nicht von Hand ändern")
        println(io, "const LIBSLC = ", repr(lib))
    end
    @info "SimLev: Bibliothek gebaut" lib
end

build()
