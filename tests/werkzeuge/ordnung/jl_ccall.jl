# ccall-Stellen und Aufrufe SLib.<f>(…) in Julia-Dateien mit Byte-Bereichen (1-basiert, inklusiv; für bindung_jl.py):
#   CCALL <datei> <anfang> <ende> <symbol> <bib> <rt_a> <rt_e> <ty_a> <ty_e> <arg_a:arg_e,...>
#   BAUFRUF <datei> <anfang> <ende> <SLib.f bzw. SimLev.SLib.f> <arg_a:arg_e,...>
const JS = Base.JuliaSyntax
kind(n) = string(JS.kind(n))
kids(n) = (c = JS.children(n); c === nothing ? JS.SyntaxNode[] : c)
br(n) = JS.byte_range(n)
function suche(n, f, out)
    if kind(n) == "call"
        c = kids(n)
        if !isempty(c) && kind(c[1]) == "Identifier" && JS.sourcetext(c[1]) == "ccall"
            ziel = c[2]; sym = ""; bib = ""
            if kind(ziel) == "tuple"
                z = kids(ziel); sym = JS.sourcetext(z[1]); bib = JS.sourcetext(z[2])
            else
                sym = JS.sourcetext(ziel)
            end
            args = join(("$(first(br(a))):$(last(br(a)))" for a in c[5:end]), ",")
            println(join(["CCALL", f, first(br(n)), last(br(n)), sym, bib, first(br(c[3])), last(br(c[3])),
                          first(br(c[4])), last(br(c[4])), args], "\t"))
        end
    end
    if kind(n) == "call"
        c = kids(n)
        if !isempty(c) && kind(c[1]) == "."
            t = JS.sourcetext(c[1])
            if startswith(t, "SLib.") || startswith(t, "SimLev.SLib.")
                args = join(("$(first(br(a))):$(last(br(a)))" for a in c[2:end]), ",")
                println(join(["BAUFRUF", f, first(br(n)), last(br(n)), t, args], "\t"))
            end
        end
    end
    for k in kids(n); suche(k, f, out); end
end
for f in ARGS
    t = read(f, String)
    b = JS.parseall(JS.SyntaxNode, t; filename = f, ignore_warnings = true)
    suche(b, f, nothing)
end
