# Bootstrap – Gegenstück zu r/R/boo_bootstrap.R und python/simlev/_boo_bootstrap.py
#
# Bootstrap-Pfade für Indizes, Hebelprodukte und Signale:
#   bootstrap_config  Spezifikation (Indizes, Hebelprodukte, Zusatzreihen)
#   bootstrap                         Preis-Pfade im Speicher (Klasse bootstrap_result)
#   bootstrap_validate, bootstrap_data, bootstrap_study_metrics, bootstrap_study,
#   bootstrap_probability, block_length
#
# Datenstrukturen wie in R: Pfade sind Matrizen mit Spaltennamen (NamedMat),
# die Niveau-Variante der Zusatzreihen steht im Attribut `aux_level`
# (`attrs(P)["aux_level"]`). Konfigurationen und Ergebnisse sind RList mit
# S3-Klasse; Ausgabe über register_print!/register_summary!.
#
# Bedingungen in bootstrap_probability(): Zeichenketten in R-Syntax (z. B.
# "cagr > 0 & max_drawdown <= 0.3"), ausgewertet vom gemeinsamen Auswerter
# `SimLev.RExpr` (Vorrang, NA-Logik und Funktionen wie in R). Spaltennamen der
# Ergebnistabelle sind Variablen; freie Variablen kommen aus `env` (Modul,
# NamedTuple oder Dict, Voreinstellung `Main`). Alternativ eine Julia-Funktion
# `RFrame -> Vektor`.

"`as.character` einer Zahl (15 signifikante Stellen)."
function _as_char(x)
    r = SimLev.RFmt.as_character(x)
    r isa AbstractString ? String(r) : String(first(r))
end

_ivec(x) = x === nothing ? Int[] : x isa Real ? [Int(x)] : Int[Int(v) for v in vec(collect(x))]

"Matrix (Float64) aus Matrix/NamedMat/Vektor."
function _mat(x)
    x isa NamedMat && return _mat(x.data)
    # seit 1.6.5: missing als NA (bis 1.6.4 MethodError)
    x isa AbstractMatrix && Missing <: eltype(x) && return Float64[v === missing ? NA : Float64(v) for v in x]
    x isa AbstractMatrix && return Matrix{Float64}(x)
    v = _dvec(x)
    return reshape(v, length(v), 1)
end

"Zahlen wie R-Literale als Double (Int → Float64), sonst unverändert."
_rval(v::Integer) = v isa Bool ? v : Float64(v)
_rval(v::AbstractVector{<:Integer}) = eltype(v) <: Bool ? v : Float64.(v)
_rval(v) = v

# ── benannte Vektoren / Listen ────────────────────────────────────────────

"Geordnete Liste (RList) aus NamedTuple/Dict/Pairs/RList/nothing."
function _as_rlist(x)
    x === nothing && return RList()
    x isa RList && return copy(x)
    out = RList()
    nms = _names(x)
    nms === nothing && (x isa AbstractVector && isempty(x)) && return out
    nms === nothing && _stop(SimLev.chk_msg("m.as_rlist"))
    for (k, v) in zip(nms, _values(x))
        v === nothing || (out[k] = _rval(v))
    end
    return out
end
"`utils::modifyList(base, val)` (flach)."
function _modify_list(base::RList, val)
    out = copy(base)
    val === nothing && return out
    for (k, v) in zip(_names(val), _values(val))
        if v === nothing
            delete!(out, k)
        else
            out[k] = v
        end
    end
    return out
end

function _duplicated(seq)
    seen = Set{Any}()
    out = Bool[]
    for s in seq
        push!(out, s in seen)
        push!(seen, s)
    end
    return out
end
function _setdiff(a, b)
    out = String[]
    for v in a
        (v in b || v in out) || push!(out, v)
    end
    return out
end

"""
Kalender der Daten (seit 1.7.0): Spalte date ohne NA und streng steigend (sonst, auch bei einer nicht lesbaren
Datumsspalte, `nothing`: Pfadtage dann Montag bis Freitag, Hebelprodukte 7/5 Tage je Zeile). cal = Tage der
Renditezeilen (Pfadtage ohne dates), tage = Kalendertage je Renditezeile seit der Vorzeile der Daten (Hebelprodukte ohne
days; die erste Zeile ohne Vorzeile mit dem Abstand zur zweiten); R `.boot_kalender`.
"""
function _boot_kalender(data, ex)
    (data isa RFrame && "date" in names(data) && SimLev.nrow(data) >= 2) || return nothing
    d = try
        Float64[x === missing ? NaN : Float64(x) for x in SimLev.DeepAnalysis._to_date_days(data["date"], "data\$date")]
    catch e
        e isa InterruptException && rethrow()
        return nothing
    end
    length(d) == SimLev.nrow(data) || return nothing
    d = floor.(d)
    (any(isnan, d) || any(<=(0), diff(d))) && return nothing
    r = Int[Int(x) for x in ex["src_rows"]]
    tage = Float64[d[x] - d[max(x - 1, 1)] + (x == 1 ? d[2] - d[1] : 0.0) for x in r]
    return (cal = length(r) >= 2 ? d[r] : nothing, tage = tage)
end

"""
Pfadtabelle für simulation(): jede Pfadzeile ist ein Handelstag (seit 1.7.0 Attribut filled, alle false; ein Knock-out
eines Hebelprodukts ändert den Kalender nicht; R `.pfad_filled`).
"""
function _pfad_filled(df)
    cn = String[c for c in names(df) if c != "date"]
    n = SimLev.nrow(df)
    SimLev.attrs(df)["filled"] = RFrame(cn, Any[fill(false, n) for _ in cn]; nrow = n)
    return df
end

# ── Warnungen sammeln / unterdrücken ──────────────────────────────────────

"Logger, der Warnungen sammelt (wie `withCallingHandlers(..., warning = ...)`)."
struct _CollectLogger <: Base.CoreLogging.AbstractLogger
    msgs::Vector{String}
end
Base.CoreLogging.min_enabled_level(::_CollectLogger) = Base.CoreLogging.Warn
Base.CoreLogging.shouldlog(::_CollectLogger, args...) = true
Base.CoreLogging.catch_exceptions(::_CollectLogger) = false
function Base.CoreLogging.handle_message(l::_CollectLogger, level, message, args...; kw...)
    level >= Base.CoreLogging.Warn && level < Base.CoreLogging.Error && push!(l.msgs, string(message))
    nothing
end

_errmsg(e) = e isa ErrorException ? e.msg : e isa ArgumentError ? e.msg :
             (hasproperty(e, :msg) ? string(getproperty(e, :msg)) : sprint(showerror, e))

# ═══════════════════════════════════════════════════════════════════════════
# Zufall: Ströme aus SimLev.SLib; .par_lapply in RParallel
# ═══════════════════════════════════════════════════════════════════════════

_SL() = SimLev.SLib

# ═══════════════════════════════════════════════════════════════════════════
# Konfiguration
# ═══════════════════════════════════════════════════════════════════════════

_is_config(x) = x isa RList && SimLev.inherits(x, "bootstrap_config")

"aux_type[[nm]] (oder nothing)."
function _aux_type_of(at, nm)
    at === nothing && return nothing
    if at isa RVector
        (at.names === nothing || !(nm in at.names)) && return nothing
        return at.values[findfirst(==(nm), at.names)]
    end
    return _get(at, nm)
end

# Dict ohne feste Reihenfolge mit mehr als einem Eintrag (seit 1.6.5; RList ist geordnet)
_ungeordnet(x) = x isa AbstractDict && !(x isa SimLev.RList) && length(x) > 1

const _LETF_FELDER = ("base", "leverage", "finance", "expense", "spread", "days", "rate_basis", "ter_basis", "name")

"""
    bootstrap_config(indices; letfs = [], regime_index = nothing, aux = nothing,
                     aux_type = nothing, cross = "joint", input = "returns")

Bootstrap-Konfiguration erstellen.

Beschreibt, welche Spalten eines Datensatzes gebootstrappt werden, welche Hebelprodukte (LETFs) daraus je Pfad
abgeleitet werden und welche Zusatzreihen (Zinsen, Inflation, Kalendertage, ...) jeweils aus derselben
historischen Zeile mitgezogen werden. Diese Zeile ist bei "wild" und "reset" die Zeile selbst, bei "evt" der gezogene Rand- oder Rumpftag und
bei der GARCH- und MS-GARCH-Familie die Zeile des gezogenen standardisierten Residuums; daraus stammen
auch Zins und Kalendertage der Hebelprodukte. Das Ergebnis ist die Eingabe `config` von `bootstrap()` und
`bootstrap_study()`.

# Argumente
- `indices`: Benannter Zeichenvektor oder benannte Liste: Pfadname -> Spaltenname in `data`, z. B. `(us =
  "us_index_l1_return", eu = "eu_index_l1_return")`. Die Pfadnamen werden zu Spaltennamen der erzeugten Pfade.
- `letfs`: Liste von Hebelprodukten (Standard: keine). Jedes Element ist eine Liste mit

  - base: Name des Basisindex (Pfadname aus `indices`), Pflicht.
  - leverage: Hebel L als Zahl ungleich 0 (Standard 2; negativ für Short-Produkte).
  - finance: Finanzierungszins in Prozent p. a. (3.5 = 3,5 Prozent) als Skalar oder Name einer Zusatzreihe aus
    `aux`, deren Werte ebenfalls in Prozent p. a. vorliegen (Standard 3.5).
  - expense: TER in Prozent p. a. (Standard 0.5; muss >= 0 sein).
  - spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
  - days: Kalendertage je Zeile: Skalar oder Name einer Zusatzreihe. Seit 1.7.0 ohne Angabe die Kalendertage der
    gezogenen Zeile in den Daten (Abstand zur Vorzeile in `data\$date`; bis 1.6.6 Standard 1), ohne Datumsspalte 7/5
    (eine Pfadzeile = ein Handelstag Montag bis Freitag).
  - rate_basis, ter_basis: Tagesbasis für Zins und Spread bzw. TER (Standard 360 bzw. 365).
  - name: Spaltenname im Pfad (Standard `<base>_l<L>`, z. B. "eu_l2", bei negativem Hebel `<base>_inv<|L|>`,
    z. B. "us_inv1").

  Zahlen sind einzelne endliche Zahlen, `base` und `name` ein einzelner Text, `finance` und `days` eine Zahl oder
  ein Name aus `aux`; andere Werte (Vektoren, `Bool`, `missing`, NaN) ergeben einen Fehler (seit 1.6.3).

  Tagesrendite (MSCI Daily Leveraged/Short, plus Fondskosten): r = 1 + L (R - 1) + (1 - L) i · d / 360 - TER ·
  d / 365
  - s · m(L) · d / 360 mit Brutto-Indexrendite R, Tagen je Zeile d, i, TER und s als Anteil (Prozentangabe /
    100) und m(L) = max(L-1,0) + max(-L,0); 360 und 365 stehen für `rate_basis` und `ter_basis`. Fällt r auf 0
    oder darunter, bleibt das Produkt ab diesem Tag bei 0 (Totalverlust). Für L = 2 und konstantem Zins
    entspricht das dem Original (Finanzierung auf L - 1); für Short-Produkte wird - anders als im Original -
    der Zinsertrag auf Kapital und Leerverkaufserlös gutgeschrieben (MSCI-Methodik: -R + 2i).
- `regime_index`: Pfadname des Referenzindex für die Verfahren "regime", "evt", "tails" und die GARCH-Familie
  (Standard `nothing` = erster Index).
- `aux`: Optional (Standard `nothing` = keine) benannter Zeichenvektor Zusatzreihen: Pfadname -> Spaltenname,
  z. B. `(rate = "eu_rate", cpi = "eu_cpi")`. Zusatzreihen werden nicht simuliert, sondern aus denselben
  historischen Zeilen gezogen wie die Renditen; wie sie in den Pfad und in die Weiterverarbeitung eingehen,
  legt `aux_type` fest.
- `aux_type`: Optional (Standard `nothing` = keine Angabe) benannter Zeichenvektor: Art je Zusatzreihe, Name
  aus `aux` -> `"level"` oder `"rate"`. Ein leerer Vektor (`character(0)`) gilt wie `nothing`. Nicht genannte
  Reihen stehen wie `"rate"` mit ihren Originalwerten im Pfad, behalten aber in der Weiterverarbeitung das
  bisherige Verhalten (siehe unten).

  - "level": Niveau, z. B. ein Preisindex (CPI). Die Reihe wird in Zeilenverhältnisse zerlegt (Wert je Zeile /
    Wert der Vorzeile); der Pfad enthält das Niveau, das sich durch Kumulieren der Verhältnisse der gezogenen
    Zeilen ergibt. Startwert (Pfadzeile 1) ist der Wert der ersten verwendeten Historienzeile, bei `input =
    "prices"` der Wert der Zeile davor (Startzeile der Kurse). So entstehen keine Sprünge an Blockgrenzen. Bei
    `input = "returns"` hat die erste Historienzeile mangels Vorzeile das Verhältnis 1. Die Werte müssen
    positiv und endlich sein.
  - "rate": Rate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil wie 0.02), z. B. ein
    Zins oder eine Inflationsrate: Werte der gezogenen Zeilen unverändert (keine Normierung auf 100; Pfadzeile
    1 wiederholt den Wert der ersten gezogenen Zeile). Als Inflation wird die Rate je Pfadzeile über die
    Kalendertage seit der Vorzeile aufgezinst, Π (1 + r/100)^Tage/365.25; eine konstante Rate 2 ergibt damit
    je Jahr 1.02^Tage/365.25 (1,02 bei 365,25 Tagen), bei Kalender- wie Handelstagsdaten.

  Eine ausdrückliche Angabe gilt einheitlich in allen Funktionen, die die Reihe weiterverarbeiten: `keep_aux`
  in `bootstrap_study()`, `inflation` in `withdrawal_paths()` und `withdrawal_simulation()` (`"level"` =
  Preisindex, `"rate"` = Inflationsrate in Prozent p. a.; `inflation_type` muss nicht erneut angegeben werden)
  und `withdrawal_cohorts()` mit einer Tabelle aus `bootstrap_data()`. Widersprechende Angaben dort (z. B.
  `inflation_type = "level"` bei `"rate"`) sind ein Fehler. Ohne Angabe gilt das bisherige Verhalten:
  Originalwerte im Pfad; als Inflation (`keep_aux`, `withdrawal_paths()` mit `inflation_type = "level"`) dient
  die Niveau-Variante (Attribut `aux_level`, siehe `bootstrap()`), also die kumulierten Zeilenverhältnisse,
  als wäre die Reihe ein Preisindex; eine Rate in Prozent p. a. muss dann mit `inflation_type = "rate_pa"` in
  `withdrawal_paths()` angegeben werden. Der Finanzierungszins von Hebelprodukten (`finance`) ist ebenfalls in
  Prozent p. a. (einfache Verzinsung je Zeile über `rate_basis`) und darf nicht `"level"` sein; ebenso die
  Tage je Zeile (`days`, Werte unverändert verwendet, am besten ohne Angabe).
- `cross`: Kopplung der Nicht-Referenzindizes bei den Verfahren "garch", "gjr_garch", "ms_garch", "ms_ar_garch_m",
  "tvtp_ms_garch" und (seit 1.7.0) "evt": `"joint"` (Standard seit 1.7.0; eigene GARCH(1,1)-Dynamik je Reihe, Kopplung
  nur über das gemeinsame Residuendatum; bei "evt" die übrigen Reihen unverändert aus dem historischen Randtag) oder
  `"ratio"` (bis 1.6.6 der Standard, bei "evt" immer: GARCH(1,1) auf das Verhältnis zur Referenz bzw. bei "evt" die
  gezogene Referenzrendite mal dem historischen Verhältnis). "ratio" passt für abgeleitete Reihen (derselbe Index in
  anderer Währung, z. B. EUR-Index = USD-Index x Wechselkurs); bei eigenständigen Anlagen verzerrt es Schwankung und
  Zusammenhang (in Proben Volatilität +18 bis 20 %, eine gegenläufige Anleihe fiel bei evt in Krisentagen mit den
  Aktien). Bei den übrigen Verfahren ohne Wirkung.
- `input`: `"returns"` (Standard; Brutto-Renditen > 0 je Zeile, wie im Original) oder `"prices"` (Kursniveaus;
  Renditen werden intern als Verhältnis aufeinanderfolgender Zeilen gebildet, die erste Zeile entfällt).

# Rückgabe
Objekt der Klasse `bootstrap_config` (Liste mit `indices`, `letfs` (mit allen Standardwerten ergänzt),
`regime_index`, `aux`, `aux_type` (Art je Zusatzreihe, vollständig), `aux_type_set` (Namen der ausdrücklich
angegebenen Arten), `cross`, `input`, `n_indices`, `n_letfs`, `n_aux`, `index_names`, `letf_names`,
`aux_names`).

# Details
Eingabedaten (`data` in `bootstrap()`): ein Tabelle (RFrame) oder eine Matrix mit einer Zeile je Beobachtung
(z. B. Kalendertage oder Handelstage) und den hier genannten Spalten. Mit `input = "returns"` enthalten die
Index-Spalten Brutto-Renditen je Zeile (z. B. 1.002 für +0,2 Prozent), mit `input = "prices"` Kursniveaus.
Eine Datumsspalte `date` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne `dates`) und die Kalendertage je Zeile der Hebelprodukte (ohne `days`), und `vol_unit = "days"` setzt sie voraus; Zeilen mit fehlenden Werten in den verwendeten
Spalten werden entfernt.

# Beispiel
```julia
using SimLev
cfg = bootstrap_config((us = "us_ret", eu = "eu_ret"); regime_index = "us",
                       letfs = [(base = "eu", leverage = 2, finance = "rate", expense = 0.5)], aux = (rate = "eu_rate",))
println(cfg["letf_names"])
```
"""
function bootstrap_config(indices; letfs = Any[], regime_index = nothing, aux = nothing, aux_type = nothing,
                          cross = nothing, input = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    # seit 1.7.0 Standard "joint" (bis 1.6.6 "ratio")
    SimLev.DataPrep._e5_match_arg(cross, ("joint", "ratio"), "bootstrap_config", "cross")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    SimLev.DataPrep._e5_match_arg(input, ("returns", "prices"), "bootstrap_config", "input")
    cross = _match_arg(cross, ("joint", "ratio"))
    input = _match_arg(input, ("returns", "prices"))
    # seit 1.6.5: Dict hat keine feste Reihenfolge (Spaltenreihenfolge der Pfade)
    _ungeordnet(indices) && @warn SimLev.chk_msg("b1.dict_reihenfolge", "bootstrap_config", "indices")
    _ungeordnet(aux) && @warn SimLev.chk_msg("b1.dict_reihenfolge", "bootstrap_config", "aux")
    inames = _names(indices)
    (inames === nothing || isempty(inames) || any(==(""), inames)) && chk_stop("ut2.indices", "bootstrap_config")
    index_names = collect(String, inames)
    ivals = Any[chk_scalar(v) for v in _values(indices)]   # seit 1.6.4 Länge 1 wie Einzelwert
    icols = String[string(v) for v in ivals]
    dup = _duplicated(index_names)
    any(dup) && chk_stop("rs.index_doppelt", "bootstrap_config", join(index_names[dup], ", "))
    if aux !== nothing && (_names(aux) === nothing || any(==(""), _names(aux)))
        chk_stop("ut2.aux", "bootstrap_config")
    end
    aux_names = aux === nothing ? String[] : collect(String, _names(aux))
    # seit 1.6.4: Spaltenangaben je ein Name (Text); bis 1.6.3 wurde jeder Wert mit string() umgewandelt
    for (nm, v) in zip(index_names, ivals)
        chk_name1(v, "bootstrap_config", "indices['$nm']")
    end
    if aux !== nothing
        for (nm, v) in zip(aux_names, _values(aux))
            chk_name1(v, "bootstrap_config", "aux['$nm']")
        end
    end
    letfs === nothing || letfs isa Union{Tuple,RList,NamedTuple,AbstractDict} ||
        (letfs isa AbstractVector && !(eltype(letfs) <: Union{Number,AbstractString,Missing})) ||
        chk_stop("liste", "bootstrap_config", "letfs")
    for (i, lt0) in enumerate(collect(letfs === nothing ? Any[] : letfs))
        lt0 isa Union{RList,NamedTuple,AbstractDict} || chk_stop("liste", "bootstrap_config", "letfs[[$i]]")
    end
    regime_index = chk_name1(regime_index, "bootstrap_config", "regime_index"; null_ok = true)
    if aux_type !== nothing && _len(aux_type) == 0
        aux_type = nothing
    end
    at_names = String[]
    at_vals = String[]
    if aux_type !== nothing
        nm = _names(aux_type)
        vals = _values(aux_type)
        if nm === nothing || any(==(""), nm) || !all(v -> v isa AbstractString, vals)
            chk_stop("ut2.aux_type", "bootstrap_config")
        end
        at_names = collect(String, nm); at_vals = String[String(v) for v in vals]
        bad = _setdiff(at_names, aux_names)
        if !isempty(bad)
            _stop(SimLev.chk_msg("b1.m_bootstrap_config", join(bad, "', '"), isempty(aux_names) ? "keine" : join(aux_names, ", ")))
        end
        d = _duplicated(at_names)
        any(d) && _stop(SimLev.chk_msg("m.bootstrap_config", at_names[d][1]))
        badi = findall(v -> !(v in ("level", "rate")), at_vals)
        if !isempty(badi)
            chk_stop("rs.aux_type_wert", "bootstrap_config", at_names[badi[1]])   # seit 1.6.4 ohne Eingabewert
        end
    end
    full = Dict{String,String}(nm => "rate" for nm in aux_names)
    for (k, v) in zip(at_names, at_vals)
        full[k] = v
    end
    aux_type_full = RVector(String[full[n] for n in aux_names]; names = aux_names)
    is_level(nm) = nm isa AbstractString && get(full, nm, "") == "level"

    # LETF-Felder (seit 1.6.3 mit Typ und Länge wie in R): Zahlen einzeln und endlich, base und name einzelner Text,
    # finance und days Zahl oder Name einer Zusatzreihe
    num1(v) = _isnum(v) && isfinite(v)
    chk_num(i, v, nm) = num1(v) || chk_stop("zahl", "bootstrap_config", "letfs[[$i]]\$$nm")
    chk_col(i, v, nm) = num1(v) || v isa AbstractString ||
        chk_stop("ut2.zahl_oder_aux", "bootstrap_config", "letfs[[$i]]\$$nm")
    letf_list = Any[]
    for (i, lt0) in enumerate(collect(letfs === nothing ? Any[] : letfs))
        lt = lt0 isa Union{RList,NamedTuple,AbstractDict} ? lt0 : RList()
        # seit 1.6.5: nur die neun Felder (bis 1.6.4 unbekannte still übergangen)
        ln = something(_names(lt), String[])
        any(k -> !(k isa AbstractString) || isempty(k), ln) && chk_stop("e2.benannt", "bootstrap_config", "letfs[[$i]]")
        for k in ln
            k in _LETF_FELDER || chk_stop("b1.letf_feld", "bootstrap_config", k, i)
        end
        # seit 1.6.4 Felder als Vektor der Länge 1 wie Einzelwerte
        _get(lt, "base") isa SimLev.RFmt.RFactor && chk_stop("text", "bootstrap_config", "letfs[[$i]]\$base")   # Faktor wie in R kein Text (seit 1.6.4)
        base = chk_scalar(_get(lt, "base"))
        base === nothing && chk_stop("fehlt", "bootstrap_config", "letfs[[$i]]\$base")
        base isa AbstractString || chk_stop("text", "bootstrap_config", "letfs[[$i]]\$base")
        base in index_names || chk_stop("rs.letf_base", "bootstrap_config", "letfs[[$i]]\$base", base, join(index_names, ", "))
        lev = _rval(chk_scalar(_get(lt, "leverage", 2.0)))
        chk_num(i, lev, "leverage")
        lev == 0 && chk_stop("rs.letf_null", "bootstrap_config", "letfs[[$i]]\$leverage")
        fin = _rval(chk_scalar(_get(lt, "finance", 3.5)))
        chk_col(i, fin, "finance")
        fin isa AbstractString && !(fin in aux_names) && chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[$i]]\$finance", fin)
        is_level(fin) && chk_stop("ut2.finance_level", "bootstrap_config", "letfs[[$i]]\$finance", fin)
        _isnum(fin) && fin < 0 && _warn(SimLev.chk_msg("m.chk_col", i))
        exp_ = _rval(chk_scalar(_get(lt, "expense", 0.5)))
        chk_num(i, exp_, "expense")
        exp_ < 0 && chk_stop("ut2.expense", "bootstrap_config", "letfs[[$i]]\$expense")
        # seit 1.7.0 ohne Angabe nothing: Kalendertage der gezogenen Zeile aus data$date, ohne Datum 7/5 je Zeile
        # (Montag bis Freitag; bis 1.6.6 Standard 1)
        days = _get(lt, "days") === nothing ? nothing : _rval(chk_scalar(_get(lt, "days")))
        if days !== nothing
            chk_col(i, days, "days")
            days isa AbstractString && !(days in aux_names) && chk_stop("rs.letf_aux", "bootstrap_config", "letfs[[$i]]\$days", days)
            is_level(days) && chk_stop("rs.letf_days_level", "bootstrap_config", "letfs[[$i]]\$days", days)
        end
        sp = _rval(chk_scalar(_get(lt, "spread", 0.0))); rb = _rval(chk_scalar(_get(lt, "rate_basis", 360.0)))
        tb = _rval(chk_scalar(_get(lt, "ter_basis", 365.0)))
        chk_num(i, sp, "spread"); chk_num(i, rb, "rate_basis"); chk_num(i, tb, "ter_basis")
        # seit 1.6.4 Tagesbasis > 0, Tage je Zeile > 0, Spread >= 0
        lw = "LETF $i"
        chk_num1(rb, lw, "rate_basis"; lo = 0, lo_open = true); chk_num1(tb, lw, "ter_basis"; lo = 0, lo_open = true)
        _isnum(days) && chk_num1(days, lw, "days"; lo = 0, lo_open = true)
        chk_num1(sp, lw, "spread"; lo = 0)
        name = chk_scalar(_get(lt, "name"))
        name === nothing || name isa AbstractString || chk_stop("text", "bootstrap_config", "letfs[[$i]]\$name")
        if name === nothing
            name = lev > 0 ? string(base, "_l", _as_char(lev)) : string(base, "_inv", _as_char(abs(lev)))
        end
        push!(letf_list, RList("name" => String(name), "base" => String(base), "leverage" => lev, "finance" => fin,
                               "expense" => exp_, "spread" => sp, "days" => days, "rate_basis" => rb, "ter_basis" => tb))
    end
    letf_names = String[l["name"] for l in letf_list]
    any(_duplicated(vcat(index_names, letf_names, aux_names))) && chk_stop("rs.namen_eindeutig", "bootstrap_config")
    if regime_index === nothing
        regime_index = index_names[1]
    elseif !(regime_index in index_names)
        chk_stop("rs.regime_index", "bootstrap_config", regime_index)
    end
    aux_out = aux === nothing ? nothing : RVector(String[string(chk_scalar(v)) for v in _values(aux)]; names = aux_names)
    return RList("indices" => Any[RList("name" => nm, "col" => c) for (nm, c) in zip(index_names, icols)],
                 "letfs" => letf_list, "regime_index" => String(regime_index), "aux" => aux_out,
                 "aux_type" => aux_type_full, "aux_type_set" => at_names, "cross" => cross, "input" => input,
                 "n_indices" => length(index_names), "n_letfs" => length(letf_list), "n_aux" => length(aux_names),
                 "index_names" => index_names, "letf_names" => letf_names, "aux_names" => aux_names;
                 class = "bootstrap_config")
end

function _print_config(io::IO, x)
    print(io, "SimLev Bootstrap-Konfiguration\n------------------------------\n")
    inames = _cfg_list(x, "index_names")
    cols = String[string(ix["col"]) for ix in x["indices"]]
    print(io, _sp("  Indizes:      %s\n", join([string(n, "=", c) for (n, c) in zip(inames, cols)], ", ")))
    print(io, _sp("  Referenz:     %s (Kopplung: %s, Eingabe: %s)\n", x["regime_index"], x["cross"], x["input"]))
    if _get(x, "n_aux", 0) != 0
        sets = _cfg_list(x, "aux_type_set")
        at = _get(x, "aux_type")
        anames = _cfg_list(x, "aux_names")
        parts = String[]
        for (nm, col) in zip(anames, _values(x["aux"]))
            typ = nm in sets ? string(" (", _aux_type_of(at, nm), ")") : ""
            push!(parts, string(nm, "=", col, typ))
        end
        print(io, _sp("  Zusatzreihen: %s\n", join(parts, ", ")))
    end
    for lt in x["letfs"]
        fin = lt["finance"]
        print(io, _sp("  Produkt %-8s Basis %s, L = %g, Zins = %s, TER = %g %%, Spread = %g %%\n",
                      lt["name"], lt["base"], lt["leverage"], fin isa AbstractString ? fin : _fmt1(fin),
                      lt["expense"], lt["spread"]))
    end
    nothing
end

# ═══════════════════════════════════════════════════════════════════════════
# Interne Daten- und Parameterhelfer
# ═══════════════════════════════════════════════════════════════════════════

const _BOOT_METHODS = ("raw", "block", "circular", "stationary", "wild", "regime", "evt",
                       "tails", "reset", "garch", "gjr_garch", "ms_garch",
                       "ms_ar_garch_m", "tvtp_ms_garch")

# seit 1.6.5: L und block_length Standard "auto" (bis 1.6.4 fest 20), vol_unit neu
const _PARAM_DEFAULTS = (
    "L" => "auto", "block_length" => "auto", "wild_type" => 0.0, "n_regimes" => 2.0, "vol_window" => 20.0,
    "vol_unit" => "rows", "tail_prob" => 0.05, "both_tails" => true, "p_break" => 0.02, "garch_order" => [1.0, 1.0], "garch_drift" => "model",
    "garch_resid" => "normalized", "ms_n_regimes" => 2.0, "ms_garch_model" => "gjrGARCH", "ms_ar_n_regimes" => 2.0,
    "ms_ar_garch_model" => "gjrGARCH", "tvtp_n_regimes" => 2.0, "tvtp_garch_model" => "gjrGARCH")

const _METHOD_PARAMS = Dict{String,Vector{String}}(
    "block" => ["block_length"], "circular" => ["block_length"], "stationary" => ["L"], "wild" => ["wild_type"],
    "regime" => ["n_regimes", "vol_window", "vol_unit"], "evt" => ["tail_prob", "both_tails"], "tails" => ["tail_prob"],
    "reset" => ["p_break"], "garch" => ["garch_drift", "garch_resid"], "gjr_garch" => ["garch_drift", "garch_resid"],
    "ms_garch" => ["ms_n_regimes", "ms_garch_model"],
    "ms_ar_garch_m" => ["ms_ar_n_regimes", "ms_ar_garch_model"], "tvtp_ms_garch" => ["tvtp_n_regimes", "tvtp_garch_model"])

"""Seit 1.6.5 (R `.check_param_names`): unbekannte Namen in `params` und `ess_grid` sind ein
Fehler, in `ess_grid` auch Namen, die das Verfahren nicht nutzt."""
function _check_param_names(params, ess_grid, method, who)
    ok = String[first(p) for p in _PARAM_DEFAULTS]
    pn = params === nothing ? String[] : something(_names(params), String[])
    if params !== nothing && _len(params) > 0 && (_names(params) === nothing || any(k -> !(k isa AbstractString) || isempty(k), pn))
        chk_stop("e2.benannt", who, "params")
    end
    for nm in pn
        nm in ok || chk_stop("b1.param_unbekannt", who, nm, "params", join(ok, ", "))
    end
    use = get(_METHOD_PARAMS, method, String[])
    gn = ess_grid === nothing ? String[] : something(_names(ess_grid), String[])
    for nm in gn
        nm in ok || chk_stop("b1.param_unbekannt", who, nm, "ess_grid", join(ok, ", "))
        nm in use || chk_stop("b1.gitter_verfahren", who, nm, method, isempty(use) ? "keine" : join(use, ", "))
    end
    return true
end

"Standardparameter je Verfahren (R: `.get_base_params`)."
function _get_base_params(params)
    p = _as_rlist(params)
    for (nm, dv) in _PARAM_DEFAULTS
        haskey(p, nm) || (p[nm] = dv isa Vector ? copy(dv) : dv)
    end
    return p
end

const _ESS_GRIDS = Dict{String,Any}(
    "raw" => nothing, "stationary" => ["L" => [5, 10, 20, 30, 50, 75, 100.0]],
    "block" => ["block_length" => [5, 10, 20, 30, 50, 75, 100.0]],
    "circular" => ["block_length" => [5, 10, 20, 30, 50, 75, 100.0]],
    "wild" => ["wild_type" => [0, 1, 2.0]], "regime" => ["n_regimes" => [2, 3, 4.0]],
    "evt" => ["tail_prob" => [0.01, 0.025, 0.05, 0.10]],
    "tails" => ["tail_prob" => [0.01, 0.025, 0.05, 0.10]],
    "reset" => ["p_break" => [0.01, 0.02, 0.05, 0.10]], "garch" => nothing, "gjr_garch" => nothing,
    "ms_garch" => ["ms_n_regimes" => [2, 3.0]], "ms_ar_garch_m" => ["ms_ar_n_regimes" => [2, 3.0]],
    "tvtp_ms_garch" => ["tvtp_n_regimes" => [2, 3.0]])

"Standard-ESS-Gitter je Verfahren (R: `.get_ess_grid`)."
function _get_ess_grid(method, n)
    g = get(_ESS_GRIDS, method, nothing)
    g === nothing && return nothing
    out = RList()
    for (k, v) in g
        vv = copy(v)
        if k in ("L", "block_length")
            vv = vv[vv .<= n / 2]
            isempty(vv) && (vv = [min(5.0, floor(n / 4))])
        end
        out[k] = vv
    end
    return out
end

const _ESS_METHODS = ("raw", "wild", "reset", "garch", "gjr_garch", "stationary", "block", "circular", "regime", "evt",
                       "tails", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
const _ESS_PAR = Dict("stationary" => ("L", 20.0), "block" => ("block_length", 20.0), "circular" => ("block_length", 20.0),
                      "regime" => ("n_regimes", 2.0), "evt" => ("tail_prob", 0.05), "tails" => ("tail_prob", 0.05),
                      "ms_garch" => ("ms_n_regimes", 2.0), "ms_ar_garch_m" => ("ms_ar_n_regimes", 2.0),
                      "tvtp_ms_garch" => ("tvtp_n_regimes", 2.0))

"Effektive Stichprobengröße je Konfiguration (R: `.calculate_ess`; seit 1.7.0 im Kern, boo_ess)."
function _calculate_ess(n, method, params, info = nothing)
    q = Float64[]
    if haskey(_ESS_PAR, method)
        nm, dflt = _ESS_PAR[method]
        v = _get(params, nm)
        q = v === nothing ? [dflt] : _dvec(v)
    end
    tr = method == "regime" ? _get(info, "trans") : nothing
    d = Float64[]
    if tr !== nothing
        T = _mat(tr)
        d = Float64[T[i, i] for i in 1:min(size(T)...)]
    end
    code = something(findfirst(==(method), _ESS_METHODS), 0)
    x_ess = Vector{Float64}(vcat(q, d)); o_ess = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_ess(x_ess, length(x_ess), Float64(code), Float64(n), Float64(length(q)),
                                                   Float64(length(d)), Float64(tr === nothing ? 0 : 1), o_ess,
                                                   length(o_ess)))
    return o_ess[1]
end

# ═══════════════════════════════════════════════════════════════════════════
# Automatische Blocklänge
# ═══════════════════════════════════════════════════════════════════════════

"""
    bootstrap_block_length(x; transform = "none")

Optimale Blocklänge nach Politis & White (2004) mit Korrektur von Patton et al. (2009).

Schätzt die optimale (erwartete) Blocklänge für den stationären und den zirkulären Block-Bootstrap nach
Politis & White (2004) mit der Korrektur von Patton, Politis & White (2009) (Flat-Top-Lagfenster, c = 2, K_N =
max(5, √log_10 n)).

# Argumente
- `x`: Numerischer Vektor oder Matrix (Spalten = Reihen), z. B. (Log-)Renditen je Zeile. Nicht-endliche Werte
  werden je Spalte entfernt.
  Seit 1.6.4 nur Zahlen (Text, Wahrheitswerte und Faktoren ergeben einen Fehler).
- `transform`: Transformation vor der Schätzung: `"none"` (Standard, Reihe selbst), `"abs"` (|x - bar x|) oder
  `"squared"` ((x - bar x)^2).

# Rückgabe
Matrix mit Spalten `stationary` (erwartete Blocklänge für den stationären Bootstrap, Parameter `L`) und
`circular` (feste Blocklänge für den zirkulären Block-Bootstrap, Parameter `block_length`), eine Zeile je
Reihe (Zeilennamen = Spaltennamen von `x` bzw. V1, V2, ...). Einheit: Zeilen (Beobachtungen) von `x`; Werte
sind nicht gerundet, mindestens 1 und höchstens ⌈min(3√(n), n/3)⌉; bei weniger als 20 Beobachtungen 1.

# Details
Hinweis: Das Verfahren optimiert die Varianzschätzung des Mittelwerts. Für tägliche Aktienrenditen ergeben
sich oft sehr kurze Blöcke, weil die Renditen kaum autokorreliert sind. Für Pfad-Simulationen mit
Trendfolge-Signalen ist daher `transform = "abs"` (Volatilitäts-Clustering) und eine Sensitivitätsanalyse
über mehrere Blocklängen zu empfehlen; die Blocklänge sollte die Signal-Lookback-Länge nicht weit
unterschreiten.

Mit `params = (L = "auto",)` bzw. `(block_length = "auto",)` verwenden `bootstrap()` und `bootstrap_study()`
diese Schätzung (Maximum über alle Indizes, jeweils für Log-Renditen und deren Beträge).

Wahl des Lagfensters (Regel von Patton, Politis & White): m-Dach ist der kleinste Lag k, ab dem ⌈K_N⌉
aufeinanderfolgende Autokorrelationen (Lags k bis k + ⌈K_N⌉ - 1) dem Betrag nach unter c √(log_10 n / n) liegen;
gibt es keinen solchen Lauf, gilt der größte auffällige Lag (ohne auffälligen Lag 1). Das Fenster ist
M = min(2 m-Dach, ⌊⌈√n⌉ + K_N⌋). So rechnen Pattons eigener Code und die Pakete np (`b.star` mit `c = 2`; Standard dort 1,96) und arch
(`optimal_block_length`). Liest man den Aufsatztext als den Lag vor diesem Lauf (so das R-Paket blocklength),
wird die Blocklänge in Beispielen bis etwa 1 % kleiner, oft ist sie gleich.

# Literatur
Politis, D.N. & White, H. (2004), Econometric Reviews 23(1); Patton, A., Politis, D.N. & White, H. (2009),
Econometric Reviews 28(4).

# Beispiel
```julia
using SimLev, Random
e = randn(MersenneTwister(1), 2000); x = similar(e); x[1] = e[1]
for t in 2:2000; x[t] = 0.5 * x[t-1] + e[t]; end   # AR(1)
println(bootstrap_block_length(x))
```
"""
function bootstrap_block_length(x, transform_ = nothing; transform = nothing)
    SimLev.DataPrep._e5_match_arg(transform === nothing ? transform_ : transform, ("none", "abs", "squared"), "bootstrap_block_length", "transform")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    transform = _match_arg(transform === nothing ? transform_ : transform, ("none", "abs", "squared"))
    # seit 1.6.4: nur Zahlen (vorher Text MethodError; R: Text still 1, Python: Text wie Zahlen)
    # Faktor bzw. Faktorspalte mit eigener Meldung
    SimLev.chk_nofactor(x, "bootstrap_block_length", "x")
    x isa RFrame && for k in names(x); SimLev.chk_col_nofactor(x, k, "bootstrap_block_length"); end
    numel(e) = e === missing || (e isa Real && !(e isa Bool))
    ok = x isa RFrame ? (length(names(x)) >= 1 && all(c -> !(eltype(x[c]) <: Bool) && all(numel, x[c]), names(x))) :
         x isa NamedMat ? (!(eltype(x.data) <: Bool) && all(numel, x.data)) :
         x isa AbstractArray ? (!(eltype(x) <: Bool) && all(numel, x)) : (x isa Real && !(x isa Bool))
    ok || chk_stop("e2.zahlen_matrix", "bootstrap_block_length", "x")
    if x isa RFrame
        cols = names(x)
        M = reduce(hcat, [_as_numeric_col(x[c]) for c in cols])
        M = reshape(M, SimLev.nrow(x), length(cols))
    else
        cols = x isa NamedMat ? x.colnames : nothing
        M = _mat(x)
    end
    # seit 1.7.0 im Kern (boo_block_length: je Spalte endliche Werte, Umformung, Politis-White)
    tr = findfirst(==(transform), ("none", "abs", "squared")) - 1
    M = Matrix{Float64}(M)
    x_bl = Vector{Float64}(vec(M)); o_bl = Vector{Float64}(undef, 2 * size(M, 2))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_block_length(x_bl, length(x_bl), Float64(size(M, 1)),
                                                            Float64(size(M, 2)), Float64(tr), 1.0, o_bl, length(o_bl)))
    res = permutedims(reshape(o_bl, 2, size(M, 2)))
    rn = cols !== nothing ? cols : ["V$j" for j in 1:size(M, 2)]
    return NamedMat(res; rownames = rn, colnames = ["stationary", "circular"])
end

"\"auto\"-Parameter auflösen (R: `.resolve_auto`)."
# seit 1.6.5: ohne Angabe gilt "auto" für den Blockparameter von `method`; `skip`: Namen, die das
# ESS-Gitter setzt
function _resolve_auto(params, returns, method = nothing, skip = String[])
    params = _as_rlist(params)
    if method !== nothing
        nm0 = method == "stationary" ? "L" : method in ("block", "circular") ? "block_length" : nothing
        nm0 !== nothing && _get(params, nm0) === nothing && !(nm0 in skip) && (params[nm0] = "auto")
    end
    for nm in ("L", "block_length")
        nm in skip && continue
        v = _get(params, nm)
        if v isa AbstractString && v == "auto"
            # seit 1.7.0 im Kern (boo_auto_block): log, Politis-White ohne Umformung und mit Betrag, Maximum
            # über Reihen und beide Formen der Spalte stationary bzw. circular, gerundet, mindestens 1
            R = Matrix{Float64}(_mat(returns))
            x_ab = Vector{Float64}(vec(R)); o_ab = Vector{Float64}(undef, 1)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_auto_block(x_ab, length(x_ab), Float64(size(R, 1)),
                                                                  Float64(size(R, 2)), Float64(nm == "L" ? 0 : 1), o_ab,
                                                                  length(o_ab)))
            params[nm] = o_ab[1]
            _message(@sprintf("Automatische Blocklänge (%s, Politis-White, max. über Reihen und |r|): %d", nm, Int(params[nm])))
        end
    end
    return params
end

# ═══════════════════════════════════════════════════════════════════════════
# Modellanpassung (GARCH-Familie, Regime, EVT)
# ═══════════════════════════════════════════════════════════════════════════

"""
GARCH(1,1) / GJR-GARCH(1,1) schätzen (ML → Momente), R: `.fit_garch11`.
Seit 1.0.0 wie R über die C-Bibliothek slc (`SLib.fit_garch11`):
ML-Punktschätzer unter Normalverteilung (GJR: BFGS von allen sieben Rasterpunkten, α + γ ≥ 0, also auch
γ < 0; GARCH: Trust-Region-Newton in den natürlichen Parametern mit den Schranken des Modells vom besten
von 20 nur ausgewerteten Startpunkten), bei Fehlschlag die Momente
mit Warnung; Methodenlabel "konstant", "ml" oder "momente". Der frühere Weg über die
rugarch-Nachbildung (mit gosolnp und Uhrzeit-Seed) und Nelder-Mead entfällt. Seit 1.7.1 `raw = true`: rohe Residuen
(e - mu) / sigma ohne Zentrieren und Normieren (params `garch_resid = "raw"`).
"""
_fit_garch11(e; gjr = false, quiet = false, raw = false) = _SL().fit_garch11(_dvec(e); gjr = gjr, quiet = quiet, raw = raw)

"Text der gemeinsamen GARCH-Warnung aus den Merkern `f[\"warn\"]` des Kerns (seit 1.7.1), R: `.garch_warnung`."
function _garch_warnung(f)
    w = Int(f["warn"]); teile = String[]
    if w & 2 != 0
        push!(teile, SimLev.chk_msg("m.garch_w_instat", f["persistence"]))
    elseif w & 1 != 0
        push!(teile, SimLev.chk_msg("m.garch_w_pers", f["persistence"]))
    end
    w & 4 != 0 && push!(teile, SimLev.chk_msg("m.garch_w_lang", f["lv_ratio"]))
    SimLev.chk_msg("m.prepare_method_info", join(teile, "; "))
end

"""Nicht-Referenzreihen als GARCH(1,1) modellieren (R: `.fit_cross`); `base` 1-basiert. Seit 1.7.0 `drift = "sample"`:
mu je Reihe = Stichprobenmittel (Kern, boo_mean_sample) statt ML-mu; seit 1.7.1 `resid = "raw"`: rohe Residuen je
Reihe (wie params `garch_resid`)."""
function _fit_cross(returns, config, base, drift = "model", resid = "normalized")
    R = _mat(returns)
    n, k = size(R)
    others = [j for j in 1:k if j != base]
    if isempty(others)
        return RList("cols" => Int[], "mu" => Float64[], "om" => Float64[], "al" => Float64[], "be" => Float64[],
                     "ratio" => Bool[], "s2" => Float64[], "z" => zeros(n, 0))
    end
    ratio = config["cross"] == "ratio"
    inames = _cfg_list(config, "index_names")
    fits = RList[]
    for j in others
        e = ratio ? SimLev.SLib.ret_paar(R[:, j], R[:, base], 0) : R[:, j] .- 1   # Verhältnis im Kern
        f = _fit_garch11(e; gjr = false, quiet = true, raw = resid == "raw")
        if drift == "sample"
            x_mu = Vector{Float64}(Float64.(e)); o_mu = Vector{Float64}(undef, 1)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_mean_sample(x_mu, length(x_mu), o_mu, length(o_mu)))
            f["mu"] = o_mu[1]
        end
        _message(_sp("  Kopplung %s (%s): mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f [%s]",
                     inames[j], config["cross"], f["mu"], f["omega"], f["alpha"], f["beta"], f["method"]))
        push!(fits, f)
    end
    return RList("cols" => Int[j - 1 for j in others],
                 "mu" => Float64[f["mu"] for f in fits], "om" => Float64[f["omega"] for f in fits],
                 "al" => Float64[f["alpha"] for f in fits], "be" => Float64[f["beta"] for f in fits],
                 "ratio" => fill(ratio, length(others)), "s2" => Float64[f["s2_init"] for f in fits],
                 "z" => reduce(hcat, [f["z"] for f in fits]))
end

"""
Tail-Schätzung (GPD-ML → Momente → empirisch → Default), R: `.fit_tail`.

Den GPD-Fit (`SLib.gpd_fit`, C-Bibliothek slc) nimmt R bei mindestens
30 Überschreitungen; Fehler darin (z. B. Suche an der Grenze ξ = -0,999) führen wie
das `tryCatch` in R zum Momenten-Schätzer.
"""
const _R_QUANT_NA = "missing values and NaN's not allowed if 'na.rm' is FALSE"

const _TAIL_METH = ("MLE", "Momente", "empirisch", "Default")

function _tail_fehler(code, ne = 0, side = "left", prob = NaN)
    code == 1 && _stop(_R_QUANT_NA)
    code == 2 && _stop(_R_NA_BED)
    # seit 1.7.0 Code 3 (weniger als 5 Überschreitungen) und 4 (alle gleich): Abbruch mit Rat
    seite = SimLev.chk_msg(side == "left" ? "b2.rand_links" : "b2.rand_rechts")
    code == 3 && _stop(SimLev.chk_msg("b2.evt_kurz", seite, Int(ne), SimLev.chk_fmt(prob)))
    code == 4 && _stop(SimLev.chk_msg("b2.evt_gleich", Int(ne), seite))
    return nothing
end

"Ergebnis einer Seite von `_fit_tail` mit den Meldungen aus den Codes (seit 1.7.0)."
function _tail_fit_list(code, out, meth, ne, mask, prob, side)
    _tail_fehler(code, ne, side, prob)
    out[3] >= 0.5 && _warn(SimLev.chk_msg("m.fit_tail_2", out[3], side))
    return RList("prob" => prob, "thresh" => out[1], "scale" => out[2], "shape" => out[3],
                 "pool" => findall(mask), "method" => _TAIL_METH[meth])
end

"""Regime aus rollierender Volatilität (R: `.prepare_regime_info`); seit 1.6.5 Fenster wahlweise in
Kalendertagen (`vol_unit = "days"`, Tage der Renditezeilen in `day`)."""
function _prepare_regime_info(base_ret, vol_window, n_regimes, vol_unit = "rows", day = nothing)
    # seit 1.7.0 im Kern (sl_bst_regime_info): Volatilität, Schwellen, Regime, Übergänge
    dd = vol_unit == "days"
    vol, reg, P = _SL().bst_regime_info(_dvec(base_ret), dd ? _dvec(day) : nothing,
                                        dd ? Float64(vol_window) : Float64(trunc(Float64(vol_window))),
                                        Int(trunc(Float64(n_regimes))))
    return RList("regimes" => reg, "trans" => P, "vol" => vol)
end

"""
MS-GARCH-Familie vorbereiten (R: `.prepare_ms_info`; eigene ML-Schätzung
`SimLev.MsGarch._ms_garch_fit`); `base` 1-basiert.
"""
function _prepare_ms_info(returns, config, base, K, garch_model, ar_gm, tvtp, cores = 1)
    MG = SimLev.MsGarch
    MG._ms_garch_check(K, garch_model)
    R = _mat(returns)
    ex = R[:, base] .- 1; n = length(ex)
    Ki = Int(Float64(K isa AbstractVector || K isa Tuple ? first(K) : K))
    gm = String(garch_model isa AbstractVector || garch_model isa Tuple ? first(garch_model) : garch_model)
    fit = try
        MG._ms_garch_fit(ex, K, garch_model; cores = cores)   # cores Threads für die Starts
    catch e
        e isa InterruptException && rethrow()
        _stop(SimLev.chk_msg("m.prepare_ms_info", Ki, gm, _errmsg(e)))
    end
    K = Ki
    om = fit["omega"]; al = fit["alpha"]; be = fit["beta"]; ga = fit["gamma"]
    P = fit["P"]
    reg = Int.(fit["regimes"])
    # seit 1.7.0 im Kern (sl_bst_ms_info): Regimemittel, AR-M, Langfrist-Varianz, TVTP, Residuen, Pools, stationäre
    # Verteilung
    mu, phi, lam, unc, delta, z, stat, pn, h0, kenn = _SL().bst_ms_info(_dvec(ex), Int32.(reg), _dvec(fit["s2"]), _dvec(om),
                                                                       _dvec(al), _dvec(be), _dvec(ga), Matrix{Float64}(_mat(P)),
                                                                       ar_gm === true, tvtp === true)
    pools = [pn[r] == 0 ? collect(1:n) : findall(==(r), reg) for r in 1:K]
    _message(_sp("MS-GARCH(%d, %s%s%s): P(stay) = %s", K, gm, ar_gm ? ", AR-M" : "", tvtp ? ", TVTP" : "",
                 join([_sp("%.3f", P[r, r]) for r in 1:K], "/")))
    # seit 1.7.1: Hinweis bei kaum getrennten Regimen (Kennzahl und Grenze im Kern)
    kenn[3] == 1 && _message(SimLev.chk_msg("b1.ms_getrennt", K, gm, kenn[2]))
    # seit 1.7.1: Start der Pfade aus den Daten (h0) und Bezug der Warnung vor zu großer Pfadvolatilität (vref)
    return RList("K" => K, "mu" => mu, "omega" => om, "alpha" => al, "beta" => be, "gamma" => ga, "phi" => phi,
                 "lambda" => lam, "trans" => P, "delta" => delta, "unc" => unc, "stat" => stat,
                 "pools" => [Int.(p) for p in pools], "z" => z, "regimes" => reg, "cross" => _fit_cross(R, config, base),
                 "h0" => h0, "vref" => kenn[1], "trenn" => kenn[2])
end

"Verfahrensspezifische Vorberechnung (R: `.prepare_method_info`)."
function _prepare_method_info(returns, config, method, params, cores = 1, day = nothing)
    R = _mat(returns)
    p = _get_base_params(params)
    base = findfirst(==(config["regime_index"]), _cfg_list(config, "index_names"))
    br = R[:, base]
    info = RList("base" => base)
    if method == "regime"
        ri = _prepare_regime_info(br, p["vol_window"], p["n_regimes"], p["vol_unit"], day)
        for (k, v) in ri
            info[k] = v
        end
    end
    # seit 1.7.0 im Kern (sl_bst_tail_info): Ränder und Kern von evt bzw. tails
    if method == "evt"
        tp = Float64(_f1(p["tail_prob"]))
        both = _istrue(p["both_tails"])
        ol, orr, meth, ne, ml, mr, bk, code, seite = _SL().bst_tail_info(_dvec(br), tp, 1, both)
        code != 0 && seite == 0 && _tail_fehler(code, ne[1], "left", tp)
        info["left"] = _tail_fit_list(0, ol, meth[1], ne[1], ml, tp, "left")
        both && (info["right"] = _tail_fit_list(code, orr, meth[2], ne[2], mr, tp, "right"))
        info["bulk"] = findall(bk)
        info["joint"] = config["cross"] == "joint"   # seit 1.7.0: Kopplung auch bei evt
    end
    if method == "tails"
        tp = _f1(p["tail_prob"])
        ol, orr, meth, ne, ml, mr, bk, code, seite = _SL().bst_tail_info(_dvec(br), Float64(tp), 2, false)
        code != 0 && _stop(_R_QUANT_NA)
        info["left"] = findall(ml)
        info["right"] = findall(mr)
        info["bulk"] = findall(bk)
        info["p"] = tp
    end
    if method in ("garch", "gjr_garch")
        gr = p["garch_resid"]; gr = gr isa AbstractVector ? first(gr) : gr
        f = _fit_garch11(br .- 1; gjr = method == "gjr_garch", raw = gr == "raw")
        # seit 1.7.0: Drift wahlweise das Stichprobenmittel (params garch_drift = "sample"; Standard "model" = ML-mu)
        gd = p["garch_drift"]; gd = gd isa AbstractVector ? first(gd) : gd
        if gd == "sample"
            x_mu = Vector{Float64}(Float64.(br .- 1)); o_mu = Vector{Float64}(undef, 1)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_mean_sample(x_mu, length(x_mu), o_mu, length(o_mu)))
            f["mu"] = o_mu[1]
        end
        _message(_sp("%s(1,1) [%s]: mu=%.2e, omega=%.2e, alpha=%.4f, beta=%.4f, gamma=%.4f, Persistenz=%.4f",
                     uppercase(method), f["method"], f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"], f["persistence"]))
        # seit 1.7.1 eine Warnung aus den Merkern des Kerns (Persistenz ab 0,99 bzw. ab 1, Langfrist-Volatilität außerhalb
        # 0,5- bis 2-fach der Daten); bis 1.7.0 nur ab Persistenz 0,999 mit dem Text "nahe IGARCH", auch über 1
        f["warn"] > 0 && _warn(_garch_warnung(f))
        info["garch"] = f
        info["cross"] = _fit_cross(R, config, base, gd, gr)
    end
    method == "ms_garch" && (info["ms"] = _prepare_ms_info(R, config, base, p["ms_n_regimes"], p["ms_garch_model"], false, false, cores))
    method == "ms_ar_garch_m" && (info["ms"] = _prepare_ms_info(R, config, base, p["ms_ar_n_regimes"], p["ms_ar_garch_model"], true, false, cores))
    method == "tvtp_ms_garch" && (info["ms"] = _prepare_ms_info(R, config, base, p["tvtp_n_regimes"], p["tvtp_garch_model"], true, true, cores))
    return info
end

# ═══════════════════════════════════════════════════════════════════════════
# Pfaderzeugung
# ═══════════════════════════════════════════════════════════════════════════

"`as.integer` (Abschneiden)."
_as_int(x) = x isa Integer ? Int(x) : Int(trunc(Float64(_f1(x))))

"""Eine Renditematrix samt Quellzeilen erzeugen (R: `.generate_returns`); Ziehungen aus dem
Strom des Pfads (Kerne slc_boot per `ccall`)."""
function _generate_returns(returns, method, p, info, n_out, stream; src_ok::Bool = false)
    # seit 1.6.3: die einmal je Lauf umgewandelte Renditematrix ohne Kopie (die Kerne lesen nur, SLib kopiert selbst);
    # src_ok (alle Zeilen endlich und > 0): Zeilenverfahren ohne die Kopie R[idx, :], der Pfad entsteht im Kern aus
    # den Zeilen der Quelle (_build_path, sl_boot_path_src)
    R = returns isa Matrix{Float64} ? returns : _mat(returns)
    n, k = size(R)
    from_idx(idx32) = (idx = Vector{Int}(idx32); src_ok ? RList("src" => R, "idx" => idx) : RList("ret" => R[idx, :], "idx" => idx))
    C = _SL()
    g = if method == "raw"
        from_idx(C.boot_idx_iid(n, n_out; stream = stream))
    elseif method == "block"
        from_idx(C.boot_idx_block(n, n_out, _as_int(p["block_length"]), false; stream = stream))
    elseif method == "circular"
        from_idx(C.boot_idx_block(n, n_out, _as_int(p["block_length"]), true; stream = stream))
    elseif method == "stationary"
        from_idx(C.boot_idx_stationary(n, n_out, Float64(_f1(p["L"])); stream = stream))
    elseif method == "regime"
        from_idx(C.boot_idx_regime(info["regimes"], info["trans"], n_out; stream = stream))
    elseif method == "tails"
        from_idx(C.boot_idx_tails(n_out, info["p"], info["p"], info["bulk"], info["left"], info["right"]; stream = stream))
    elseif method == "wild"
        RList("ret" => C.boot_wild(R, _as_int(p["wild_type"]); stream = stream), "idx" => collect(1:n))
    elseif method == "reset"
        RList("ret" => C.boot_reset(R, _f1(p["p_break"]); stream = stream), "idx" => collect(1:n))
    elseif method == "evt"
        lt = info["left"]; rt = _get(info, "right")
        C.boot_evt(R, info["base"] - 1, n_out, lt["prob"], lt["thresh"], lt["scale"], lt["shape"], lt["pool"],
                   rt === nothing ? 0.0 : rt["prob"], rt === nothing ? Inf : rt["thresh"],
                   rt === nothing ? 0.0 : rt["scale"], rt === nothing ? 0.0 : rt["shape"],
                   rt === nothing ? Int[] : rt["pool"], info["bulk"]; stream = stream, joint = _get(info, "joint") === true)
    elseif method in ("garch", "gjr_garch")
        f = info["garch"]; cr = info["cross"]
        C.boot_garch(n_out, info["base"] - 1, k, f["mu"], f["omega"], f["alpha"], f["beta"], f["gamma"],
                     f["s2_init"], f["z"], collect(1:n), cr["cols"], cr["mu"], cr["om"], cr["al"],
                     cr["be"], cr["ratio"], cr["s2"], cr["z"]; stream = stream)
    elseif method in ("ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")
        m = info["ms"]; cr = m["cross"]
        C.boot_ms_garch(n_out, info["base"] - 1, k, Int(m["K"]), m["mu"], m["omega"], m["alpha"], m["beta"], m["gamma"],
                        m["phi"], m["lambda"], m["trans"], m["delta"], m["unc"], m["stat"], m["pools"], m["z"],
                        cr["cols"], cr["mu"], cr["om"], cr["al"], cr["be"], cr["ratio"], cr["s2"], cr["z"];
                        h_start = m["h0"], vref = m["vref"], stream = stream)
    else
        _stop(SimLev.chk_msg("m.from_idx", method))
    end
    return g
end

"""Angaben für den Kern `sl_boot_path` (seit 1.6.0; wie `.boot_path_spec` in R) oder `nothing` (seit 1.6.3 ein
interner Fehler in `_build_path`): Zusatzreihen als Matrix, Merker der Niveau-Reihen, Hebelprodukte (`SLib.Letf`)."""
function _boot_path_spec(aux, config, aux_ratio, aux_start, tage = nothing)
    try
        inames = _cfg_list(config, "index_names")
        anames = aux === nothing ? String[] : _cfg_list(config, "aux_names")
        lnames = config["n_letfs"] != 0 ? _cfg_list(config, "letf_names") : String[]
        allnames = vcat(inames, lnames, anames)
        length(unique(allnames)) == length(allnames) || return nothing
        A = aux === nothing ? nothing : _mat(aux)
        A === nothing || size(A, 2) == length(anames) || return nothing
        AR = aux === nothing || aux_ratio === nothing ? nothing : _mat(aux_ratio)
        AR === nothing || size(AR) == size(A) || return nothing
        s0 = AR === nothing || aux_start === nothing ? nothing : _dvec(aux_start)
        s0 === nothing || length(s0) == length(anames) || return nothing
        at = _get(config, "aux_type")
        level = Cint[_aux_type_of(at, a) == "level" for a in anames]
        cv(v) = v isa AbstractString ? (j = findfirst(==(v), anames); j === nothing ? error(SimLev.chk_msg("m.boot_path_spec")) : (Cint(j - 1), 0.0)) :
                (Cint(-1), Float64(_f1(v)))
        letf = SimLev.SLib.Letf[]
        for lt in (isempty(lnames) ? Any[] : config["letfs"])
            b = findfirst(==(lt["base"]), inames)
            b === nothing && return nothing
            # Tage je Zeile: Zusatzreihe, Zahl oder (seit 1.7.0 ohne Angabe) Kalendertage der gezogenen Zeile (-2),
            # ohne Kalender der Daten 7/5 (Montag bis Freitag)
            rc, rv = cv(_get(lt, "finance"))
            dc, dv = _get(lt, "days") !== nothing ? cv(_get(lt, "days")) : (tage !== nothing ? (Cint(-2), 0.0) : (Cint(-1), 7 / 5))
            push!(letf, SimLev.SLib.Letf(Cint(b - 1), Float64(_f1(_get(lt, "leverage"))), rc, rv, dc, dv,
                                         Float64(_f1(_get(lt, "rate_basis"))), Float64(_f1(_get(lt, "ter_basis"))),
                                         Float64(_f1(_get(lt, "expense"))), Float64(_f1(_get(lt, "spread")))))
        end
        tg = tage !== nothing && any(l -> l.days_col == -2, letf) ? Vector{Float64}(tage) : nothing
        return (aux = A, ratio = AR, start = s0, level = level, letf = letf, inames = inames, cols = allnames, anames = anames,
                tage = tg)
    catch e
        (e isa UndefVarError || e isa MethodError) && rethrow()
        return nothing
    end
end

"""Preis-Pfad aus Renditen bauen (R: `.build_path`); NamedMat oder `nothing` (seit 1.6.0 mit `spec` im Kern; seit
1.6.3 ohne Rückfall in Julia: unerreichbar, `bootstrap_config` prüft die LETF-Felder)."""
function _build_path(g, aux, config; start = 100.0, aux_ratio = nothing, aux_start = nothing, spec = nothing)
    if haskey(g, "src")   # Zeilen der geprüften Quelle (seit 1.6.3): gleiche Prüfungen, Kern sl_boot_path_src
        src = g["src"]::Matrix{Float64}
        idx = Vector{Int64}(g["idx"])
        (spec !== nothing && length(idx) >= 1 && size(src, 2) == length(spec.inames) &&
         (spec.aux === nothing || all(i -> 1 <= i <= size(spec.aux, 1), idx))) ||
            _stop("bootstrap: interner Fehler: Angaben für den Pfadkern unvollständig (.boot_path_spec)")
        r = SimLev.SLib.boot_path_src(src, idx, spec.aux, spec.ratio, spec.start, spec.level, spec.letf, Float64(start),
                                      spec.tage)
        r === nothing && return nothing
        out = NamedMat(r[1]; colnames = copy(spec.cols))
        r[2] === nothing || (out.attrs["aux_level"] = NamedMat(r[2]; colnames = copy(spec.anames)))
        return out
    end
    ret = g["ret"]
    idx = _ivec(g["idx"])
    ret isa AbstractMatrix || return nothing
    # seit 1.6.4 ohne Kopie einer Matrix{Float64} und ohne Vorprüfung auf nicht endliche Werte bzw. Werte <= 0:
    # der Kern (sl_boot_path) prüft dieselbe Bedingung und liefert dann nothing (wie bisher); er liest ret nur
    ret = ret isa Matrix{Float64} ? ret : _mat(ret)
    # seit 1.6.0 im Kern (sl_boot_path: Kurspfade, Hebelprodukte, Zusatzreihen und Niveau-Variante in einem Aufruf)
    (spec !== nothing && size(ret, 1) >= 1 && length(idx) == size(ret, 1) && size(ret, 2) == length(spec.inames) &&
     (spec.aux === nothing || all(i -> 1 <= i <= size(spec.aux, 1), idx))) ||
        _stop("bootstrap: interner Fehler: Angaben für den Pfadkern unvollständig (.boot_path_spec)")
    r = SimLev.SLib.boot_path(ret, Int64.(idx), spec.aux, spec.ratio, spec.start, spec.level, spec.letf, Float64(start),
                              spec.tage)
    r === nothing && return nothing
    out = NamedMat(r[1]; colnames = copy(spec.cols))
    r[2] === nothing || (out.attrs["aux_level"] = NamedMat(r[2]; colnames = copy(spec.anames)))
    return out
end

"ESS-Design (R: `.ess_design`): RFrame oder `nothing`."
function _ess_design(method, grid, budget, n_obs, params = nothing, base_ret = nothing, who = "bootstrap", day = nothing)
    grid === nothing && (grid = _get_ess_grid(method, n_obs))
    (grid === nothing || _len(grid) == 0) && return nothing
    ess_params = ("L", "block_length", "n_regimes", "tail_prob", "ms_n_regimes", "ms_ar_n_regimes", "tvtp_n_regimes")
    non_ess = ("vol_window", "wild_type", "both_tails", "p_break", "garch_order")   # seit 1.6.4 ohne Textparameter
    nm = collect(String, _names(grid))
    vals = [_dvec(v) for v in _values(grid)]
    # expand.grid: erster Faktor läuft am schnellsten
    rows = [Float64[]]
    for v in vals
        rows = [vcat(r, x) for x in v for r in rows]
    end
    nr = length(rows)
    # seit 1.6.4 bleiben Wahrheitswerte logisch wie in R expand.grid (bis 1.6.3 als 1.0/0.0, die
    # Parameterprüfung lehnte both_tails dann ab)
    isb = Bool[(v isa Bool) || (v isa Union{AbstractVector,Tuple} && !isempty(v) && all(x -> x isa Bool, v)) for v in _values(grid)]
    cols = Pair{String,Any}[k => (isb[i] ? Bool[r[i] != 0 for r in rows] : Float64[r[i] for r in rows]) for (i, k) in enumerate(nm)]
    rl = [RList((k => (isb[j] ? rows[i][j] != 0 : rows[i][j]) for (j, k) in enumerate(nm))...) for i in 1:nr]
    # seit 1.6.5: jede Kombination vor der ESS-Rechnung prüfen; "regime" mit der Verweildauer der geschätzten
    # Übergangsmatrix (P04-R13)
    if base_ret !== nothing
        for r in rl
            _check_boot_params(method, _get_base_params(_modify_list(_as_rlist(params === nothing ? RList() : params), r)),
                               n_obs, who, _span_days(day))
        end
    end
    infos = Any[nothing for _ in 1:nr]
    if method == "regime" && base_ret !== nothing
        for i in 1:nr
            p = _get_base_params(_modify_list(_as_rlist(params === nothing ? RList() : params), rl[i]))
            infos[i] = _prepare_regime_info(base_ret, p["vol_window"], p["n_regimes"], p["vol_unit"], day)
        end
    end
    ess = Float64[_calculate_ess(n_obs, method, RList((k => rows[i][j] for (j, k) in enumerate(nm))...), infos[i]) for i in 1:nr]
    push!(cols, "ess_per_boot" => ess)
    group = nothing
    if any(k -> k in non_ess, nm)
        ec = [k for k in nm if k in ess_params]
        grp = isempty(ec) ? fill("all", nr) :
              String[join([_as_char(rows[i][findfirst(==(k), nm)]) for k in ec], "_") for i in 1:nr]
        ids = Dict{String,Int32}()
        group = Int32[get!(ids, gname, Int32(length(ids) + 1)) for gname in grp]
        push!(cols, "ess_group" => grp)
    end
    # seit 1.7.0 im Kern (sl_bst_ess_alloc): Anteile, Runden, genau budget Pfade, Gewichte
    nv, wa, ns, tot, wt, _ = _SL().bst_ess_alloc(ess, group, Float64(budget))
    push!(cols, "n_variants" => nv)
    push!(cols, "weight_alloc" => wa)
    push!(cols, "n_sims" => ns)
    push!(cols, "total_ESS" => tot)
    push!(cols, "weight" => wt)
    # Kombinationen ohne Pfad entfallen vor der Vorberechnung (seit 1.6.5 mit Hinweis)
    if any(==(0.0), ns)
        _message(SimLev.chk_msg("b1.ess_ohne_pfad", who, count(==(0.0), ns), nr, _as_char(Float64(budget))))
        keep = ns .> 0
        cols = Pair{String,Any}[k => v[keep] for (k, v) in cols]
    end
    design = RFrame(cols...)
    SimLev.attrs(design)["param_names"] = nm
    return design
end

"Verfahrensparameter vor dem Ziehen prüfen (R: `.check_boot_params`)."
function _check_boot_params(method, p, n_obs, who = "bootstrap", n_days = nothing)
    # seit 1.6.4 vor der Vorberechnung, ohne Eingabewert in den Meldungen; dazu n_regimes, vol_window, tail_prob,
    # both_tails und höchstens 64 MS-GARCH-Regime (R: .check_boot_params)
    if method == "stationary" && (!_num1(_get(p, "L")) || _f1(_get(p, "L")) < 1)
        chk_stop("ut2.param_L", who)
    end
    if method in ("block", "circular")
        b = _get(p, "block_length")
        hi = method == "block" ? n_obs - 1 : n_obs
        bv = _num1(b) ? _f1(b) : nothing
        if bv === nothing || bv != _round0(bv) || bv < 1 || bv > hi
            chk_stop("ut2.param_block", who, Int(hi), Int(n_obs), method == "block" ? ", sonst gäbe es nur einen Blockstart" : "")
        end
    end
    if method == "wild"
        w = _get(p, "wild_type")
        if !_num1(w) || !(_f1(w) in (0.0, 1.0, 2.0))
            chk_stop("ut2.param_wild", who)
        end
    end
    if method == "reset"
        pb = _get(p, "p_break")
        if !_num1(pb) || _f1(pb) < 0 || _f1(pb) > 1
            chk_stop("ut2.param_p_break", who)
        end
    end
    if method == "regime"
        chk_int1(_get(p, "n_regimes"), who, "params\$n_regimes"; lo = 1)
        chk_int1(_get(p, "vol_window"), who, "params\$vol_window"; lo = 2)
        SimLev.chk_choice(_get(p, "vol_unit"), who, "params\$vol_unit", ["rows", "days"])
        # seit 1.6.5: Fenster höchstens so lang wie die Historie, höchstens ein Regime je 10 Beobachtungen
        days = _get(p, "vol_unit") == "days"
        span = days ? n_days : n_obs
        span !== nothing && _f1(_get(p, "vol_window")) > span &&
            chk_stop("b1.vol_window", who, SimLev.chk_fmt(span), days ? "Kalendertage" : "Zeilen")
        mx = max(1, n_obs ÷ 10)
        _f1(_get(p, "n_regimes")) > mx && chk_stop("b1.n_regimes", who, Int(mx), Int(n_obs))
    end
    method in ("evt", "tails") &&
        chk_num1(_get(p, "tail_prob"), who, "params\$tail_prob"; lo = 0, hi = 0.5, lo_open = true, hi_open = true)
    method == "evt" && chk_bool1(_get(p, "both_tails"), who, "params\$both_tails")
    kn = method == "ms_garch" ? "ms_n_regimes" : method == "ms_ar_garch_m" ? "ms_ar_n_regimes" :
         method == "tvtp_ms_garch" ? "tvtp_n_regimes" : nothing
    # K < 2, nicht ganz usw. meldet _ms_garch_check (Vorberechnung); hier nur die Obergrenze des Kerns
    kn !== nothing && _num1(_get(p, kn)) && _f1(_get(p, kn)) > 64 && chk_stop("ganz_bis", who, "params\$" * kn, "2", "64")
    method in ("garch", "gjr_garch") && SimLev.chk_choice(_get(p, "garch_drift"), who, "params\$garch_drift", ["model", "sample"])
    method in ("garch", "gjr_garch") && SimLev.chk_choice(_get(p, "garch_resid"), who, "params\$garch_resid", ["normalized", "raw"])
    return true
end

"""Seit 1.7.0 (R: `.reset_pruefen`): reset spiegelt um das Spaltenmittel; eine Bruttorendite >= 2 oder ein Spiegelbild
<= 0 ist ein Fehler (Prüfung im Kern, boo_reset_check)."""
function _reset_pruefen(ex, config, who)
    R = _mat(ex["ret"])
    x_rc = Vector{Float64}(vec(R)); r = Vector{Float64}(undef, 3)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_reset_check(x_rc, length(x_rc), Float64(size(R, 1)), Float64(size(R, 2)),
                                                           r, length(r)))
    if r[1] != 0
        i = Int(r[2]); j = Int(r[3])
        chk_stop("b2.reset_wert", who, SimLev.chk_fmt(R[i, j]), Int(ex["src_rows"][i]), _cfg_list(config, "index_names")[j],
                 SimLev.chk_msg(r[1] == 1 ? "b2.reset_ab2" : "b2.reset_spiegel"))
    end
    return true
end

"Atomarer Wert wie ein Element eines R-Vektors (Zahl, Text, Wahrheitswert)."
_atomic1(v) = v isa Union{Real,AbstractString,Missing}

"ESS-Gitter: `nothing` oder benannte Liste nicht leerer Wertevektoren (R: `.check_ess_grid`, seit 1.6.4)."
function _check_ess_grid(g, who)
    g === nothing && return nothing
    g isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} && any(v -> v isa SimLev.RFmt.RFactor, _values(g)) &&
        chk_stop("faktor", who, "ess_grid")
    nms = g isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} ? _names(g) : nothing
    ok = nms !== nothing && !isempty(nms) && all(k -> k isa AbstractString && !isempty(k), nms)
    if ok
        for v in _values(g)
            ok &= v isa Union{AbstractVector,Tuple} ? (!isempty(v) && all(_atomic1, v)) : _atomic1(v)   # missing wie R NA (seit 1.6.5)
        end
    end
    ok || chk_stop("e2.gitter", who)
    length(unique(nms)) == length(nms) || chk_stop("e2.doppelt", who, "ess_grid")
    # seit 1.6.4 nur Zahlen (Wahrheitswerte erlaubt); R: is.numeric/is.logical
    for v in _values(g)
        all(z -> z isa Real || z === missing, v isa Union{AbstractVector,Tuple} ? v : (v,)) || chk_stop("gitter_zahlen", who)
    end
    # seit 1.6.5: keine fehlenden Werte (bis 1.6.4 je Sprache andere Rohfehler)
    for v in _values(g)
        any(z -> z === missing || (z isa AbstractFloat && isnan(z)), v isa Union{AbstractVector,Tuple} ? v : (v,)) &&
            chk_stop("b1.gitter_na", who)
    end
    return nothing
end

"Einträge von params mit Länge 1 wie Einzelwerte; garch_order bleibt."
function _unwrap_params(params)
    params isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} || return params
    nms = _names(params)
    nms === nothing && return params
    out = RList()
    for (k, v) in zip(nms, _values(params))
        out[k] = k == "garch_order" ? v : chk_scalar(v)
    end
    return out
end

"Datum der Renditezeilen als Tage (seit 1.6.5, `vol_unit = \"days\"`; R `.boot_days`)."
function _boot_days(data, ex, who)
    (data isa RFrame && "date" in names(data)) || chk_stop("b1.vol_days", who)
    d = Float64[x === missing ? NaN : Float64(x) for x in SimLev.DeepAnalysis._to_date_days(data["date"], who * ": data\$date")][ex["src_rows"]]
    (any(isnan, d) || (length(d) > 1 && any(<=(0), diff(d)))) && chk_stop("b1.vol_days", who)
    return d
end

_span_days(day) = (day === nothing || isempty(day)) ? nothing : day[end] - day[1] + 1

"Seit 1.6.5 (R `.boot_mem_check`): Speicher aller Pfade gegen den freien Speicher laut System."
function _boot_mem_check(setup, config, who)
    cols = Int(config["n_indices"]) + Int(config["n_letfs"]) + 2 * Int(config["n_aux"])
    need = Float64(setup["n_paths"]) * (setup["n_out"] + 1) * cols * 8
    avail = _SL().mem_avail()
    avail >= 0 && need > avail && chk_stop("b1.speicher", who, _sp("%.1f", need / 1e9))
    return need
end

"Gemeinsame Vorbereitung für bootstrap() und bootstrap_study() (R: `.boot_setup`)."
function _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores = 1, max_tries = 10,
                     progress = true, who = "bootstrap")
    _is_config(config) || chk_stop("klasse", who, "config", "bootstrap_config()")
    # seit 1.6.4: Methode als einzelner Text, n auch NaN, Meldungen ohne Eingabewert; Länge 1 wie Einzelwert
    method, n, path_length = chk_scalar(method), chk_scalar(n), chk_scalar(path_length)
    (method isa AbstractString && method in _BOOT_METHODS) || chk_stop("auswahl", who, "method", join(["\"$m\"" for m in _BOOT_METHODS], ", "))
    (!_isnum(n) || isnan(Float64(n)) || n < 1) && chk_stop("ut2.n_positiv", who)
    if path_length !== nothing && (!_num1(path_length) || _f1(path_length) < 1 || _f1(path_length) != _round0(_f1(path_length)))
        chk_stop("ganz", who, "path_length", "1")
    end
    # einheitliche Eingabeprüfung (seit 1.6.4): data wie _extract_returns, dann die übrigen Argumente vor der Vorberechnung
    _boot_data_check(data, who)
    chk_int1(n, who, "n")
    # seit 1.6.4 Obergrenzen (36 und 46): n <= 10^8, path_length <= 36 600 Tage (100 Jahre)
    SimLev.chk_max(n, SimLev.SL_MAX_N, who, "n")
    path_length === nothing || SimLev.chk_max(path_length, SimLev.SL_MAX_TAGE, who, "path_length")
    _is_listlike(params) || chk_stop("liste", who, "params")
    params = _unwrap_params(params)
    ess = chk_bool1(ess, who, "ess")
    _check_ess_grid(ess_grid, who)
    _check_param_names(params, ess ? ess_grid : nothing, method, who)   # seit 1.6.5
    chk_int1(max_tries, who, "max_tries")
    cores = SimLev.chk_cores(cores, who)   # seit 1.6.4 höchstens Zahl der Prozessoren, mit Hinweis
    chk_bool1(progress, who, "progress")
    _boot_numcols(data, config, who)   # seit 1.6.4 nur Zahlenspalten
    ex = _extract_returns(data, config, who)
    kal = _boot_kalender(data, ex)   # seit 1.7.0: Kalender der Daten (Pfadtage, Tage je Zeile der Hebelprodukte)
    ex["_path_spec"] = _boot_path_spec(ex["aux"], config, ex["aux_ratio"], ex["aux_start"],
                                       kal === nothing ? nothing : kal.tage)   # Kern sl_boot_path (seit 1.6.0)
    # seit 1.6.3: Renditematrix einmal je Lauf (bis 1.6.2 je Pfad und Versuch kopiert) und ob alle Zeilen gültig sind
    ex["_ret_m"] = _mat(ex["ret"])
    ex["_src_ok"] = all(v -> isfinite(v) && v > 0, ex["_ret_m"])
    n_obs = size(ex["ret"], 1)
    # seit 1.6.4: ess = true mit dem Standardgitter braucht für Blocklängen mindestens 4 Renditen
    ess && ess_grid === nothing && method in ("stationary", "block", "circular") && n_obs < 4 && chk_stop("ess_kurz", who, 4)
    n_out = _as_int(path_length !== nothing ? path_length : n_obs)
    # seit 1.6.5: Hinweise bei langen Pfaden und GARCH-Schätzung auf wenigen Beobachtungen
    n_out > 5 * n_obs && _message(SimLev.chk_msg("b1.pfad_lang", who, Int(n_out), Int(n_obs)))
    method in ("garch", "gjr_garch", "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch") && n_obs < 500 &&
        _message(SimLev.chk_msg("b1.garch_kurz", who, method, Int(n_obs)))
    if method in ("wild", "reset") && n_out != n_obs
        chk_stop("ut2.chronologie", who, method, Int(n_obs))
    end
    # seit 1.6.5: Datum der Renditezeilen nur für vol_unit = "days"
    day = nothing
    if method == "regime" && params !== nothing && _get(_as_rlist(params), "vol_unit") == "days"
        day = _boot_days(data, ex, who)
    end
    grid0 = ess ? (ess_grid === nothing ? _get_ess_grid(method, n_obs) : ess_grid) : nothing
    params = _resolve_auto(params, ex["ret"], method, grid0 === nothing ? String[] : collect(String, _names(grid0)))   # 178
    bcol = findfirst(==(config["regime_index"]), _cfg_list(config, "index_names"))
    design = ess ? _ess_design(method, ess_grid, _as_int(n), n_obs, params, ex["_ret_m"][:, bcol], who, day) : nothing
    ess && design === nothing && _message("Keine Hyperparameter für ESS - nutze Standard-Bootstrap")
    if design === nothing
        combos = RList[params]
        combo_of_path = ones(Int, Int(floor(Float64(n))))
    else
        pn = SimLev.attrs(design)["param_names"]
        combos = RList[_modify_list(params, RList((k => design[k][i] for k in pn)...)) for i in 1:SimLev.nrow(design)]
        combo_of_path = reduce(vcat, [fill(i, Int(design["n_sims"][i])) for i in 1:SimLev.nrow(design)]; init = Int[])
    end
    n_paths = length(combo_of_path)
    base_p = RList[_get_base_params(cp) for cp in combos]
    for bp in base_p
        _check_boot_params(method, bp, n_obs, who, _span_days(day))   # seit 1.6.4 vor der Vorberechnung
    end
    if method == "reset"
        _reset_pruefen(ex, config, who)   # seit 1.7.0
    end
    infos = RList[]
    for cp in combos
        info = try
            _prepare_method_info(ex["ret"], config, method, cp, cores, day)
        catch err
            (err isa UndefVarError || err isa MethodError) && rethrow()
            _stop(SimLev.chk_msg("m.boot_setup", _errmsg(err)))
        end
        push!(infos, info)
    end
    weights = design === nothing ? ones(n_paths) : design["weight"][combo_of_path]
    x_w = Vector{Float64}(Float64.(weights)); o_w = Vector{Float64}(undef, length(weights))
    # seit 1.7.0 im Kern (boo_weights)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_weights(x_w, length(x_w), o_w, length(o_w)))
    weights = o_w
    return RList("ex" => ex, "n_obs" => n_obs, "n_out" => n_out, "design" => design, "combos" => combos, "base_p" => base_p,
                 "cal" => kal === nothing ? nothing : kal.cal,
                 "infos" => infos, "combo_of_path" => combo_of_path, "n_paths" => n_paths, "weights" => weights,
                 "cores" => cores)
end

"""Einen gültigen Pfad mit eigenem Zufallsstrom erzeugen (R: `.draw_path`); `i` 1-basiert.
`stream` ist der SimLev-Strom des Pfads; Wiederholungen ziehen daraus weiter."""
function _draw_path(setup, i, stream, config, method, max_tries)
    c_id = setup["combo_of_path"][i]
    err = "Pfad ungültig (Indexrendite <= 0 oder nicht endlich)"
    ex = setup["ex"]
    hoch = false   # seit 1.7.1: ein Versuch mit zu großer Pfadvolatilität (MS-GARCH, Prüfung im Kern)
    for tr in 1:Int(max_tries)
        g = try
            _generate_returns(ex["_ret_m"], method, setup["base_p"][c_id], setup["infos"][c_id], setup["n_out"], stream;
                              src_ok = ex["_src_ok"]::Bool)
        catch e
            (e isa UndefVarError || e isa MethodError) && rethrow()
            err = _errmsg(e)
            nothing
        end
        if g !== nothing
            _get(g, "hoch") === true && (hoch = true)
            P = _build_path(g, ex["aux"], config; aux_ratio = ex["aux_ratio"], aux_start = ex["aux_start"],
                            spec = _get(ex, "_path_spec"))
            P === nothing || return (path = P, tries = tr, err = nothing, hoch = hoch)
        end
    end
    return (path = nothing, tries = Int(max_tries), err = err, hoch = hoch)
end

# ═══════════════════════════════════════════════════════════════════════════
# bootstrap()
# ═══════════════════════════════════════════════════════════════════════════

"`nothing` -> einmal k aus G, sonst geprüft (Wert bleibt)."
_seed_or_draw(seed, fn) = seed === nothing ? _SL().next_seed() : (_SL().check_seed(seed, fn); seed)

"""
    bootstrap(data, config; method = "stationary", n = 1000, params = RList(), ess = false,
              ess_grid = nothing, path_length = nothing, max_tries = 10, seed = nothing,
              cores = "auto", progress = true)

Bootstrap-Pfade erzeugen.

Erzeugt `n` simulierte Preis-Pfade für alle Indizes der Konfiguration, leitet daraus die Hebelprodukte ab und
zieht Zusatzreihen mit. Eingabe ist ein Datensatz mit historischen Renditen oder Kursen (Format siehe
`bootstrap_config()`); Ergebnis sind Pfadmatrizen im Speicher. Einen einzelnen Pfad macht `bootstrap_data()`
zum Tabelle (RFrame) für `simulation()`; `withdrawal_paths()` wandelt alle Pfade in Periodenrenditen für
`withdrawal_simulation()` um. Für Strategievergleiche über viele Pfade ohne Speicherung der Pfade dient
`bootstrap_study()`.

# Argumente
- `data`: Tabelle (RFrame) oder Matrix mit den in `config` genannten Spalten (Index-Spalten als
  Brutto-Renditen je Zeile oder, bei `input = "prices"`, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile
  ist ein Simulationsschritt ("Tag"); eine Datumsspalte `date` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne `dates`) und die Kalendertage je Zeile der Hebelprodukte (ohne `days`); `vol_unit = "days"` setzt sie voraus.
  Seit 1.6.4 keine Faktorspalten (Kategorien).
  Seit 1.6.4 müssen die Spalten aus config Zahlen enthalten (Text, auch Zahlen als Text, ist ein Fehler).
- `config`: Objekt aus `bootstrap_config()`.
- `method`: Verfahren (Standard `"stationary"`, seit 1.7.0 auch in `bootstrap()`, bis 1.6.6 dort `"raw"`). In
  Klammern die Einträge von `params`, die das Verfahren verwendet:

  - "raw": IID-Zeilen-Bootstrap (Efron 1979); zerstört Zeitabhängigkeit (Nullmodell): ruhige und unruhige Phasen gehen
  verloren. Keine Parameter. Bis 1.6.6 der Standard von `bootstrap()`.
  - "block": Moving Block Bootstrap (Künsch 1989) (`block_length`)
  - "circular": Circular Block Bootstrap (Politis & Romano 1992) (`block_length`)
  - "stationary": Stationärer Bootstrap (Politis & Romano 1994), geometrisch verteilte Blöcke (`L`)
  - "wild": Wild Bootstrap mit gemeinsamem Gewicht je Zeile für alle Reihen (`wild_type`); erhält die
    Chronologie
  - "regime": Volatilitätsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilität des
    Referenzindex (`n_regimes`, `vol_window`); die obere Grenze des obersten Regimes ist um 1e-10 erhöht, damit
    die größte Volatilität dazugehört. Die rollierende Volatilität der ersten Zeile ist 0 (ein Wert, also die kleinste Volatilität); die ersten `vol_window` - 1 Zeilen (bei `vol_unit = "days"` die Zeilen, deren Fenster vor dem ersten Datum beginnt) rechnen mit einem kürzeren Fenster ab der ersten Zeile. Die Übergangsmatrix zählt die Regimewechsel mit Laplace-Glättung 0,1 je
    Feld. Jeder Pfad beginnt in einem Regime aus der stationären Verteilung der Übergangsmatrix (Regime ohne Zeilen
    ausgenommen) und zieht je Tag gleichverteilt eine Zeile des aktuellen Regimes.
  - "evt": GPD-Tails des Referenzindex plus empirischer Bulk (`tail_prob`, `both_tails`). Rand nach McNeil und Frey
    (2000), in Stufen nach eigener Festlegung: GPD-ML ab 30, Momente ab 20, empirisch ab 5 Werten jenseits der Schwelle.
    Auch die Stufe "empirisch" zieht aus einer GPD (Skala = Standardabweichung der Überschreitungen, fester Formparameter 0,1), nicht aus den beobachteten Überschreitungen; bei den Stufen Momente und empirisch ist die Skala mindestens 1e-3 (absolut, in Renditeeinheiten). Die GPD-ML läuft mit projiziertem BFGS in (log sigma, xi) mit xi im Kasten [-0,999; 10] vom
    ersten Startwert mit endlicher Likelihood in der Reihenfolge PWM (Hosking, Wallis 1987), Momente, (sd, 0,1);
    endet sie an einer Kastengrenze, gilt die Momente-Stufe. Mit weniger als 5
    Werten (z. B. 60 Monatsrenditen bei `tail_prob = 0.05`) oder lauter gleichen Werten bricht SimLev seit 1.7.0 mit
    einem Rat ab (größeres `tail_prob` oder `method = "raw"`; bis 1.6.6 sehr breite Ersatzwerte bzw. eine Grenzlösung
    mit Warnung). Übrige Indizes nach `cross` in `bootstrap_config()` (seit 1.7.0; Standard "joint": unverändert aus
    dem historischen Randtag, "ratio": über das Verhältnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren
    Indizes ist der Randtag seit 1.7.0 der Tag, dessen Überschreitung der gezogenen am nächsten liegt (bis 1.6.6 ein
    zufälliger Tag des Rands)
  - "tails": Empirische Tail-Schichtung des Referenzindex (`tail_prob`): zieht mit Wahrscheinlichkeit `tail_prob` eine
  Zeile aus dem linken Rand, ebenso aus dem rechten Rand, sonst aus der Mitte, je gleich verteilt über die Zeilen des Teils (ein leerer Rand fällt in die Mitte). Linker Rand sind die Zeilen unter dem `tail_prob`-Quantil (Typ 7), rechter Rand die über dem (1 - `tail_prob`)-Quantil, Mitte die übrigen. Bei zwei nicht leeren Rändern hat eine Randzeile also die Wahrscheinlichkeit `tail_prob` / (Zeilen des Rands), eine Zeile der Mitte (1 - 2 `tail_prob`) / (Zeilen der Mitte); dieselbe Verteilung wie "raw" ergibt sich nur, wenn jeder Rand genau den Anteil `tail_prob` der Zeilen hat.
  - "reset": Chronologie mit zufällig gespiegelten Segmenten (`p_break`); erhält die Chronologie. Gespiegelt wird je
  Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2 mu - v (seit 1.7.0; bis 1.6.6 um 1, 2 - v, Pfade ohne
  Drift). Seit 1.7.1 beginnt an Tag 1 und mit Wahrscheinlichkeit `p_break` vor jedem weiteren Tag ein Segment, und
  jedes Segment, auch das erste, wird mit Wahrscheinlichkeit 1/2 gespiegelt; damit ist jeder Tag mit 1/2 gespiegelt,
  und alle Pfade ändern sich bei gleichem Seed (bis 1.7.0 begann jeder Pfad ungespiegelt und wechselte an jedem Bruch:
  Die Drift der Pfade hing am Anfang der Daten, je Datensatz bis etwa 2,8 Prozentpunkte p. a.). Sichtbar wechselt die
  Spiegelung je Tag mit Wahrscheinlichkeit `p_break`/2 (bis 1.7.0 `p_break`), die Autokorrelation der Renditen (Lag 1)
  sinkt auf das (1 - `p_break`)-Fache, die Summe der quadrierten Abweichungen vom Spaltenmittel ist in jedem Pfad die
  der Daten; mit `p_break` = 0 ist jeder Pfad die Daten oder ihr volles Spiegelbild. Simulationsstudie mit bekannter
  Wahrheit (nur simulierte Daten, echte Märkte nicht geprüft; 500 bis 5000 Tage, `p_break` 0,005 bis 0,1, je 200
  Datensätze mit 500 Pfaden): Das Mittel der Pfade trifft das Datenmittel im Rahmen des Monte-Carlo-Fehlers, auch bei
  starkem oder schwachem Datenanfang (mittlere Abweichung je Zelle höchstens 0,06 Prozentpunkte p. a.; je Datensatz
  von null nicht zu unterscheiden bei einer Auflösung von 0,15 Prozentpunkten p. a. bei 500 Tagen bis 0,06 bei 5000).
  Bei wenigen Segmenten (in der Studie 500 Tage mit `p_break` 0,005 und 0,02, n · `p_break` 2,5 und 10) lag der Median
  des größten Rückgangs der Pfade bei 93,9 bis 95,9 % dessen des Datenerzeugers, sonst bei 96,8 bis 103,1 %.
  Eine Bruttorendite ab 2 (Tagesrendite ab +100 %)
  oder ein Spiegelbild <= 0 ist seit 1.7.0 ein Fehler (bis 1.6.6 still verworfene Pfade).
  - "garch", "gjr_garch": (GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung über
    `cross` in `bootstrap_config()`). Geschätzt per Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev (GJR mit α + γ ≥ 0, also auch γ < 0; bis Version 1.0.0 γ ≥ 0; GJR: BFGS von sieben
    Rasterpunkten; GARCH: Trust-Region-Newton mit Schranken vom besten von 20 nur ausgewerteten Startpunkten; der
    Varianzfilter der Likelihood startet mit der Stichprobenvarianz s^2), notfalls mit festen Werten für die Dynamik und Momentschätzern für omega und mu (
    alpha = 0,08, beta = 0,88, bei GJR gamma = 0,04, omega = s^2 (1 - alpha - beta - gamma/2), mu =
    Stichprobenmittel); seit 1.6.6 zusätzlich je ein Lauf von den besten Startpunkten der übrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zählt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewöhnliche Daten wie bisher, bei einem extremen Ausreißer das bessere innere Optimum statt der Randlösung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw. "momente" (bis 0.10.0
    "rugarch"/"optim"). Seit 1.7.0: Landet die Schätzung am Rand (keine Reaktion auf Schocks, max(alpha, alpha + gamma) <= 1e-6, oder seit 1.7.1 omega <= 1e-6 × Stichprobenvarianz, bis 1.7.0 nur omega = 0; auf Reihen ohne Schwankungscluster häufig), rechnet SimLev mit konstanter Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu = Stichprobenmittel; Weg "konstant" mit Hinweis); bis 1.6.6 lief die Randlösung weiter (Abbruch "omega muss > 0 sein" oder gekoppelte Reihen ohne Streuung). Mit omega nahe 0 hat das Modell kein Langfrist-Niveau; bis 1.7.0 standen die Pfade dann fast still (in einer Simulationsstudie Pfadvolatilität bis 1e-5 der Daten, ohne Warnung). Bei "gjr_garch" rechnen Persistenz, Startvarianz und Warnung mit dem Anteil kappa = mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa gamma; bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig): Die Pfade ziehen diese Residuen, kappa beschreibt also ihre Dynamik. Die Schätzung selbst begrenzt alpha + beta + gamma/2 < 1 (Normalverteilung, kappa = 1/2); mit einem extremen Tag in den Daten kann die Persistenz der Pfade deshalb über 1 liegen (in der Studie bis 1,77), ihr Modell hat dann keine endliche Langfrist-Varianz. Startvarianz der Pfade ist omega / (1 - Persistenz), wenn die Langfrist-Volatilität zwischen dem 0,5- und dem 2-Fachen der Stichprobenvolatilität liegt und die Persistenz unter 0,9999, sonst seit 1.7.1 die Stichprobenvarianz (bis 1.7.0 omega / (1 - Persistenz) bis Persistenz 0,9999: in der Studie am ersten Tag bis 2,6-fache Volatilität der Daten); danach laufen die Pfade zum geschätzten Niveau. SimLev warnt einmal je Aufruf mit einer gemeinsamen Meldung: seit 1.7.1 ab einer Persistenz von 0.99 (bis 1.7.0 ab 0.999), ab Persistenz 1 mit eigenem Text (bis 1.7.0 "nahe IGARCH") und bei einer Langfrist-Volatilität außerhalb des 0,5- bis 2-Fachen. Schocks klingen dann kaum ab, und lange Pfade aus kurzen Historien werden deutlich unruhiger als die Historie (in einer Probe mit 500 Tagen Historie, 30 Jahren Pfadlänge und Persistenz ab 0.999 im Median rund 74 % mehr Volatilität, im 95-%-Quantil rund das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft; Persistenz 0,90 bis 0,98, je Lauf 100 Pfade zu 2500 Tagen): Eine Explosion (Pfadvolatilität über dem Doppelten der Daten oder ein Pfad über dem Fünffachen) kam bei 250 / 500 / 1250 / 2500 / 5000 Tagen Historie in 3,1 / 1,2 / 0,35 / 0,05 / 0 % der Läufe vor, gewarnt wurde in 8,7 / 7,6 / 3,4 / 1,1 / 0,05 %; ohne Warnung blieb einer von 8400 Läufen (Persistenz 0,983, ein seltener Zug). Ursache ist meist eine geschätzte Persistenz nahe 1. Mit dicken Rändern der Schocks (t-Verteilung, 5 Freiheitsgrade) oder einem extremen Tag in den Daten blieben 0,3 bis 0,5 % der Läufe ohne Warnung. Auf Reihen ohne Schwankungscluster endet die Schätzung in 43 bis 63 % der Läufe als "konstant" ("gjr_garch" 16 bis 27 %). Pfade mit einer Tagesrendite unter -100 % sind ungültig und werden neu gezogen (max_tries, knockout_rate). Mit einem extremen Tag in den Daten (in der Studie -30 %, das Residuum z liegt dann um -12 bis -20) geschieht das, wenn dieses Residuum in einem Pfad auf einen unruhigen Tag trifft: im Zellmittel bis 3,7 % der Versuche, in einzelnen Läufen bis 29 %. Die übrigen Pfade sind dann eine Auslese ohne diese Abstürze. Urteil der Studie (nur simulierte Daten): trägt eingeschränkt; die Grenze sind Ausreißer: Mit einem einzelnen extremen Tag in den Daten steigt der Anteil ungültiger Versuche (knockout_rate), und mit einem solchen Tag oder Schocks mit dicken Rändern (t-Verteilung, 5 Freiheitsgrade) explodieren vereinzelt Pfade ohne Warnung (Zahlen oben). Die Drift der
    Pfade ist der ML-Schätzwert mu (`garch_drift = "model"`, Standard) oder das Stichprobenmittel (`garch_drift =
    "sample"`); beide liegen meist innerhalb der Schätzunsicherheit, über lange Pfade aber deutlich auseinander (in
    einer Probe 4,2 % statt 8,3 % geometrische Rendite p. a.). Bei `garch_drift = "sample"` wird nur die Drift ersetzt; Residuen, kappa,
    Persistenz und Startvarianz bleiben die der Schätzung mit dem ML-Schätzwert mu. Mit `garch_resid = "raw"` kommt zur ersetzten Drift etwa mean(z) mal die mittlere Volatilität hinzu (siehe `garch_resid`). Gezogen werden die standardisierten Residuen, zentriert und auf Streuung 1 gebracht (Standard) oder seit 1.7.1 roh (`garch_resid`).
  - "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch": Markov-Switching-GARCH-Familie: eigene ML-Schätzung des
    MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung mit Mittelwert 0 auf den Nettorenditen (Bruttorendite - 1, ohne Abzug des Stichprobenmittels), Varianzmodell "sGARCH" oder
    "gjrGARCH" je Regime (GJR mit α + γ ≥ 0, also auch γ < 0; BFGS mit analytischem Gradienten von 12 bzw. bei
    "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden hält), wird mit dieser Untergrenze neu geschätzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen); "ms_ar_garch_m" zusätzlich mit AR- und GARCH-in-Mean-Termen je Regime,
    "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten (`ms_n_regimes`/`ms_garch_model`,
    `ms_ar_n_regimes`/`ms_ar_garch_model` bzw. `tvtp_n_regimes`/`tvtp_garch_model`). Vorgehen in zwei Stufen: zuerst
    die ML-Schätzung des MS-GARCH (omega, alpha, beta, gamma je Regime und die Übergangsmatrix P), dann je Regime das Mittel mu_s (bei "ms_garch" seit 1.7.1 mit den geglätteten Regimewahrscheinlichkeiten der Schätzung gewichtet (Kim 1994) und alle um dieselbe Größe verschoben, so dass Summe pi_s mu_s mit der stationären Verteilung pi von P das Stichprobenmittel ist, also auch das erwartete Mittel der Pfade; bis 1.7.0 und bei den beiden anderen Verfahren das Mittel der Tage des Viterbi-Pfads, dann weicht das Pfadmittel bei zwei Regimen, phi = lambda = 0 und fester Übergangsmatrix P um (pi_2 - Anteil_2) (mu_2 - mu_1) vom Stichprobenmittel ab, wenn der Anteil des Regimes auf dem Viterbi-Pfad von pi abweicht), bei "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in
    [-0.5, 0.5] und lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Übergänge (Logit
    je Übergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes minus 1, delta in [-3, 3]).
    Regressor der zeitvariablen Übergänge ist bei der Schätzung die vorhergesagte Varianz der Mischung (Summe der Varianzpfade, gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten) geteilt durch die Langfrist-Varianz des Viterbi-Regimes des Tages, im Pfad die Varianz des aktuellen Regimes geteilt durch dessen Langfrist-Varianz, jeweils minus 1, im Pfad auf [-0.99, 10] begrenzt; delta wird nur für Regime mit mindestens 50 Viterbi-Tagen (ohne den letzten Tag) und nur für Übergänge mit mindestens 5 Wechseln auf dem Viterbi-Pfad geschätzt, sonst ist es 0. Simuliert wird seit 1.7.0 das geschätzte Modell: alle K Varianzpfade laufen parallel, h_k,t = omega_k + (alpha_k +
    gamma_k 1(eps_t-1 < 0)) eps_t-1^2 + beta_k h_k,t-1 für jedes Regime k mit demselben Schock; im aktuellen Regime s
    = s_t ist eps_t = sqrt(h_s,t) z_t mit z_t aus den standardisierten Residuen des Regimes (Rendite minus bedingtes Mittel des Viterbi-Regimes, geteilt durch die Wurzel der vorhergesagten Varianz der Mischung, also aller Varianzpfade gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten; je Regime mit mindestens 10 Viterbi-Tagen danach zentriert und auf Streuung 1 gebracht) und die Rendite r_t = mu_s
    + phi_s r_t-1 + lambda_s sqrt(h_s,t) + eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade starten seit 1.7.1 aus den Daten: Start-Regime j aus der stationären Verteilung pi von P, h_k = Summe_t xs_t,j h_k,t / Summe_t xs_t,j, das Mittel des gefilterten Varianzpfads k der Schätzung (Filterstart Stichprobenvarianz wie in der Likelihood), gewichtet mit den geglätteten Wahrscheinlichkeiten xs_t,j des Regimes j (Rückwärtsschritt nach Kim 1994; das Gegenstück zu E[h_k | s = j] auf den Daten, eigene Festlegung). Dieser Start bleibt in der Größe der Daten, auch wenn die Schätzung am Rand liegt (Persistenz nahe 1, z. B. beta ≈ 1 und alpha ≈ 0). Bis 1.7.0 begannen die Pfade im stationären Zustand des Modells, h_k = E[h_k | s]; der wird bei Persistenz nahe 1 beliebig groß (in einer Simulationsstudie am ersten Tag bis 615 % Volatilität gegen 1 % der Daten, bei längeren Pfaden Abbruch „Keine gültigen Pfade“). Hat ein Pfad im Mittel mehr als die doppelte Stichprobenvolatilität (mittlere Varianz des jeweiligen Regimes über dem 4-Fachen der Stichprobenvarianz), warnt SimLev einmal je Aufruf. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft): Bei schwach getrennten Regimen (Volatilität je Regime 0,96 % und 1,21 % je Tag) sind Regimeanteile, -dauern und Persistenz auch mit 10 000 Tagen nicht bestimmbar; bei einem kurzen Regime (mittlere Dauer 5 Tage) liegt die geschätzte Persistenz in 15 bis 24 % der Fälle am Rand (≥ 0,999). SimLev gibt den Hinweis „Regime kaum getrennt“, wenn das kleinste Verhältnis der Volatilitäten zweier Regime (Wurzel aus dem Verhältnis der Startvarianzen h_k bei Start in k) unter 1,5 liegt (eigene Grenze; in der Studie bei schwach getrennten Regimen in 75 bis 90 % der Schätzungen, bei klar getrennten mit Verhältnis um 2 in höchstens 12 % bei 1250 Tagen und höchstens 1 % ab 5000 Tagen). Die Langfrist-Varianz je Regime E[h_s | s] (Normierung der zeitvariablen Übergänge) folgt aus pi: mit q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2
    gilt q_.k = (I - beta_k P')^-1 (omega_k pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d;
    E[eps^2] = Summe d_j. Ohne stationäre Lösung gilt je Regime die Stichprobenvarianz. Mindestzahlen: Das Regimemittel braucht
    bei "ms_garch" eine Summe der geglätteten Wahrscheinlichkeiten von mindestens 10, bei den anderen beiden 10 Tage des
    Viterbi-Pfads, andernfalls gilt das Stichprobenmittel; AR- und GARCH-in-Mean-Terme werden nur für Regime mit
    mindestens 30 Viterbi-Tagen geschätzt (sonst 0); ein Regime mit weniger als 10 Viterbi-Tagen zieht seine
    Residuen aus allen Tagen, und seine Stichprobenvarianz (ohne stationäre Lösung) ist die aller Tage. Bis 1.6.6 lief ein einziger
    Varianzpfad mit Glättung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega / (1 - alpha - beta
    - gamma/2) (Pfade in Proben bis 271 % zu unruhig).

  Bei "wild" und "reset" muss `path_length` der Länge der Historie entsprechen.
- `n`: Anzahl Pfade (Standard 1000); bei `ess = true` das Gesamtbudget, das auf die Parameterkombinationen
  verteilt wird. Pfade, die nach `max_tries` Versuchen ungültig bleiben, fehlen im Ergebnis.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
  Seit 1.6.4 höchstens 10^8.
- `params`: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
  (Standard `()` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:
  Seit 1.6.4 geprüft: n_regimes ganze Zahl ≥ 1, vol_window ganze Zahl ≥ 2, tail_prob > 0 und < 0.5, both_tails TRUE oder FALSE, MS-GARCH-Regime höchstens 64.
  Hinweis: Fenster und Blöcke zählen Zeilen der Basisrenditen auf dem Kalender der Simulation (mit
  `vol_unit = "days"` Kalendertage).

  - L: Erwartete Blocklänge in Zeilen für "stationary" (Zahl >= 1) oder `"auto"` (Standard seit 1.6.5, bis
    1.6.4 fest 20; `bootstrap_block_length()`, Spalte `stationary`; der gewählte Wert wird als Meldung ausgegeben).
  - block_length: Feste Blocklänge in Zeilen für "block" und "circular" (ganze Zahl; bei "block"
    höchstens Zeilen der Historie minus 1, bei "circular" höchstens Zeilen der Historie) oder `"auto"`
    (Standard seit 1.6.5, bis 1.6.4 fest 20; `bootstrap_block_length()`, Spalte `circular`).
  - wild_type: Gewichte beim Wild Bootstrap: 0 = Rademacher (Standard), 1 = Mammen, 2 = Standardnormal; andere
    Werte sind ein Fehler.
  - n_regimes: Anzahl Volatilitätsregime für "regime" (Standard 2).
  - vol_window: Fensterlänge der rollierenden Volatilität für "regime" (Standard 20) in der Einheit von
    `vol_unit`; seit 1.6.5 höchstens so lang wie die Historie (bis 1.6.4 still gekürzt). `n_regimes` ist seit
    1.6.5 höchstens ein Regime je 10 Renditen.
  - vol_unit: Seit 1.6.5, nur "regime": `"rows"` (Standard, Fenster in Zeilen wie bis 1.6.4) oder `"days"`
    (Fenster in Kalendertagen über die Spalte `date`; Lücken wie Wochenenden zählen mit).
  - tail_prob: Tail-Wahrscheinlichkeit je Seite als Anteil für "evt" und "tails" (Standard 0.05 = 5 Prozent).
  - both_tails: Logisch, nur "evt": auch den rechten Tail mit einer GPD modellieren (Standard `true`).
  - p_break: Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass bei "reset" ein neues Segment beginnt
    (Standard 0.02).
  - garch_drift: Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, `"model"` (Standard, der
    ML-Schätzwert mu wie bis 1.6.6) oder `"sample"` (Stichprobenmittel der Renditen; ebenso für die
    gekoppelten Reihen).
  - garch_resid: Seit 1.7.1, nur "garch" und "gjr_garch": gezogene Residuen, `"normalized"` (Standard, wie bis 1.7.0: die
    standardisierten Residuen z = (r - mu) / sigma, zentriert und auf Streuung 1 gebracht) oder `"raw"` (z ohne diesen
    Schritt, wie im Python-Paket arch; ebenso für die gekoppelten Reihen; bei "gjr_garch" rechnet kappa mit diesen
    Residuen). Persistenz, Startvarianz und Warnung rechnen auch mit "raw" mit alpha + beta + kappa gamma (bei "garch" alpha + beta), nehmen also mean(z^2) = 1 an; die bedingte Varianz der Pfade folgt dann im Mittel dem Faktor alpha mean(z^2) + beta + kappa gamma je Schritt. Mit "normalized" ist die erwartete Drift der Pfade der Wert aus `garch_drift`; mit "raw" kommt etwa mean(z)
    mal die mittlere Volatilität hinzu (in acht simulierten Reihen mit 1000 bzw. 2500 Tagen und `garch_drift = "model"`
    -0,7 bis +2,7 Prozentpunkte p. a.; das Pfadmittel lag dann in allen acht näher am Stichprobenmittel der Renditen).
  - ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes: Anzahl Regime für "ms_garch", "ms_ar_garch_m" bzw.
    "tvtp_ms_garch" (Standard je 2). Hat die Reihe weniger deutlich getrennte Regime als angefordert (z. B.
    drei Regime auf einer Reihe mit nur einem oder zwei Volatilitätszuständen), kann ein Regime entarten:
    Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"), kaum oder keine Tage im Regimepfad, mitunter
    Persistenz nahe 1 mit unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann kaum über der
    mit einem Regime weniger. In diesem Fall die Anzahl Regime verkleinern.
  - ms_garch_model, ms_ar_garch_model, tvtp_garch_model: Varianzmodell je Regime: "sGARCH" (GARCH(1,1)) oder
    "gjrGARCH" (GJR-GARCH(1,1), Standard je "gjrGARCH"); andere Werte sind ein Fehler.

  Der Eintrag `garch_order` (Standard `[1, 1]`) ist vorhanden, ändert aber nichts: die GARCH-Verfahren
  schätzen immer GARCH(1,1).
- `ess`: Logisch (Standard `false`): ESS-gewichtete Gittersuche über Hyperparameter (wie im Original). Das
  Budget `n` wird invers zur effektiven Stichprobengröße (ESS) je Kombination verteilt (ESS bei n Renditen der Historie: n / `L` bei "stationary", n / `block_length` bei "block" und "circular", n / (`n_regimes` d) bei "regime" mit d = Mittel von 1 / max(1 - P_kk, 1e-6) über die Diagonale der geschätzten Übergangsmatrix, n (1 - 2 `tail_prob`) bei "evt" (unabhängig von `both_tails`) und "tails", n / (2 K) mit K Regimen bei der MS-GARCH-Familie, sonst n; mindestens 1); die Pfade erhalten
  Gewichte (Mittel 1), mit denen `bootstrap_probability()` und `summary()` rechnen. Für "raw", "garch" und
  "gjr_garch" gibt es kein Standardgitter (dann normaler Bootstrap). Die Gewichte gleichen die ESS aus, nicht den
  Anteil der Pfade: Kombinationen mit langen Blöcken (kleine ESS) erhalten mehr Pfade, beim Standardgitter von
  "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts (in einer Probe 34,5 %). Die Pfade liegen nach
  Kombination geordnet; wer nur einen Teil auswertet, sollte gleichmäßig über alle Pfade wählen (wie seit 1.7.0
  `dependence_validate()`).
  Seit 1.6.4 nur TRUE oder FALSE.
  Seit 1.6.4 braucht ess = True mit dem Standardgitter bei stationary, block und circular mindestens 4 Renditen
  (sonst Fehler).
- `ess_grid`: Benannte Liste von Wertevektoren je Hyperparameter (z. B. `(L = [20, 50, 100],)`); `nothing`
  (Standard) = Standardgitter des Verfahrens (z. B. `L` bzw. `block_length` 5, 10, 20, 30, 50, 75, 100 Zeilen,
  begrenzt auf die halbe Historienlänge). Nur bei `ess = true` verwendet.
  Seit 1.6.4 eine benannte Liste nicht leerer Wertevektoren (kein Faktor).
  Seit 1.6.4 nur Zahlen (und Wahrheitswerte); Text wie ms_garch_model ist ein Fehler.
- `path_length`: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); `nothing` (Standard) =
  Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren Historie
  erzeugen. Jeder Pfad hat `path_length + 1` Zeilen (Startzeile plus Schritte).
  Seit 1.6.4 höchstens 36600 (100 Jahre in Tagen).
- `max_tries`: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
  endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig, eine nicht endliche
  Hebelrendite schon.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `seed`: Ganzzahliger Startwert (|seed| < 2^53); `nothing` (Standard) = genau einmal aus dem Zufallszustand
  von SimLev gezogen (siehe `simlev_seed()`; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter `seed`
  gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte je
  Pfad), so dass Pfad i unabhängig von `cores` (und bei `bootstrap_study()` von `chunk_size`) ist und
  `bootstrap()` und `bootstrap_study()` mit gleichem Seed (und gleichen Daten, Verfahren, `params`, `ess` und
  `path_length`) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der Zufallszustand von SimLev
  unverändert; mit `seed = nothing` liefern wiederholte Aufrufe, außer bei gleichem gezogenem Startwert k (einer von 2^31 Werten), verschiedene Pfade. `Random.seed!()` wirkt nicht.
- `cores`: Anzahl Läufe:
  `"auto"` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
  Mit `"auto"` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
  die Zahl der Aufgaben (Tasks auf Threads statt Prozesse) und der Kern-Threads je Lauf selbst (Planer,
  gleiche Regel in R, Python und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende
  Prozesse gleicher oder höherer Priorität) und der Julia-Threads, so viele, wie
  der freie Speicher trägt, und nur, wenn die Startkosten kleiner sind als der Gewinn (kleine Rechnungen
  bleiben bei einer Aufgabe; mit einem Thread, `julia` ohne `-t`, immer einer).
  Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit `cores = 1`, in
  Einheitenreihenfolge.
  Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
  `"auto"`, nimmt aber höchstens so viele Aufgaben (bis 1.6.4 immer so viele ohne Messung; höchstens Zahl der
  Julia-Threads, mit einem Thread nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
  Das Ergebnis hängt nicht von
  cores ab.
  Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
  Bei den MS-GARCH-Verfahren (`ms_garch`, `ms_ar_garch_m`, `tvtp_ms_garch`) rechnet der Fit seine
  Startpunkte zudem auf so vielen Threads (mit `"auto"` auf den Kern-Threads: Zahl der Prozessoren bzw.
  `SIMLEV_THREADS`); das Ergebnis hängt davon nicht ab.
- `progress`: Logisch: Fortschritts- und Abschlussmeldung per `message()` ausgeben (Standard `true`).
  Seit 1.6.4 nur TRUE oder FALSE.

# Rückgabe
Objekt der Klasse `bootstrap_result`, eine Liste mit

- paths: Liste von Matrizen, eine je gültigem Pfad, mit `path_length + 1` Zeilen: Zeile 1 = Startwert 100 für
  Indizes und Hebelprodukte, danach je Simulationsschritt. Spalten: Indizes, Hebelprodukte, Zusatzreihen in
  dieser Reihenfolge. Keine Datumsspalte. Zusatzreihen mit `aux_type = "rate"` (Prozent p. a.) und ohne Angabe
  in `aux_type` enthalten die Originalwerte der gezogenen Zeilen, solche mit `"level"` das kumulierte Niveau
  (Startwert = erste verwendete Historienzeile bzw. Startzeile der Kurse, danach die historischen
  Zeilenverhältnisse der gezogenen Zeilen kumuliert; keine Sprünge an Blockgrenzen). Bei Zusatzreihen trägt
  jede Matrix zusätzlich das Attribut `aux_level`: diese Niveau-Variante für alle Zusatzreihen (für
  `"level"`-Reihen identisch mit der Pfadspalte). Ihr Startwert (Zeile 1) ist die erste Historienzeile (bzw.
  Startzeile der Kurse) und damit für alle Pfade gleich; früher war es der Wert der Historienzeile vor dem
  ersten gezogenen Schritt (je Pfad verschieden). Die Zeilenverhältnisse sind unverändert die historischen
  Verhältnisse der gezogenen Zeilen, können aber durch die andere Startskalierung um 1 ulp von früheren Läufen
  abweichen (beabsichtigt; betrifft z. B. `withdrawal_paths()` mit `inflation_type = "level"` und `keep_aux`).
  Es dient als Inflation für Reihen ohne Angabe in `aux_type` (`withdrawal_paths()` mit `inflation_type =
  "level"`, `keep_aux` in `bootstrap_study()`); für Reihen mit `aux_type = "rate"` wird es dort nicht
  verwendet.
- weights: Pfadgewichte (Mittel 1; ohne ESS alle 1).
- method, config, seed: Verfahren, Konfiguration und verwendeter Seed.
- params: Vollständige Parameterliste (bei ESS: der ersten Kombination).
- ess, ess_design: Logisch, ob ESS verwendet wurde, und das ESS-Design (Tabelle (RFrame) je Kombination mit
  Parametern, `ess_per_boot`, `n_sims`, `weight` u. a.) bzw. `nothing`.
- param_values: Bei ESS: Parameterliste je Pfad, sonst `nothing`.
- knockout_rate: Anteil der ungültigen Versuche an allen Versuchen in Prozent (`100 *
  stats["knockout_rate"]`).
- stats: Liste mit `attempts` (Versuche gesamt), `success` (gültige Pfade), `null` (Versuche ohne gültigen
  Pfad) und `knockout_rate` (`null / attempts`, als Anteil).

# Literatur
Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D. (1989),
Econometrica 57(2) (Filter); Kim, C.-J. (1994), Dynamic Linear Models with Markov-Switching, Journal of Econometrics 60(1-2), 1-22 (Glättung: Start der Pfade und Regimemittel); Barone-Adesi, G., Giannopoulos, K. & Vosper, L. (1999), Journal of Futures Markets 19(5), 583-602 (gefilterte historische Simulation, Verfahren "garch" und "gjr_garch"); Bollerslev, T. (1986), Journal of Econometrics 31(3), 307-327 (GARCH(1,1)); Glosten, L. R., Jagannathan, R. & Runkle, D. E. (1993), Journal of Finance 48(5), 1779-1801 (GJR-GARCH).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(2)
us = 1 .+ 3e-4 .+ 0.01 .* randn(rng, 1500)
d = RFrame("us" => us, "eu" => us .* (1 .+ 0.004 .* randn(rng, 1500)))
d["rate"] = fill(2.0, 1500)
cfg = bootstrap_config((us = "us", eu = "eu"); aux = (rate = "rate",),
                       letfs = [(base = "eu", leverage = 2, finance = "rate")])
b = bootstrap(d, cfg; method = "stationary", n = 5, params = (L = 50,), seed = 1, progress = false)
println(size(b["paths"][1]))
```
"""
function bootstrap(data, config, method_pos = nothing; method = "stationary", n = 1000, params = RList(), ess = false,
                   ess_grid = nothing, path_length = nothing, max_tries = 10, seed = nothing, cores = "auto", progress = true)
    method_pos === nothing || (method = method_pos)   # seit 1.6.4 data nur als RFrame oder Matrix
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    t0 = time()
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, "bootstrap")
    _boot_mem_check(setup, config, "bootstrap")   # seit 1.6.5
    cores = setup["cores"]   # begrenzt
    seed = _seed_or_draw(seed, "bootstrap")
    streams = _SL().streams(seed, setup["n_paths"])            # U_i = J^i(S_0)
    res = _par_lapply(1:setup["n_paths"],
        i -> _draw_path(setup, i, streams[i], config, method, max_tries), cores)
    ok = Bool[r.path !== nothing for r in res]
    tries = Float64[r.tries for r in res]
    # seit 1.7.0 im Kern (boo_tries): Versuche, Erfolge, ungültige, Anteil ungültiger Versuche, Prozent
    x_ks = Vector{Float64}(vcat(tries, Float64.(ok))); ks = Vector{Float64}(undef, 5)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_tries(x_ks, length(x_ks), Float64(length(ok)), ks, length(ks)))
    st = ks[1]; nok = Int(ks[2])
    any(r -> r.hoch === true, res) && _warn(SimLev.chk_msg("b1.ms_pfad_hoch", "bootstrap"))
    if !any(ok)
        last = isempty(res) ? nothing : res[end].err
        _stop(SimLev.chk_msg("m.bootstrap", Int(st), last === nothing ? "unbekannt" : last))
    end
    w = Float64.(setup["weights"][ok])
    x_w = Vector{Float64}(w); o_w = Vector{Float64}(undef, length(w))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_weights(x_w, length(x_w), o_w, length(o_w)))   # Gewichte (boo_weights)
    w = o_w
    progress && _message(_sp("Bootstrap '%s': %d Pfade x %d Tage in %.1f s (Knockout-Rate %.2f %%).",
                             method, nok, setup["n_out"], time() - t0, ks[5]))
    design = setup["design"]
    return RList("paths" => Any[r.path for (r, o) in zip(res, ok) if o], "weights" => w, "method" => method,
                 "config" => config, "params" => setup["base_p"][1], "ess" => design !== nothing, "ess_design" => design,
                 "param_values" => design === nothing ? nothing : Any[setup["combos"][c] for (c, o) in zip(setup["combo_of_path"], ok) if o],
                 "seed" => seed, "knockout_rate" => ks[5],
                 "stats" => RList("attempts" => st, "success" => nok, "null" => ks[3], "knockout_rate" => ks[4]),
                 "calendar" => setup["cal"];   # seit 1.7.0: Tage der Renditezeilen der Daten (Pfadtage ohne dates)
                 class = "bootstrap_result")
end

_is_boot_result(x) = x isa RList && SimLev.inherits(x, "bootstrap_result")
_nrow(p) = p isa RFrame ? SimLev.nrow(p) : p isa AbstractMatrix ? size(p, 1) : 0
_ncol(p) = p isa RFrame ? SimLev.ncol(p) : p isa AbstractMatrix ? size(p, 2) : 0

function _print_boot_result(io::IO, x)
    P = x["paths"][1]
    ess = _istrue(_get(x, "ess")) ? _sp(", ESS-gewichtet (%d Kombinationen)", SimLev.nrow(x["ess_design"])) : ""
    cn = _colnames(P)
    print(io, _sp("SimLev Bootstrap '%s': %d Pfade, je %d Zeilen x %d Spalten (%s)%s\n",
                  x["method"], length(x["paths"]), _nrow(P), _ncol(P), join(cn === nothing ? String[] : cn, ", "), ess))
end

"""
    bootstrap_validate(result; min_rows = nothing, verbose = true)

Bootstrap-Ergebnis validieren und bereinigen.

Entfernt leere, unvollständige (`NA`) oder nicht endliche Pfade sowie Pfade, deren Zeilenzahl von der
häufigsten Zeilenzahl abweicht, und normiert die Gewichte neu auf Mittel 1 (wie im Original). Nützlich vor der
Weiterverarbeitung von `bootstrap()`-Ergebnissen, die z. B. von Hand verändert oder aus mehreren Läufen
zusammengesetzt wurden. Die Funktion prüft nur Form und Gültigkeit der Pfade, nicht ihre Verteilung (Mittel, Schwankung, Wölbung)
gegen die Daten; dafür `dependence_validate()` oder ein eigener Vergleich.

# Argumente
- `result`: Objekt der Klasse `bootstrap_result` aus `bootstrap()`.
- `min_rows`: Mindestzeilenzahl je Pfad; `nothing` (Standard) = keine Mindestlänge.
  Seit 1.6.4 eine ganze Zahl ≥ 0.
- `verbose`: Logisch: Anzahl entfernter und gültiger Pfade ausgeben (Standard `true`).
  Seit 1.6.4 nur TRUE oder FALSE.

# Rückgabe
Das bereinigte `bootstrap_result` (`paths`, `weights` und `param_values` gekürzt). Bleibt kein Pfad übrig,
bricht die Funktion mit einem Fehler ab.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 3e-4 .+ 0.01 .* randn(MersenneTwister(1), 500))
b = bootstrap(d, bootstrap_config((idx = "r",)); method = "stationary", n = 3, params = (L = 20,), seed = 1,
              progress = false)
b["paths"][2][10, 1] = NaN       # einen Pfad beschädigen
b = bootstrap_validate(b)
println(length(b["paths"]))
```
"""
function bootstrap_validate(result; min_rows = nothing, verbose = true)
    _is_boot_result(result) || chk_stop("klasse", "bootstrap_validate", "result", "bootstrap()")
    P = collect(Any, something(_get(result, "paths"), Any[]))
    isempty(P) && chk_stop("rs.keine_pfade", "bootstrap_validate")
    min_rows = chk_int1(min_rows, "bootstrap_validate", "min_rows"; lo = 0, null_ok = true)   # seit 1.6.4
    verbose = chk_bool1(verbose, "bootstrap_validate", "verbose")
    function valid(p)
        (p === nothing || !(p isa AbstractMatrix || p isa RFrame) || _nrow(p) == 0) && return false
        a = p isa RFrame ? reduce(vcat, [_as_numeric_col(c) for c in p.cols]) : vec(_mat(p))
        return !any(isnan, a) && all(isfinite, a)
    end
    ok = Bool[valid(p) for p in P]
    if any(ok)
        ln = [p === nothing ? nothing : _nrow(p) for p in P]
        # seit 1.7.0 im Kern (boo_mode_len): häufigste Länge, bei Gleichstand die kleinste
        x_ml = Vector{Float64}(Float64[v for (v, o) in zip(ln, ok) if o]); o_ml = Vector{Float64}(undef, 1)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_mode_len(x_ml, length(x_ml), o_ml, length(o_ml)))
        best = o_ml[1]
        ok = ok .& Bool[v !== nothing && v == best for v in ln]
        min_rows === nothing || (ok = ok .& Bool[v !== nothing && v >= min_rows for v in ln])
    end
    any(ok) || _stop(SimLev.chk_msg("b1.m_bootstrap_validate"))
    verbose && any(!, ok) && print(stdout, @sprintf("%d von %d Pfaden entfernt\n", count(!, ok), length(ok)))
    out = copy(result)
    out["paths"] = P[ok]
    if _get(result, "weights") !== nothing
        w = _dvec(result["weights"])[ok]
        x_w = Vector{Float64}(w); o_w = Vector{Float64}(undef, length(w))
        # seit 1.7.0 im Kern (boo_weights)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_weights(x_w, length(x_w), o_w, length(o_w)))
        out["weights"] = o_w
    end
    pv = _get(result, "param_values")
    pv === nothing || (out["param_values"] = collect(Any, pv)[ok])
    verbose && print(stdout, @sprintf("%d valide Pfade, je %d Zeilen\n", length(out["paths"]), _nrow(out["paths"][1])))
    return out
end

"""
    bootstrap_data(result, i = 1; dates = nothing, start = "2000-01-01")

Bootstrap-Pfad als `RFrame` für `simulation`.

Wandelt einen Pfad aus `bootstrap()` in einen Tabelle (RFrame) mit Datumsspalte um, der direkt an
`simulation()` übergeben werden kann. Die Spaltennamen sind die Pfadnamen aus `bootstrap_config()` (Indizes,
Hebelprodukte, Zusatzreihen); die Strategie muss Assets mit diesen Namen verwenden.

# Argumente
- `result`: `bootstrap_result` aus `bootstrap()` oder eine einzelne Pfadmatrix (z. B. `result["paths"][[i]]`).
  Seit 1.6.4 auch wie beschrieben ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen heißen V1, V2, …) oder Tabelle
  aus Zahlenspalten.
- `i`: Pfadnummer (Standard 1); nur bei `bootstrap_result` verwendet.
  Seit 1.6.4 eine ganze Zahl von 1 bis zur Pfadzahl.
- `dates`: Datumsvektor mit genau so vielen Elementen wie der Pfad Zeilen hat (`path_length + 1`), z. B. ein
  Handelstagskalender; `nothing` (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag: ab `start` der erste Tag mit
  dem Wochentag des ersten Datentags, dann die Abstände der Tage in `data\$date` von `bootstrap()` der Reihe nach
  (bei längeren Pfaden wieder von vorn); ohne Datumsspalte Montag bis Freitag; mit Hinweis (bis 1.6.6 Kalendertage).
  Die Tabelle trägt das Attribut `filled` (jede Zeile ein Handelstag).
- `start`: Startdatum für `dates = nothing` (Zeichenkette oder Date, Standard "2000-01-01").
  Seit 1.6.4 ein einzelnes Datum (Date oder "JJJJ-MM-TT"), keine Zahl.

# Rückgabe
Tabelle (RFrame) mit Spalte `date` (Klasse Date) und allen Pfadspalten (Kursniveaus mit Startwert 100;
Zusatzreihen mit `aux_type = "rate"` (Prozent p. a.) und ohne Angabe als Originalwerte der gezogenen Zeilen,
mit `"level"` als kumuliertes Niveau, z. B. ein durchgehender CPI ohne Sprünge an Blockgrenzen; siehe
`bootstrap_config()`). Bei einem `bootstrap_result`, dessen Konfiguration Reihen ausdrücklich als `aux_type =
"rate"` kennzeichnet, trägt der Tabelle (RFrame) das Attribut `aux_type` mit diesen Reihen (z. B. `(infl =
"rate",)`); `withdrawal_cohorts()` behandelt sie als Inflationsrate in Prozent p. a. Ohne solche Angabe
entfällt das Attribut (Ergebnis wie bisher). Umformungen wie `transform()`, `merge()`, `cbind()` oder
CSV-Export entfernen das Attribut; dann in `withdrawal_cohorts()` `inflation_type = "rate_pa"` angeben.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 3e-4 .+ 0.01 .* randn(MersenneTwister(1), 800))
cfg = bootstrap_config((idx = "r",); letfs = [(base = "idx", leverage = 2)])
b = bootstrap(d, cfg; method = "stationary", n = 2, params = (L = 20,), path_length = 400, seed = 1, progress = false)
x = bootstrap_data(b, 2; start = "2030-01-01")
res = simulation(x, create_strategy(idx_l2 = asset_config("etf")))
println(res["cagr"])
```
"""
function bootstrap_data(result, i_pos = 1; i = i_pos, dates = nothing, start = "2000-01-01")
    is_res = _is_boot_result(result)
    # seit 1.6.4: Pfadnummer als ganze Zahl von 1 bis zur Pfadzahl (vorher z. B. 2.5 InexactError), start als Datum
    is_res && (i = chk_int1(i, "bootstrap_data", "i"; lo = 1, hi = length(result["paths"])))
    # seit 1.6.4 wie dokumentiert auch ein einzelner Pfad: Zahlenmatrix (Spalten ohne Namen V1, V2, …
    # wie R as.data.frame) oder RFrame aus Zahlenspalten (bis 1.6.3 Matrix Fehler, Dict/NamedTuple angenommen)
    if !is_res
        ok = if result isa AbstractMatrix
            eltype(_mat_or_self(result)) <: Real && !(eltype(_mat_or_self(result)) <: Bool) && size(result, 2) >= 1
        elseif result isa RFrame
            fr = SimLev._to_frame(result)
            !isempty(fr.names) && all(nm -> fr.kinds[nm] == :numeric, fr.names)
        else
            false
        end
        ok || chk_stop("pfad", "bootstrap_data")
    end
    chk_date1(start, "bootstrap_data", "start")
    start = chk_scalar(start)
    P = is_res ? result["paths"][Int(i)] : result
    # seit 1.6.5: eine Pfadspalte 'date' ist ein Fehler (bis 1.6.4 zwei Spalten date)
    pc = P isa RFrame ? names(P) : (P isa NamedMat && P.colnames !== nothing ? P.colnames : String[])
    "date" in pc && chk_stop("b1.pfad_date", "bootstrap_data")
    nr = _nrow(P)
    SimLev.chk_nofactor(dates, "bootstrap_data", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.7.0 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    dates === nothing && (dates = _seq_dates(_todate(start, "start")[1], nr, is_res ? _get(result, "calendar") : nothing,
                                             "bootstrap_data"))
    _len(dates) != nr && chk_stop("rs.dates_pfad", "bootstrap_data", _len(dates), nr)
    d = _todate(dates, "dates")
    out = _pfad_filled(_path_frame(d, P))
    if is_res
        cfg = result["config"]
        sets = _cfg_list(cfg, "aux_type_set")
        at = _get(cfg, "aux_type")
        keep = [s for s in sets if _aux_type_of(at, s) == "rate"]
        isempty(keep) || (SimLev.attrs(out)["aux_type"] = RVector(fill("rate", length(keep)); names = keep))
    end
    return out
end

# ═══════════════════════════════════════════════════════════════════════════
# Gewichtete Quantile, Wahrscheinlichkeiten, Zusammenfassung
# ═══════════════════════════════════════════════════════════════════════════

const _R_LAENGE = "longer object length is not a multiple of shorter object length"

# ── Bedingungen in R-Syntax (gemeinsamer Auswerter SimLev.RExpr) ─────────

const _LGL = Vector{Union{Missing,Bool}}

_as_lgl(v::_LGL) = v
_as_lgl(v::AbstractVector{Bool}) = _LGL(v)
_as_lgl(v::AbstractVector{<:Real}) = _LGL([isnan(Float64(x)) ? missing : Float64(x) != 0 for x in v])
_as_lgl(v::AbstractVector) = _LGL([x === missing ? missing : x isa Bool ? x : x isa Real ? (isnan(Float64(x)) ? missing : x != 0) :
                                   x isa AbstractString ? (x in ("TRUE", "true", "T", "True") ? true : x in ("FALSE", "false", "F", "False") ? false : missing) : missing
                                   for x in v])

"""
Bedingung in `d` auswerten wie `as.logical(eval(cond, d, env))`; Ergebnis
`Vector{Union{Missing,Bool}}`. Text in R-Syntax über `SimLev.RExpr` (Länge wie
in R), Julia-Funktionen `RFrame -> Vektor` (Skalar wird auf `nrow(d)` erweitert).
"""
function _eval_condition(cond, d::RFrame, env)
    cond isa Function || return SimLev.RExpr.as_logical(SimLev.RExpr.eval_r(string(cond), d; env = env))
    v = cond(d)
    v isa NamedMat && (v = v.data)
    v isa AbstractMatrix && (v = vec(v))   # seit 1.6.5: Matrix spaltenweise wie R as.logical (bis 1.6.4 NA)
    v isa AbstractVector || (v = [v])
    l = _as_lgl(collect(v))
    nr = SimLev.nrow(d)
    length(l) == 1 && nr != 1 && (l = _LGL(fill(l[1], nr)))
    return l
end

"""
    bootstrap_probability(study, conds...; thresholds = nothing, env = Main, named...)

Wahrscheinlichkeiten aus einer Bootstrap-Studie.

Wertet beliebige logische Bedingungen je Strategie über alle Pfade einer `bootstrap_study()` aus (mit den
Pfadgewichten, also ESS-gewichtet), z. B. die gemeinsame Wahrscheinlichkeit, eine Mindestrendite zu erreichen
und einen maximalen Drawdown nicht zu überschreiten (wie `calc_metrics` in '06 Bootstraps').

# Argumente
- `study`: Objekt der Klasse `SimLevBootstrapStudy` aus `bootstrap_study()`.
- `conds...`: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. `ttwror >= 0.13`, `joint = ttwror
  >= 0.13 & max_drawdown <= 0.95`. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.
- `thresholds`: Optional (Standard `nothing`) benannte Liste je Strategiename mit einer benannten Liste von
  Ausdrücken (`quote()`), z. B. `(sma = (ziel = quote(cagr >= 0.08),),)`. Für eine hier genannte Strategie
  ersetzen diese Bedingungen die Bedingungen aus `...` (strategiespezifische Schwellen).
  Seit 1.6.4 geprüft: benannte Liste benannter Listen; ohne Bedingung (weder hier noch in ...) bricht die Funktion ab.
- `env`: Modul, in dem freie Variablen und Funktionen der Bedingungen gesucht werden (Standard `Main`).
- `named...`: Benannte oder unbenannte Bedingungen in Kennzahlnamen, z. B. `ttwror >= 0.13`, `joint = ttwror
  >= 0.13 & max_drawdown <= 0.95`. Unbenannte Bedingungen werden nach ihrem Ausdruck benannt.

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Strategie und Bedingung: `strategy`, `condition` (Name), `probability`
(gewichtete Wahrscheinlichkeit als Anteil), `se` (Monte-Carlo-Standardfehler √p(1-p)/n_eff mit effektiver
Pfadzahl n_eff = (Σ w)^2 / Σ w^2) und `n` (Anzahl ausgewerteter Pfade), seit 1.7.0 dazu `lower` und `upper`:
Wilson-Intervall 95 % (Wilson 1927) mit der effektiven Pfadzahl, (p + z^2/(2 n) -+ z sqrt(p (1 - p)/n + z^2/(4 n^2)))
/ (1 + z^2/n) mit z = qnorm(0.975). Es bleibt auch bei p = 0 oder 1 sinnvoll (bei 1000 Pfaden ohne Treffer obere
Grenze 0,38 %), wo `se` 0 ist.

# Details
Die Bedingungen werden zeilenweise in `study["results"]` ausgewertet; verwendbar sind dort alle Spalten, also
die Kennzahlen aus `metrics` (bei `bootstrap_study_metrics()` z. B. `cagr`, `ttwror`, `max_drawdown` als
Anteil) sowie `path`, `weight`, `combo` und `tries`. Zeilen mit `NA`-Ergebnis zählen nicht. Freie Variablen in
den Bedingungen (z. B. eine Schwelle `thr`) werden im Modul `env` gesucht (Standard `Main`, also globale
Variablen); lokale Werte einer aufrufenden Funktion nicht – dafür die Zahl in den Text einsetzen oder eine
Funktion `d -> d["cagr"] .> thr` übergeben (seit 1.6.5 richtiggestellt). Spalten von
`study["results"]` haben Vorrang.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
cfg = bootstrap_config((akt = "aktien",); input = "prices", letfs = [(base = "akt", leverage = 2, finance = 2)])
st = bootstrap_study(d, cfg; method = "stationary", n = 5, params = (L = 30,), path_length = 500, seed = 1,
                     progress = false,
                     strategies = (etf = create_strategy(akt = asset_config("etf")),
                                   letf = create_strategy(akt_l2 = asset_config("etf"))))
println(bootstrap_probability(st, "cagr > 0"; joint = "cagr > 0.05 & max_drawdown <= 0.3"))
```
"""
function bootstrap_probability(study, conds...; thresholds = nothing, env = Main, named...)
    _is_study(study) || chk_stop("klasse", "bootstrap_probability", "study", "bootstrap_study()")
    # seit 1.6.4: thresholds als benannte Liste (je Strategie eine benannte Liste von Bedingungen)
    if thresholds !== nothing
        isnamed(t) = t isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} && (nm = _names(t); nm !== nothing &&
                     !isempty(nm) && all(k -> k isa AbstractString && !isempty(k), nm))
        (isnamed(thresholds) && all(isnamed, _values(thresholds))) || chk_stop("e2.benannt", "bootstrap_probability", "thresholds")
    end
    cl0 = Pair{String,Any}[]
    for c in conds
        push!(cl0, (c isa Function ? string(nameof(c)) : string(c)) => c)
    end
    for (k, c) in named
        push!(cl0, string(k) => c)
    end
    isempty(cl0) && thresholds === nothing && chk_stop("e2.bedingung", "bootstrap_probability")   # seit 1.6.4 (vorher leer; R NULL)
    tab = study["results"]
    s_out = String[]; c_out = String[]; p_out = Float64[]; se_out = Float64[]; n_out = Int[]
    lo_out = Float64[]; hi_out = Float64[]
    for s in _uniq(collect(String, tab["strategy"]))
        d = SimLev.rows(tab, tab["strategy"] .== s)
        th = thresholds === nothing ? nothing : _get(thresholds, s)
        cl = th !== nothing ? collect(zip(_names(th), _values(th))) : [(p.first, p.second) for p in cl0]
        for (cn, ce) in cl
            v = _eval_condition(ce, d, env)
            w = _dvec(d["weight"])
            # seit 1.7.0 im Kern (boo_wprob, boo_wprob_paired): R's Index- und Recycling-Regeln von w[ok] * v[ok]
            vd = Float64[z === missing ? NaN : (z === true ? 1.0 : 0.0) for z in v]
            # seit 1.7.0 mit Wilson-Intervall 95 % (intervall 1): lower, upper
            x_wp = Vector{Float64}(vcat(vd, w)); r = Vector{Float64}(undef, 8)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_wprob(x_wp, length(x_wp), Float64(length(vd)),
                                                             Float64(length(w)), 0.0, 1.0, r, length(r)))
            r[6] != 0 && _warn(_R_LAENGE)
            r[5] != 0 && _warn("NaNs produced")
            push!(s_out, s); push!(c_out, string(cn)); push!(p_out, r[1])
            push!(se_out, r[3]); push!(n_out, Int(r[4])); push!(lo_out, r[7]); push!(hi_out, r[8])
        end
    end
    return RFrame("strategy" => s_out, "condition" => c_out, "probability" => p_out, "se" => se_out, "n" => n_out,
                  "lower" => lo_out, "upper" => hi_out)
end

# ── Registrierung der S3-Methoden ─────────────────────────────────────────

function __init__()
    SimLev.register_print!("bootstrap_config", _print_config)
    SimLev.register_print!("bootstrap_result", _print_boot_result)
    SimLev.register_print!("SimLevBootstrapStudy", _print_study)
    SimLev.register_print!("summary.SimLevBootstrapStudy", _print_summary_study)
    SimLev.register_summary!("SimLevBootstrapStudy", (x, args...; kw...) -> _summary_study(x; _pos_kw(args, ("metrics", "probs"))..., kw...))
    SimLev.register_plot!("SimLevBootstrapStudy", SimLev._plot_method(_plot_study, "SimLevBootstrapStudy"))
end
