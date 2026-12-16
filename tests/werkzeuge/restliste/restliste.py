#!/usr/bin/env python3
"""tests/werkzeuge/restliste/restliste.py – Restliste: Rechnungen in den Sprachschichten (Kernvertrag Regel 2).

    python3 tests/werkzeuge/restliste/restliste.py <repo> [--echt] [--tsv DATEI] [--erlaubt DATEI]

Durchsucht r/R/*.R, python/simlev/*.py (ohne den Nachbauordner _r/) und julia/src/*.jl (ohne r/) nach Stellen, die
eine Zahl oder eine Auswahl erzeugen können:
  Funktion    Aufrufe von Rechen-, Statistik-, Kumulations-, Rundungs- und Elementarfunktionen (sum, mean, quantile,
              cumprod, round, sqrt, np.*, r_* aus den Nachbauten, …),
  Auswahl     Sortieren und Auswählen nach Werten (order, sort, rank, which.max, np.argsort, sortperm, findmax, …),
  Arithmetik  zweistellige Rechenzeichen (+ - * / ^ %% %/% %*% ** // @ ÷ \\ und die Punktformen in Julia,
              zusammengesetzte Zuweisungen +=, -=, …), ausgenommen beide Seiten Zahlliterale,
  Vergleich   <, <=, >, >= (auch Punktformen) mit einer Zahl oder einer benannten Toleranz auf einer Seite;
              == und != nur mit einer Gleitkommazahl (Punkt oder Exponent) oder einer benannten Toleranz.
Kommentare und Zeichenketten zählen nicht (auch keine Docstrings und Beispiele darin).

Jede Fundstelle wird gegen tests/werkzeuge/restliste/erlaubt.tsv geprüft. Eine Regel trifft, wenn Sprache, Ort und
alle Teile des Musters passen. Ort: Datei-Glob (relativ zum Repo), optional `::<regex>` für die Funktion; eine Datei
des Prüfzugangs (Schritte „Prüfzugang“ in register/umbenennung.tsv) passt auch über die Dateien, aus denen ihre Einheiten
kamen, die Regel folgt also der Funktion. Muster:
Teile mit ` && `; ohne Vorsatz ein regulärer Ausdruck auf den Ausdruck der Fundstelle, `in:` auf die umgebenden
Aufrufe (außen nach innen, durch Leerzeichen getrennt, `[` für Indizes, `if`/`while`/`for` für Köpfe in Python und
Julia), `zeile:` auf die ganze Zeile (ohne Kommentare und Zeichenketten), `naechste:` auf die nächste nicht leere
Zeile, `art:` auf die Art der Fundstelle. Zeilen `#def NAME<Tab>regex` definieren Bausteine, eingesetzt als {NAME}.
Ohne Treffer gilt die Stelle als echt (Kategorie-Vorschlag Ergebnis, Auswahl oder Steuert).

Ausgabe: Zählung je Sprache, Modul und gesamt (Fundstellen und Zeilen), erlaubt je Kategorie; --tsv schreibt je
Fundstelle sprache, modul, datei, zeile, funktion, art, ausdruck, kategorie, regel (bei --echt nur echte).
--echt: Ausgabe nur der echten Stellen; Rückgabewert 1, wenn es echte Stellen gibt. Nur Standardbibliothek.
"""
import argparse
import ast
import collections
import fnmatch
import io
import os
import re
import sys
import time
import tokenize

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "kernkarte"))
import kernkarte as KK  # noqa: E402

# ----------------------------------------------------------------------------------------------------------------------
# Funktionsnamen je Sprache

R_FUN = ("sum mean median quantile var sd cumsum cumprod cummax cummin prod min max pmin pmax range diff colSums "
         "rowSums colMeans rowMeans cor cov cov2cor weighted.mean tabulate table rowsum scale sqrt exp log log2 log10 "
         "log1p expm1 round signif floor ceiling trunc abs sign crossprod tcrossprod solve outer optimize optimise "
         "optim uniroot nlm nlminb integrate approx approxfun spline splinefun smooth.spline density ecdf fivenum mad "
         "IQR cut findInterval tapply aggregate ave rowsum.default sweep apply sapply_sum cor.test lm lsfit qr chol "
         "eigen svd det mahalanobis dist hclust cutree cmdscale prcomp pnorm qnorm dnorm pt qt dt pchisq qchisq pbinom "
         "qbinom pgamma qgamma pbeta qbeta beta gamma lgamma choose factorial filter embed acf pacf ar arima rev_cumsum "
         "exp1 cosh sinh tanh atan atan2 sin cos tan acos asin rowMins rowMaxs colMins colMaxs Reduce").split()
R_SEL = "order sort rank which.max which.min which rev.order sort.int sort.list xtfrm head_order".split()
PY_FUN = ("sum mean median quantile percentile nanquantile nanpercentile nanmean nansum nanmedian var std nanvar "
          "nanstd cumsum cumprod nancumsum prod nanprod diff sqrt exp log log2 log10 log1p expm1 round around floor "
          "ceil trunc rint abs fabs sign maximum minimum fmax fmin amax amin max min nanmax nanmin ptp cov corrcoef dot "
          "matmul inner outer einsum tensordot cholesky solve inv det eigh eig svd lstsq qr norm pinv interp histogram "
          "digitize searchsorted bincount clip power exp2 hypot arctan2 sin cos tan tanh arctan arcsin arccos "
          "gradient trapz convolve correlate average pct_change rolling expanding ewm fsum isclose").split()
PY_SEL = "argsort sort sorted lexsort argmax argmin nanargmax nanargmin argpartition partition where flatnonzero nonzero rank".split()
JL_FUN = ("sum mean median quantile var std cumsum cumprod accumulate prod diff sqrt exp log log2 log10 log1p expm1 "
          "round floor ceil trunc abs sign maximum minimum max min extrema cor cov dot cross inv det cholesky eigen svd "
          "qr lu norm clamp hypot atan sin cos tan tanh asin acos sinh cosh mod rem div fld cld exp2 exp10 cbrt "
          "mapreduce reduce foldl foldr sum! cumsum! cumprod! fma muladd evalpoly").split()
JL_SEL = ("sort sort! sortperm sortperm! partialsort partialsortperm argmax argmin findmax findmin findall findfirst "
          "findlast searchsortedfirst searchsortedlast searchsorted issorted").split()
# Nachbauten von R in Python/Julia (Aufrufe zählen, die Nachbauordner selbst nicht)
_RNB_TEXT = r"(?!sprintf|format|paste|print|cat\b|str|deparse|names|chr|nchar|encode|warn|stop|list|env|is_|as_char|" \
    r"toupper|tolower|sub|gsub|grepl|regmatches|match_arg|pretty_names|quote|dput|fmt|text|label|class|typeof|inherits|is\b)"
PY_RNB = re.compile(r"^(?:(?:\w+\.)?r_%s\w+|_quantile|_median|_order|_ldsum|_wquantile|_?libm\.\w+)$" % _RNB_TEXT)
JL_RNB = re.compile(r"^(?:(?:\w+\.)*r_%s\w+|_median|_quantile|_order|_seq_len_out|seq_len_out|_rb_\w+|"
                    r"(?:SimLev\.)?RStats\.\w+|(?:SimLev\.)?RLibm\.\w+)$" % _RNB_TEXT)

NUM = r"(?:\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+(?:[eE][-+]?\d+)?)"
NUMLIT = re.compile(r"^[-+]?(?:%s)L?[if]?$|^(?:Inf|NaN|NA_real_|NA_integer_|NA|inf|nan|pi|π|TRUE|FALSE|True|False|"
                    r"true|false)$" % NUM)
FLOATLIT = re.compile(r"^[-+]?(?:\d+\.\d*|\.\d+|\d+\.?\d*[eE][-+]?\d+)$")
TOLNAME = re.compile(r"^(?:[A-Z][A-Z0-9_]{2,}|\w*(?:tol|eps|TOL|EPS)\w*|\.Machine\$double\.eps|eps\(\))$")

# ----------------------------------------------------------------------------------------------------------------------
# Leeren: Kommentare und Zeichenketten


def py_strip(text):
    lines = text.split("\n")
    out = [list(l) for l in lines]

    def blank(sr, sc, er, ec):
        for r in range(sr, er + 1):
            row = out[r - 1]
            a = sc if r == sr else 0
            b = ec if r == er else len(row)
            for c in range(a, min(b, len(row))):
                row[c] = " "
    try:
        for tok in tokenize.generate_tokens(io.StringIO(text).readline):
            typ = tok.type
            if typ in (tokenize.COMMENT, tokenize.STRING) or \
                    (hasattr(tokenize, "FSTRING_MIDDLE") and typ == tokenize.FSTRING_MIDDLE):
                (sr, sc), (er, ec) = tok.start, tok.end
                if typ == tokenize.STRING:
                    # Anführungszeichen stehen lassen
                    q = re.match(r"^[rRbBuUfF]*('''|\"\"\"|'|\")", tok.string)
                    ql = len(q.group(0)) if q else 0
                    qe = len(q.group(1)) if q else 0
                    if sr == er:
                        blank(sr, sc + ql, er, ec - qe)
                    else:
                        blank(sr, sc + ql, er, ec - qe)
                else:
                    blank(sr, sc, er, ec)
    except (tokenize.TokenError, IndentationError, SyntaxError):
        pass
    return "\n".join("".join(r) for r in out)


# ----------------------------------------------------------------------------------------------------------------------
# Funktion je Zeile

def r_funcs(path, nlines):
    owner = [""] * (nlines + 2)
    items = KK.r_items(path)
    for i, (name, zeile, raw, st) in enumerate(items):
        end = zeile + raw.count("\n")
        for z in range(zeile, min(end, nlines) + 1):
            owner[z] = name
    return owner


def py_funcs(text, nlines):
    owner = [""] * (nlines + 2)
    try:
        tree = ast.parse(text)
    except SyntaxError:
        return owner

    def mark(node, name):
        for z in range(node.lineno, (node.end_lineno or node.lineno) + 1):
            if z <= nlines:
                owner[z] = name
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            mark(node, node.name)
        elif isinstance(node, ast.ClassDef):
            mark(node, node.name)
            for sub in node.body:
                if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef)):
                    mark(sub, "%s.%s" % (node.name, sub.name))
    return owner


def jl_funcs(stripped, nlines):
    owner = [""] * (nlines + 2)
    L = KK.Lines(stripped)
    starts = [m.start() for m in KK._JL_START.finditer(stripped)]
    for i, s in enumerate(starts):
        e = starts[i + 1] if i + 1 < len(starts) else len(stripped)
        st = stripped[s:e]
        m = KK._JL_FN.match(st)
        name = m.group(1) if m else KK._jl_onedef(st)
        if name is None:
            mc = KK._JL_CONST.match(st)
            name = mc.group(1) if mc else ""
        z0, z1 = L.line(s), L.line(max(s, e - 1))
        for z in range(z0, min(z1, nlines) + 1):
            owner[z] = name
    return owner


# ----------------------------------------------------------------------------------------------------------------------
# Umgebende Aufrufe (Klammerstapel über die Datei)

def contexts(stripped, lang):
    """Je Position den Stapel der umgebenden Aufrufe: Liste von (start, ende, name) und eine Abfrage."""
    spans = []
    stack = []
    ident = re.compile(r"([.A-Za-z_][\w.$@:!]*)\s*$" if lang == "R" else r"([A-Za-z_][\w.!]*)\s*\.?$")
    for m in re.finditer(r"[()\[\]{}]", stripped):
        ch, p = m.group(0), m.start()
        if ch in "([{":
            name = "["
            if ch == "(":
                pre = stripped[max(0, p - 80):p]
                mi = ident.search(pre)
                name = mi.group(1) if mi else "("
                if lang == "R" and "::" in name:
                    name = name.split("::")[-1]
                if lang != "R":
                    name = name.split(".")[-1] if name not in ("(",) else name
            elif ch == "{":
                name = "{"
            stack.append((p, name))
        else:
            if stack:
                p0, name = stack.pop()
                spans.append((p0, p, name))
    spans.sort()
    return spans


class Ctx:
    def __init__(self, spans):
        self.spans = spans
        self.starts = [s[0] for s in spans]

    def at(self, pos):
        import bisect
        i = bisect.bisect_right(self.starts, pos)
        out = [s for s in self.spans[max(0, i - 400):i] if s[0] < pos <= s[1]]
        out.sort()
        return [s[2] for s in out if s[2] != "{"]


# ----------------------------------------------------------------------------------------------------------------------
# Operanden

def _ident_chars(lang):
    return r"[\w.$@]" if lang == "R" else (r"[\w.]" if lang == "Python" else r"[\w.!']")


def operand_left(s, p, lang):
    ic = re.compile(_ident_chars(lang))
    j = p - 1
    while j >= 0 and s[j] in " \t":
        j -= 1
    end = j + 1
    while j >= 0:
        ch = s[j]
        if ch in ")]}":
            d, k = 0, j
            while k >= 0:
                if s[k] in ")]}":
                    d += 1
                elif s[k] in "([{":
                    d -= 1
                    if d == 0:
                        break
                k -= 1
            if k < 0:
                break
            j = k - 1
            continue
        if ic.match(ch) or (lang == "R" and ch == ":" and j > 0 and s[j - 1] == ":"):
            j -= 1
            continue
        break
    return s[j + 1:end].strip(), j + 1


def operand_right(s, p, lang):
    ic = re.compile(_ident_chars(lang))
    j = p
    n = len(s)
    while j < n and s[j] in " \t":
        j -= 0
        j += 1
    start = j
    if j < n and s[j] in "-+!~":
        j += 1
    mnum = re.match(NUM + r"L?", s[j:])
    if mnum and mnum.group(0):
        j += len(mnum.group(0))
    while j < n:
        ch = s[j]
        if ch in "([{":
            d, k = 0, j
            while k < n:
                if s[k] in "([{":
                    d += 1
                elif s[k] in ")]}":
                    d -= 1
                    if d == 0:
                        break
                k += 1
            j = k + 1
            continue
        if ic.match(ch) or (lang == "R" and ch == ":" and j + 1 < n and s[j + 1] == ":"):
            j += 1
            continue
        break
    return s[start:j].strip(), j


def call_text(s, p_open):
    d, k = 0, p_open
    while k < len(s):
        if s[k] in "([{":
            d += 1
        elif s[k] in ")]}":
            d -= 1
            if d == 0:
                return s[p_open:k + 1]
        k += 1
    return s[p_open:]


# ----------------------------------------------------------------------------------------------------------------------
# Suche

OPS = {
    "R": re.compile(r"<<-|<-|->>|->|%/%|%%|%\*%|%o%|%in%|%\|\|%|%[^%\s]*%|<=|>=|==|!=|\*\*|[-+*/^<>]"),
    "Python": re.compile(r"\*\*=|//=|->|\+=|-=|\*=|/=|%=|@=|\*\*|//|<=|>=|==|!=|<<|>>|[-+*/%@<>]"),
    "Julia": re.compile(r"\.\+=|\.-=|\.\*=|\./=|\+=|-=|\*=|/=|\^=|÷=|->|=>|<:|>:|\.\.\.|\.<=|\.>=|\.==|\.!=|\.<|\.>|"
                        r"\.\+|\.-|\.\*|\./|\.\^|\.÷|\.\\|<=|>=|==|!=|===|!==|//|\|>|[-+*/^<>÷\\%]"),
}
ARITH = {
    "R": {"+", "-", "*", "/", "^", "**", "%/%", "%%", "%*%", "%o%"},
    "Python": {"+", "-", "*", "/", "**", "//", "%", "@", "+=", "-=", "*=", "/=", "**=", "//=", "%=", "@="},
    "Julia": {"+", "-", "*", "/", "^", "÷", "\\", "%", "//", ".+", ".-", ".*", "./", ".^", ".÷", ".\\", "+=", "-=", "*=",
              "/=", "^=", "÷=", ".+=", ".-=", ".*=", "./="},
}
CMP = {"<", "<=", ">", ">=", ".<", ".<=", ".>", ".>=", "==", "!=", ".==", ".!="}


def is_unary(s, p, lang):
    j = p - 1
    while j >= 0 and s[j] in " \t":
        j -= 1
    if j < 0:
        return True
    ch = s[j]
    if re.match(r"[\w)\]}'.]", ch):
        # Exponent einer Zahl (1e-5)
        if ch in "eE" and re.search(r"(?<![\w.])\d+\.?\d*[eE]$", s[:j + 1]):
            return True
        # Schlüsselwörter
        mw = re.search(r"([A-Za-z_]\w*)$", s[:j + 1])
        if mw and mw.group(1) in ("return", "else", "in", "if", "elif", "and", "or", "not", "while", "for", "yield",
                                  "lambda", "repeat", "function", "begin", "do", "then", "is"):
            return True
        return False
    return True


def scan_file(rel, text, lang):
    if lang == "R":
        st = KK.r_strip(text)
    elif lang == "Python":
        st = py_strip(text)
    else:
        st = KK.jl_strip(text)
    lines = st.split("\n")
    nl = len(lines)
    if lang == "R":
        owner = r_funcs(os.path.join(ROOT, rel), nl)
    elif lang == "Python":
        owner = py_funcs(text, nl)
    else:
        owner = jl_funcs(st, nl)
    ctx = Ctx(contexts(st, lang))
    offs = [0]
    for ln in lines:
        offs.append(offs[-1] + len(ln) + 1)
    funs = {"R": set(R_FUN), "Python": set(PY_FUN), "Julia": set(JL_FUN)}[lang]
    sels = {"R": set(R_SEL), "Python": set(PY_SEL), "Julia": set(JL_SEL)}[lang]
    rnb = {"R": None, "Python": PY_RNB, "Julia": JL_RNB}[lang]
    callre = re.compile(r"(?<![\w$@])((?:[A-Za-z_][\w]*(?:::|\.))*[.A-Za-z_][\w.!]*)\s*(\.?)\(") if lang != "Python" \
        else re.compile(r"(?<![\w])((?:[A-Za-z_]\w*\.)*[A-Za-z_]\w*)\s*()\(")
    out = []
    for i, s in enumerate(lines):
        z = i + 1
        if not s.strip():
            continue
        head = ""
        if lang != "R":
            mh = re.match(r"\s*(if|elif|elseif|while|for)\b", s)
            if mh:
                head = {"elif": "if", "elseif": "if"}.get(mh.group(1), mh.group(1))
        fn = owner[z] if z < len(owner) else ""

        def add(art, ausdruck, pos):
            c = ctx.at(offs[i] + pos)
            if head:
                c = [head] + c
            nxt = ""
            for k in range(i + 1, min(i + 4, nl)):
                if lines[k].strip():
                    nxt = lines[k]
                    break
            out.append({"datei": rel, "zeile": z, "funktion": fn, "art": art, "ausdruck": ausdruck.strip(),
                        "in": " ".join(c), "zeile_text": s, "naechste": nxt})
        # Aufrufe
        for m in callre.finditer(s):
            full = m.group(1).rstrip(".")
            if re.search(r"(?:\bdef|\bfunction)\s+(?:[\w.]+\.)?$", s[:m.start()]):
                continue   # Definition, kein Aufruf
            if lang == "Julia" and m.start() == 0 and KK._jl_onedef(s) == full.split(".")[-1]:
                continue   # Kurzdefinition name(...) = …
            if lang == "R" and m.start() > 0 and s[m.start() - 1] == ".":
                continue
            base = full.split("::")[-1] if lang == "R" else full.split(".")[-1]
            if lang == "R" and "::" not in full and "." in full and base not in funs and base not in sels:
                base = full
            art = None
            if rnb and rnb.match(full):
                art = "Funktion"
            elif lang == "Python" and "." not in full:
                if base in ("max", "min", "sum", "round", "abs", "pow", "divmod"):
                    art = "Funktion"
                elif base == "sorted":
                    art = "Auswahl"
            elif base in sels:
                art = "Auswahl"
            elif base in funs:
                art = "Funktion"
            if art is None:
                continue
            p_open = m.end() - 1
            add(art, full + call_text(s, p_open)[:200], m.start())
        # Rechenzeichen und Vergleiche
        for m in OPS[lang].finditer(s):
            op = m.group(0)
            if op in ARITH[lang]:
                if op in ("-", "+", "*", "**", "@", ".-", ".+") and is_unary(s, m.start(), lang):
                    continue
                if lang == "Python" and op == "@" and re.match(r"\s*@", s):
                    continue
                if lang == "R" and op == "^" and False:
                    continue
                left, lp = operand_left(s, m.start(), lang)
                right, rp = operand_right(s, m.end(), lang)
                if not left and op not in ("+=", "-=", "*=", "/=", "**=", "//=", "%=", "@=", "^=", "÷=", ".+=",
                                           ".-=", ".*=", "./="):
                    continue
                if NUMLIT.match(left or "x") and NUMLIT.match(right or "x"):
                    continue
                if lang == "Julia" and op == "*" and (re.search(r'"\s*$', s[:m.start()]) or
                                                       re.match(r'\s*"', s[m.end():])):
                    continue   # Verkettung von Zeichenketten
                if lang == "Python" and op in ("+", "-", "+=", "|", "*") and (left.startswith(("[", "(", "{", "set(", "list(",
                                                                                     "tuple(")) or
                                                               right.startswith(("[", "{", "set(", "list(", "tuple("))):
                    continue   # Listen, Tupel, Mengen
                if lang == "Python" and op in ("+", "*") and (re.search(r"['\"]\s*$", s[:m.start()]) or
                                                              re.match(r"\s*[rbuf]*['\"]", s[m.end():])):
                    continue   # Verkettung von Zeichenketten
                add("Arithmetik", "%s %s %s" % (left, op, right), m.start())
            elif op in CMP:
                left, lp = operand_left(s, m.start(), lang)
                right, rp = operand_right(s, m.end(), lang)
                if not left or not right:
                    continue
                lnum, rnum = bool(NUMLIT.match(left)), bool(NUMLIT.match(right.lstrip("-")) or NUMLIT.match(right))
                if lnum and rnum:
                    continue
                if op.lstrip(".") in ("==", "!="):
                    if not (FLOATLIT.match(left) or FLOATLIT.match(right) or TOLNAME.match(left) or
                            TOLNAME.match(right)):
                        continue
                else:
                    if left in ("TRUE", "FALSE", "true", "false", "True", "False") or \
                            right in ("TRUE", "FALSE", "true", "false", "True", "False"):
                        continue
                    if not (lnum or rnum or TOLNAME.match(left) or TOLNAME.match(right)):
                        continue
                add("Vergleich", "%s %s %s" % (left, op, right), m.start())
    return out


# ----------------------------------------------------------------------------------------------------------------------
# Regeln

class Regel:
    def __init__(self, nr, sprache, ort, muster, kategorie, begruendung):
        self.nr, self.sprache, self.kategorie, self.begruendung = nr, sprache, kategorie, begruendung
        self.ort, self.muster = ort, muster
        if "::" in ort:
            self.datei, f = ort.split("::", 1)
            self.fun = re.compile(f)
        else:
            self.datei, self.fun = ort, None
        self.teile = []
        for t in muster.split(" && "):
            t = t.strip()
            for pre in ("in:", "zeile:", "art:", "naechste:"):
                if t.startswith(pre):
                    self.teile.append((pre[:-1], re.compile(t[len(pre):])))
                    break
            else:
                self.teile.append(("ausdruck", re.compile(t)))
        self.treffer = 0

    def passt(self, lang, f):
        if self.sprache not in ("*", lang):
            return False
        if not any(fnmatch.fnmatchcase(d, self.datei) for d in (f["datei"],) + HERKUNFT.get(f["datei"], ())):
            return False
        if self.fun is not None and not self.fun.fullmatch(f["funktion"]):
            return False
        for art, rx in self.teile:
            val = {"ausdruck": f["ausdruck"], "in": f["in"], "zeile": f["zeile_text"], "art": f["art"],
                   "naechste": f["naechste"]}[art]
            if not rx.search(val):
                return False
        return True


def lade_regeln(path):
    regeln = []
    if not os.path.exists(path):
        return regeln
    makros = {}
    with open(path, encoding="utf-8") as fh:
        kopf = None
        for nr, ln in enumerate(fh, 1):
            ln = ln.rstrip("\n")
            if ln.startswith("#def "):
                name, _, rx = ln[5:].partition("\t")
                for k, v in makros.items():
                    rx = rx.replace("{%s}" % k, v)
                makros[name.strip()] = rx
                continue
            if not ln.strip() or ln.startswith("#"):
                continue
            for k, v in makros.items():
                ln = ln.replace("{%s}" % k, v)
            teile = ln.split("\t")
            if kopf is None:
                kopf = teile
                continue
            d = dict(zip(kopf, teile))
            try:
                regeln.append(Regel(d.get("id", str(nr)), d["sprache"], d["ort"], d["muster"], d["kategorie"],
                                    d.get("begruendung", "")))
            except (KeyError, re.error) as e:
                raise SystemExit("erlaubt.tsv Zeile %d: %s" % (nr, e))
    return regeln


KATEGORIEN = ("Prüfung", "Größe", "Kerneingabe", "Umwandlung", "Anzeige", "Hülle", "Datum", "Text",
              "Sortierung nach Namen", "Protokoll", "Laufzeit", "Hinweis")


def vorschlag(f):
    if f["art"] == "Auswahl":
        return "Auswahl"
    if f["art"] == "Vergleich" or re.search(r"(^| )if\b|(^| )ifelse\b|(^| )while\b", f["in"]) or \
            re.match(r"\s*(if|while)\b", f["zeile_text"]):
        return "Steuert"
    return "Ergebnis"


def modul(rel):
    """Modulname über die Sprachen gleich: Dateiname ohne Endung und ohne führenden Unterstrich (__init__ -> init)."""
    b = os.path.splitext(os.path.basename(rel))[0]
    if b == "__init__":
        return "init"
    return b[1:] if b.startswith("_") else b


def dateien(root):
    out = []
    for f in sorted(os.listdir(os.path.join(root, "r", "R"))):
        if f.endswith(".R"):
            out.append(("R", os.path.join("r", "R", f)))
    for f in sorted(os.listdir(os.path.join(root, "python", "simlev"))):
        if f.endswith(".py"):
            out.append(("Python", os.path.join("python", "simlev", f)))
    for f in sorted(os.listdir(os.path.join(root, "julia", "src"))):
        if f.endswith(".jl"):
            out.append(("Julia", os.path.join("julia", "src", f)))
    return out


ROOT = None


HERKUNFT = {}   # Datei des Prüfzugangs -> Dateien, aus denen ihre Einheiten kamen (register/umbenennung.tsv)


def lade_herkunft(root):
    h = collections.defaultdict(set)
    p = os.path.join(root, "register", "umbenennung.tsv")
    if os.path.exists(p):
        with open(p, encoding="utf-8") as fh:
            k = fh.readline().rstrip("\n").split("\t")
            for z in fh:
                d = dict(zip(k, z.rstrip("\n").split("\t")))
                if "Prüfzugang" in d.get("schritt", ""):
                    h[d["neu"]].add(d["alt"])
    return {n: tuple(sorted(a)) for n, a in h.items()}


def lauf(root, erlaubt):
    global ROOT, HERKUNFT
    ROOT = root
    HERKUNFT = lade_herkunft(root)
    regeln = lade_regeln(erlaubt)
    funde = []
    for lang, rel in dateien(root):
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        for f in scan_file(rel, text, lang):
            f["sprache"] = lang
            f["modul"] = modul(rel)
            for r in regeln:
                if r.passt(lang, f):
                    r.treffer += 1
                    if r.kategorie == "echt":
                        f["kategorie"], f["regel"] = vorschlag(f), ""
                    else:
                        f["kategorie"], f["regel"] = r.kategorie, r.nr
                    break
            else:
                f["kategorie"], f["regel"] = vorschlag(f), ""
            funde.append(f)
    return funde, regeln


LANGS = ("R", "Python", "Julia")


def bericht(funde, regeln, echt_only, out=sys.stdout):
    echt = [f for f in funde if not f["regel"]]
    zeilen = lambda fs: len({(f["datei"], f["zeile"]) for f in fs})
    p = lambda *a: print(*a, file=out)
    p("Restliste: %d Fundstellen in %d Zeilen; echt %d Fundstellen in %d Zeilen; erlaubt %d" % (
        len(funde), zeilen(funde), len(echt), zeilen(echt), len(funde) - len(echt)))
    for L in LANGS:
        fl = [f for f in funde if f["sprache"] == L]
        el = [f for f in echt if f["sprache"] == L]
        p("  %-6s gesamt %5d (%5d Zeilen), echt %5d (%5d Zeilen)" % (L, len(fl), zeilen(fl), len(el), zeilen(el)))
    if not echt_only:
        kat = collections.Counter(f["kategorie"] for f in funde if f["regel"])
        p("Erlaubt je Kategorie: " + ", ".join("%s %d" % (k, kat.get(k, 0)) for k in KATEGORIEN))
        unbenutzt = [r.nr for r in regeln if r.treffer == 0]
        if unbenutzt:
            p("Regeln ohne Treffer: " + ", ".join(unbenutzt))
    mods = collections.defaultdict(lambda: collections.Counter())
    for f in echt:
        mods[f["modul"]][f["sprache"]] += 1
    p("Echt je Modul (R, Python, Julia, gesamt):")
    for m in sorted(mods, key=lambda m: (-sum(mods[m].values()), m)):
        c = mods[m]
        p("  %-24s %4d %4d %4d %5d" % (m, c["R"], c["Python"], c["Julia"], sum(c.values())))


TSV_COLS = ["sprache", "modul", "datei", "zeile", "funktion", "art", "ausdruck", "kategorie", "regel"]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("repo")
    ap.add_argument("--echt", action="store_true", help="nur Stellen ohne Regel; Rückgabewert 1, wenn es welche gibt")
    ap.add_argument("--tsv", help="Fundstellen als TSV")
    ap.add_argument("--erlaubt", default=os.path.join(HERE, "erlaubt.tsv"))
    a = ap.parse_args(argv)
    t0 = time.time()
    root = os.path.abspath(a.repo)
    funde, regeln = lauf(root, a.erlaubt)
    bericht(funde, regeln, a.echt)
    if a.tsv:
        with open(a.tsv, "w", encoding="utf-8", newline="\n") as fh:
            fh.write("\t".join(TSV_COLS) + "\n")
            for f in funde:
                if a.echt and f["regel"]:
                    continue
                fh.write("\t".join(str(f[c]).replace("\t", " ") for c in TSV_COLS) + "\n")
    print("Laufzeit %.1f s" % (time.time() - t0))
    if a.echt:
        return 1 if any(not f["regel"] for f in funde) else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
