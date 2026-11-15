# ─────────────────────────────────────────────────────────────────────────────
# Einkommensteuertarif und Solidaritätszuschlag als Datei (Gegenstück zu tax_tariff.R)
#
#   tax_tariff(file = nothing)  → RList der Klasse "SimLevTaxTariff"
#                                      (zones::RFrame, soli::RList, geltung, file)
#   tarifliche ESt und Soli rechnet der Tarifkern core/tariff_core_impl.h (_tariff_income_tax und
#   _tariff_soli sind als ungenutzt entfallen)
# ─────────────────────────────────────────────────────────────────────────────

const _TT_DATA_DIR = normpath(joinpath(@__DIR__, "..", "data"))

"Veranlagungsjahre der mitgelieferten Tarifdateien `data/steuertarif_<VZ>.csv` (aufsteigend; seit 1.6.6)."
function _tariff_years()
    names = try readdir(_TT_DATA_DIR) catch; String[] end
    sort!([parse(Int, n[13:16]) for n in names if occursin(r"^steuertarif_[0-9]{4}\.csv$", n)])
end

"""Pfad der neuesten mitgelieferten Tarifdatei (seit 1.6.6 `data/steuertarif_<VZ>.csv`; R: `tax_tariff()\$file`);
ohne Jahresdateien der Pfad von `data/steuertarif.csv`."""
function default_tariff_file()
    ys = _tariff_years()
    isempty(ys) ? joinpath(_TT_DATA_DIR, "steuertarif.csv") : joinpath(_TT_DATA_DIR, "steuertarif_$(ys[end]).csv")
end

# Felder einer CSV-Zeile wie read.csv(strip.white = TRUE): nur Leerzeichen und Tabulatoren ausserhalb der
# Anfuehrungszeichen werden abgeschnitten; seit 1.6.5 bleibt der Inhalt eines Felds in
# Anfuehrungszeichen unveraendert (bis 1.6.4 auch gekuerzt)
function _split_csv_line(line::AbstractString)
    out = String[]; cur = Char[]; q = false
    quoted = false; qend = 0
    ws = (' ', '\t')
    field() = quoted ? String(cur[1:qend]) * String(rstrip(String(cur[qend+1:end]), ws)) : String(strip(String(cur), ws))
    cs = collect(line)
    i = 1
    while i <= length(cs)
        ch = cs[i]
        if q
            if ch == '"'
                if i < length(cs) && cs[i+1] == '"'
                    push!(cur, '"'); i += 1
                else
                    q = false
                    qend = length(cur)
                end
            else
                push!(cur, ch)
            end
        elseif ch == '"'
            (!quoted && isempty(strip(String(cur), ws))) && empty!(cur)   # Leerraum vor dem oeffnenden Anfuehrungszeichen
            q = true
            quoted = true
        elseif ch == ','
            push!(out, field())
            cur = Char[]; quoted = false; qend = 0
        else
            push!(cur, ch)
        end
        i += 1
    end
    push!(out, field())
    return out
end

"""
    tax_tariff(file = nothing; year = nothing)

Einkommensteuertarif (§ 32a Abs. 1 EStG) und Soli (§§ 3, 4 SolZG) aus einer CSV-Datei lesen.

Liest den Einkommensteuertarif (§ 32a Abs. 1 EStG) und den Solidaritätszuschlag (§§ 3, 4 SolZG) aus einer
CSV-Datei, prüft sie und liefert ein Objekt für `simulation(tax = tax_profile(income =
income_tariff(taxable_income, tariff)))`. Mitgeliefert wird die Rechtslage ab VZ 2026 (Einzelveranlagung,
Grundtarif; kein Splitting). Für eine künftige Rechtslage genügt es, die Datei auszutauschen bzw. eine eigene
Datei anzugeben; der Code bleibt unverändert.

# Argumente
- `file`: Zeichenkette oder nothing. Pfad der Tarifdatei; nothing = mitgelieferte Datei (`year`; ohne `year` die
  neueste, seit 1.6.6 `data/steuertarif_<VZ>.csv`, bis 1.6.5 `steuertarif.csv`).
  Zahlen der Datei seit 1.6.4 nur mit ASCII-Ziffern und -Leerzeichen, unabhängig von der Spracheinstellung (z. B. ein
  geschütztes Leerzeichen ist ein Fehler); ein UTF-8-BOM am Anfang wird übergangen.
- `year`: ganze Zahl oder nothing (seit 1.6.6). Veranlagungsjahr 2000 bis 2026: liest die mitgelieferte Datei
  `steuertarif_<year>.csv` (Rechtslage des Jahres mit Quellen im Kopf der Datei). `file` und `year` schließen sich
  aus; ohne beides gilt die neueste mitgelieferte Datei (ab VZ 2026).

# Rückgabe
Objekt der Klasse "SimLevTaxTariff" (Liste) mit `zones` (Tabelle (RFrame) ab, bezug, teiler, a, b, c), `soli`
(Liste freigrenze, satz, milderung; Sätze in Prozent), `geltung` (Text aus der Datei) und `file` (Pfad).
print() zeigt Geltung, Zonen und Soli.

# Details
Dateiformat (Basis-R lesbar mit `read.csv(file, comment.char = "#")`; Komma als Trennzeichen, Punkt als
Dezimalzeichen; Zeilen mit `#` sind Kommentare, eine Kommentarzeile `# Geltung: ...` wird als Geltung
angezeigt). Spalten `art, ab, bezug, teiler, a, b, c`:

- art = "zone": Tarifzone: gilt für x ≥ `ab` (x = zu versteuerndes Einkommen, auf volle Euro abgerundet);
  Steuer (a u + b) u + c mit u = (x - bezug) / teiler, danach auf volle Euro abgerundet. Lineare Zonen: `a =
  0, bezug = 0, teiler = 1`, `b` = Satz als Anteil, `c` = Abzugsbetrag.
- art = "soli": genau eine Zeile: `ab` = Freigrenze in EUR Einkommensteuer, `a` = Zuschlagsatz in Prozent, `b`
  = Milderungssatz in Prozent.

Einheiten: `ab`, `bezug`, `teiler` und `c` in EUR; bei Progressionszonen (`teiler = 10000`, u dimensionslos)
auch `a`, `b` in EUR; bei linearen Zonen (`a = 0, bezug = 0, teiler = 1`) ist `b` der Grenzsteuersatz als
Anteil (`0.42` für 42 %, nicht 42); die Soli-Sätze dagegen in Prozent (`5.5` für 5,5 %).

Geprüft wird (seit 1.6.4 auch: kein Ordner, Kodierung UTF-8, ein UTF-8-BOM am Anfang wird übergangen,
geschlossene Anführungszeichen, keine Pflichtspalte doppelt, Zahlen nur mit ASCII-Ziffern): Komma als Trennzeichen (wird nur eine Spalte gelesen, z. B. Semikolon-CSV, bzw. hat eine Zeile
mehr Felder als die Kopfzeile, z. B. Dezimalkomma: Fehler mit Hinweis), Pflichtspalten vorhanden, `art` nur
"zone", "soli", "waehrung" oder "rundung", alle benötigten Werte numerisch und endlich, `teiler > 0`, Zonen streng aufsteigend mit
erster Zone ab 0, genau eine soli-Zeile mit Sätzen von 0 bis 100. Plausibilität: Der Grenzsteuersatz jeder
Zone (Ableitung (2 a u + b) / teiler) muss an beiden Rändern (Zonenbeginn und letzter Euro der Zone; letzte
Zone: bei 10 Mio. EUR) zwischen 0 und 1 liegen, und die Steuer darf an diesen Stellen das Einkommen nicht
übersteigen (T(x) ≤ x); sonst Fehler mit Zeile, Wert und Hinweis auf die Einheiten. Springt der Tarif an einer
Zonengrenze um mehr als 1 EUR (Formel der vorigen und der neuen Zone an der Grenze), wird gewarnt.

Rechenregeln (intern): tarifliche ESt T(x): x auf volle Euro abrunden (negativ: 0), Formel der Zone mit dem
größten `ab <= x`, Ergebnis auf volle Euro abrunden. Soli S(E) auf die ESt E: 0, wenn E die Freigrenze nicht
übersteigt, sonst min(a / 100 · E, b / 100 · (E - Freigrenze)) (Milderungszone), Bruchteile eines Cents
bleiben außer Ansatz.

Mitgelieferter Tarif (ab VZ 2026): bis 12 348 EUR 0; 12 349 bis 17 799: (914,51 y + 1 400) y; 17 800 bis 69
878: (173,10 z + 2 397) z + 1 034,87; 69 879 bis 277 825: 0,42 x - 11 135,63; ab 277 826: 0,45 x - 19 470,38
mit y = (x - 12 348) / 10 000, z = (x - 17 799) / 10 000. Soli 5,5 % über der Freigrenze 20 350 EUR, höchstens
11,9 % des Mehrbetrags.

Seit 1.6.6 zusätzlich je höchstens eine Zeile `waehrung` (`ab` = Einheiten der
Tarifwährung je EUR, z. B. `waehrung,1.95583,,,,,` für die DM-Tarife 2000 und 2001; alle Beträge der Datei
sind dann in der Tarifwährung) und `rundung` (Tabellenstufen nach § 32a Abs. 2 und 3 EStG bis VZ 2003, z. B.
`rundung,54,27,,3,,`: `ab` = Stufe, ganze Zahl >= 1; `bezug` = Zuschlag, ganze Zahl von 0 bis Stufe - 1;
`a` = Dezimalstellen 0 bis 6 der Zwischenergebnisse nach dem Horner-Schema oder leer; bei Stufe > 1 sind alle
Zonengrenzen Vielfache der Stufe). Rechnung dann: zvE in EUR mal Kurs, auf volle Einheiten abgerundet, auf ein
Vielfaches der Stufe abgerundet und um den Zuschlag erhöht; a u und (a u + b) u auf die Stellen gekürzt; ESt
und Soli in der Tarifwährung abgerundet, danach durch den Kurs geteilt (in EUR ungerundet). Bei Tabellenstufen
warnt die Sprungprüfung erst, wenn der Sprung eine Stufe zum Grenzsteuersatz plus 1 übersteigt. Dateien ohne
diese Zeilen gelten unverändert; SimLev bis 1.6.5 lehnt Dateien mit ihnen ab.

Mitgeliefert (seit 1.6.6): `steuertarif_2000.csv` bis `steuertarif_2026.csv`, je Veranlagungsjahr eine, mit
Fundstellen im Kopf (2000, 2001 in DM; 2000 bis 2003 mit Tabellenstufen; rückwirkend geänderte Jahre in der
endgültigen Fassung; § 32c EStG 2007 nicht abgebildet; 2001 bis 2003 ohne unabhängigen Vergleich);
`steuertarif.csv` bleibt als Kopie der neuesten Datei. Es gilt ein Tarif für alle Simulationsjahre.

`print()` (seit 1.6.6; Julia `SimLev.format_SimLevTaxTariff(x; income = ...)`) zeigt die Formeln der
Zonen wie in § 32a Abs. 1 EStG, Grundfreibetrag, Spitzensteuersatz, den Soli in Worten und Beispielwerte für
`income` (Standard 20 000, 50 000, 100 000 EUR; nothing = keine): ESt und Soli in EUR, Durchschnittssteuersatz
(ESt / zvE) und Grenzsteuersatz (Ableitung der Zonenformel) in Prozent. Vergleich zweier Tarife:
`tax_tariff_compare`.

# Beispiel
```julia
using SimLev
println(tax_tariff())
println(SimLev.format_SimLevTaxTariff(tax_tariff(; year = 2001); income = [15000, 40000]))
```
"""
function tax_tariff(file_pos = nothing; file = file_pos, year = nothing)
    # seit 1.6.6: year wählt die mitgelieferte Datei steuertarif_<VZ>.csv; ohne file und year
    # gilt die neueste mitgelieferte Datei
    (file !== nothing && year !== nothing) && chk_stop("t.file_year")
    file === nothing && return _tariff_shipped(year)
    return _tax_tariff_read(file)[1]
end

const _TT_CACHE = Dict{Int,Any}()   # je Jahr (Schlüssel, Ergebnis) der mitgelieferten Datei; 0 = neueste
const _TT_LOCK = ReentrantLock()

"""Mitgelieferter Tarif eines Veranlagungsjahres (nothing: das neueste). Seit 1.6.3 je Prozess gemerkt (wie R und
Python), seit 1.6.6 je Jahr: Schlüssel Pfad, Größe, Änderungszeit; nur ohne Warnung; je Aufruf eine Kopie."""
function _tariff_shipped(year)
    if year === nothing   # schneller Weg: gemerkte neueste Datei unverändert
        hit = lock(() -> get(_TT_CACHE, 0, nothing), _TT_LOCK)
        if hit !== nothing
            st0 = stat(hit[1][1])
            (st0.size, st0.mtime) == (hit[1][2], hit[1][3]) && isfile(hit[1][1]) && return deepcopy(hit[2])
        end
    end
    ys = _tariff_years()
    isempty(ys) && chk_stop("t.keine_dateien")
    year === nothing || chk_int1(year, "tax_tariff", "year"; lo = ys[1], hi = ys[end])
    y = year === nothing ? ys[end] : Int(Float64(year))
    file = joinpath(_TT_DATA_DIR, "steuertarif_$(y).csv")
    isfile(file) || chk_stop("t.jahr_fehlt", y, y)
    stt = stat(file); key = (file, stt.size, stt.mtime)
    hit = lock(_TT_LOCK) do
        c = get(_TT_CACHE, y, nothing)
        c !== nothing && c[1] == key ? c[2] : nothing
    end
    if hit !== nothing
        year === nothing && lock(() -> (_TT_CACHE[0] = (key, hit)), _TT_LOCK)
        return deepcopy(hit)
    end
    out, warned = _tax_tariff_read(file)
    warned || lock(() -> (_TT_CACHE[y] = (key, deepcopy(out)); year === nothing && (_TT_CACHE[0] = _TT_CACHE[y])), _TT_LOCK)
    return out
end

"Tarifdatei lesen und prüfen (Rumpf von `tax_tariff`); `(Ergebnis, Warnung ausgegeben?)`."
function _tax_tariff_read(file)
    warned = false
    (file isa AbstractString) || chk_stop("a.m_tax_tariff_read")
    file = String(file)
    # seit 1.6.4: Ordner, Kodierung und Anführungszeichen vorab mit Meldung; ein UTF-8-BOM am
    # Dateianfang (Excel "CSV UTF-8") wird übergangen
    isdir(file) && chk_stop("e1.tarif_ordner", "tax_tariff", file)
    isfile(file) || chk_stop("a.m_tax_tariff_read_2", file)
    txt = read(file, String)
    occursin('\0', txt) && chk_stop("a.tarif_nul", "tax_tariff", file)   # seit 1.6.5, vor der Kodierung
    isvalid(txt) || chk_stop("e1.tarif_utf8", "tax_tariff", file)
    startswith(txt, "\ufeff") && (txt = txt[nextind(txt, 1):end])
    # seit 1.6.5: Zeilenende LF, CRLF oder nur CR wie R's readLines (bis 1.6.4 nur LF/CRLF)
    raw = String.(split(txt, r"\r\n|\r|\n"))
    !isempty(raw) && isempty(raw[end]) && pop!(raw)
    gl = [ln for ln in raw if occursin(r"^#\s*Geltung\s*:", ln)]
    # seit 1.6.4 wie R's trimws nur [ \t\r\n] abschneiden (bis dahin auch Unicode-Leerraum)
    ws = (' ', '\t', '\r', '\n')
    geltung = isempty(gl) ? missing : String(strip(replace(gl[1], r"^#\s*Geltung\s*:" => ""), ws))
    body = [String(strip(replace(ln, r"#.*$" => ""), ws)) for ln in raw]
    body = [ln for ln in body if !isempty(ln)]
    if !isempty(body)
        any(ln -> isodd(count(==('"'), ln)), body) && chk_stop("e1.tarif_quote", "tax_tariff", file)
        nf = [count(==(','), ln) + 1 for ln in body]
        # seit 1.6.4 ohne die Zeileninhalte; die Datenzeile bleibt als Ort
        if nf[1] == 1
            error(chk_msg("a.m_tax_tariff_read_3", file, (occursin(';', body[1]) ? " " * chk_msg("t.hinweis_semikolon") : "")))
        end
        for i in 2:length(nf)
            nf[i] != nf[1] && chk_stop("m.tax_tariff_read", file, i - 1, nf[i], nf[1])
        end
    end
    isempty(body) && chk_stop("a.m_tax_tariff_read_5", file)
    header = _split_csv_line(body[1])
    rws = [_split_csv_line(ln) for ln in body[2:end]]
    d = Dict{String,Vector{String}}(h => String[j <= length(r) ? r[j] : "" for r in rws] for (j, h) in enumerate(header))
    need = ["art", "ab", "bezug", "teiler", "a", "b", "c"]
    dup = [c for c in need if count(==(c), header) > 1]   # seit 1.6.4: Pflichtspalte doppelt
    isempty(dup) || chk_stop("e1.tarif_doppelt", "tax_tariff", file, dup[1])
    miss = [c for c in need if !haskey(d, c)]
    isempty(miss) || error(chk_msg("m.tax_tariff_read_2", file, join(miss, ", "), join(need, ",")))
    art = lowercase.(d["art"])
    # seit 1.6.6 auch waehrung und rundung (Tarifwährung, Tabellenstufen)
    bad = findfirst(a -> !(a in ("zone", "soli", "waehrung", "rundung")), art)
    bad === nothing || chk_stop("t.art", bad)
    # seit 1.6.4 Felder mit Nicht-ASCII-Zeichen als NA (wie R für fremde Ziffern)
    function num(col, rows)
        v = Float64[chk_as_num(d[col][i]) for i in rows]   # nur ASCII (gemeinsame Hilfe)
        nb = findfirst(x -> !isfinite(x), v)
        if nb !== nothing
            i = rows[nb]
            chk_stop("m.num", col, i, art[i])
        end
        v
    end
    zr = findall(==("zone"), art); sr = findall(==("soli"), art)
    isempty(zr) && chk_stop("a.m_num")
    length(sr) == 1 || chk_stop("m.num_2", length(sr))
    zd = Dict(c => num(c, zr) for c in ("ab", "bezug", "teiler", "a", "b", "c"))
    ab = zd["ab"]
    ab[1] != 0 && chk_stop("a.m_num_2")
    for k in 1:length(ab)-1
        ab[k+1] - ab[k] <= 0 && chk_stop("m.num_3", k + 1)
    end
    k0 = findfirst(<=(0), zd["teiler"])
    k0 === nothing || chk_stop("m.num_4", k0)
    soli = RList("freigrenze" => num("ab", sr)[1], "satz" => num("a", sr)[1], "milderung" => num("b", sr)[1])
    soli["freigrenze"] < 0 && chk_stop("a.m_num_3")
    for s in ("satz", "milderung")
        (soli[s] < 0 || soli[s] > 100) &&
            error(chk_msg("a.m_num_4", chk_msg(s == "satz" ? "t.soli_zuschlag" : "t.soli_milderung")))
    end
    # seit 1.6.6: Tarifwährung (waehrung: ab = Einheiten je EUR) und Tabellenstufen (rundung: ab =
    # Stufe, bezug = Zuschlag, a = Stellen der Horner-Zwischenrundung oder leer), je höchstens eine Zeile
    wr = findall(==("waehrung"), art); rr = findall(==("rundung"), art)
    kurs = 1.0
    length(wr) > 1 && chk_stop("t.mehrfach", "waehrung", length(wr))
    if !isempty(wr)
        kurs = num("ab", wr)[1]
        kurs > 0 || chk_stop("t.kurs")
    end
    rund = nothing
    length(rr) > 1 && chk_stop("t.mehrfach", "rundung", length(rr))
    if !isempty(rr)
        st = num("ab", rr)[1]
        (st >= 1 && st == trunc(st)) || chk_stop("t.stufe")
        zu = num("bezug", rr)[1]
        (zu >= 0 && zu == trunc(zu) && zu < st) || chk_stop("t.zuschlag")
        sa = d["a"][rr[1]]
        dz = if sa == ""
            NA
        else
            v = chk_as_num(sa)
            (isfinite(v) && v == trunc(v) && 0 <= v <= 6) || chk_stop("t.stellen")
            Float64(v)
        end
        rund = RList("stufe" => st, "zuschlag" => zu, "stellen" => dz)
        if st > 1
            bv = findfirst(v -> v - floor(v / st) * st != 0, ab)
            bv === nothing || chk_stop("t.vielfache", r_format1(ab[bv]; scientific = false), zr[bv], r_format1(st; scientific = false))
        end
    end
    zones = RFrame("ab" => zd["ab"], "bezug" => zd["bezug"], "teiler" => zd["teiler"], "a" => zd["a"],
                   "b" => zd["b"], "c" => zd["c"])
    out = RList("zones" => zones, "soli" => soli, "geltung" => geltung, "file" => realpath(abspath(file));
                class = ["SimLevTaxTariff"])
    # die Felder waehrung und rundung nur, wenn die Datei die Zeile hat (wie in R)
    isempty(wr) || (out["waehrung"] = kurs)
    rund === nothing || (out["rundung"] = rund)
    cur = _tt_cur(kurs)
    f(j, x) = (u = (x - zd["bezug"][j]) / zd["teiler"][j]; (zd["a"][j] * u + zd["b"][j]) * u + zd["c"][j])
    unit_hint = chk_msg("t.hinweis_einheiten", cur)
    nz = length(ab)
    for k in 1:nz
        x_hi = k < nz ? ab[k+1] - 1 : r_max2(ab[k], 1e7)
        xs = unique([ab[k], r_max2(ab[k], x_hi)])
        for x in xs
            u = (x - zd["bezug"][k]) / zd["teiler"][k]
            m = (2 * zd["a"][k] * u + zd["b"][k]) / zd["teiler"][k]
            fab = r_format1(ab[k]; scientific = false); fx = r_format1(x; scientific = false)
            if !isfinite(m) || m < -1e-12 || m > 1 + 1e-12
                kurs == 1 && error(chk_msg("m.f", fab, zr[k], r_format1(r_signif(m, 6)), fx, unit_hint))
                error(chk_msg("t.f", fab, cur, zr[k], r_format1(r_signif(m, 6)), fx, cur, unit_hint))
            end
            if f(k, x) > x + 1e-9
                kurs == 1 && error(chk_msg("m.f_2", fab, zr[k], f(k, x), fx, unit_hint))
                error(chk_msg("t.f_2", fab, cur, zr[k], f(k, x), cur, fx, cur, unit_hint))
            end
        end
    end
    # Stetigkeit; seit 1.6.6 bei Tabellenstufen (Stufe > 1) Warnung erst, wenn der Sprung über eine Stufe zum
    # Grenzsteuersatz der neuen Zone hinausgeht
    stepped = rund !== nothing && rund["stufe"] > 1
    for k in 2:nz
        jump = f(k, ab[k]) - f(k - 1, ab[k])
        if kurs == 1 && !stepped
            abs(jump) > 1 && (warned = true) && @warn chk_msg("m.f_3", r_format1(ab[k]; scientific = false), jump, f(k - 1, ab[k]), f(k, ab[k]))
        else
            u = (ab[k] - zd["bezug"][k]) / zd["teiler"][k]
            m = (2 * zd["a"][k] * u + zd["b"][k]) / zd["teiler"][k]
            lim = stepped ? 1 + rund["stufe"] * m : 1.0
            abs(jump) > lim && (warned = true) && @warn chk_msg("t.sprung", r_format1(ab[k]; scientific = false), cur, jump, cur,
                                                                f(k - 1, ab[k]), f(k, ab[k]), cur, lim, cur)
        end
    end
    return out, warned
end

# ── Anzeige (seit 1.6.6): Formeln wie § 32a Abs. 1 EStG, Beispielwerte, Vergleich zweier Tarife ──

"Währungszeichen der Tarifwährung (EUR, DM für 1.95583, sonst TW)."
_tt_cur(kurs) = kurs == 1 ? "EUR" : kurs == 1.95583 ? "DM" : "TW"
_tt_kurs(t) = haskey(t, "waehrung") ? Float64(t["waehrung"]) : 1.0
_tt_rund(t) = haskey(t, "rundung") ? t["rundung"] : nothing
_tt_isna(v) = v === nothing || v === missing || (v isa AbstractFloat && isnan(v))

"Zahl mit `d` Nachkommastellen in deutscher Schreibweise (Komma, Tausender mit Leerzeichen); NA als \"-\"."
function _tt_de(v, d::Integer)
    _tt_isna(v) && return "-"
    s = r_sprintf("%." * string(d) * "f", Float64(v))
    neg = startswith(s, "-")
    neg && (s = s[2:end])
    p = findfirst('.', s)
    ip, fp = p === nothing ? (s, "") : (s[1:p-1], s[p+1:end])
    g = String[]
    while length(ip) > 3
        pushfirst!(g, ip[end-2:end])
        ip = ip[1:end-3]
    end
    return (neg ? "-" : "") * join([ip; g], " ") * (isempty(fp) ? "" : "," * fp)
end
"Wie `_tt_de`, Nullen am Ende der Nachkommastellen entfallen (0,42; 48,5; 45)."
function _tt_trim(v, d::Integer)
    s = _tt_de(v, d)
    occursin(',', s) && (s = replace(replace(s, r"0+$" => ""), r",$" => ""))
    return s
end
"Betrag: ganze Zahl ohne, sonst mit zwei Nachkommastellen."
_tt_amt(v) = (!_tt_isna(v) && Float64(v) == trunc(Float64(v))) ? _tt_de(v, 0) : _tt_de(v, 2)
_tt_amt_cur(v, kurs) = _tt_amt(v) * " " * _tt_cur(kurs) * (kurs != 1 ? " (" * _tt_de(v / kurs, 2) * " EUR)" : "")
_tt_pad(s, w; left = true) = (p = " "^max(0, w - length(s)); left ? s * p : p * s)
function _tt_table(hdr, cols; indent = "    ")
    w = [max(length(hdr[j]), maximum(length.(cols[j]); init = 0)) for j in eachindex(hdr)]
    row(v) = indent * join([_tt_pad(v[j], w[j]; left = false) for j in eachindex(v)], "   ")
    return [row(hdr); [row([cl[i] for cl in cols]) for i in eachindex(cols[1])]]
end

function _tt_zone(t, k)
    z = t["zones"]
    return (Float64(z["ab"][k]), Float64(z["bezug"][k]), Float64(z["teiler"][k]), Float64(z["a"][k]),
            Float64(z["b"][k]), Float64(z["c"][k]))
end

"Grundfreibetrag, Spitzensteuersatz und Soli-Freigrenze als Text (nothing, wenn der Tarif keinen hat)."
function _tariff_facts(t)
    nz = length(t["zones"]["ab"]); kurs = _tt_kurs(t)
    z1 = _tt_zone(t, 1)
    gfb = (nz >= 2 && z1[4] == 0 && z1[5] == 0 && z1[6] == 0) ? _tt_amt_cur(_tt_zone(t, 2)[1] - 1, kurs) : nothing
    zl = _tt_zone(t, nz)
    top = zl[4] == 0 ? _tt_trim(zl[5] / zl[3] * 100, 4) * " % ab " * _tt_amt_cur(zl[1], kurs) : nothing
    return (gfb = gfb, top = top, soli = _tt_amt_cur(Float64(t["soli"]["freigrenze"]), kurs))
end

"Zeilen der Druckausgabe von `tax_tariff` (R `.tariff_lines`)."
function _tariff_lines(t, income)
    nz = length(t["zones"]["ab"]); kurs = _tt_kurs(t); r = _tt_rund(t)
    cur = _tt_cur(kurs)
    full = kurs == 1 ? "Euro" : cur == "DM" ? "Deutsche Mark" : "Einheiten der Tarifwährung"
    g = t["geltung"]
    out = String["Einkommensteuertarif (SimLev)",
                 "  Geltung: " * ((g === missing || g === nothing) ? "(keine Angabe in der Datei)" : g),
                 "  Datei:   " * string(t["file"])]
    kurs != 1 && push!(out, "  Tarifwährung: $cur (1 EUR = $(_tt_trim(kurs, 6)) $cur); das zvE in EUR wird umgerechnet, ESt und Soli in EUR = Betrag / $(_tt_trim(kurs, 6)) (ungerundet)")
    xr = (r === nothing || r["stufe"] == 1) ? "auf volle $full abgerundet" :
         "abgerundet auf ein Vielfaches von " * _tt_amt(r["stufe"]) * " " * cur *
         (r["zuschlag"] > 0 ? ", dann + " * _tt_amt(r["zuschlag"]) * " " * cur : "")
    push!(out, "  Tarif (§ 32a Abs. 1 EStG), x = zu versteuerndes Einkommen in $cur, $xr:")
    lab = String[]; fml = String[]; defs = String[]
    vars = ["y", "z", "u", "v", "w"]; nv = 0
    term(v) = v > 0 ? " + " * _tt_amt(v) : v < 0 ? " - " * _tt_amt(-v) : ""
    for k in 1:nz
        lo, bz, te, a, b, c = _tt_zone(t, k)
        hi = k < nz ? _tt_zone(t, k + 1)[1] - 1 : NaN
        push!(lab, nz == 1 ? "alle" : k == 1 ? "bis " * _tt_amt(hi) * " " * cur :
                   k == nz ? "ab " * _tt_amt(lo) * " " * cur : _tt_amt(lo) * " bis " * _tt_amt(hi) * " " * cur)
        if a == 0 && b == 0 && c == 0
            push!(fml, "0")
        elseif a == 0 && bz == 0 && te == 1
            push!(fml, _tt_trim(b, 6) * " · x" * term(c))
        else
            if bz == 0 && te == 1
                vn = "x"
            else
                nv += 1
                vn = nv <= length(vars) ? vars[nv] : "u" * string(nv)
                push!(defs, vn * " = (x" * term(-bz) * ") / " * _tt_amt(te))
            end
            push!(fml, a == 0 ? _tt_trim(b, 6) * " · " * vn * term(c) : "(" * _tt_amt(a) * " · " * vn * term(b) * ") · " * vn * term(c))
        end
    end
    w = maximum(length.(lab))
    append!(out, ["    " * _tt_pad(lab[k], w) * "   " * fml[k] for k in 1:nz])
    isempty(defs) || push!(out, "    mit " * join(defs, ", "))
    (r !== nothing && !_tt_isna(r["stellen"])) &&
        push!(out, "    Zwischenergebnisse der Multiplikationen mit $(_tt_amt(r["stellen"])) Dezimalstellen, weitere Stellen fortgelassen (Horner-Schema)")
    push!(out, "    Steuer auf volle $full abgerundet")
    fa = _tariff_facts(t)
    ft = String[]
    fa.gfb === nothing || push!(ft, "Grundfreibetrag: " * fa.gfb)
    fa.top === nothing || push!(ft, "Spitzensteuersatz: " * fa.top)
    isempty(ft) || push!(out, "  " * join(ft, "; "))
    push!(out, "  Solidaritätszuschlag: $(_tt_trim(Float64(t["soli"]["satz"]), 4)) % der Einkommensteuer, wenn sie $(fa.soli) übersteigt (Freigrenze); höchstens $(_tt_trim(Float64(t["soli"]["milderung"]), 4)) % des Betrags über der Freigrenze")
    if !isempty(income)
        ex = _tariff_examples(t, income)
        push!(out, "  Beispielwerte (zvE, ESt und Soli in EUR; Sätze der Einkommensteuer):")
        append!(out, _tt_table(["zvE", "ESt", "Soli", "Durchschnittssteuersatz", "Grenzsteuersatz"],
                               [_tt_amt.(ex.income), [_tt_de(v, 2) for v in ex.tax], [_tt_de(v, 2) for v in ex.soli],
                                [_tt_isna(v) ? "-" : _tt_de(v, 2) * " %" for v in ex.avg_rate],
                                [_tt_de(v, 2) * " %" for v in ex.marginal_rate]]))
    end
    return out
end

"`income` (Beispielwerte) prüfen: nothing oder endliche Zahlen >= 0; Ergebnis als Vector{Float64}."
function _tt_chk_income(income, fn)
    income === nothing && return Float64[]
    vals = income isa Union{AbstractArray,Tuple} ? collect(income) : Any[income]
    ok = all(v -> v isa Real && !(v isa Bool) && isfinite(v) && v >= 0, vals)
    ok || chk_stop("t.income", fn)
    return Float64[Float64(v) for v in vals]
end

"x nach § 32a EStG in der Tarifwährung (R `.tariff_x`)."
function _tariff_x(t, zve::Float64)
    kurs = _tt_kurs(t); r = _tt_rund(t)
    zz = kurs != 1 ? zve * kurs : zve
    x = floor(zz + 1e-9)
    x = x > 0 ? x : 0.0
    r === nothing || (x = floor(x / r["stufe"]) * r["stufe"] + r["zuschlag"])
    return x
end
function _tt_zone_of(t, x)
    ab = t["zones"]["ab"]
    k = length(ab)
    while k > 1 && !(ab[k] <= x)
        k -= 1
    end
    return k
end

"Tarifliche Einkommensteuer in EUR (R `.tariff_income_tax`; Rechnung wie `core/tariff_core_impl.h`)."
function _tariff_income_tax(t, zve)
    zve = Float64(zve); kurs = _tt_kurs(t); r = _tt_rund(t)
    if kurs == 1 && r === nothing
        x = floor(zve + 1e-9)
        x = x > 0 ? x : 0.0
    else
        x = _tariff_x(t, zve)
    end
    _, bz, te, a, b, c = _tt_zone(t, _tt_zone_of(t, x))
    u = (x - bz) / te
    if r !== nothing && !_tt_isna(r["stellen"])
        s = 10.0^Int(r["stellen"])
        m1 = trunc(RFmt.r_round((a * u) * s, 6.0)) / s
        m2 = trunc(RFmt.r_round(((m1 + b) * u) * s, 6.0)) / s
        v = m2 + c
    else
        v = (a * u + b) * u + c
    end
    e = floor(RFmt.r_round(v, 6.0))
    e = e > 0 ? e : 0.0
    return kurs != 1 ? e / kurs : e
end

"Solidaritätszuschlag in EUR (R `.tariff_soli`)."
function _tariff_soli(t, est)
    so = t["soli"]; kurs = _tt_kurs(t)
    fg = Float64(so["freigrenze"]); satz = Float64(so["satz"]); mild = Float64(so["milderung"])
    e = kurs != 1 ? Float64(est) * kurs : Float64(est)
    e > fg || return 0.0
    v1 = satz / 100 * e; v2 = mild / 100 * (e - fg)
    v = v2 < v1 ? v2 : v1
    res = floor(RFmt.r_round(v * 100, 6.0)) / 100
    return kurs != 1 ? res / kurs : res
end

"Grenzsteuersatz in Prozent (R `.tariff_marginal`)."
function _tariff_marginal(t, zve)
    x = _tariff_x(t, Float64(zve))
    _, bz, te, a, b, _ = _tt_zone(t, _tt_zone_of(t, x))
    u = (x - bz) / te
    return (2 * a * u + b) / te * 100
end

"Beispielwerte je zvE (R `.tariff_examples`)."
function _tariff_examples(t, income::Vector{Float64})
    tax = Float64[_tariff_income_tax(t, v) for v in income]
    so = Float64[_tariff_soli(t, e) for e in tax]
    avg = Float64[income[i] > 0 ? tax[i] / income[i] * 100 : NA for i in eachindex(income)]
    mr = Float64[_tariff_marginal(t, v) for v in income]
    return (income = income, tax = tax, soli = so, avg_rate = avg, marginal_rate = mr)
end

"""Zusatzwerte des Tarifkerns (R `.tariff_par_ext`): Kurs, Stufe (0 = keine), Zuschlag, Stellen (-1 = keine); leer
ohne die Zeilen waehrung und rundung."""
function _tariff_par_ext(t)
    kurs = _tt_kurs(t); r = _tt_rund(t)
    (kurs == 1 && r === nothing) && return Float64[]
    r === nothing && return Float64[kurs, 0.0, 0.0, -1.0]
    return Float64[kurs, Float64(r["stufe"]), Float64(r["zuschlag"]), _tt_isna(r["stellen"]) ? -1.0 : Float64(r["stellen"])]
end

"Druckausgabe von `SimLevTaxTariff` (wie `print.SimLevTaxTariff(x, income = c(20000, 50000, 100000))`)."
function format_SimLevTaxTariff(x; income = [20000, 50000, 100000])
    return join(_tariff_lines(x, _tt_chk_income(income, "print")), "\n")
end

"Registrierte Druckmethode (R `print.SimLevTaxTariff(x, income = c(20000, 50000, 100000), ...)`; weitere Schlüsselwörter ignoriert wie R)."
function _print_tax_tariff(io::IO, x; income = [20000, 50000, 100000], kw...)
    println(io, format_SimLevTaxTariff(x; income = income))
    return nothing
end

register_print!("SimLevTaxTariff", _print_tax_tariff)

function _tariff_arg(v, arg)
    (v isa RList && inherits(v, "SimLevTaxTariff")) && return v
    v isa AbstractString && return tax_tariff(v)
    (v isa Real && !(v isa Bool) && isfinite(v) && v == trunc(v)) && return tax_tariff(; year = v)
    chk_stop("t.compare_arg", arg)
end

"""
    tax_tariff_compare(x, y; income = [20000, 50000, 100000])

Zwei Einkommensteuertarife vergleichen (seit 1.6.6).

Stellt zwei Tarife gegenüber (z. B. zwei Veranlagungsjahre): Grundfreibetrag, Spitzensteuersatz, Soli-Freigrenze und
für einige zu versteuernde Einkommen die Einkommensteuer, den Solidaritätszuschlag, die Differenz der Einkommensteuer
sowie Durchschnitts- und Grenzsteuersatz.

# Argumente
- `x`, `y`: Tarife: Veranlagungsjahr als ganze Zahl (mitgelieferte Datei, wie `tax_tariff(; year = )`), Pfad einer
  Tarifdatei (wie `tax_tariff(file)`) oder Objekt aus `tax_tariff()`.
- `income`: Zahlen. Zu versteuernde Einkommen in EUR (endlich, >= 0) für die Beispielwerte; nothing = keine.

# Rückgabe
Objekt der Klasse "SimLevTaxTariffCompare" (Liste) mit `x`, `y` (die Tarife) und `table` (Tabelle (RFrame) income,
tax_1, tax_2, tax_diff = tax_2 - tax_1, soli_1, soli_2, avg_rate_1, avg_rate_2, marginal_rate_1, marginal_rate_2;
Beträge in EUR, Sätze in Prozent). print() zeigt die Gegenüberstellung.

# Beispiel
```julia
using SimLev
println(tax_tariff_compare(2025, 2026; income = [20000, 60000]))
```
"""
function tax_tariff_compare(x, y; income = [20000, 50000, 100000])
    tx = _tariff_arg(x, "x"); ty = _tariff_arg(y, "y")
    inc = _tt_chk_income(income, "tax_tariff_compare")
    ex = _tariff_examples(tx, inc); ey = _tariff_examples(ty, inc)
    tab = RFrame("income" => ex.income, "tax_1" => ex.tax, "tax_2" => ey.tax, "tax_diff" => ey.tax .- ex.tax,
                 "soli_1" => ex.soli, "soli_2" => ey.soli, "avg_rate_1" => ex.avg_rate, "avg_rate_2" => ey.avg_rate,
                 "marginal_rate_1" => ex.marginal_rate, "marginal_rate_2" => ey.marginal_rate)
    return RList("x" => tx, "y" => ty, "table" => tab; class = ["SimLevTaxTariffCompare"])
end

function _print_tax_tariff_compare(io::IO, x)
    t1 = x["x"]; t2 = x["y"]
    gl(t) = (g = t["geltung"]; (g === missing || g === nothing) ? "(keine Angabe in der Datei)" : g)
    out = String["Vergleich zweier Einkommensteuertarife (SimLev)", "  Tarif 1: " * gl(t1), "  Tarif 2: " * gl(t2)]
    f1 = _tariff_facts(t1); f2 = _tariff_facts(t2)
    na_d(v) = v === nothing ? "-" : v
    rl = ["", "Grundfreibetrag", "Spitzensteuersatz", "Soli-Freigrenze"]
    c1 = ["Tarif 1", na_d(f1.gfb), na_d(f1.top), f1.soli]; c2 = ["Tarif 2", na_d(f2.gfb), na_d(f2.top), f2.soli]
    w0 = maximum(length.(rl)); w1 = maximum(length.(c1))
    append!(out, ["  " * _tt_pad(rl[i], w0) * "   " * _tt_pad(c1[i], w1) * "   " * c2[i] for i in 1:4])
    tb = x["table"]
    if length(tb["income"]) > 0
        zv = _tt_amt.(tb["income"])
        e2(col) = [_tt_de(v, 2) for v in tb[col]]
        pc(col) = [_tt_isna(v) ? "-" : _tt_de(v, 2) * " %" for v in tb[col]]
        push!(out, "  Einkommensteuer und Soli in EUR (zvE in EUR):")
        append!(out, _tt_table(["zvE", "ESt 1", "ESt 2", "Differenz", "Soli 1", "Soli 2"],
                               [zv, e2("tax_1"), e2("tax_2"), e2("tax_diff"), e2("soli_1"), e2("soli_2")]))
        push!(out, "  Sätze der Einkommensteuer:")
        append!(out, _tt_table(["zvE", "Durchschnitt 1", "Durchschnitt 2", "Grenzsteuersatz 1", "Grenzsteuersatz 2"],
                               [zv, pc("avg_rate_1"), pc("avg_rate_2"), pc("marginal_rate_1"), pc("marginal_rate_2")]))
    end
    println(io, join(out, "\n"))
    return nothing
end

register_print!("SimLevTaxTariffCompare", _print_tax_tariff_compare)
