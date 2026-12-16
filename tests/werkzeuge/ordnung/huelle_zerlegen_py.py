#!/usr/bin/env python3
"""Zerlegt Python-Hüllenmodule nach Bereich oder benennt sie um (Schrittart huelle_zerlegen) und führt alle Verweise nach.

    huelle_zerlegen_py.py --repo <repo> --register <ordner> --plan <plan.tsv> --datei python/simlev/<alt>.py [...]
                          [--schritt <text>] [--probe]

Plan: TSV alt, bereich, neu (je Bereich des alten Moduls der neue Pfad; ein Ziel = Umbenennung). Mehrere --datei werden
gemeinsam zerlegt (z. B. ein Modul und die Module, die es durchreicht). Erst wird alles bestimmt, dann geschrieben.

Teile: Kopf (Docstring, Importe, `__all__`) in jedem Teil, je Teil nur die dort genutzten Importe und die eigenen Namen in
`__all__`; Funktionen und Konstanten in den Teil ihres Bereichs (register/einheiten.tsv), mit den vorangehenden Kommentar-
und Leerzeilen. Eine Klasse ist eine Einheit: Bereich ihrer Methoden, bei mehreren der des Konstruktors (`__init__`, sonst
`__new__`), sonst der häufigste; ohne Methoden der Bereich, dessen Einheiten der Datei sie am häufigsten nennen. Eine
Einheit, die Modulzustand schreibt (`global`, `globals()[…] =`), liegt beim Zustand; Leser in anderen Teilen: Abbruch.
Späte Importe in jeden Teil, der ihre Namen nutzt; Importe ohne Nutzer im Modul (Durchreichen, auch `import *`) und
`__all__ +=` entfallen, Importierende holen beim Ursprung. Übrige Modulanweisungen in den Teil der Klasse bzw. Funktion,
deren Attribut sie setzen, sonst in den Teil der genannten Namen (mehrere: Hauptteil, der mit den meisten Einheiten).
`quiet_fp(globals(), …)` je Teil mit dessen Namen und den eingebundenen Namen, die er nutzt; eingehüllt durchgereichte
Namen holen Importierende bei diesem Teil. Namen aus Geschwisterteilen: auf Modulebene gebraucht → Import nach dem Kopf;
nur in Rümpfen oder nicht ausgewerteten Annotationen → Import am Dateiende.

Nachgeführt in allen .py-Dateien des Repos (AST): `from <alt> import …` je Name zum Teil, der ihn bindet (Durchreichen:
Ursprung, auch umbenannt); Modulimporte (`from . import <alt>`, `import simlev.<alt>`, `importlib.import_module`) mit
ihren Attributzugriffen im Gültigkeitsbereich, bei mehreren Teilen je Teil ein Name (<alias>_<ber>), Importe in
Funktionen nur mit den dort genutzten Teilen; Zugriffsfunktionen `def F(): from . import <alt>; return <alt>` je Teil
(F_<ber>); `_ext("<alt>", name)`; `simlev.<alt>.x` über einen Paketnamen; `_LAZY` und `_LAZY_SUBMODULES` in
simlev/__init__.py. In Textdateien (Fallcode der Generatoren, Werkzeuge, Doku, C-Hüllen): `from simlev.<alt> import`,
`simlev.<alt>.x`, Modulaliase (mehrere Teile: `namensraum(...)` aus tests/lib, Fallcode mit Julia geteilt), bei
Umbenennung auch der bloße Modulpfad; übrige Fundstellen werden gemeldet. Außerdem Bau-Tabelle (Kopien über
core/sync.py), register/fest.tsv (Einheit mit dem Bereich ihres Teils) und register/umbenennung.tsv. Nur
Standardbibliothek.
"""
import argparse, ast, collections, os, re, subprocess, sys

sys.dont_write_bytecode = True
BREITE = 118
NAME_VON = {}       # Name im alten Modul → Name am Ursprung (Durchreichen mit `as`), je Schritt gesetzt
BLOSS_ERLAUBT = None  # Modulname: bloße Nutzung des Moduls erlaubt, wenn alle Attribute dort bleiben (Schrittart pruefzugang)
PAKETNAMEN = ("bootstrap", "param_search", "backcast")   # auch Funktionsnamen des Pakets: `from simlev import X` ist die Funktion


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return k, [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def schreibe_tsv(p, k, zeilen):
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(k) + "\n")
        for z in zeilen: fh.write("\t".join(z.get(x, "") for x in k) + "\n")


def fehler(*t): sys.exit("Abbruch: " + " ".join(str(x) for x in t))


def anfang(n): return min([n.lineno] + [d.lineno for d in getattr(n, "decorator_list", [])])


def ziel_namen(n):
    """Namen, die eine Anweisung auf Modulebene bindet (auch in if/try auf Modulebene)."""
    if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)): return [n.name]
    if isinstance(n, (ast.Import, ast.ImportFrom)): return import_namen(n)
    if isinstance(n, (ast.If, ast.Try, ast.With, ast.For, ast.While)):
        out = []
        for f in ("body", "orelse", "finalbody", "handlers"):
            for s in getattr(n, f, []):
                out += ziel_namen(s) if not isinstance(s, ast.ExceptHandler) else [x for t in s.body for x in ziel_namen(t)]
        return out
    out = []
    ts = n.targets if isinstance(n, ast.Assign) else [n.target] if isinstance(n, (ast.AnnAssign, ast.AugAssign)) else []
    for t in ts:
        if isinstance(t, (ast.Name, ast.Tuple, ast.List, ast.Starred)):
            for x in ast.walk(t):
                if isinstance(x, ast.Name): out.append(x.id)
    return out


def import_namen(n): return [(a.asname or a.name).split(".")[0] for a in n.names if a.name != "*"]


ZUKUNFT_ANNOT = [False]     # from __future__ import annotations: Annotationen werden nicht ausgewertet


class Nutzung(ast.NodeVisitor):
    """Geladene Namen: auf Modulebene (auch Klassenrumpf, Dekoratoren, Standardwerte) und in Funktionsrümpfen;
    nicht ausgewertete Annotationen (__future__) zählen wie Rümpfe (später Import genügt)."""
    def __init__(self): self.modul, self.rumpf, self.tiefe = set(), set(), 0
    def visit_Name(self, n):
        if isinstance(n.ctx, ast.Load): (self.rumpf if self.tiefe else self.modul).add(n.id)
    def _anno(self, a):
        if a is None: return
        if ZUKUNFT_ANNOT[0]: self.tiefe += 1; self.visit(a); self.tiefe -= 1
        else: self.visit(a)
    def visit_arguments(self, a):
        for x in a.posonlyargs + a.args + a.kwonlyargs + [y for y in (a.vararg, a.kwarg) if y]: self._anno(x.annotation)
        for x in a.defaults + [k for k in a.kw_defaults if k]: self.visit(x)
    def visit_AnnAssign(self, n):
        self._anno(n.annotation); self.visit(n.target)
        if n.value: self.visit(n.value)
    def _fun(self, n):
        for d in n.decorator_list: self.visit(d)
        self.visit(n.args)
        self._anno(n.returns)
        self.tiefe += 1
        for s in n.body: self.visit(s)
        self.tiefe -= 1
    visit_FunctionDef = visit_AsyncFunctionDef = _fun
    def visit_Lambda(self, n):
        self.visit(n.args); self.tiefe += 1; self.visit(n.body); self.tiefe -= 1


def nutzung(nodes):
    v = Nutzung()
    for n in nodes: v.visit(n)
    return v.modul, v.rumpf


def ist_quiet(n):
    return (isinstance(n, ast.Expr) and isinstance(n.value, ast.Call) and isinstance(n.value.func, ast.Name)
            and n.value.func.id == "quiet_fp")


def quiet_liste(call, alle):
    def ev(e):
        if isinstance(e, ast.Name) and e.id == "__all__": return list(alle)
        if isinstance(e, ast.Call) and isinstance(e.func, ast.Name) and e.func.id in ("list", "tuple") and len(e.args) == 1: return ev(e.args[0])
        if isinstance(e, (ast.List, ast.Tuple)): return [x.value for x in e.elts]
        if isinstance(e, ast.BinOp) and isinstance(e.op, ast.Add): return ev(e.left) + ev(e.right)
        fehler("quiet_fp-Liste nicht lesbar:", ast.dump(e)[:200])
    return ev(call.args[1])


def modname(p): return os.path.basename(p)[:-3]


def kopf_all(p):
    for n in ast.parse(open(p, encoding="utf-8").read()).body:
        if isinstance(n, ast.Assign) and ziel_namen(n) == ["__all__"]: return [e.value for e in n.value.elts]
    fehler("kein __all__ in", p)


def umbrechen(kopf, teile, schluss, ein=""):
    """ein + kopf + Teile mit ", " + schluss; zu lang: Teile eingerückt auf Folgezeilen (bei `from` in Klammern)."""
    s = ein + kopf + ", ".join(teile) + schluss
    if len(s) <= BREITE: return [s]
    klammer = not kopf.endswith(("[", "("))
    out, cur = [ein + kopf + ("(" if klammer else "")], ein + "    "
    for i, t in enumerate(teile):
        tok = t + ("," if i < len(teile) - 1 else "")
        if cur.strip() and len(cur) + len(tok) > BREITE: out.append(cur.rstrip()); cur = ein + "    "
        cur += tok + " "
    out.append(cur.rstrip()); out.append(ein + (")" if klammer else "") + schluss)
    return out


def from_zeilen(punkte, mod, namen, ein="", noqa=""):
    z = umbrechen(f"from {punkte}{mod} import ", namen, "", ein)
    if noqa: z[0] += "  # noqa: " + noqa
    return z


# ---------------------------------------------------------------------------------------------------------------- Zerlegen
def zerlege(repo, E, d, ziel):
    src = open(os.path.join(repo, d), encoding="utf-8").read()
    z = src.split("\n")
    if z and z[-1] == "": z = z[:-1]
    stm = ast.parse(src).body
    ZUKUNFT_ANNOT[0] = any(isinstance(n, ast.ImportFrom) and n.module == "__future__" and any(a.name == "annotations" for a in n.names) for n in stm)
    # Bereiche der Einheiten
    fun = collections.defaultdict(set); meth = collections.defaultdict(list)
    for x in E:
        if x["datei"] != d or x["art"] not in ("rumpf", "konstante"): continue
        if "." in x["name"]: meth[x["name"].split(".")[0]].append((x["name"].split(".", 1)[1], x["bereich"]))
        else: fun[x["name"]].add(x["bereich"])
    ber, notiz = {}, []
    for k, v in fun.items():
        if len(v) > 1: fehler(d, k, "mit mehreren Bereichen", sorted(v))
        ber[k] = next(iter(v))
    klassen = [n for n in stm if isinstance(n, ast.ClassDef)]
    for c in klassen:
        m = meth.get(c.name, [])
        if c.name in ber: continue
        bs = collections.Counter(b for _, b in m)
        if len(bs) == 1: ber[c.name] = next(iter(bs))
        elif len(bs) > 1:
            k = dict(m).get("__init__") or dict(m).get("__new__")
            ber[c.name] = k or bs.most_common(1)[0][0]
            notiz.append(f"Klasse {c.name}: Methoden in {dict(bs)} → {ber[c.name]}" + (" (Konstruktor)" if k else " (häufigster)"))
    # Klassen ohne Methoden: Bereich der Einheiten, die sie am häufigsten nennen
    for c in klassen:
        if c.name in ber: continue
        cnt = collections.Counter()
        for n in stm:
            nm = ziel_namen(n)
            if c.name in nm: continue
            if any(isinstance(x, ast.Name) and x.id == c.name for x in ast.walk(n)):
                for b in {ber[x] for x in nm if x in ber}: cnt[b] += 1
        if not cnt: fehler(d, "Klasse", c.name, "ohne Methoden und ohne Nutzer in der Datei")
        top = cnt.most_common()
        if len(top) > 1 and top[0][1] == top[1][1]: fehler(d, "Klasse", c.name, "Gleichstand", top)
        ber[c.name] = top[0][0]; notiz.append(f"Klasse {c.name} ohne Methoden: Nutzer {dict(cnt)} → {ber[c.name]}")
    # Kopf
    erste = next(i for i, n in enumerate(stm) if any(x in ber for x in ziel_namen(n)) and not isinstance(n, (ast.Import, ast.ImportFrom)))
    kopf = stm[:erste]
    kopf_ende = anfang(stm[erste]) - 1
    while kopf_ende > (kopf[-1].end_lineno if kopf else 0) and (z[kopf_ende - 1].lstrip().startswith("#") or not z[kopf_ende - 1].strip()):
        kopf_ende -= 1
    alle = None; n_all = None
    for n in kopf:
        if isinstance(n, ast.Assign) and ziel_namen(n) == ["__all__"]: alle = [e.value for e in n.value.elts]; n_all = n
        elif not isinstance(n, (ast.Import, ast.ImportFrom)) and not (isinstance(n, ast.Expr) and isinstance(n.value, ast.Constant)):
            fehler(d, "Anweisung im Kopf, Zeile", n.lineno)
    for n in stm[erste:]:
        if "__all__" in ziel_namen(n) and not isinstance(n, ast.AugAssign): fehler(d, "__all__ außerhalb des Kopfes")
    kopf_imp = [n for n in kopf if isinstance(n, (ast.Import, ast.ImportFrom))]
    kopf_import = {x for n in kopf_imp for x in import_namen(n)}
    # Abschnitte nach dem Kopf
    seg = []; prev = kopf_ende; quiet = []; durch = {}
    for n in stm[erste:]:
        e0 = n.end_lineno
        if ist_quiet(n): quiet.append(n); seg.append([prev + 1, e0, "quiet", "quiet", n]); prev = e0; continue
        tn = [x for x in ziel_namen(n) if x in ber]
        if isinstance(n, (ast.Import, ast.ImportFrom)): b, art = None, "import"
        elif isinstance(n, ast.AugAssign) and isinstance(n.target, ast.Name) and n.target.id == "__all__":
            b, art = None, "weg"; notiz.append(f"__all__-Erweiterung um Durchgereichtes entfällt, Zeile {n.lineno}")
        elif tn:
            bs = {ber[x] for x in tn}
            if len(bs) > 1: fehler(d, "Anweisung bindet Namen mehrerer Bereiche, Zeile", n.lineno)
            b, art = bs.pop(), "einheit"
        else:
            b, art = None, "anweisung"
            t0 = n.targets[0] if isinstance(n, ast.Assign) and len(n.targets) == 1 else None
            while isinstance(t0, (ast.Attribute, ast.Subscript)): t0 = t0.value
            if isinstance(t0, ast.Name) and t0.id in ber: b = ber[t0.id]
        seg.append([prev + 1, e0, b, art, n]); prev = e0
    rest = z[prev:]
    # Modulzustand (global, globals()[…] =): schreibende Einheiten gehen in den Bereich des Zustands
    def geschrieben(n):
        out = set()
        for x in ast.walk(n):
            if isinstance(x, ast.Global): out |= set(x.names)
            if (isinstance(x, ast.Subscript) and isinstance(x.ctx, ast.Store) and isinstance(x.value, ast.Call)
                    and isinstance(x.value.func, ast.Name) and x.value.func.id == "globals" and isinstance(x.slice, ast.Constant)):
                out.add(x.slice.value)
        return out
    for s in seg:
        if s[3] != "einheit": continue
        zb = {ber[x] for x in geschrieben(s[4]) if x in ber and x not in ziel_namen(s[4])}
        if len(zb) > 1: fehler(d, "Einheit schreibt Modulzustand mehrerer Bereiche, Zeile", s[4].lineno)
        if zb and zb != {s[2]}:
            neu = zb.pop()
            notiz.append(f"{'/'.join(ziel_namen(s[4]))} schreibt Modulzustand {sorted(geschrieben(s[4]))}: {s[2]} → {neu}")
            s[2] = neu
            for x in ziel_namen(s[4]): ber[x] = neu
    zaehl = collections.Counter(s[2] for s in seg if s[3] == "einheit")
    folge = []
    for s in seg:
        if s[3] == "einheit" and s[2] not in folge: folge.append(s[2])
    haupt = max(folge, key=lambda b: (zaehl[b], -folge.index(b)))
    for b in folge:
        if b not in ziel: fehler("kein Ziel für Bereich", b)
    def_teil = {x: s[2] for s in seg if s[3] == "einheit" for x in ziel_namen(s[4])}
    for s in seg:
        if s[3] == "anweisung" and s[2] is None:
            m, r = nutzung([s[4]]); bs = {def_teil[x] for x in m | r if x in def_teil}
            s[2] = next(iter(bs)) if len(bs) == 1 else haupt
            for x in ziel_namen(s[4]): def_teil.setdefault(x, s[2])
    nodes = collections.defaultdict(list)
    for s in seg:
        if s[3] in ("einheit", "anweisung"): nodes[s[2]].append(s[4])
    nutz = {b: nutzung(nodes[b]) for b in folge}
    for s in seg:
        if s[3] == "import":
            nm = set(import_namen(s[4]))
            s[2] = [b for b in folge if nm & (nutz[b][0] | nutz[b][1])]
            if not s[2]:
                if nm & set(x for q in quiet for x in [q.value.func.id]): s[2] = ["quiet"]
                else:                                   # ohne Nutzer im Modul: Durchreichen, Importierende holen beim Ursprung
                    n = s[4]
                    if not (isinstance(n, ast.ImportFrom) and n.level == 1 and n.module): fehler(d, "Import ohne Nutzer, Zeile", n.lineno)
                    for a in n.names:
                        if a.name == "*":
                            for x in kopf_all(os.path.join(repo, os.path.dirname(d), n.module + ".py")): durch[x] = (n.module, x)
                        else: durch[a.asname or a.name] = (n.module, a.name)
                    s[3] = "weg"; notiz.append(f"Durchreichen aus .{n.module} entfällt, Zeile {n.lineno}")
    # Modulzustand: Leser im Teil des Zustands
    zustand = set()
    for n in ast.walk(ast.Module(body=stm, type_ignores=[])):
        if isinstance(n, ast.Global): zustand |= set(n.names)
        if (isinstance(n, ast.Subscript) and isinstance(n.ctx, ast.Store) and isinstance(n.value, ast.Call)
                and isinstance(n.value.func, ast.Name) and n.value.func.id == "globals" and isinstance(n.slice, ast.Constant)):
            zustand.add(n.slice.value)
    for x in zustand:
        leser = {b for b in folge if x in nutz[b][0] | nutz[b][1]}
        if leser - {def_teil.get(x)}: fehler(d, "Modulzustand", x, "in", def_teil.get(x), "gelesen in", sorted(leser))
    q_namen = [x for q in quiet for x in quiet_liste(q.value, alle or [])]
    texte = {}; quiet_teil = {}
    for b in folge:
        eigene = {x for x, bb in def_teil.items() if bb == b}
        mod_n, rumpf_n = nutz[b]
        alle_n = mod_n | rumpf_n
        frueh = [x for x in def_teil if x in mod_n and x not in eigene]
        spaet = [x for x in def_teil if x in rumpf_n and x not in eigene and x not in mod_n]
        # quiet_fp: eigene Namen; eingebundene Namen (Kopf, späte Importe) in jedem Teil, der sie nutzt (eigene Bindung)
        qn = [x for x in q_namen if def_teil.get(x) == b or (x not in def_teil and x in alle_n)]
        for x in qn:
            if x not in def_teil: quiet_teil.setdefault(x, ziel[b])
        # Kopf mit den genutzten Importen und eigenem __all__
        aus = {}
        for n in kopf_imp:
            nm = import_namen(n)
            if isinstance(n, ast.ImportFrom) and n.module == "__future__": continue
            if all(x in alle_n or (x == "quiet_fp" and qn) for x in nm): continue
            genutzt = [a for a in n.names if (a.asname or a.name).split(".")[0] in alle_n or ((a.asname or a.name) == "quiet_fp" and qn)]
            if not genutzt: aus[n.lineno] = (n.end_lineno, [])
            else:
                if not isinstance(n, ast.ImportFrom): fehler(d, "teilweise genutzter import, Zeile", n.lineno)
                kom = z[n.end_lineno - 1][n.end_col_offset:] if n.end_col_offset is not None else ""
                tx = from_zeilen("." * n.level, n.module or "", [a.name + (f" as {a.asname}" if a.asname else "") for a in genutzt])
                if "#" in kom: tx[0] += "  " + kom.strip()
                aus[n.lineno] = (n.end_lineno, tx)
        if n_all is not None:
            meine = [x for x in alle if def_teil.get(x) == b]
            aus[n_all.lineno] = (n_all.end_lineno, umbrechen("__all__ = [", ['"%s"' % x for x in meine], "]") if meine else [])
        kz, i = [], 1
        while i <= kopf_ende:
            if i in aus: kz += aus[i][1]; i = aus[i][0] + 1
            else: kz.append(z[i - 1]); i += 1
        # Leerzeilen-Häufungen aus entfernten Importen zusammenziehen
        out = []
        for l in kz:
            if not l.strip() and len(out) >= 2 and not out[-1].strip() and not out[-2].strip(): continue
            out.append(l)
        while out and not out[-1].strip(): out.pop()
        fr = collections.defaultdict(list)
        for x in frueh: fr[ziel[def_teil[x]]].append(x)
        if fr:
            out.append("")
            for p in sorted(fr): out += from_zeilen(".", modname(p), fr[p])
        letzt = None
        for s in seg:
            if not ((s[3] == "import" and b in s[2]) or (s[3] in ("einheit", "anweisung") and s[2] == b)
                    or (s[3] == "import" and s[2] == ["quiet"] and qn)): continue
            tx = z[s[0] - 1:s[1]]
            if letzt is None or s[0] != letzt + 1:             # nicht anschließend: zwei Leerzeilen davor
                while tx and not tx[0].strip(): tx = tx[1:]
                while out and not out[-1].strip(): out.pop()
                out += ["", ""]
            out += tx; letzt = s[1]
        if qn:
            while out and not out[-1].strip(): out.pop()
            out += ["", ""]
            if "quiet_fp" not in kopf_import and not any(s[3] == "import" and s[2] == ["quiet"] for s in seg):
                fehler(d, "quiet_fp ohne Import")
            out += umbrechen("quiet_fp(globals(), [", ['"%s"' % x for x in qn], "])")
        sp = collections.defaultdict(list)
        for x in spaet: sp[ziel[def_teil[x]]].append(x)
        if sp:
            while out and not out[-1].strip(): out.pop()
            out += ["", "", "# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)"]
            for p in sorted(sp): out += from_zeilen(".", modname(p), sp[p], noqa="E402")
        if b == folge[-1]: out += rest
        while out and not out[-1].strip(): out.pop()
        texte[ziel[b]] = "\n".join(out) + "\n"
    teil_von = {x: ziel[bb] for x, bb in def_teil.items()}
    for x, u in durch.items(): teil_von[x] = ("durch",) + u
    for s in seg:
        if s[3] == "import" and s[2] != ["quiet"] and s[2]:
            for x in import_namen(s[4]): teil_von.setdefault(x, ziel[s[2][0]])
    for n in kopf_imp:                                         # Durchreichen aus dem Kopf: Importierende holen beim Ursprung
        if isinstance(n, ast.ImportFrom) and n.level == 1 and n.module:
            for a_ in n.names: teil_von.setdefault(a_.asname or a_.name, ("durch", n.module, a_.name))
    for x in kopf_import: teil_von.setdefault(x, None)
    for x, p in quiet_teil.items(): teil_von[x] = p          # eingehüllt durchgereicht: beim Teil holen, der einhüllt
    return texte, teil_von, ziel[haupt], folge, notiz


# --------------------------------------------------------------------------------------------------------------- Nachführen
def b2c(zeile, col): return len(zeile.encode("utf-8")[:col].decode("utf-8", "replace"))


def import_kommentar(d, z, n):
    """Kommentar einer Importanweisung: am Ende der letzten Zeile oder (mehrzeilig) nach der öffnenden Klammer."""
    nach = z[n.end_lineno - 1][b2c(z[n.end_lineno - 1], n.end_col_offset):].strip()
    if nach and not nach.startswith("#"): fehler(d, n.lineno, "Text nach dem Import")
    k1 = ""
    for i in range(n.lineno, n.end_lineno):
        l = z[i - 1]
        if "#" in l:
            if i == n.lineno: k1 = l[l.index("#"):].strip()
            else: fehler(d, n.lineno, "Kommentar im mehrzeiligen Import")
    if k1 and nach: fehler(d, n.lineno, "zwei Kommentare im Import")
    return k1 or nach


FUN = (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)


def eigene_knoten(f):
    """Knoten im eigenen Gültigkeitsbereich von f (ohne Rümpfe eingeschachtelter Funktionen)."""
    stapel = list(f.body) if isinstance(f.body, list) else [f.body]
    while stapel:
        x = stapel.pop(); yield x
        if isinstance(x, FUN): continue
        stapel.extend(ast.iter_child_nodes(x))


def bindet(f, lname):
    a = f.args
    if lname in [x.arg for x in a.posonlyargs + a.args + a.kwonlyargs] + [x.arg for x in (a.vararg, a.kwarg) if x]: return True
    for x in eigene_knoten(f):
        if isinstance(x, ast.Name) and x.id == lname and not isinstance(x.ctx, ast.Load): return True
        if isinstance(x, (ast.Import, ast.ImportFrom)) and lname in import_namen(x): return True
        if isinstance(x, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)) and x.name == lname: return True
    return False


def namen_in(knoten, lname):
    """Name-Knoten lname im Bereich von knoten; Funktionen, die lname selbst binden, ohne ihren Rumpf."""
    for c in ast.iter_child_nodes(knoten):
        if isinstance(c, FUN) and bindet(c, lname):
            for x in list(getattr(c, "decorator_list", [])) + c.args.defaults + [k for k in c.args.kw_defaults if k]:
                yield from ([x] if isinstance(x, ast.Name) and x.id == lname else []); yield from namen_in(x, lname)
            continue
        if isinstance(c, ast.Name) and c.id == lname: yield c
        yield from namen_in(c, lname)


def relativ(d, n, ziel):
    """Relativer Modulpfad (mit Punkten wie in n) für das Ziel `simlev.<…>`."""
    basis = aufloesen(d, ast.ImportFrom(module=None, names=[], level=n.level))
    if not ziel.startswith(basis + "."): fehler(d, n.lineno, "Ziel", ziel, "außerhalb von", basis)
    return "." * n.level + ziel[len(basis) + 1:]


def paket_von(datei):
    """python/simlev/_r/x.py → ['simlev', '_r']; außerhalb von python/ → None."""
    if not datei.startswith("python/"): return None
    teile = datei[len("python/"):].split("/")[:-1]
    return teile if teile and teile[0] == "simlev" else None


def aufloesen(datei, n):
    """Absoluter Modulname einer ImportFrom-Anweisung."""
    if not n.level: return n.module or ""
    p = paket_von(datei)
    if p is None: return None
    p = p[:len(p) - (n.level - 1)]
    return ".".join(p + ([n.module] if n.module else []))


def nachfuehren(repo, alt, neu_von, einzig, melde, inhalt, teile_liste=()):
    """alt: 'simlev.<mod>'; neu_von(name) → 'simlev.<teil>' (None: unbekannt); einzig: Zielmodul bei reiner Umbenennung."""
    altkurz = alt.split(".")[-1]
    dateien = subprocess.run(["git", "-C", repo, "ls-files", "*.py"], capture_output=True, text=True, check=True).stdout.split()
    dateien = sorted(set(dateien) | {k for k in inhalt if k.endswith(".py")})
    geaendert = []
    for d in dateien:
        if d in inhalt and inhalt[d] is None: continue
        src = inhalt[d] if d in inhalt else open(os.path.join(repo, d), encoding="utf-8").read()
        if altkurz not in src: continue
        if BLOSS_ERLAUBT and all(neu_von(w) == BLOSS_ERLAUBT for w in set(re.findall(r"[A-Za-z_]\w*", src))): continue
        z = src.split("\n")
        try: t = ast.parse(src)
        except SyntaxError: fehler("nicht lesbar:", d)
        block = []        # (z0, z1, neue Zeilen)  1-basiert, inklusiv
        stelle = []       # (zeile, c0, c1, text)
        lokal = {}        # lokaler Name → (art, knoten)
        for n in ast.walk(t):
            if isinstance(n, ast.ImportFrom) and n.names[0].name != "*":
                m = aufloesen(d, n)
                if m is None: continue
                if m == alt:
                    gruppen = collections.OrderedDict()
                    for a in n.names:
                        ziel = einzig or neu_von(a.name)
                        if ziel is None: fehler(d, n.lineno, "Name", a.name, "aus", alt, "ohne Teil")
                        orig = NAME_VON.get(a.name, a.name) if not einzig else a.name
                        lokal_ = a.asname or a.name
                        gruppen.setdefault(ziel, []).append(orig + (f" as {lokal_}" if lokal_ != orig else ""))
                    block.append((n, gruppen))
                elif m == ".".join(alt.split(".")[:-1]):
                    for a in n.names:
                        if a.name == altkurz and not (a.asname is None and altkurz in PAKETNAMEN): lokal.setdefault(a.asname or a.name, []).append(("from", n, a))
            elif isinstance(n, ast.Import):
                for a in n.names:
                    if a.name == alt or a.name.startswith(alt + "."): lokal.setdefault(a.asname or "<absolut>", []).append(("import", n, a))
            elif isinstance(n, ast.Constant) and isinstance(n.value, str) and re.search(r"(?<![\w.])" + re.escape(alt) + r"(?![\w])", n.value):
                melde.append(f"{d}:{n.lineno}: Zeichenkette mit {alt}")
        neue_bloecke = []; bz_frei = set()
        for n, gruppen in block:
            namen_gleich = all(not einzig and NAME_VON.get(a_.name, a_.name) == a_.name or einzig for a_ in n.names)
            if len(gruppen) == 1 and namen_gleich:        # ein Ziel: nur den Modulnamen in der ersten Zeile ersetzen
                ziel_ = next(iter(gruppen)); l = z[n.lineno - 1]
                if n.level: m = re.search(r"\bfrom\s+\.{%d}%s\b" % (n.level, re.escape(n.module)), l)
                else: m = re.search(r"\bfrom\s+%s\b" % re.escape(n.module), l)
                if not m: fehler(d, n.lineno, "Modulname nicht in der ersten Zeile")
                neu_ = "from " + (relativ(d, n, ziel_) if n.level else ziel_)
                stelle.append((n.lineno, m.start(), m.end(), neu_)); bz_frei.add(n.lineno)
                continue
            ein = z[n.lineno - 1][:b2c(z[n.lineno - 1], n.col_offset)]
            if ein.strip(): fehler(d, n.lineno, "Import nicht am Zeilenanfang")
            nach = import_kommentar(d, z, n)
            punkte = "." * n.level
            zeilen = []
            for ziel, namen in gruppen.items():
                zl = from_zeilen("", relativ(d, n, ziel) if n.level else ziel, namen, ein)
                if nach: zl[0] += "  " + nach
                zeilen += zl
            neue_bloecke.append((n.lineno, n.end_lineno, zeilen))
        # V = importlib.import_module("simlev.<alt>") in einer Funktion: V.attr je Teil
        eltern_i = {id(c): p_ for p_ in ast.walk(t) for c in ast.iter_child_nodes(p_)}
        for x in ast.walk(t):
            if not (isinstance(x, ast.Assign) and len(x.targets) == 1 and isinstance(x.targets[0], ast.Name)
                    and isinstance(x.value, ast.Call) and len(x.value.args) == 1 and isinstance(x.value.args[0], ast.Constant)
                    and x.value.args[0].value == alt
                    and ((isinstance(x.value.func, ast.Attribute) and x.value.func.attr == "import_module")
                         or (isinstance(x.value.func, ast.Name) and x.value.func.id == "import_module"))): continue
            v = x.targets[0].id; sc = eltern_i.get(id(x))
            while sc is not None and not isinstance(sc, FUN): sc = eltern_i.get(id(sc))
            if sc is None: fehler(d, x.lineno, "import_module auf Modulebene")
            ziele_v = collections.OrderedDict(); nicht_attr = []
            for nm_ in namen_in(sc, v):
                par = eltern_i.get(id(nm_))
                if nm_ is x.targets[0]: continue
                if isinstance(par, ast.Attribute) and par.value is nm_:
                    zt = einzig or neu_von(par.attr)
                    if zt is None: fehler(d, nm_.lineno, "Attribut", par.attr, "von", alt, "ohne Teil")
                    ziele_v.setdefault(zt, []).append(nm_)
                else: nicht_attr.append(nm_)
            if nicht_attr and len(ziele_v) > 1 and not (BLOSS_ERLAUBT and set(ziele_v) <= {BLOSS_ERLAUBT}):
                fehler(d, nicht_attr[0].lineno, "Modul", alt, "als Objekt genutzt")
            if not ziele_v: ziele_v[einzig or fehler(d, x.lineno, "import_module ohne Attributzugriff")] = []
            k = x.value.args[0]; l = z[k.lineno - 1]
            if len(ziele_v) == 1:
                stelle.append((k.lineno, b2c(l, k.col_offset), b2c(l, k.end_col_offset), '"%s"' % next(iter(ziele_v))))
                continue
            ein = l[:b2c(l, x.col_offset)]
            if x.lineno != x.end_lineno: fehler(d, x.lineno, "import_module-Zuweisung mehrzeilig")
            vor = l[b2c(l, x.value.func.col_offset):b2c(l, x.value.func.end_col_offset)]
            zeilen_v = []
            for zt, ks in ziele_v.items():
                kz_ = re.match(r"_([a-z]{3})_", zt.split(".")[-1]).group(1); vn = f"{v}_{kz_}"
                zeilen_v.append(f'{ein}{vn} = {vor}("{zt}")')
                for k2 in ks:
                    l2 = z[k2.lineno - 1]; stelle.append((k2.lineno, b2c(l2, k2.col_offset), b2c(l2, k2.end_col_offset), vn))
            nach_ = l[b2c(l, x.end_col_offset):]
            if nach_.strip(): zeilen_v[0] += nach_
            neue_bloecke.append((x.lineno, x.end_lineno, zeilen_v))
        # spät geladene Namen _ext("<alt>", "name") (simlev.<modul> über importlib)
        for x in ast.walk(t):
            if (isinstance(x, ast.Call) and isinstance(x.func, ast.Name) and x.func.id == "_ext" and len(x.args) == 2
                    and all(isinstance(g_, ast.Constant) and isinstance(g_.value, str) for g_ in x.args) and x.args[0].value == altkurz):
                zt = einzig or neu_von(x.args[1].value)
                if zt is None: fehler(d, x.lineno, "_ext: Name", x.args[1].value, "von", alt, "ohne Teil")
                k = x.args[0]; l = z[k.lineno - 1]
                stelle.append((k.lineno, b2c(l, k.col_offset), b2c(l, k.end_col_offset), '"%s"' % zt.split(".")[-1]))
        # Paket.<alt>.attr über einen Namen des Pakets (import simlev as sl): sl.<teil>.attr
        paket = {a_.asname or "simlev" for x in ast.walk(t) if isinstance(x, ast.Import) for a_ in x.names if a_.name == "simlev"}
        if "<absolut>" in lokal: paket.discard("simlev")
        for x in ast.walk(t):
            if (isinstance(x, ast.Attribute) and isinstance(x.value, ast.Attribute) and x.value.attr == altkurz
                    and isinstance(x.value.value, ast.Name) and x.value.value.id in paket):
                zt = einzig or neu_von(x.attr)
                if zt is None: fehler(d, x.lineno, "Attribut", x.attr, "von", alt, "ohne Teil")
                v = x.value; l = z[v.lineno - 1]
                stelle.append((v.lineno, b2c(l, v.col_offset), b2c(l, v.end_col_offset), v.value.id + "." + zt.split(".")[-1]))
        # Zugriffsfunktionen `def F(): from . import <alt>; return <alt>` (Laden erst beim Aufruf): je Teil eine F_<kürzel>
        eltern_t = {id(c): p_ for p_ in ast.walk(t) for c in ast.iter_child_nodes(p_)}
        for f in t.body:
            if not (isinstance(f, ast.FunctionDef) and not f.args.args and not f.decorator_list): continue
            body = f.body[1:] if f.body and isinstance(f.body[0], ast.Expr) and isinstance(f.body[0].value, ast.Constant) else f.body
            if not (len(body) == 2 and isinstance(body[0], ast.ImportFrom) and isinstance(body[1], ast.Return)
                    and isinstance(body[1].value, ast.Name) and len(body[0].names) == 1 and body[0].names[0].name == altkurz
                    and aufloesen(d, body[0]) == ".".join(alt.split(".")[:-1])
                    and body[1].value.id == (body[0].names[0].asname or altkurz)): continue
            imp = body[0]; ln = imp.names[0].asname or altkurz
            if einzig: continue                          # Umbenennung: wie jeder lokale Modulimport
            if ln in lokal:
                lokal[ln] = [e for e in lokal[ln] if e[1] is not imp]
                if not lokal[ln]: del lokal[ln]
            ruf, bloss_f = collections.OrderedDict(), []
            for x in ast.walk(t):
                if isinstance(x, ast.Name) and x.id == f.name and isinstance(x.ctx, ast.Load):
                    c = eltern_t.get(id(x)); at = eltern_t.get(id(c))
                    if isinstance(c, ast.Call) and c.func is x and not c.args and not c.keywords and isinstance(at, ast.Attribute):
                        zt = einzig or neu_von(at.attr)
                        if zt is None: fehler(d, x.lineno, "Attribut", at.attr, "von", alt, "ohne Teil")
                        ruf.setdefault(zt, []).append(x)
                    else: bloss_f.append(x)
            if bloss_f: fehler(d, bloss_f[0].lineno, "Zugriffsfunktion", f.name, "anders als F().attr genutzt")
            if not ruf: ruf[einzig] = [] if einzig else fehler(d, f.lineno, "Zugriffsfunktion", f.name, "ungenutzt")
            kuerz = {zt: (re.match(r"_([a-z]{3})_", zt.split(".")[-1]) or re.match(r"_?(.*)", zt.split(".")[-1])).group(1) for zt in ruf}
            if len(set(kuerz.values())) < len(kuerz): kuerz = {zt: zt.split(".")[-1].lstrip("_") for zt in ruf}
            doku = z[f.body[0].lineno - 1:f.body[0].end_lineno] if body is not f.body else []
            ein_imp = z[imp.lineno - 1][:b2c(z[imp.lineno - 1], imp.col_offset)]
            neu_def = []
            for i, zt in enumerate(ruf):
                fn = f.name if len(ruf) == 1 else f"{f.name}_{kuerz[zt]}"
                m = zt.split(".")[-1]
                if i: neu_def += ["", ""]
                neu_def += [z[f.lineno - 1].replace(f"def {f.name}(", f"def {fn}(", 1)] + doku
                neu_def += [f"{ein_imp}from {'.' * imp.level}{imp.module or ''} import {m}", f"{ein_imp}return {m}"]
                if len(ruf) > 1:
                    for x in ruf[zt]:
                        l = z[x.lineno - 1]
                        stelle.append((x.lineno, b2c(l, x.col_offset), b2c(l, x.end_col_offset), fn))
            if z[f.lineno - 1].rstrip().endswith(":") is False: fehler(d, f.lineno, "Kopf der Zugriffsfunktion mehrzeilig")
            neue_bloecke.append((f.lineno, f.end_lineno, neu_def))
        # Modulnamen
        for lname, eintraege in lokal.items():
            art, n, a = eintraege[0]
            if len({(e[0], e[2].asname) for e in eintraege}) > 1: fehler(d, "uneinheitliche Importe von", alt, "als", lname)
            if art == "import" and a.name != alt: fehler(d, n.lineno, "Import eines Untermoduls von", alt)
            absolut = art == "import" and a.asname is None
            nutz = []          # (knoten zum Ersetzen, attr)
            bloss = []; im_bereich = None; bereich_von_imp = {}
            if absolut:
                for x in ast.walk(t):
                    if (isinstance(x, ast.Attribute) and isinstance(x.value, ast.Attribute) and x.value.attr == altkurz
                            and isinstance(x.value.value, ast.Name) and x.value.value.id == alt.split(".")[0]):
                        nutz.append((x.value, x.attr))
            else:
                eltern = {id(c): p for p in ast.walk(t) for c in ast.iter_child_nodes(p)}
                bereiche = {}
                for _, n_, _ in eintraege:
                    sc = eltern.get(id(n_))
                    while sc is not None and not isinstance(sc, FUN): sc = eltern.get(id(sc))
                    sc = sc or t
                    bereiche[id(sc)] = sc
                eigene_imp = {id(e[1]) for e in eintraege}
                names = {}; im_bereich = {}; bereich_von_imp = {}
                for _, n_, _ in eintraege:
                    sc = eltern.get(id(n_))
                    while sc is not None and not isinstance(sc, FUN): sc = eltern.get(id(sc))
                    bereich_von_imp[id(n_)] = id(sc or t)
                for sc in bereiche.values():
                    for x in eigene_knoten(sc):
                        if isinstance(x, ast.Name) and x.id == lname and not isinstance(x.ctx, ast.Load):
                            fehler(d, "lokaler Name", lname, "anderweitig gebunden, Zeile", x.lineno)
                        if isinstance(x, (ast.Import, ast.ImportFrom)) and id(x) not in eigene_imp and lname in import_namen(x):
                            fehler(d, "lokaler Name", lname, "anderweitig importiert, Zeile", x.lineno)
                        if isinstance(x, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)) and x.name == lname:
                            fehler(d, "lokaler Name", lname, "als Funktion/Klasse gebunden, Zeile", x.lineno)
                    for x in namen_in(sc, lname): names[id(x)] = x; im_bereich.setdefault(id(sc), set()).add(id(x))
                for x in names.values():
                    par = eltern.get(id(x))
                    if isinstance(par, ast.Attribute) and par.value is x: nutz.append((x, par.attr))
                    else: bloss.append(x)
            ziele = collections.OrderedDict()
            for k, at in nutz:
                zt = einzig or neu_von(at)
                if zt is None: fehler(d, k.lineno, "Attribut", at, "von", alt, "ohne Teil")
                if not einzig and NAME_VON.get(at, at) != at:        # Durchreichen mit `as`: Attribut heißt am Ursprung anders
                    par = eltern_t.get(id(k)); l = z[par.end_lineno - 1]; e_ = b2c(l, par.end_col_offset)
                    if l[e_ - len(at):e_] != at: fehler(d, k.lineno, "Attribut", at, "nicht am Ende der Zeile gefunden")
                    stelle.append((par.end_lineno, e_ - len(at), e_, NAME_VON[at]))
                ziele.setdefault(zt, []).append(k)
            if bloss and not einzig and not (BLOSS_ERLAUBT and set(ziele) <= {BLOSS_ERLAUBT}):
                fehler(d, bloss[0].lineno, "Modul", alt, "als Objekt genutzt")
            if not ziele and (einzig or BLOSS_ERLAUBT): ziele[einzig or BLOSS_ERLAUBT] = []
            if not ziele: fehler(d, n.lineno, "Modul", alt, "importiert, aber ohne Attributzugriff")
            mehr = len(ziele) > 1
            name_fuer = {}
            kuerzel = {}
            for zt in ziele:
                m = re.match(r"_([a-z]{3})_", zt.split(".")[-1]); kuerzel[zt] = m.group(1) if m else zt.split(".")[-1].lstrip("_")
            doppelt = {k for k in kuerzel.values() if list(kuerzel.values()).count(k) > 1}
            for zt in ziele:
                kurz = zt.split(".")[-1]
                if absolut: name_fuer[zt] = zt
                elif a.asname is None: name_fuer[zt] = kurz
                elif not mehr: name_fuer[zt] = a.asname
                else: name_fuer[zt] = a.asname + "_" + (kurz.lstrip("_") if kuerzel[zt] in doppelt else kuerzel[zt])
            for zt, ks in ziele.items():
                for k in ks:
                    l = z[k.lineno - 1]
                    stelle.append((k.lineno, b2c(l, k.col_offset), b2c(l, k.end_col_offset), name_fuer[zt]))
            for k in bloss:
                l = z[k.lineno - 1]
                stelle.append((k.lineno, b2c(l, k.col_offset), b2c(l, k.end_col_offset), name_fuer[einzig or BLOSS_ERLAUBT]))
            # Importanweisungen: diesen Alias ersetzen
            for art, n, a in eintraege:
                hier = list(ziele)
                if im_bereich is not None:
                    knoten = im_bereich.get(bereich_von_imp[id(n)], set())
                    hier = [zt for zt in ziele if any(id(k) in knoten for k in ziele[zt])] or list(ziele)
                andere = [x for x in n.names if x is not a]
                ein = z[n.lineno - 1][:b2c(z[n.lineno - 1], n.col_offset)]
                nach = import_kommentar(d, z, n)
                zeilen = []
                if art == "from":
                    rest = [x.name + (f" as {x.asname}" if x.asname else "") for x in andere]
                    neu_al = [zt.split(".")[-1] + ("" if name_fuer[zt] == zt.split(".")[-1] else f" as {name_fuer[zt]}") for zt in hier]
                    zeilen = from_zeilen("." * n.level, n.module or "", rest + neu_al, ein)
                else:
                    if andere: fehler(d, n.lineno, "import mit mehreren Modulen")
                    for zt in hier: zeilen.append(ein + f"import {zt}" + ("" if absolut else f" as {name_fuer[zt]}"))
                if nach: zeilen[0] += "  " + nach
                neue_bloecke.append((n.lineno, n.end_lineno, zeilen))
        # _LAZY in simlev/__init__.py
        if d == "python/simlev/__init__.py":
            for n in t.body:
                if isinstance(n, ast.Assign) and ziel_namen(n) == ["_LAZY"]:
                    for k, v in zip(n.value.keys, n.value.values):
                        if k.value != altkurz: continue
                        if einzig:
                            l = z[k.lineno - 1]
                            stelle.append((k.lineno, b2c(l, k.col_offset), b2c(l, k.end_col_offset), '"%s"' % einzig.split(".")[-1]))
                            continue
                        ein = z[k.lineno - 1][:b2c(z[k.lineno - 1], k.col_offset)]
                        nach = z[v.end_lineno - 1][b2c(z[v.end_lineno - 1], v.end_col_offset):]
                        gr = collections.OrderedDict()
                        for e in v.elts:
                            zt = einzig or neu_von(e.value)
                            if zt is None: fehler("_LAZY:", e.value, "ohne Teil")
                            gr.setdefault(zt.split(".")[-1], []).append('"%s"' % e.value)
                        zeilen = []
                        for i, (m, nm) in enumerate(gr.items()):
                            zeilen += [f'{ein}"{m}": ({nm[0]},),'] if len(nm) == 1 else umbrechen(f'"{m}": (', nm, "),", ein)
                        km = nach.strip()
                        if km.startswith(","): km = km[1:].strip()
                        if km: zeilen[0] += "   " + km
                        for i in range(k.lineno, v.end_lineno):
                            if "#" in z[i - 1]: fehler("_LAZY: Kommentar im Eintrag", altkurz)
                        neue_bloecke.append((k.lineno, v.end_lineno, zeilen))
                if isinstance(n, ast.Assign) and ziel_namen(n) == ["_LAZY_SUBMODULES"]:
                    for x in ast.walk(n):
                        if isinstance(x, ast.Constant) and x.value == altkurz:
                            ns_ = [einzig] if einzig else list(teile_liste)
                            if not ns_: fehler("_LAZY_SUBMODULES: Teile von", altkurz, "unbekannt")
                            l = z[x.lineno - 1]
                            stelle.append((x.lineno, b2c(l, x.col_offset), b2c(l, x.end_col_offset), ", ".join('"%s"' % m.split(".")[-1] for m in ns_)))
        for x in ast.walk(t):
            if (isinstance(x, ast.Attribute) and x.attr == altkurz and isinstance(x.value, ast.Name) and x.value.id == "simlev"
                    and "<absolut>" not in lokal):
                melde.append(f"{d}:{x.lineno}: simlev.{altkurz} ohne Import des Moduls")
        if not neue_bloecke and not stelle: continue
        # anwenden: Stellen je Zeile von rechts, dann Blöcke von unten (Blöcke und Stellen überschneiden sich nicht)
        bz = set(i for a0, e0, _ in neue_bloecke for i in range(a0, e0 + 1))
        for zl, c0, c1, tx in sorted(stelle, key=lambda s: (s[0], -s[1])):
            if zl in bz and zl not in bz_frei: fehler(d, zl, "Stelle in einer Importzeile")
        for zl, c0, c1, tx in sorted(stelle, key=lambda s: (s[0], s[1]), reverse=True):
            z[zl - 1] = z[zl - 1][:c0] + tx + z[zl - 1][c1:]
        for a0, e0, zeilen in sorted(neue_bloecke, reverse=True):
            z[a0 - 1:e0] = zeilen
        inhalt[d] = "\n".join(z)
        geaendert.append(d)
    return geaendert


# ---------------------------------------------------------------------------------------------------------------- Tabellen
def tabellen(repo, d, teile, teil_von_einheit, schritt):
    """teile: [(bereich, pfad)]; teil_von_einheit(name) → pfad des Teils (Methoden: ihrer Klasse)."""
    ber_von = {p: b for b, p in teile}
    tp = os.path.join(repo, "core", "dateien.tsv"); k, T = lese_tsv(tp)
    alt = next(t for t in T if t["datei"] == d)
    neu = []
    for t in T:
        if t is alt: neu += [dict(alt, datei=p, bereich=b) for b, p in teile]
        else: neu.append(t)
    neu.sort(key=lambda t: t["datei"]); schreibe_tsv(tp, k, neu)
    fp = os.path.join(repo, "register", "fest.tsv"); kf, F = lese_tsv(fp)
    for f in F:
        if f["datei"] != d: continue
        f["datei"] = teil_von_einheit(f["name"].split(".")[0], f["bereich"])
        f["bereich"] = ber_von[f["datei"]]
    F.sort(key=lambda f: tuple(f[x] for x in kf)); schreibe_tsv(fp, kf, F)
    up = os.path.join(repo, "register", "umbenennung.tsv"); ku, R = lese_tsv(up)
    for b, p in teile: R.append({"alt": d, "neu": p, "schritt": schritt})
    schreibe_tsv(up, ku, R)


# ------------------------------------------------------------------------------------------- eingebettetes Python, Texte
TEXT_AUS = re.compile(r"(^|/)NEWS\.md$|^register/|\.gz$|^tests/schnittstelle/api\.json$|\.(png|svg|pdf|rds|RData|so|o)$")


def text_nachfuehren(d, src, alt, neu_von, einzig, teile_all, melde, nur_strings=False, haupt=None):
    """Python-Text in anderen Dateien (R-Generatoren, Werkzeuge, Doku): from-/import-Anweisungen, Alias.attr und
    simlev.<alt>.attr. teile_all: Teilmodule (simlev.<teil>) mit nicht leerem __all__ in Reihenfolge (für `import *`).
    nur_strings (.py nach der AST-Nachführung): nur from-Anweisungen und simlev.<alt>.attr."""
    kurz = alt.split(".")[-1]
    if not re.search(r"\b" + re.escape(kurz) + r"\b", src): return src
    def ziel(name):
        return einzig or neu_von(name)
    def trenner(text, ende, anf):
        if text.startswith("\\n", ende): return "\\n"
        zs = text.rfind("\n", 0, anf) + 1
        if (ende >= len(text) or text[ende] == "\n") and not text[zs:anf].strip(): return "\n" + text[zs:anf]
        return "; "
    out = src
    # A: from simlev.<alt> import …
    pat = re.compile(r"from " + re.escape(alt) + r" import (\*|\w+(?: as \w+)?(?:, *\w+(?: as \w+)?)*)(?=$|[^\w,(])", re.M)
    while True:
        m = pat.search(out)
        if not m: break
        if m.group(1) == "*":
            zs = [einzig] if einzig else teile_all
            neu = [f"from {z} import *" for z in zs]
        else:
            gr = collections.OrderedDict()
            for x in re.split(r", *", m.group(1)):
                gr.setdefault(ziel(x.split(" as ")[0]), []).append(x)
            if None in gr:
                melde.append(f"{d}:{out.count(chr(10), 0, m.start()) + 1}: unbekannter Name in {m.group(0)!r}, nicht geändert")
                out = out[:m.start()] + m.group(0).replace("from ", "from\0", 1) + out[m.end():]; continue
            neu = [f"from {z} import " + ", ".join(v) for z, v in gr.items()]
        if neu == [m.group(0)]:                         # unverändert (Name bleibt im alten Modul): nicht erneut suchen
            neu = [m.group(0).replace("from ", "from\0", 1)]
        out = out[:m.start()] + trenner(out, m.end(), m.start()).join(neu) + out[m.end():]
    out = out.replace("from\0", "from ")
    # C: simlev.<alt>.attr
    def c_ersetzen(m):
        z = ziel(m.group(1))
        if z is None:
            melde.append(f"{d}:{out.count(chr(10), 0, m.start()) + 1}: {m.group(0)} unbekannt, nicht geändert"); return m.group(0)
        return z + "." + m.group(1)
    out = re.sub(r"(?<![\w.])" + re.escape(alt) + r"\.(\w+)", c_ersetzen, out)
    if einzig:                                          # Umbenennung: auch der bloße Modulpfad (Text, C-Hüllen)
        out = re.sub(r"(?<![\w.])" + re.escape(alt) + r"(?![\w.])", einzig, out)
    if nur_strings:
        for m in re.finditer(r"(?<![\w.])" + re.escape(alt) + r"\b(?!\.)", out):
            melde.append(f"{d}:{out.count(chr(10), 0, m.start()) + 1}: {alt} ohne Attribut")
        return out
    # B: import simlev.<alt> as Y / from simlev import …, <alt> [as Y], …
    pi = re.compile(r"import " + re.escape(alt) + r" as (\w+)")
    pf = re.compile(r"from simlev import (\w+(?: as \w+)?(?:, *\w+(?: as \w+)?)*)(?=$|[^\w,])", re.M)
    aliase = collections.OrderedDict()
    for m in pi.finditer(out): aliase.setdefault(m.group(1), True)
    for m in pf.finditer(out):
        for it in re.split(r", *", m.group(1)):
            nm, _, al = it.partition(" as ")
            if nm == kurz and not (not al and kurz in PAKETNAMEN): aliase.setdefault(al or kurz, True)
    for y in aliase:
        andere = re.findall(r"import simlev\.(\w+) as " + re.escape(y) + r"\b", out)
        andere += [it.partition(" as ")[0] for m in pf.finditer(out) for it in re.split(r", *", m.group(1))
                   if (it.partition(" as ")[2] or it.partition(" as ")[0]) == y]
        if any(a != kurz for a in andere): fehler(d, "Alias", y, "für verschiedene Module")
        attrs = collections.OrderedDict()
        for m in re.finditer(r"(?<![\w.$@])" + re.escape(y) + r"\.(\w+)", out):
            z = einzig or neu_von(m.group(1))
            if z is None: melde.append(f"{d}:{out.count(chr(10), 0, m.start()) + 1}: {y}.{m.group(1)} unbekannt (Alias von {alt}?)"); continue
            attrs.setdefault(z, []).append(m.group(1))
        if not attrs:                                   # Alias ohne Zugriff: Umbenennung bzw. Hauptteil
            attrs[einzig or haupt or fehler(d, "Alias", y, "von", alt, "ohne Attributzugriff")] = []
        mehr = len(attrs) > 1
        ns_zeile = f"{y} = namensraum(" + ", ".join("'%s'" % z.split(".")[-1] for z in attrs) + ")"
        z1 = next(iter(attrs))
        def ersetze_i(m):
            if m.group(1) != y: return m.group(0)
            if not mehr: return f"import {z1} as {y}"
            return trenner(out_alt, m.end(), m.start()).join(["from namensraum import namensraum", ns_zeile])
        def ersetze_f(m):
            its = re.split(r", *", m.group(1)); rest = []; treffer = False
            for it in its:
                nm, _, al = it.partition(" as ")
                if nm == kurz and (al or kurz) == y:
                    treffer = True
                    if not mehr: rest.append(f"{z1.split('.')[-1]} as {y}")
                else: rest.append(it)
            if not treffer: return m.group(0)
            if not mehr: return "from simlev import " + ", ".join(rest)
            sep = trenner(out_alt, m.end(), m.start())
            teile = (["from simlev import " + ", ".join(rest)] if rest else []) + ["from namensraum import namensraum", ns_zeile]
            return sep.join(teile)
        out_alt = out; out = pi.sub(ersetze_i, out)
        out_alt = out; out = pf.sub(ersetze_f, out)
    for m in re.finditer(r"(?<![\w.])" + re.escape(alt) + r"\b(?!\.)", out):
        melde.append(f"{d}:{out.count(chr(10), 0, m.start()) + 1}: {alt} ohne Attribut")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True)
    ap.add_argument("--plan", required=True, help="TSV alt, bereich, neu")
    ap.add_argument("--datei", nargs="+", required=True, help="Module eines Schritts (gemeinsam zerlegt)")
    ap.add_argument("--schritt", default=""); ap.add_argument("--probe", action="store_true")
    a = ap.parse_args(); r = a.repo
    _, P = lese_tsv(a.plan); _, E = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    erg = {}
    for d in a.datei:                                           # erst alles lesen, dann schreiben
        ziel = {x["bereich"]: x["neu"] for x in P if x["alt"] == d}
        if not ziel: fehler("nicht im Plan:", d)
        if len(set(ziel.values())) == 1: erg[d] = ("umb", ziel)
        else:
            texte, teil_von, haupt, folge, notiz = zerlege(r, E, d, ziel)
            for x in notiz: print("  " + d + ": " + x)
            erg[d] = ("zer", ziel, texte, teil_von, folge, "simlev." + modname(haupt))
    if a.probe:
        for d, e in erg.items():
            print(d, "->", ", ".join(f"{p} ({t.count(chr(10))})" for p, t in e[2].items()) if e[0] == "zer" else next(iter(e[1].values())))
        return
    def final2(mod, name):
        """(Zielmodul, Name dort) für name aus simlev.<mod>; Durchreichen folgt dem Ursprung (auch umbenannt)."""
        d = "python/simlev/" + mod.replace(".", "/") + ".py"
        if d not in erg: return ("simlev." + mod, name)
        e = erg[d]
        if e[0] == "umb": return ("simlev." + modname(next(iter(e[1].values()))), name)
        p = e[3].get(name, "?")
        if isinstance(p, tuple): return final2(p[1], p[2])
        return (None, name) if p in (None, "?") else ("simlev." + modname(p), name)
    def final(mod, name): return final2(mod, name)[0]
    inhalt = {}
    for d, e in erg.items():
        if e[0] == "umb":
            p = next(iter(e[1].values()))
            if p != d: inhalt[p] = open(os.path.join(r, d), encoding="utf-8").read(); inhalt[d] = None
        else:
            for p, tx in e[2].items(): inhalt[p] = tx
            if d not in e[2]: inhalt[d] = None
    melde = []; zeilen = []
    for d, e in erg.items():
        mod = modname(d)
        if e[0] == "umb":
            p = next(iter(e[1].values()))
            if p != d: nachfuehren(r, "simlev." + mod, None, "simlev." + modname(p), melde, inhalt)
        else:
            NAME_VON.clear(); NAME_VON.update({x: final2(mod, x)[1] for x in e[3]})
            nachfuehren(r, "simlev." + mod, lambda x, mod=mod: final(mod, x), None, melde, inhalt,
                        ["simlev." + modname(p) for p in e[2]])
    # eingebettetes Python und Texte (alle versionierten Textdateien außer Historie, Register, Katalogen)
    alle = subprocess.run(["git", "-C", r, "ls-files"], capture_output=True, text=True, check=True).stdout.split("\n")
    alle = sorted((set(x for x in alle if x) | {k for k, v in inhalt.items() if v is not None}) - {k for k, v in inhalt.items() if v is None})
    for d, e in erg.items():
        mod = modname(d); alt = "simlev." + mod
        if e[0] == "umb":
            p = next(iter(e[1].values()))
            if p == d: continue
            einzig, nv, ta = "simlev." + modname(p), None, []
        else:
            einzig, nv = None, (lambda x, mod=mod: final(mod, x))
            ta = []
            for p, tx in e[2].items():
                for n in ast.parse(tx).body:
                    if isinstance(n, ast.Assign) and ziel_namen(n) == ["__all__"] and n.value.elts: ta.append("simlev." + modname(p))
            if not any("__all__" in tx for tx in e[2].values()): ta = ["simlev." + modname(p) for p in e[2]]
        for f in alle:
            if TEXT_AUS.search(f): continue
            pfad = os.path.join(r, f)
            if f in inhalt: src = inhalt[f]
            else:
                try: src = open(pfad, encoding="utf-8").read()
                except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError): continue
            if mod not in src: continue
            neu = text_nachfuehren(f, src, alt, nv, einzig, ta, melde, nur_strings=f.endswith(".py"),
                                   haupt=None if e[0] == "umb" else e[5])
            if neu != src: inhalt[f] = neu
    # alles bestimmt: anwenden
    for d, e in erg.items():
        if e[0] == "umb":
            p = next(iter(e[1].values()))
            if p != d: subprocess.run(["git", "-C", r, "mv", d, p], check=True)
        elif d not in e[2]:
            subprocess.run(["git", "-C", r, "rm", "-q", "--cached", d], check=True); os.remove(os.path.join(r, d))
    for k, v in inhalt.items():
        if v is not None: open(os.path.join(r, k), "w", encoding="utf-8").write(v)
    subprocess.run(["git", "-C", r, "add", *[k for k, v in inhalt.items() if v is not None]], check=True)
    for d, e in erg.items():
        if e[0] == "umb":
            p = next(iter(e[1].values()))
            tabellen(r, d, [(next(iter(e[1])), p)], lambda top, b, p=p: p, a.schritt)
        else:
            ziel, teil_von, folge = e[1], e[3], e[4]
            def tve(top, b, teil_von=teil_von, ziel=ziel):
                p = teil_von.get(top)
                return p if isinstance(p, str) else ziel[b]
            tabellen(r, d, [(b, ziel[b]) for b in folge], tve, a.schritt)
    print(len([k for k, v in inhalt.items() if v is not None]), "Dateien geschrieben,", sum(v is None for v in inhalt.values()), "entfernt")
    subprocess.run([sys.executable, "-I", "-B", os.path.join(r, "core", "sync.py"), "--write"], cwd=r, check=True,
                   stdout=subprocess.DEVNULL)
    for x in melde: print("  MELDUNG", x)


if __name__ == "__main__":
    main()
