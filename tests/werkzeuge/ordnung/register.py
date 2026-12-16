#!/usr/bin/env python3
"""Einheitenregister: jede Definition im Quelltext mit Schlüssel (Datei, qualifizierter Name, Signatur).

    register.py erzeugen --repo <repo> --aus <register-ordner> [--zwischen <ordner>]
    register.py check    --repo <repo> --register <register-ordner>

Einheiten (Spalte art): rumpf (Funktion, Methode, Konstruktor, Operator mit Rumpf), konstante (C/C++ #define mit Wert und
const/constexpr-Variablen auf Datei- oder Namensraumebene; Python Großbuchstaben-Zuweisungen auf Modulebene; R oberste
Zuweisungen ohne function; Julia const), dateirest (je Datei eine Zeile: alles außerhalb der übrigen Einheiten).
Parser je Sprache: C/C++ über clang++ -Xclang -ast-dump=json (Namensraum::Struktur::Name, Signatur = Parametertypen;
die Ausgabe wird stückweise aus dem Datenstrom gelesen: Namensräume und Strukturen Kind für Kind, jeder andere Knoten
mit seinem Teilbaum),
Python über ast (Klasse.Methode, Signatur leer), R über Rscript und getParseData (Signatur leer), Julia über
Meta.parseall unter julia.lock (Signatur = Argumentliste der Methode). Kopien des Kerns (r/src, python/src/core,
julia/deps/core; core/sync.py hält sie bytegleich) zählen nicht als eigene Dateien.
Schicht: core/ K außer cabi_* (B), r/src und python/src B, Hüllen H, julia/src/b_<ber>.jl und Julia-Funktionen mit
ccall (Aufruf ccall(…), nicht Namen wie _engine_ccall) B.
Schlüssel doppelt: laufende Nummer #2, #3 … in Zeilenfolge (Spalte nr).
erzeugen schreibt <aus>/einheiten.tsv (datei, name, signatur, nr, art, anfang, ende, schicht) und übernimmt die
Handspalten (bereich, rang, beleg, rolle, bedarf_1, spez, zustand) einer vorhandenen einheiten.tsv über den Schlüssel;
check meldet Handzeilen ohne Nachfolger und Quelldateien ohne Einheit (Ende 1).
Nur Standardbibliothek.
"""
import argparse, ast, collections, glob, json, os, re, subprocess, sys, tempfile

sys.dont_write_bytecode = True
HAND = ("bereich", "rang", "beleg", "rolle", "bedarf_1", "spez", "zustand")
KOPF = ("datei", "name", "signatur", "nr", "art", "anfang", "ende", "schicht") + HAND
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []   # Julia-Sperre (wahlweise)
PY_INC = "/usr/local/include/python3.%d" % sys.version_info[1]
R_INC = "/usr/share/R/include"


# ---------------------------------------------------------------- Dateien und Schichten
def dateien(repo):
    kern = {os.path.basename(p) for p in glob.glob(os.path.join(repo, "core", "*"))}
    out = []
    for p in sorted(glob.glob(os.path.join(repo, "core", "*"))):   # cabi_*.cpp ist die Julia-Bindung (Schicht B)
        if p.endswith((".cpp", ".h", ".c")): out.append(("core/" + os.path.basename(p), "B" if os.path.basename(p).startswith("cabi_") else "K"))
    for p in sorted(glob.glob(os.path.join(repo, "r", "src", "*"))):
        b = os.path.basename(p)
        if b.endswith((".cpp", ".h", ".c")) and b not in kern: out.append(("r/src/" + b, "B"))
    for p in sorted(glob.glob(os.path.join(repo, "python", "src", "*"))):
        b = os.path.basename(p)
        if b.endswith((".cpp", ".h", ".c")): out.append(("python/src/" + b, "B"))
    for p in sorted(glob.glob(os.path.join(repo, "r", "R", "*.R"))): out.append(("r/R/" + os.path.basename(p), "H"))
    for p in sorted(glob.glob(os.path.join(repo, "python", "simlev", "**", "*.py"), recursive=True)):
        out.append((os.path.relpath(p, repo), "H"))
    # Julia: b_<ber>.jl ist Bindung; sonst gilt die Schicht aus core/dateien.tsv (Schicht nach Inhalt, z. B. Prüfzugangsdateien
    # nur mit Bindungen), ohne Zeile dort H
    tab = {}
    p_tab = os.path.join(repo, "core", "dateien.tsv")
    if os.path.exists(p_tab):
        z = open(p_tab, encoding="utf-8").read().split("\n")
        k = z[0].split("\t")
        for l in z[1:]:
            if l:
                f = dict(zip(k, l.split("\t")))
                tab[f["datei"]] = f.get("schicht", "")
    for p in sorted(glob.glob(os.path.join(repo, "julia", "src", "**", "*.jl"), recursive=True)):
        rel = os.path.relpath(p, repo)
        b_ = "B" if re.match(r"b_[a-z]{3}\.jl$", os.path.basename(p)) or tab.get(rel) == "B" else "H"
        out.append((rel, b_))
    return out, kern


def kanon(pfad, repo, kern):
    """Pfad im Repo; Kopien des Kerns auf core/ abbilden; Dateien außerhalb: None."""
    p = os.path.realpath(pfad); r = os.path.realpath(repo)
    if not p.startswith(r + os.sep): return None
    rel = os.path.relpath(p, r); b = os.path.basename(rel)
    if rel.startswith(("r/src/", "python/src/core/", "julia/deps/core/")) and b in kern: return "core/" + b
    return rel


# ---------------------------------------------------------------- C/C++ über clang
def _tus(repo):
    c = lambda *p: os.path.join(repo, *p)
    tus = [(p, ["-I", c("core")]) for p in sorted(glob.glob(c("core", "*.cpp")))]
    for p in sorted(glob.glob(c("r", "src", "*.cpp"))):
        if not os.path.exists(c("core", os.path.basename(p))): tus.append((p, ["-I", c("r", "src"), "-I", R_INC]))
    for p in sorted(glob.glob(c("python", "src", "_ext*.cpp"))): tus.append((p, ["-I", c("python", "src"), "-I", PY_INC]))
    return tus


class Ort:
    """Ortsangaben des clang-JSON: file und line fehlen, wenn sie gleich der zuletzt ausgegebenen sind."""
    def __init__(self): self.f = None; self.z = None
    def lies(self, loc):
        if not isinstance(loc, dict): return None
        if "spellingLoc" in loc:
            self.lies(loc["spellingLoc"]); e = self.lies(loc.get("expansionLoc")); return e
        if "file" in loc: self.f = loc["file"]
        if "line" in loc: self.z = loc["line"]
        return (self.f, self.z) if "offset" in loc or "line" in loc or "file" in loc else None


DEFS = {"FunctionDecl", "CXXMethodDecl", "CXXConstructorDecl", "CXXDestructorDecl", "CXXConversionDecl"}
SCOPES = {"NamespaceDecl", "CXXRecordDecl", "ClassTemplateDecl", "ClassTemplateSpecializationDecl",
          "FunctionTemplateDecl", "LinkageSpecDecl", "ExternCContextDecl", "TranslationUnitDecl"}


def _hat_rumpf(n):
    return any(isinstance(i, dict) and i.get("kind") in ("CompoundStmt", "CXXTryStmt") for i in n.get("inner", []))


def _params(qt):
    # "double (int, const double *) noexcept" -> "int, const double *"
    i = qt.find("("); t = 0
    if i < 0: return ""
    for j in range(i, len(qt)):
        t += {"(": 1, ")": -1}.get(qt[j], 0)
        if t == 0: return qt[i + 1:j]
    return qt[i + 1:]


KANTEN = set()   # (aufrufer-schlüssel ohne nr, gerufener name, gerufene signatur)

# Knoten, deren Kinder einzeln aus dem Datenstrom gelesen werden (Namensräume, Strukturen, Vorlagen von Strukturen);
# jeder andere Knoten wird mit seinem ganzen Teilbaum gelesen. So liegt nie der ganze AST im Speicher.
BEHAELTER = {"TranslationUnitDecl", "NamespaceDecl", "LinkageSpecDecl", "ExternCContextDecl", "CXXRecordDecl",
             "ClassTemplateDecl", "ClassTemplateSpecializationDecl", "ClassTemplatePartialSpecializationDecl"}
_LEER = re.compile(r"[ \t\n\r]*")
_KOPF = re.compile(r'\{[ \t\n\r]*"id"[ \t\n\r]*:[ \t\n\r]*"([^"\\]*)"[ \t\n\r]*,[ \t\n\r]*"kind"[ \t\n\r]*:[ \t\n\r]*"(\w+)"')


class Strom:
    """JSON-Text aus einem Textstrom stückweise lesen: einzelne Werte über json.JSONDecoder.raw_decode; der Puffer
    hält nur den noch nicht gelesenen Rest und wächst nur, solange ein Wert nicht vollständig ist."""
    def __init__(self, fh):
        self.fh = fh; self.buf = ""; self.pos = 0; self.ende = False; self.dec = json.JSONDecoder()

    def mehr(self, n):
        if self.pos: self.buf = self.buf[self.pos:]; self.pos = 0
        s = self.fh.read(n)
        if not s: self.ende = True
        self.buf += s

    def zeichen(self):
        """nächstes Zeichen außer Leerraum (nicht verbraucht)"""
        while True:
            self.pos = _LEER.match(self.buf, self.pos).end()
            if self.pos < len(self.buf): return self.buf[self.pos]
            if self.ende: raise ValueError("clang-JSON endet unerwartet")
            self.mehr(1 << 20)

    def nimm(self, c):
        if self.zeichen() != c: raise ValueError(f"clang-JSON: {c!r} erwartet an Stelle {self.pos}")
        self.pos += 1

    def wert(self):
        self.zeichen(); n = 1 << 20
        while True:
            try:
                v, e = self.dec.raw_decode(self.buf, self.pos)
                if e < len(self.buf) or self.ende:   # ein Wert am Pufferende könnte abgeschnitten sein (Zahl)
                    self.pos = e; return v
            except json.JSONDecodeError:
                if self.ende: raise
            self.mehr(n); n = min(2 * n, 1 << 28)

    def kopf(self):
        """(id, kind) des Objekts an der Leseposition, ohne es zu lesen; None, wenn die Form nicht passt"""
        self.zeichen()
        while len(self.buf) - self.pos < 4096 and not self.ende: self.mehr(1 << 20)
        m = _KOPF.match(self.buf, self.pos)
        return (m.group(1), m.group(2)) if m else None

    def merkmale(self):
        """Merkmale eines Objekts bis zum Schlüssel inner: (dict, inner folgt)"""
        self.nimm("{"); n = {}
        if self.zeichen() == "}": self.pos += 1; return n, False
        while True:
            k = self.wert(); self.nimm(":")
            if k == "inner": return n, True
            n[k] = self.wert(); c = self.zeichen(); self.pos += 1
            if c == "}": return n, False
            if c != ",": raise ValueError(f"clang-JSON: ',' oder '}}' erwartet an Stelle {self.pos - 1}")


def cpp_einheiten(repo, kern, zw):
    ids = {}            # id -> qualifizierter Name (Strukturen, Namensräume)
    gefunden = {}       # (datei, name, sig, anfang) -> (ende, art)
    for tu, inc in _tus(repo):
        cmd = ["clang++", "-std=gnu++17", "-fsyntax-only", "-Xclang", "-ast-dump=json", "-w",
               "-DSIMLEV_FP_CONTRACT_BY_FLAG=1", "-DSLC_THREADS", *inc, tu]
        ort = Ort(); declmap = {}; offen = []

        def knoten(n, scope, im_rumpf, wer):
            """Auswertung eines Knotens ohne seine Kinder; gibt (kind, Namenspfad, Kinder im Rumpf, Aufrufer) zurück"""
            k = n.get("kind"); anf = ort.lies(n.get("loc")); rg = n.get("range") or {}
            b = ort.lies(rg.get("begin")); e = ort.lies(rg.get("end"))
            name = n.get("name", "")
            if k in ("NamespaceDecl", "CXXRecordDecl", "ClassTemplateSpecializationDecl") and name and not n.get("isImplicit"):
                q = scope + [name]; ids[n.get("id")] = q
            else:
                q = scope
            if not im_rumpf and k in DEFS and _hat_rumpf(n) and b and e and b[0]:
                f = kanon(b[0], repo, kern)
                if f:
                    sc = scope
                    if n.get("parentDeclContextId") in ids: sc = ids[n["parentDeclContextId"]]
                    qn = "::".join(sc + [name]); sig = _params(n.get("type", {}).get("qualType", ""))
                    sig = sig.replace(os.path.realpath(repo) + os.sep, "").replace("./", "")
                    key = (f, qn, sig, b[1]); gefunden[key] = (max(gefunden.get(key, (0,))[0], e[1]), "rumpf")
                    wer = (f, qn, sig)
            if k in DEFS | {"FunctionTemplateDecl"} and n.get("id"):   # qualifizierter Name jeder Deklaration (auch std::)
                sc = ids.get(n.get("parentDeclContextId")) or scope
                declmap[n["id"]] = ("::".join(sc + [name]), _params(n.get("type", {}).get("qualType", "")))
            if wer and k == "DeclRefExpr":
                rd = n.get("referencedDecl")
                if isinstance(rd, dict) and rd.get("kind") in DEFS | {"FunctionTemplateDecl"}:
                    offen.append((wer, rd.get("id"), ("?" + rd.get("name", ""), _params(rd.get("type", {}).get("qualType", "")))))
            if wer and k == "MemberExpr" and n.get("referencedMemberDecl"):
                offen.append((wer, n["referencedMemberDecl"], None))
            if not im_rumpf and k == "VarDecl" and b and b[0] and n.get("storageClass") != "extern":
                qt = n.get("type", {}).get("qualType", "")
                if n.get("constexpr") or qt.startswith("const ") or " const" in qt.split("[")[0]:
                    f = kanon(b[0], repo, kern)
                    if f and e: gefunden[(f, "::".join(scope + [name]), "", b[1])] = (e[1], "konstante")
            return k, q, im_rumpf or (k in DEFS), wer

        def kind_art(k, ck, cid, muster):
            """in Vorlagen nur das Muster (erstes Kind der Art), Instanzen nur für die Ortsangaben lesen: (inst, muster)"""
            if k in ("FunctionTemplateDecl", "ClassTemplateDecl") and ck in DEFS | {"CXXRecordDecl", "ClassTemplateSpecializationDecl"}:
                return muster is not None, muster or cid
            return False, muster

        def lauf(n, scope, im_rumpf, wer=None):
            """Knoten mit gelesenem Teilbaum"""
            k, q, tief, wer = knoten(n, scope, im_rumpf, wer)
            muster = None
            for c in n.get("inner", []):
                if isinstance(c, dict):
                    inst, muster = kind_art(k, c.get("kind"), c.get("id"), muster)
                    lauf(c, q, tief or inst, None if inst else wer)

        def strom_lauf(st, scope, im_rumpf, wer=None):
            """Behälterknoten aus dem Datenstrom: Merkmale lesen, Kinder einzeln (Behälter wieder stückweise, sonst ganz)"""
            n, inner = st.merkmale()
            k, q, tief, wer = knoten(n, scope, im_rumpf, wer)
            if not inner: return
            st.nimm("["); muster = None
            if st.zeichen() == "]": st.pos += 1
            else:
                while True:
                    kk = st.kopf()
                    if kk and kk[1] in BEHAELTER:
                        inst, muster = kind_art(k, kk[1], kk[0], muster)
                        strom_lauf(st, q, tief or inst, None if inst else wer)
                    else:
                        c = st.wert()
                        if isinstance(c, dict):
                            inst, muster = kind_art(k, c.get("kind"), c.get("id"), muster)
                            lauf(c, q, tief or inst, None if inst else wer)
                        del c
                    z = st.zeichen(); st.pos += 1
                    if z == "]": break
                    if z != ",": raise ValueError(f"clang-JSON: ',' oder ']' erwartet an Stelle {st.pos - 1}")
            if st.zeichen() != "}": raise ValueError("clang-JSON: Merkmal nach inner")   # inner ist stets das letzte Merkmal
            st.pos += 1

        with tempfile.TemporaryFile(mode="w+", encoding="utf-8", dir=zw) as fehler:
            p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=fehler, text=True)
            try:
                st = Strom(p.stdout); strom_lauf(st, [], False)
                rest = st.buf[st.pos:] + p.stdout.read(); del st
                if rest.strip(): raise ValueError("clang-JSON: Text nach dem Wurzelknoten")
            except ValueError:
                p.stdout.read(); p.wait()
                if p.returncode == 0: raise
            p.wait()
            if p.returncode != 0:
                fehler.seek(0)
                sys.exit(f"clang scheitert an {os.path.relpath(tu, repo)}:\n{fehler.read()[-1500:]}")
        for w, i, ersatz in offen:
            if i in declmap: KANTEN.add(w + declmap[i])
            elif ersatz: KANTEN.add(w + ersatz)     # Deklaration nicht gefunden: nur Name, mit ? markiert
    # Makros mit Wert aus dem Quelltext
    for f, _ in dateien(repo)[0]:
        if not f.endswith((".cpp", ".h", ".c")): continue
        for i, z in enumerate(open(os.path.join(repo, f), encoding="utf-8", errors="replace"), 1):
            m = re.match(r"\s*#\s*define\s+([A-Za-z_][A-Za-z0-9_]*)(\s+\S.*)?$", z)
            if m and m.group(2) and "(" not in m.group(1): gefunden[(f, "#" + m.group(1), "", i)] = (i, "konstante")
    return gefunden


# ---------------------------------------------------------------- Python
def py_einheiten(repo, f):
    t = open(os.path.join(repo, f), encoding="utf-8").read(); tree = ast.parse(t)
    out = {}
    def lauf(knoten, scope):
        for n in knoten:
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
                out[(f, ".".join(scope + [n.name]), "", n.lineno)] = (n.end_lineno, "rumpf")
            elif isinstance(n, ast.ClassDef):
                lauf(n.body, scope + [n.name])
            elif not scope and isinstance(n, (ast.Assign, ast.AnnAssign)):
                ziele = n.targets if isinstance(n, ast.Assign) else [n.target]
                for z in ziele:
                    if isinstance(z, ast.Name) and z.id.lstrip("_").isupper():
                        out[(f, z.id, "", n.lineno)] = (n.end_lineno, "konstante")
    lauf(tree.body, [])
    return out


# ---------------------------------------------------------------- R
R_PARSER = r'''
a <- commandArgs(TRUE)
for (f in a[-1]) {
  e <- parse(f, keep.source = TRUE); pd <- getParseData(e)
  top <- pd[pd$parent == 0 & pd$token == "expr", ]
  for (i in seq_len(nrow(top))) {
    id <- top$id[i]; kids <- pd[pd$parent == id, ]
    ops <- kids$token[kids$token %in% c("LEFT_ASSIGN", "EQ_ASSIGN")]
    if (!length(ops)) next
    lhs <- pd[pd$parent == kids$id[1], ]; nm <- getParseText(pd, kids$id[1])
    rhs <- kids$id[nrow(kids)]; isf <- any(pd$token[pd$parent == rhs] == "FUNCTION")
    cat(f, gsub("`", "", nm), if (isf) "rumpf" else "konstante", top$line1[i], top$line2[i], sep = "\t"); cat("\n")
  }
}
'''


def r_einheiten(repo, files, zw):
    p = os.path.join(zw, "r_parser.R"); open(p, "w").write(R_PARSER)
    r = subprocess.run(["Rscript", p, "-", *[os.path.join(repo, f) for f in files]], capture_output=True, text=True,
                       env=dict(os.environ, LC_ALL="C.UTF-8"))
    if r.returncode: sys.exit("R-Parser:\n" + r.stderr[-1500:])
    out = {}
    for z in r.stdout.splitlines():
        f, nm, art, a, e = z.split("\t"); out[(os.path.relpath(f, repo), nm, "", int(a))] = (int(e), art)
    return out


# ---------------------------------------------------------------- Julia
JL_PARSER = r'''
rein(x) = x isa Expr ? Expr(x.head == :kw ? :(=) : x.head, [rein(y) for y in x.args if !(y isa LineNumberNode)]...) : x
function sig(c)
    c isa Expr && c.head == :where && return sig(c.args[1])
    c isa Expr && c.head == :(::) && length(c.args) == 2 && c.args[1] isa Expr && return sig(c.args[1])
    c isa Expr && c.head == :call || return ""
    pos = String[]; kw = String[]
    for x in c.args[2:end]
        if x isa Expr && x.head == :parameters
            append!(kw, [string(rein(y)) for y in x.args])
        else
            push!(pos, string(rein(x)))
        end
    end
    join(pos, ", ") * (isempty(kw) ? "" : "; " * join(kw, ", "))
end
fname(c) = c isa Expr && c.head in (:where, :(::)) ? fname(c.args[1]) : (c isa Expr && c.head == :call ? string(c.args[1]) : "")
function walk(io, f, ex, scope, line)
    for a in (ex isa Expr ? ex.args : [])
        if a isa LineNumberNode; line = a.line; continue; end
        a isa Expr || continue
        if a.head == :module
            walk(io, f, a.args[3], vcat(scope, string(a.args[2])), line)
        elseif a.head in (:function, :macro) || (a.head == :(=) && a.args[1] isa Expr && a.args[1].head in (:call, :where) && fname(a.args[1]) != "")
            c = a.args[1]; n = a.head == :macro ? "@" * fname(c) : fname(c)
            e = line; for x in a.args; x isa Expr && for y in x.args; y isa LineNumberNode && (e = max(e, y.line)); end; end
            println(io, f, "\t", join(vcat(scope, n), "."), "\t", replace(sig(c), r"[\t\n]" => " "), "\trumpf\t", line)
        elseif a.head == :const
            b = a.args[1]; n = b isa Expr && b.head == :(=) ? string(b.args[1] isa Expr ? b.args[1].args[1] : b.args[1]) : string(b)
            println(io, f, "\t", join(vcat(scope, n), "."), "\t\tkonstante\t", line)
        elseif a.head in (:macrocall, :block, :toplevel)
            walk(io, f, a, scope, line)
        end
    end
end
# include innerhalb eines module-Blocks: die eingebundene Datei erbt den Modulpfad (ohne das Paketmodul SimLev)
function incs(f, ex, scope, out)
    for a in (ex isa Expr ? ex.args : [])
        a isa Expr || continue
        if a.head == :module
            incs(f, a.args[3], vcat(scope, string(a.args[2])), out)
        elseif a.head == :call && a.args[1] == :include && length(a.args) == 2 && a.args[2] isa String
            push!(out, (normpath(joinpath(dirname(f), a.args[2])), scope))
        elseif a.head in (:macrocall, :block, :toplevel)
            incs(f, a, scope, out)
        end
    end
end
cd(ARGS[1])
exs = Dict(f => Meta.parseall(read(f, String); filename = f) for f in ARGS[2:end])
stellen = Dict{String, Vector{Tuple{String, Vector{String}}}}()
for f in ARGS[2:end]; o = Tuple{String, Vector{String}}[]; incs(f, exs[f], String[], o); stellen[f] = o; end
pre = Dict{String, Vector{String}}()
for _ in 1:20, f in ARGS[2:end], (g, sc) in stellen[f]
    p = vcat(get(pre, f, String[]), sc)
    !isempty(p) && p[1] == "SimLev" && (p = p[2:end])
    haskey(exs, g) && (pre[g] = p)
end
for f in ARGS[2:end]
    walk(stdout, f, exs[f], get(pre, f, String[]), 0)
end
# genaue Enden über JuliaSyntax: je Anfangszeile eines Definitionsknotens (auch Docstring, Makroaufruf) die letzte Zeile
const JS = Base.JuliaSyntax
function spans(io, f, n)
    k = string(JS.kind(n))
    if k in ("toplevel", "module", "block")
        JS.children(n) === nothing || for c in JS.children(n); spans(io, f, c); end
        return
    end
    if k in ("doc", "function", "macro", "const", "=", "macrocall")
        a, _ = JS.source_location(n); e, _ = JS.source_location(JS.sourcefile(n), last(JS.byte_range(n)))
        println(io, "SPAN\t", f, "\t", a, "\t", e)
        k in ("macrocall", "doc") && JS.children(n) !== nothing && for c in JS.children(n); spans(io, f, c); end
    end
end
for f in ARGS[2:end]
    spans(stdout, f, JS.parseall(JS.SyntaxNode, read(f, String); filename = f, ignore_warnings = true))
end
'''


def jl_einheiten(repo, files, zw):
    p = os.path.join(zw, "jl_parser.jl"); open(p, "w").write(JL_PARSER)
    r = subprocess.run([*SPERRE_JL, JULIA, "--startup-file=no", p, os.path.realpath(repo),
                        *files], capture_output=True, text=True,
                       env=dict(os.environ, LC_ALL="C.UTF-8", JULIA_PKG_OFFLINE="true"))
    if r.returncode: sys.exit("Julia-Parser:\n" + r.stderr[-1500:])
    zeilen = collections.defaultdict(list); span = {}
    for z in r.stdout.splitlines():
        if z.startswith("SPAN\t"):
            _, f, a, e = z.split("\t"); span[(f, int(a))] = max(span.get((f, int(a)), 0), int(e)); continue
        f, nm, sg, art, a = z.split("\t"); zeilen[f].append((int(a), nm, sg, art))
    out = {}
    for f, L in zeilen.items():          # Ende: genau aus JuliaSyntax; sonst Zeile vor dem nächsten Eintrag bzw. Dateiende
        L.sort(); n = sum(1 for _ in open(os.path.join(repo, f), encoding="utf-8"))
        for i, (a, nm, sg, art) in enumerate(L):
            e = span.get((f, a)) or ((L[i + 1][0] - 1) if i + 1 < len(L) else n)
            out[(f, nm, sg, a)] = (max(a, e), art)
    return out


# ---------------------------------------------------------------- zusammenführen
def erzeugen(a):
    os.makedirs(a.aus, exist_ok=True); zw = a.zwischen or os.path.join(a.aus, "zwischen"); os.makedirs(zw, exist_ok=True)
    liste, kern = dateien(a.repo); schicht = dict(liste)
    E = {}
    E.update(cpp_einheiten(a.repo, kern, zw))
    for f, _ in liste:
        if f.endswith(".py"): E.update(py_einheiten(a.repo, f))
    E.update(r_einheiten(a.repo, [f for f, _ in liste if f.endswith(".R")], zw))
    E.update(jl_einheiten(a.repo, [f for f, _ in liste if f.endswith(".jl")], zw))
    for f, _ in liste: E[(f, "<dateirest>", "", 0)] = (0, "dateirest")
    # laufende Nummer bei gleichem Schlüssel
    zahl = collections.Counter(); zeilen = []
    for (f, nm, sg, anf), (ende, art) in sorted(E.items(), key=lambda x: (x[0][0], x[0][3], x[0][1], x[0][2])):
        if f not in schicht: continue
        zahl[(f, nm, sg)] += 1
        sch = schicht[f]
        if f.endswith(".jl") and art == "rumpf" and re.search(r"(?<![\w.])ccall\(", "\n".join(text_von(a.repo, f)[anf - 1:ende])): sch = "B"
        zeilen.append({"datei": f, "name": nm, "signatur": sg, "nr": str(zahl[(f, nm, sg)]), "art": art,
                       "anfang": str(anf), "ende": str(ende), "schicht": sch})
    alt = {}
    p = os.path.join(a.aus, "einheiten.tsv")
    if os.path.exists(p):
        for z in lese_tsv(p): alt[(z["datei"], z["name"], z["signatur"], z["nr"])] = z
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(KOPF) + "\n")
        for z in zeilen:
            h = alt.get((z["datei"], z["name"], z["signatur"], z["nr"]), {})
            fh.write("\t".join([z[k] for k in KOPF[:8]] + [h.get(k, "") for k in HAND]) + "\n")
    with open(os.path.join(a.aus, "kanten_kern.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\tname\tsignatur\truft_name\truft_signatur\n")
        for k in sorted(KANTEN): fh.write("\t".join(k) + "\n")
    print(len(KANTEN), "Aufrufkanten C/C++ (Name und Signatur des Gerufenen)")
    c = collections.Counter((z["schicht"], z["art"]) for z in zeilen)
    print(f"{len(zeilen)} Einheiten in {len(liste)} Dateien:", ", ".join(f"{s}/{r} {n}" for (s, r), n in sorted(c.items())))
    print("Schlüssel mit laufender Nummer > 1:", sum(1 for z in zeilen if z["nr"] != "1"))
    return 0


_TEXTE = {}


def text_von(repo, f):
    if f not in _TEXTE: _TEXTE[f] = open(os.path.join(repo, f), encoding="utf-8").read().split("\n")
    return _TEXTE[f]


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def check(a):
    liste, _ = dateien(a.repo); reg = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    mit = {z["datei"] for z in reg if z["art"] != "dateirest"}; fehler = 0
    for f, _ in liste:
        if f not in mit: print("Datei ohne Einheit außer Dateirest:", f)
    for z in reg:
        if any(z.get(k) for k in HAND) and not os.path.exists(os.path.join(a.repo, z["datei"])):
            print("Handzeile ohne Datei:", z["datei"], z["name"]); fehler += 1
    return 1 if fehler else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    e = sp.add_parser("erzeugen"); e.add_argument("--repo", required=True); e.add_argument("--aus", required=True)
    e.add_argument("--zwischen")
    c = sp.add_parser("check"); c.add_argument("--repo", required=True); c.add_argument("--register", required=True)
    a = ap.parse_args()
    return erzeugen(a) if a.cmd == "erzeugen" else check(a)


if __name__ == "__main__":
    sys.exit(main())
