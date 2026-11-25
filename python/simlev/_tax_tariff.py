"""Einkommensteuertarif und Solidaritätszuschlag als Datei (Gegenstück zu ``tax_tariff.R``).

* :func:`tax_tariff` liest und prüft eine Tarifdatei (Standard: neueste mitgelieferte
  ``simlev/data/steuertarif_<VZ>.csv``, derzeit VZ 2026, wie ``inst/extdata/steuertarif_<VZ>.csv`` in R).
* Tarifliche Einkommensteuer und Soli rechnet der Tarifkern ``core/tariff_core_impl.h`` (die
  Python-Fassungen ``tariff_income_tax``/``tariff_soli`` sind als ungenutzt entfallen).

Verwendet von ``simulation(tax=tax_profile(income=income_tariff(taxable_income, tariff)))``.
"""
from __future__ import annotations

import math
import os
import re
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)
from typing import Any

import numpy as np
import pandas as pd

from ._r.rformat import r_format1, r_round, r_signif, r_sprintf
from ._r.rlist import RList, _PrintFormat
from ._r.rnum import NA_REAL
from ._pruefen import chk_as_num, chk_int1, chk_stop
from ._pruefen import chk_msg   # seit 1.6.6

__all__ = ["SimLevTaxTariff", "SimLevTaxTariffCompare", "tax_tariff", "tax_tariff_compare", "default_tariff_file"]

_DATA_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data")
_YEAR_RE = re.compile(r"^steuertarif_[0-9]{4}\.csv$")


def _tariff_years() -> list:
    """Veranlagungsjahre der mitgelieferten Tarifdateien ``data/steuertarif_<VZ>.csv`` (aufsteigend)."""
    try:
        names = os.listdir(_DATA_DIR)
    except OSError:
        return []
    return sorted(int(n[12:16]) for n in names if _YEAR_RE.match(n))


def default_tariff_file() -> str:
    """Pfad der neuesten mitgelieferten Tarifdatei (seit 1.6.6 ``data/steuertarif_<VZ>.csv``; R:
    ``tax_tariff()$file``); ohne Jahresdateien der Pfad von ``data/steuertarif.csv``."""
    ys = _tariff_years()
    if not ys:
        return os.path.join(_DATA_DIR, "steuertarif.csv")
    return os.path.join(_DATA_DIR, "steuertarif_%d.csv" % ys[-1])


def _as_numeric(s: Any) -> float:
    """``as.numeric()`` für eine Zeichenkette (NA bei ungültigem Text); seit 1.6.4 nur ASCII-Ziffern und -Leerraum,
    gemeinsame Hilfe :func:`simlev._pruefen.chk_as_num`."""
    return chk_as_num(s)


def _split_csv_line(line: str) -> list[str]:
    """Felder einer CSV-Zeile (Komma, Anführungszeichen wie ``read.csv``).

    Wie ``read.csv(strip.white = TRUE)`` werden nur Leerzeichen und Tabulatoren außerhalb der Anführungszeichen
    abgeschnitten; seit 1.6.5 bleibt der Inhalt eines Felds in Anführungszeichen unverändert (bis 1.6.4
    auch gekürzt, R lehnte z. B. ``" zone "`` ab, Python las ``zone``)."""
    out, cur, q = [], [], False
    quoted, qend = False, 0   # Feld mit Anführungszeichen; Länge des Inhalts beim Schließen
    def field():
        if not quoted:
            return "".join(cur).strip(" \t")
        return "".join(cur[:qend]) + "".join(cur[qend:]).rstrip(" \t")
    i = 0
    while i < len(line):
        ch = line[i]
        if q:
            if ch == '"':
                if i + 1 < len(line) and line[i + 1] == '"':
                    cur.append('"')
                    i += 1
                else:
                    q = False
                    qend = len(cur)
            else:
                cur.append(ch)
        elif ch == '"':
            if not quoted and not "".join(cur).strip(" \t"):
                cur = []   # Leerraum vor dem öffnenden Anführungszeichen
            q = True
            quoted = True
        elif ch == ",":
            out.append(field())
            cur, quoted, qend = [], False, 0
        else:
            cur.append(ch)
        i += 1
    out.append(field())
    return out


class SimLevTaxTariff(_PrintFormat):
    """Einkommensteuertarif (R-Klasse ``SimLevTaxTariff``).

    Felder wie in R: ``zones`` (``pandas.DataFrame`` mit ab, bezug, teiler, a, b, c),
    ``soli`` (``dict`` freigrenze, satz, milderung; Sätze in Prozent), ``geltung`` (Text oder
    ``None``) und ``file`` (Pfad).
    """

    def __init__(self, zones: pd.DataFrame, soli: dict, geltung: str | None, file: str,
                 waehrung: float | None = None, rundung: dict | None = None):
        self.zones = zones
        self.soli = soli
        self.geltung = geltung
        self.file = file
        # seit 1.6.6: nur, wenn die Datei die Zeile waehrung bzw. rundung hat (wie in R)
        self.waehrung = waehrung
        self.rundung = rundung

    def __getitem__(self, key: str) -> Any:
        return getattr(self, key)

    def keys(self) -> list[str]:
        return ["zones", "soli", "geltung", "file"] + (["waehrung"] if self.waehrung is not None else []) + \
            (["rundung"] if self.rundung is not None else [])

    def _copy(self) -> "SimLevTaxTariff":
        return SimLevTaxTariff(self.zones.copy(), dict(self.soli), self.geltung, self.file, self.waehrung,
                               None if self.rundung is None else dict(self.rundung))

    def format(self, income=(20000, 50000, 100000)) -> str:
        """Druckausgabe wie ``print.SimLevTaxTariff(x, income = c(20000, 50000, 100000))`` (seit 1.6.6: Formeln wie
        § 32a Abs. 1 EStG, Grundfreibetrag, Spitzensteuersatz, Soli, Beispielwerte für ``income``; None = keine)."""
        inc = _chk_income(income, "print")
        return "\n".join(_tariff_lines(self, inc))

    def print(self, income=(20000, 50000, 100000)):
        print(self.format(income))
        return self

    def __repr__(self) -> str:
        return self.format()

    __str__ = __repr__


def tax_tariff(file: str | None = None, *, year: Any = None) -> SimLevTaxTariff:
    """Einkommensteuertarif (§ 32a Abs. 1 EStG) und Soli (§§ 3, 4 SolZG) aus einer CSV-Datei lesen.

    Liest den Einkommensteuertarif (§ 32a Abs. 1 EStG) und den Solidaritätszuschlag (§§ 3, 4 SolZG) aus einer
    CSV-Datei, prüft sie und liefert ein Objekt für ``simulation(tax = tax_profile(income =
    income_tariff(taxable_income, tariff)))``. Mitgeliefert wird die Rechtslage ab VZ 2026 (Einzelveranlagung,
    Grundtarif; kein Splitting). Für eine künftige Rechtslage genügt es, die Datei auszutauschen bzw. eine eigene
    Datei anzugeben; der Code bleibt unverändert.

    Args:
        file: Zeichenkette oder None. Pfad der Tarifdatei; None = mitgelieferte Datei (``year``; ohne ``year`` die
            neueste, seit 1.6.6 ``data/steuertarif_<VZ>.csv``, bis 1.6.5 ``steuertarif.csv``).
            Zahlen der Datei seit 1.6.4 nur mit ASCII-Ziffern und -Leerzeichen, unabhängig von der Spracheinstellung
            (z. B. ein geschütztes Leerzeichen ist ein Fehler); ein UTF-8-BOM am Anfang wird übergangen.
        year: ganze Zahl oder None (seit 1.6.6). Veranlagungsjahr 2000 bis 2026: liest die mitgelieferte Datei
            ``steuertarif_<year>.csv`` (Rechtslage des Jahres mit Quellen im Kopf der Datei). ``file`` und ``year``
            schließen sich aus; ohne beides gilt die neueste mitgelieferte Datei (ab VZ 2026).

    Returns:
        Objekt der Klasse "SimLevTaxTariff" (Liste) mit ``zones`` (DataFrame ab, bezug, teiler, a, b, c), ``soli``
        (Liste freigrenze, satz, milderung; Sätze in Prozent), ``geltung`` (Text aus der Datei) und ``file``
        (Pfad). print() zeigt Geltung, Zonen und Soli.

    Details:
        Dateiformat (Basis-R lesbar mit ``read.csv(file, comment.char = "#")``; Komma als Trennzeichen, Punkt als
        Dezimalzeichen; Zeilen mit ``#`` sind Kommentare, eine Kommentarzeile ``# Geltung: ...`` wird als Geltung
        angezeigt). Spalten ``art, ab, bezug, teiler, a, b, c``:

        - art = "zone": Tarifzone: gilt für x ≥ ``ab`` (x = zu versteuerndes Einkommen, auf volle Euro
          abgerundet); Steuer (a u + b) u + c mit u = (x - bezug) / teiler, danach auf volle Euro abgerundet.
          Lineare Zonen: ``a = 0, bezug = 0, teiler = 1``, ``b`` = Satz als Anteil, ``c`` = Abzugsbetrag.
        - art = "soli": genau eine Zeile: ``ab`` = Freigrenze in EUR Einkommensteuer, ``a`` = Zuschlagsatz in
          Prozent, ``b`` = Milderungssatz in Prozent.

        Einheiten: ``ab``, ``bezug``, ``teiler`` und ``c`` in EUR; bei Progressionszonen (``teiler = 10000``, u
        dimensionslos) auch ``a``, ``b`` in EUR; bei linearen Zonen (``a = 0, bezug = 0, teiler = 1``) ist ``b``
        der Grenzsteuersatz als Anteil (``0.42`` für 42 %, nicht 42); die Soli-Sätze dagegen in Prozent (``5.5``
        für 5,5 %).

        Geprüft wird (seit 1.6.4 auch: kein Ordner, Kodierung UTF-8, ein UTF-8-BOM am Anfang wird übergangen,
        geschlossene Anführungszeichen, keine Pflichtspalte doppelt, Zahlen nur mit ASCII-Ziffern): Komma als Trennzeichen (wird nur eine Spalte gelesen, z. B. Semikolon-CSV, bzw. hat eine
        Zeile mehr Felder als die Kopfzeile, z. B. Dezimalkomma: Fehler mit Hinweis), Pflichtspalten vorhanden,
        ``art`` nur "zone", "soli", "waehrung" oder "rundung", alle benötigten Werte numerisch und endlich, ``teiler > 0``, Zonen streng
        aufsteigend mit erster Zone ab 0, genau eine soli-Zeile mit Sätzen von 0 bis 100. Plausibilität: Der
        Grenzsteuersatz jeder Zone (Ableitung (2 a u + b) / teiler) muss an beiden Rändern (Zonenbeginn und
        letzter Euro der Zone; letzte Zone: bei 10 Mio. EUR) zwischen 0 und 1 liegen, und die Steuer darf an
        diesen Stellen das Einkommen nicht übersteigen (T(x) ≤ x); sonst Fehler mit Zeile, Wert und Hinweis auf
        die Einheiten. Springt der Tarif an einer Zonengrenze um mehr als 1 EUR (Formel der vorigen und der neuen
        Zone an der Grenze), wird gewarnt.

        Rechenregeln (intern): tarifliche ESt T(x): x auf volle Euro abrunden (negativ: 0), Formel der Zone mit
        dem größten ``ab <= x``, Ergebnis auf volle Euro abrunden. Soli S(E) auf die ESt E: 0, wenn E die
        Freigrenze nicht übersteigt, sonst min(a / 100 · E, b / 100 · (E - Freigrenze)) (Milderungszone),
        Bruchteile eines Cents bleiben außer Ansatz.

        Mitgelieferter Tarif (ab VZ 2026): bis 12 348 EUR 0; 12 349 bis 17 799: (914,51 y + 1 400) y; 17 800 bis
        69 878: (173,10 z + 2 397) z + 1 034,87; 69 879 bis 277 825: 0,42 x - 11 135,63; ab 277 826: 0,45 x - 19
        470,38 mit y = (x - 12 348) / 10 000, z = (x - 17 799) / 10 000. Soli 5,5 % über der Freigrenze 20 350
        EUR, höchstens 11,9 % des Mehrbetrags.

        Seit 1.6.6 zusätzlich je höchstens eine Zeile ``waehrung`` (``ab`` = Einheiten der
        Tarifwährung je EUR, z. B. ``waehrung,1.95583,,,,,`` für die DM-Tarife 2000 und 2001; alle Beträge der Datei
        sind dann in der Tarifwährung) und ``rundung`` (Tabellenstufen nach § 32a Abs. 2 und 3 EStG bis VZ 2003, z. B.
        ``rundung,54,27,,3,,``: ``ab`` = Stufe, ganze Zahl >= 1; ``bezug`` = Zuschlag, ganze Zahl von 0 bis Stufe - 1;
        ``a`` = Dezimalstellen 0 bis 6 der Zwischenergebnisse nach dem Horner-Schema oder leer; bei Stufe > 1 sind alle
        Zonengrenzen Vielfache der Stufe). Rechnung dann: zvE in EUR mal Kurs, auf volle Einheiten abgerundet, auf ein
        Vielfaches der Stufe abgerundet und um den Zuschlag erhöht; a u und (a u + b) u auf die Stellen gekürzt; ESt
        und Soli in der Tarifwährung abgerundet, danach durch den Kurs geteilt (in EUR ungerundet). Bei Tabellenstufen
        warnt die Sprungprüfung erst, wenn der Sprung eine Stufe zum Grenzsteuersatz plus 1 übersteigt. Dateien ohne
        diese Zeilen gelten unverändert; SimLev bis 1.6.5 lehnt Dateien mit ihnen ab.

        Mitgeliefert (seit 1.6.6): ``steuertarif_2000.csv`` bis ``steuertarif_2026.csv``, je Veranlagungsjahr eine, mit
        Fundstellen im Kopf (2000, 2001 in DM; 2000 bis 2003 mit Tabellenstufen; rückwirkend geänderte Jahre in der
        endgültigen Fassung; § 32c EStG 2007 nicht abgebildet; 2001 bis 2003 ohne unabhängigen Vergleich);
        ``steuertarif.csv`` bleibt als Kopie der neuesten Datei. Es gilt ein Tarif für alle Simulationsjahre.

        ``print()`` (seit 1.6.6; Python ``x.print(income=...)`` bzw. ``x.format(income=...)``) zeigt die Formeln der
        Zonen wie in § 32a Abs. 1 EStG, Grundfreibetrag, Spitzensteuersatz, den Soli in Worten und Beispielwerte für
        ``income`` (Standard 20 000, 50 000, 100 000 EUR; None = keine): ESt und Soli in EUR, Durchschnittssteuersatz
        (ESt / zvE) und Grenzsteuersatz (Ableitung der Zonenformel) in Prozent. Vergleich zweier Tarife:
        :func:`tax_tariff_compare`.

    Beispiel::

        import simlev
        print(simlev.tax_tariff())
        simlev.tax_tariff(year=2001).print(income=[15000, 40000])
    """
    # seit 1.6.6: year wählt die mitgelieferte Datei steuertarif_<VZ>.csv; ohne file und
    # year gilt die neueste mitgelieferte Datei
    if file is not None and year is not None:
        chk_stop("t.file_year")
    if file is None:
        return _tariff_shipped(year)
    return _tax_tariff_read(file)[0]


_DEFAULT_CACHE: dict = {}


def _tariff_shipped(year) -> SimLevTaxTariff:
    """Mitgelieferter Tarif eines Veranlagungsjahres (None: das neueste). Je Prozess und Jahr gemerkt (seit 1.6.3;
    Studien lesen ihn sonst je Lauf), solange Pfad, Änderungszeit und Größe gleich sind; gemerkt wird nur ein Ergebnis
    ohne Warnung, zurück kommt eine Kopie."""
    if year is None:   # schneller Weg: gemerkte neueste Datei unverändert
        hit = _DEFAULT_CACHE.get("neueste")
        if hit is not None:
            try:
                st = os.stat(hit[0][0])
                if (hit[0][0], st.st_mtime_ns, st.st_size) == hit[0]:
                    return hit[1]._copy()
            except OSError:
                pass
    ys = _tariff_years()
    if not ys:
        chk_stop("t.keine_dateien")
    if year is not None:
        chk_int1(year, "tax_tariff", "year", lo=ys[0], hi=ys[-1])
    y = ys[-1] if year is None else int(float(year))
    file = os.path.join(_DATA_DIR, "steuertarif_%d.csv" % y)
    if not os.path.exists(file):
        chk_stop("t.jahr_fehlt", y, y)
    try:
        st = os.stat(file)
        key = (os.path.realpath(os.path.abspath(file)), st.st_mtime_ns, st.st_size)
    except OSError:
        key = None
    hit = _DEFAULT_CACHE.get(y)
    if key is not None and hit is not None and hit[0] == key:
        if year is None:
            _DEFAULT_CACHE["neueste"] = hit
        return hit[1]._copy()
    out = _tax_tariff_read(file)
    if key is not None and out[1]:
        _DEFAULT_CACHE[y] = (key, out[0]._copy())
        if year is None:
            _DEFAULT_CACHE["neueste"] = _DEFAULT_CACHE[y]
    return out[0]


def _tax_tariff_read(file) -> tuple:
    """``tax_tariff(file)``: (Tarif, ohne Sprungwarnung?)."""
    if not isinstance(file, (str, os.PathLike)):
        chk_stop("a.m_tax_tariff_read")
    file = os.fspath(file)
    if not os.path.exists(file):
        chk_stop("a.m_tax_tariff_read_2", file)
    # seit 1.6.4: Ordner, Kodierung und Anführungszeichen vorab mit Meldung; ein UTF-8-BOM am
    # Dateianfang (Excel "CSV UTF-8") wird übergangen
    if os.path.isdir(file):
        chk_stop("e1.tarif_ordner", "tax_tariff", file)
    with open(file, "rb") as fh:
        rawb = fh.read()
    if b"\x00" in rawb:   # seit 1.6.5: NUL-Byte vorab ablehnen, in allen drei Sprachen gleich
        chk_stop("a.tarif_nul", "tax_tariff", file)
    try:
        txt = rawb.decode("utf-8")
    except UnicodeDecodeError:
        chk_stop("e1.tarif_utf8", "tax_tariff", file)
    if txt.startswith("\ufeff"):
        txt = txt[1:]
    # seit 1.6.7 Zeilenende LF, CRLF oder nur CR wie R's readLines und Julia (bis 1.6.6 splitlines(), das auch an
    # Seitenvorschub, senkrechtem Tabulator, U+001C bis U+001E, U+0085, U+2028 und U+2029 trennte)
    raw = re.split(r"\r\n|\r|\n", txt)
    if raw and raw[-1] == "":
        raw.pop()
    # seit 1.6.7 nur ASCII-Leerraum (Leerzeichen, Tabulator) zwischen #, Geltung und dem Doppelpunkt wie in R
    gl = [ln for ln in raw if re.match(r"^#[ \t]*Geltung[ \t]*:", ln)]
    # seit 1.6.4 wie R's trimws nur [ \t\r\n] abschneiden (bis dahin auch Unicode-Leerraum)
    geltung = re.sub(r"^#[ \t]*Geltung[ \t]*:", "", gl[0]).strip(" \t\r\n") if gl else None
    body = [re.sub(r"#.*$", "", ln).strip(" \t\r\n") for ln in raw]
    body = [ln for ln in body if ln]
    if body:
        if any(ln.count('"') % 2 == 1 for ln in body):
            chk_stop("e1.tarif_quote", "tax_tariff", file)
        nf = [ln.count(",") + 1 for ln in body]
        # seit 1.6.4 ohne die Zeileninhalte; die Datenzeile bleibt als Ort
        if nf[0] == 1:
            raise ValueError(
                chk_msg("a.m_tax_tariff_read_3", file, (" " + chk_msg("t.hinweis_semikolon"))
                        if ";" in body[0] else ""))
        for i in range(1, len(nf)):
            if nf[i] != nf[0]:
                raise ValueError(
                    chk_msg("m.tax_tariff_read", file, i, nf[i], nf[0]))
    if not body:
        chk_stop("a.m_tax_tariff_read_5", file)
    header = _split_csv_line(body[0])
    rows = [_split_csv_line(ln) for ln in body[1:]]
    d = {h: [r[j] if j < len(r) else "" for r in rows] for j, h in enumerate(header)}
    need = ["art", "ab", "bezug", "teiler", "a", "b", "c"]
    dup = [c for c in need if header.count(c) > 1]   # seit 1.6.4: Pflichtspalte doppelt
    if dup:
        chk_stop("e1.tarif_doppelt", "tax_tariff", file, dup[0])
    miss = [c for c in need if c not in d]
    if miss:
        raise ValueError(chk_msg("m.tax_tariff_read_2", file, ", ".join(miss), ",".join(need)))
    art = [a.lower() for a in d["art"]]
    # seit 1.6.6 auch waehrung und rundung (Tarifwährung, Tabellenstufen)
    bad = [i for i, a in enumerate(art) if a not in ("zone", "soli", "waehrung", "rundung")]
    if bad:
        chk_stop("t.art", bad[0] + 1)

    def num(col: str, rws: list[int]) -> list[float]:
        v = [_as_numeric(d[col][i]) for i in rws]
        nb = [k for k, x in enumerate(v) if not math.isfinite(x)]
        if nb:
            i = rws[nb[0]]
            raise ValueError(chk_msg("m.num", col, i + 1, art[i]))
        return v

    zr = [i for i, a in enumerate(art) if a == "zone"]
    sr = [i for i, a in enumerate(art) if a == "soli"]
    if not zr:
        chk_stop("a.m_num")
    if len(sr) != 1:
        raise ValueError(chk_msg("m.num_2", len(sr)))
    zd = {c: num(c, zr) for c in ("ab", "bezug", "teiler", "a", "b", "c")}
    z = pd.DataFrame(zd)
    ab = zd["ab"]
    if ab[0] != 0:
        chk_stop("a.m_num_2")
    for k in range(len(ab) - 1):
        if ab[k + 1] - ab[k] <= 0:
            raise ValueError(chk_msg("m.num_3", k + 2))
    for k, t in enumerate(zd["teiler"]):
        if t <= 0:
            raise ValueError(chk_msg("m.num_4", k + 1))
    soli = {"freigrenze": num("ab", sr)[0], "satz": num("a", sr)[0], "milderung": num("b", sr)[0]}
    if soli["freigrenze"] < 0:
        chk_stop("a.m_num_3")
    for s in ("satz", "milderung"):
        if soli[s] < 0 or soli[s] > 100:
            chk_stop("a.m_num_4", chk_msg("t.soli_zuschlag" if s == "satz" else "t.soli_milderung"))
    # seit 1.6.6: Tarifwährung (waehrung: ab = Einheiten je EUR) und Tabellenstufen (rundung: ab =
    # Stufe, bezug = Zuschlag, a = Stellen der Horner-Zwischenrundung oder leer), je höchstens eine Zeile
    wr = [i for i, a in enumerate(art) if a == "waehrung"]
    rr = [i for i, a in enumerate(art) if a == "rundung"]
    kurs = 1.0
    if len(wr) > 1:
        chk_stop("t.mehrfach", "waehrung", len(wr))
    if wr:
        kurs = num("ab", wr)[0]
        if not kurs > 0:
            chk_stop("t.kurs")
    rund = None
    if len(rr) > 1:
        chk_stop("t.mehrfach", "rundung", len(rr))
    if rr:
        st = num("ab", rr)[0]
        if not (st >= 1 and st == math.trunc(st)):
            chk_stop("t.stufe")
        zu = num("bezug", rr)[0]
        if not (zu >= 0 and zu == math.trunc(zu) and zu < st):
            chk_stop("t.zuschlag")
        sa = d["a"][rr[0]]
        if sa == "":
            dz = NA_REAL
        else:
            dz = _as_numeric(sa)
            if not (math.isfinite(dz) and dz == math.trunc(dz) and 0 <= dz <= 6):
                chk_stop("t.stellen")
        rund = {"stufe": st, "zuschlag": zu, "stellen": dz}
        if st > 1:
            bv = [k for k, v in enumerate(ab) if v - math.floor(v / st) * st != 0]
            if bv:
                chk_stop("t.vielfache", r_format1(ab[bv[0]], scientific=False), zr[bv[0]] + 1,
                         r_format1(st, scientific=False))
    out = SimLevTaxTariff(z, soli, geltung, os.path.realpath(os.path.abspath(file)),
                          kurs if wr else None, rund)
    cur = _tt_cur(kurs)

    def f(j: int, x: float) -> float:
        u = (x - zd["bezug"][j]) / zd["teiler"][j]
        return (zd["a"][j] * u + zd["b"][j]) * u + zd["c"][j]

    unit_hint = chk_msg("t.hinweis_einheiten", cur)
    nz = len(ab)
    for k in range(nz):
        x_hi = ab[k + 1] - 1 if k < nz - 1 else max(ab[k], 1e7)
        xs = [ab[k]]
        x2 = max(ab[k], x_hi)
        if x2 != ab[k]:
            xs.append(x2)
        for x in xs:
            u = (x - zd["bezug"][k]) / zd["teiler"][k]
            m = (2 * zd["a"][k] * u + zd["b"][k]) / zd["teiler"][k]
            fab = r_format1(ab[k], scientific=False)
            fx = r_format1(x, scientific=False)
            if not math.isfinite(m) or m < -1e-12 or m > 1 + 1e-12:
                if kurs == 1:
                    chk_stop("m.f", fab, zr[k] + 1, r_format1(r_signif(m, 6)), fx, unit_hint)
                chk_stop("t.f", fab, cur, zr[k] + 1, r_format1(r_signif(m, 6)), fx, cur, unit_hint)
            if f(k, x) > x + 1e-9:
                if kurs == 1:
                    chk_stop("m.f_2", fab, zr[k] + 1, f(k, x), fx, unit_hint)
                chk_stop("t.f_2", fab, cur, zr[k] + 1, f(k, x), cur, fx, cur, unit_hint)
    # Stetigkeit; seit 1.6.6 bei Tabellenstufen (Stufe > 1) Warnung erst, wenn der Sprung über eine Stufe zum
    # Grenzsteuersatz der neuen Zone hinausgeht
    stepped = rund is not None and rund["stufe"] > 1
    quiet = True
    for k in range(1, nz):
        jump = f(k, ab[k]) - f(k - 1, ab[k])
        if kurs == 1 and not stepped:
            if abs(jump) > 1:
                quiet = False
                _sw.warn(chk_msg("m.f_3", r_format1(ab[k], scientific=False), jump, f(k - 1, ab[k]), f(k, ab[k])),
                              stacklevel=3)
        else:
            u = (ab[k] - zd["bezug"][k]) / zd["teiler"][k]
            m = (2 * zd["a"][k] * u + zd["b"][k]) / zd["teiler"][k]
            lim = 1 + rund["stufe"] * m if stepped else 1.0
            if abs(jump) > lim:
                quiet = False
                _sw.warn(chk_msg("t.sprung", r_format1(ab[k], scientific=False), cur, jump, cur, f(k - 1, ab[k]),
                                      f(k, ab[k]), cur, lim, cur), stacklevel=3)
    return out, quiet



# ── Anzeige (seit 1.6.6): Formeln wie § 32a Abs. 1 EStG, Beispielwerte, Vergleich zweier Tarife ──

def _tt_cur(kurs: float) -> str:
    """Währungszeichen der Tarifwährung (EUR, DM für 1.95583, sonst TW)."""
    return "EUR" if kurs == 1 else ("DM" if kurs == 1.95583 else "TW")


def _kurs(t) -> float:
    return 1.0 if t.waehrung is None else float(t.waehrung)


def _isna(v) -> bool:
    return v is None or (isinstance(v, float) and math.isnan(v))


def _tt_de(v: float, d: int) -> str:
    """Zahl mit ``d`` Nachkommastellen in deutscher Schreibweise (Komma, Tausender mit Leerzeichen); NA als "-"."""
    if _isna(v):
        return "-"
    s = r_sprintf("%." + str(d) + "f", float(v))
    neg = s.startswith("-")
    if neg:
        s = s[1:]
    p = s.find(".")
    ip, fp = (s[:p], s[p + 1:]) if p >= 0 else (s, "")
    g = []
    while len(ip) > 3:
        g.insert(0, ip[-3:])
        ip = ip[:-3]
    return ("-" if neg else "") + " ".join([ip] + g) + ("," + fp if fp else "")


def _tt_trim(v: float, d: int) -> str:
    """Wie :func:`_tt_de`, Nullen am Ende der Nachkommastellen entfallen (0,42; 48,5; 45)."""
    s = _tt_de(v, d)
    if "," in s:
        s = re.sub(r",$", "", re.sub(r"0+$", "", s))
    return s


def _tt_amt(v: float) -> str:
    """Betrag: ganze Zahl ohne, sonst mit zwei Nachkommastellen."""
    if not _isna(v) and float(v) == math.trunc(float(v)):
        return _tt_de(v, 0)
    return _tt_de(v, 2)


def _tt_koef(v: float) -> str:
    """Koeffizient der Formel (seit 1.6.7; bis 1.6.6 wie ein Betrag mit höchstens zwei Nachkommastellen): ganze Zahl
    ohne, sonst mindestens zwei und so viele Nachkommastellen, wie die Zahl hat (kürzeste Darstellung, die beim Lesen
    dieselbe Zahl ergibt; höchstens 15 gültige Stellen); mitgelieferte Tarife drucken daher wie bisher."""
    if _isna(v):
        return "-"
    v = float(v)
    if v == math.trunc(v):
        return _tt_de(v, 0)
    dmax = max(0, 15 - (len(r_sprintf("%.0f", abs(v))) if abs(v) >= 1 else 0))
    d = min(2, dmax)
    while d < dmax and float(r_sprintf("%.*f", d, v)) != v:
        d += 1
    return _tt_de(v, d)


def _tt_amt_cur(v: float, kurs: float) -> str:
    cur = _tt_cur(kurs)
    return _tt_amt(v) + " " + cur + ((" (" + _tt_de(v / kurs, 2) + " EUR)") if kurs != 1 else "")


def _tt_pad(s: str, w: int, left: bool = True) -> str:
    p = " " * max(0, w - len(s))
    return s + p if left else p + s


def _tt_table(hdr: list, cols: list, indent: str = "    ") -> list:
    w = [max([len(hdr[j])] + [len(v) for v in cols[j]]) for j in range(len(hdr))]

    def row(v):
        return indent + "   ".join(_tt_pad(v[j], w[j], False) for j in range(len(v)))
    n = len(cols[0])
    return [row(hdr)] + [row([cl[i] for cl in cols]) for i in range(n)]


def _zone(t, k: int) -> tuple:
    z = t.zones
    return (float(z["ab"].iloc[k]), float(z["bezug"].iloc[k]), float(z["teiler"].iloc[k]), float(z["a"].iloc[k]),
            float(z["b"].iloc[k]), float(z["c"].iloc[k]))


def _tariff_facts(t) -> dict:
    """Grundfreibetrag, Spitzensteuersatz und Soli-Freigrenze als Text (None, wenn der Tarif keinen hat)."""
    nz = len(t.zones)
    kurs = _kurs(t)
    z0 = _zone(t, 0)
    gfb = _tt_amt_cur(_zone(t, 1)[0] - 1, kurs) if nz >= 2 and z0[3] == 0 and z0[4] == 0 and z0[5] == 0 else None
    zl = _zone(t, nz - 1)
    top = (_tt_trim(zl[4] / zl[2] * 100, 4) + " % ab " + _tt_amt_cur(zl[0], kurs)) if zl[3] == 0 else None
    return {"gfb": gfb, "top": top, "soli": _tt_amt_cur(float(t.soli["freigrenze"]), kurs)}


def _tariff_lines(t, income) -> list:
    """Zeilen der Druckausgabe von :func:`tax_tariff` (R ``.tariff_lines``)."""
    nz = len(t.zones)
    kurs = _kurs(t)
    r = t.rundung
    cur = _tt_cur(kurs)
    full = "Euro" if kurs == 1 else ("Deutsche Mark" if cur == "DM" else "Einheiten der Tarifwährung")
    out = ["Einkommensteuertarif (SimLev)",
           "  Geltung: %s" % ("(keine Angabe in der Datei)" if t.geltung is None else t.geltung),
           "  Datei:   %s" % t.file]
    if kurs != 1:
        out.append("  Tarifwährung: %s (1 EUR = %s %s); das zvE in EUR wird umgerechnet, ESt und Soli in EUR = Betrag / "
                   "%s (ungerundet)" % (cur, _tt_trim(kurs, 6), cur, _tt_trim(kurs, 6)))
    if r is None or r["stufe"] == 1:
        xr = "auf volle %s abgerundet" % full
    else:
        xr = "abgerundet auf ein Vielfaches von " + _tt_amt(r["stufe"]) + " " + cur + \
            ((", dann + " + _tt_amt(r["zuschlag"]) + " " + cur) if r["zuschlag"] > 0 else "")
    out.append("  Tarif (§ 32a Abs. 1 EStG), x = zu versteuerndes Einkommen in %s, %s:" % (cur, xr))
    lab, fml, defs = [], [], []
    vars_ = ["y", "z", "u", "v", "w"]
    nv = 0

    def term(v):
        return (" + " + _tt_koef(v)) if v > 0 else ((" - " + _tt_koef(-v)) if v < 0 else "")
    for k in range(nz):
        lo, bz, te, a, b, c = _zone(t, k)
        hi = _zone(t, k + 1)[0] - 1 if k < nz - 1 else None
        if nz == 1:
            lab.append("alle")
        elif k == 0:
            lab.append("bis " + _tt_amt(hi) + " " + cur)
        elif k == nz - 1:
            lab.append("ab " + _tt_amt(lo) + " " + cur)
        else:
            lab.append(_tt_amt(lo) + " bis " + _tt_amt(hi) + " " + cur)
        if a == 0 and b == 0 and c == 0:
            fml.append("0")
        elif a == 0 and bz == 0 and te == 1:
            fml.append(_tt_trim(b, 6) + " · x" + term(c))
        else:
            if bz == 0 and te == 1:
                vn = "x"
            else:
                nv += 1
                vn = vars_[nv - 1] if nv <= len(vars_) else "u" + str(nv)
                defs.append(vn + " = (x" + term(-bz) + ") / " + _tt_koef(te))
            fml.append((_tt_trim(b, 6) + " · " + vn + term(c)) if a == 0 else
                       ("(" + _tt_koef(a) + " · " + vn + term(b) + ") · " + vn + term(c)))
    w = max(len(v) for v in lab)
    out += ["    " + _tt_pad(lab[k], w) + "   " + fml[k] for k in range(nz)]
    if defs:
        out.append("    mit " + ", ".join(defs))
    if r is not None and not _isna(r["stellen"]):
        out.append("    Zwischenergebnisse der Multiplikationen mit %s Dezimalstellen, weitere Stellen fortgelassen "
                   "(Horner-Schema)" % _tt_amt(r["stellen"]))
    out.append("    Steuer auf volle %s abgerundet" % full)
    fa = _tariff_facts(t)
    ft = ([("Grundfreibetrag: " + fa["gfb"])] if fa["gfb"] is not None else []) + \
        ([("Spitzensteuersatz: " + fa["top"])] if fa["top"] is not None else [])
    if ft:
        out.append("  " + "; ".join(ft))
    out.append("  Solidaritätszuschlag: %s %% der Einkommensteuer, wenn sie %s übersteigt (Freigrenze); höchstens %s %% "
               "des Betrags über der Freigrenze" % (_tt_trim(float(t.soli["satz"]), 4), fa["soli"],
                                                    _tt_trim(float(t.soli["milderung"]), 4)))
    if income:
        ex = _tariff_examples(t, income)
        out.append("  Beispielwerte (zvE, ESt und Soli in EUR; Sätze der Einkommensteuer):")
        out += _tt_table(["zvE", "ESt", "Soli", "Durchschnittssteuersatz", "Grenzsteuersatz"],
                         [[_tt_amt(v) for v in ex["income"]], [_tt_de(v, 2) for v in ex["tax"]],
                          [_tt_de(v, 2) for v in ex["soli"]],
                          ["-" if _isna(v) else _tt_de(v, 2) + " %" for v in ex["avg_rate"]],
                          [_tt_de(v, 2) + " %" for v in ex["marginal_rate"]]])
    return out


def _chk_income(income, fn) -> list:
    """``income`` (Beispielwerte) prüfen: None oder endliche Zahlen >= 0; Ergebnis als Liste von float."""
    if income is None:
        return []
    if isinstance(income, pd.Series):
        vals = list(income.to_numpy())
    elif isinstance(income, (list, tuple, np.ndarray)):
        vals = list(np.asarray(income, dtype=object).ravel()) if isinstance(income, np.ndarray) else list(income)
    else:
        vals = [income]
    ok = all(isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_))
             and math.isfinite(float(v)) and float(v) >= 0 for v in vals)
    if not ok:
        chk_stop("t.income", fn)
    return [float(v) for v in vals]


def _tariff_kern(t, v, mode):
    """Tarifkern je Wert (seit 1.6.7; ``core/tariff_core_impl.h``, R ``.tariff_kern``): mode 1 ESt, 2 Soli, 4 x nach
    § 32a, 5 Grenzsteuersatz; 6 Beispielwerte (Matrix n x 4)."""
    from ._withdrawal_core import wd_tariff_check
    from .withdrawal import _wd_tariff_par
    return wd_tariff_check(_wd_tariff_par(t, 0.0, False), np.atleast_1d(np.asarray(v, dtype=np.float64)), mode)


def _tariff_x(t, zve: float) -> float:
    """x nach § 32a EStG in der Tarifwährung (R ``.tariff_x``; seit 1.6.7 im Tarifkern)."""
    return float(_tariff_kern(t, zve, 4)[0])


def _tariff_income_tax(t, zve: float) -> float:
    """Tarifliche Einkommensteuer in EUR (R ``.tariff_income_tax``; seit 1.6.7 im Tarifkern ``core/tariff_core_impl.h``)."""
    return float(_tariff_kern(t, zve, 1)[0])


def _tariff_soli(t, est: float) -> float:
    """Solidaritätszuschlag in EUR (R ``.tariff_soli``; seit 1.6.7 im Tarifkern)."""
    return float(_tariff_kern(t, est, 2)[0])


def _tariff_marginal(t, zve: float) -> float:
    """Grenzsteuersatz in Prozent (R ``.tariff_marginal``; seit 1.6.7 im Tarifkern)."""
    return float(_tariff_kern(t, zve, 5)[0])


def _tariff_examples(t, income: list) -> dict:
    """Beispielwerte je zvE (R ``.tariff_examples``; seit 1.6.7 im Tarifkern)."""
    m = _tariff_kern(t, income, 6)
    c = [[float(v) for v in m[:, j]] for j in range(4)]
    return {"income": list(income), "tax": c[0], "soli": c[1], "avg_rate": c[2], "marginal_rate": c[3]}


def _tariff_par_ext(t) -> list:
    """Zusatzwerte des Tarifkerns (R ``.tariff_par_ext``): Kurs, Stufe (0 = keine), Zuschlag, Stellen (-1 = keine);
    leer ohne die Zeilen waehrung und rundung."""
    kurs = _kurs(t)
    r = t.rundung
    if kurs == 1 and r is None:
        return []
    if r is None:
        return [kurs, 0.0, 0.0, -1.0]
    return [kurs, float(r["stufe"]), float(r["zuschlag"]), -1.0 if _isna(r["stellen"]) else float(r["stellen"])]


class SimLevTaxTariffCompare(RList):
    """Vergleich zweier Tarife aus :func:`tax_tariff_compare` (R-Klasse ``SimLevTaxTariffCompare``): ``x``, ``y``
    (die Tarife) und ``table`` (``pandas.DataFrame``)."""

    r_class = ("SimLevTaxTariffCompare",)

    def format(self) -> str:
        """Druckausgabe wie ``print.SimLevTaxTariffCompare``."""
        t1, t2 = self["x"], self["y"]

        def gl(t):
            return "(keine Angabe in der Datei)" if t.geltung is None else t.geltung
        out = ["Vergleich zweier Einkommensteuertarife (SimLev)", "  Tarif 1: " + gl(t1), "  Tarif 2: " + gl(t2)]
        f1, f2 = _tariff_facts(t1), _tariff_facts(t2)

        def na_d(v):
            return "-" if v is None else v
        rl = ["", "Grundfreibetrag", "Spitzensteuersatz", "Soli-Freigrenze"]
        c1 = ["Tarif 1", na_d(f1["gfb"]), na_d(f1["top"]), f1["soli"]]
        c2 = ["Tarif 2", na_d(f2["gfb"]), na_d(f2["top"]), f2["soli"]]
        w0 = max(len(v) for v in rl)
        w1 = max(len(v) for v in c1)
        out += ["  " + _tt_pad(rl[i], w0) + "   " + _tt_pad(c1[i], w1) + "   " + c2[i] for i in range(4)]
        tb = self["table"]
        if len(tb):
            zv = [_tt_amt(v) for v in tb["income"]]

            def e2(col):
                return [_tt_de(v, 2) for v in tb[col]]

            def pc(col):
                return ["-" if _isna(v) else _tt_de(v, 2) + " %" for v in tb[col]]
            out.append("  Einkommensteuer und Soli in EUR (zvE in EUR):")
            out += _tt_table(["zvE", "ESt 1", "ESt 2", "Differenz", "Soli 1", "Soli 2"],
                             [zv, e2("tax_1"), e2("tax_2"), e2("tax_diff"), e2("soli_1"), e2("soli_2")])
            out.append("  Sätze der Einkommensteuer:")
            out += _tt_table(["zvE", "Durchschnitt 1", "Durchschnitt 2", "Grenzsteuersatz 1", "Grenzsteuersatz 2"],
                             [zv, pc("avg_rate_1"), pc("avg_rate_2"), pc("marginal_rate_1"), pc("marginal_rate_2")])
        return "\n".join(out)


def _tariff_arg(v, arg) -> SimLevTaxTariff:
    if isinstance(v, SimLevTaxTariff):
        return v
    if isinstance(v, (str, os.PathLike)):
        return tax_tariff(file=v)
    if isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_)) and \
            math.isfinite(float(v)) and float(v) == math.trunc(float(v)):
        return tax_tariff(year=v)
    chk_stop("t.compare_arg", arg)


def tax_tariff_compare(x, y, *, income=(20000, 50000, 100000)) -> SimLevTaxTariffCompare:
    """Zwei Einkommensteuertarife vergleichen (seit 1.6.6).

    Stellt zwei Tarife gegenüber (z. B. zwei Veranlagungsjahre): Grundfreibetrag, Spitzensteuersatz, Soli-Freigrenze
    und für einige zu versteuernde Einkommen die Einkommensteuer, den Solidaritätszuschlag, die Differenz der
    Einkommensteuer sowie Durchschnitts- und Grenzsteuersatz.

    Args:
        x, y: Tarife: Veranlagungsjahr als ganze Zahl (mitgelieferte Datei, wie ``tax_tariff(year=)``), Pfad einer
            Tarifdatei (wie ``tax_tariff(file=)``) oder Objekt aus ``tax_tariff()``.
        income: Zahlen. Zu versteuernde Einkommen in EUR (endlich, >= 0) für die Beispielwerte; None = keine.

    Returns:
        Objekt der Klasse "SimLevTaxTariffCompare" (Liste) mit ``x``, ``y`` (die Tarife) und ``table`` (DataFrame
        income, tax_1, tax_2, tax_diff = tax_2 - tax_1, soli_1, soli_2, avg_rate_1, avg_rate_2, marginal_rate_1,
        marginal_rate_2; Beträge in EUR, Sätze in Prozent). print() zeigt die Gegenüberstellung.

    Beispiel::

        import simlev
        print(simlev.tax_tariff_compare(2025, 2026, income=[20000, 60000]))
    """
    tx = _tariff_arg(x, "x")
    ty = _tariff_arg(y, "y")
    inc = _chk_income(income, "tax_tariff_compare")
    ex = _tariff_examples(tx, inc)
    ey = _tariff_examples(ty, inc)
    f64 = lambda v: np.asarray(v, dtype=np.float64)   # noqa: E731
    from .signals import _tsp_rv   # seit 1.6.7 Differenz im Kern (research_vec op 62 Art 5)
    tab = pd.DataFrame({"income": f64(ex["income"]), "tax_1": f64(ex["tax"]), "tax_2": f64(ey["tax"]),
                        "tax_diff": _tsp_rv(5, np.concatenate([f64(ex["tax"]), f64(ey["tax"])]), [len(inc)], len(inc)),
                        "soli_1": f64(ex["soli"]), "soli_2": f64(ey["soli"]), "avg_rate_1": f64(ex["avg_rate"]),
                        "avg_rate_2": f64(ey["avg_rate"]), "marginal_rate_1": f64(ex["marginal_rate"]),
                        "marginal_rate_2": f64(ey["marginal_rate"])})
    out = SimLevTaxTariffCompare()
    out["x"] = tx
    out["y"] = ty
    out["table"] = tab
    return out
