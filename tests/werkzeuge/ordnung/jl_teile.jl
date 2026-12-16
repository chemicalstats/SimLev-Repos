# Oberste Anweisungen einer Julia-Datei für das Zerlegen nach Bereich (je Zeile ein Eintrag, Felder durch Tab):
#   EINTRAG <art> <anfang> <ende> <definiert> <ladezeit> <alle>
#   MODUL <name> <anfang> <ende> <rumpf_anfang> <rumpf_ende>
# definiert: neu gebundene Namen (Funktion, Konstante, Typ, Makro @x); ladezeit: Bezeichner, die beim Laden ausgewertet
# werden (Typen in Signaturen und Feldern, rechte Seite von const, Makronamen, sonstige Anweisungen ganz); alle: alle
# Bezeichner. Bei a.b nur a. Listen durch Komma.
const JS = Base.JuliaSyntax
kind(n) = string(JS.kind(n))
kids(n) = (c = JS.children(n); c === nothing ? JS.SyntaxNode[] : c)
zeilen(n) = (JS.source_location(n)[1], JS.source_location(JS.sourcefile(n), last(JS.byte_range(n)))[1])
txt(n) = JS.sourcetext(n)

function ids!(out, n)
    k = kind(n)
    if k == "Identifier"; push!(out, txt(n)); return out; end
    if k == "MacroName" || k == "macro_name"; push!(out, "@" * txt(n)); return out; end
    if k == "."; isempty(kids(n)) || ids!(out, kids(n)[1]); return out; end
    if k == "quote" || k == "inert"; return out; end
    for c in kids(n); ids!(out, c); end
    out
end
ids(n) = ids!(String[], n)

# Signatur: Typen der Argumente (nach ::), where-Schranken, Rückgabetyp; keine Standardwerte
function sigtypen!(out, n)
    k = kind(n)
    if k == "::"
        c = kids(n); ids!(out, c[end])
    elseif k == "where"
        c = kids(n); sigtypen!(out, c[1]); for x in c[2:end]; ids!(out, x); end
    elseif k == "=" || k == "kw"
        c = kids(n); sigtypen!(out, c[1])          # Standardwert erst beim Aufruf
    elseif k == "call"
        c = kids(n); f = c[1]
        kind(f) == "." && !isempty(kids(f)) && ids!(out, kids(f)[1])     # Base.show: Base
        kind(f) == "curly" && ids!(out, f)
        for x in c[2:end]; sigtypen!(out, x); end
    elseif k in ("parameters", "tuple", "...", "curly")
        for x in kids(n); sigtypen!(out, x); end
    end
    out
end

fname(c) = (k = kind(c); k in ("where", "::") ? fname(kids(c)[1]) : k == "call" ? txt(kids(c)[1]) : "")

function eintrag(n)
    k = kind(n); c = kids(n)
    if k == "doc"; return eintrag(c[2]); end
    if k == "macrocall"
        m = txt(c[1]); inner = [x for x in c[2:end] if kind(x) in ("struct", "function", "const", "=", "abstract", "macro")]
        if length(inner) == 1
            a, d, l, al = eintrag(inner[1]); return (a, d, vcat(l, ["@" * lstrip(m, '@')]), al)
        end
        return ("macrocall", String[], ids(n), ids(n))
    end
    if k == "function" || k == "macro"
        s = c[1]; nm = fname(s)
        d = k == "macro" ? ["@" * nm] : (occursin('.', nm) ? String[] : [nm])
        return (k, d, sigtypen!(String[], s), ids(n))
    end
    if k == "=" && kind(c[1]) in ("call", "where", "::") && fname(c[1]) != ""
        nm = fname(c[1]); return ("function", occursin('.', nm) ? String[] : [nm], sigtypen!(String[], c[1]), ids(n))
    end
    if k == "const"
        z = c[1]; zk = kind(z)
        lhs = zk == "=" ? kids(z)[1] : z
        nm = kind(lhs) == "::" ? txt(kids(lhs)[1]) : txt(lhs)
        return ("const", [nm], zk == "=" ? ids(kids(z)[2]) : String[], ids(n))
    end
    if k == "struct"
        kopf = c[1]; nm = kind(kopf) == "<:" ? kids(kopf)[1] : kopf
        nm = kind(nm) == "curly" ? kids(nm)[1] : nm
        l = String[]
        kind(kopf) == "<:" && ids!(l, kids(kopf)[2])
        for f in kids(c[2])
            kind(f) == "::" && ids!(l, kids(f)[end])
            kind(f) in ("function", "=") && append!(l, eintrag(f)[3])
        end
        return ("struct", [txt(nm)], l, ids(n))
    end
    if k == "abstract"
        kopf = c[1]; nm = kind(kopf) == "<:" ? kids(kopf)[1] : kopf
        return ("abstract", [txt(kind(nm) == "curly" ? kids(nm)[1] : nm)], ids(n), ids(n))
    end
    if k == "call" && kind(c[1]) == "Identifier" && txt(c[1]) == "include" && kind(c[2]) == "string"
        return ("include", String[], String[], [txt(c[2])])
    end
    if k in ("using", "import", "export", "public"); return (k, String[], String[], String[]); end
    if k == "string"; return ("string", String[], String[], String[]); end
    (k, String[], ids(n), ids(n))
end

j(v) = join(unique(v), ",")
function oben(io, n)
    for c in kids(n)
        if kind(c) == "module"
            a, e = zeilen(c); b = kids(c)[end]; ba, be = zeilen(b)
            println(io, "MODUL\t", txt(kids(c)[1]), "\t", a, "\t", e, "\t", ba, "\t", be)
            oben(io, b)
        else
            a, e = zeilen(c); art, d, l, al = eintrag(c)
            println(io, "EINTRAG\t", art, "\t", a, "\t", e, "\t", j(d), "\t", j(l), "\t", j(al))
        end
    end
end
for f in ARGS
    println("DATEI\t", f)
    oben(stdout, JS.parseall(JS.SyntaxNode, read(f, String); filename = f, ignore_warnings = true))
end
