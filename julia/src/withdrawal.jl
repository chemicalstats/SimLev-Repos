# Withdrawal – Gegenstück zu r/R/withdrawal.R und python/simlev/withdrawal.py
#
# Entnahme-Simulationen (Ruhestand / Decumulation):
#   withdrawal_rule        Regel-Objekt (14 Regeln)
#   withdrawal_cohorts     historische rollierende Kohorten (Bengen/Trinity)
#   withdrawal_paths       Periodenrenditen aus Bootstrap-Pfaden, Ergebnislisten oder Studien
#   result_index           zeitgewichteter Wertindex eines Simulationsergebnisses
#   withdrawal_simulation  schneller Kern über viele Pfade, optional mit Steuern
#   withdrawal_perfect_rate, withdrawal_max_rate, withdrawal_horizon
#
# PROZENT-KONVENTION: rate, ceiling, floor, cut, raise, exp_return usw. in
# Prozent (rate = 4 bedeutet 4 % p. a.), wie im restlichen Paket.
module Withdrawal

import ..SimLev
using Dates
using Printf

export withdrawal_rule, withdrawal_cohorts, result_index, withdrawal_paths, withdrawal_perfect_rate,
       withdrawal_simulation, withdrawal_max_rate, withdrawal_horizon

const RList = SimLev.RList
const RFrame = SimLev.RFrame
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat
const NA = SimLev.NA

# Gemeinsame Hilfen aus Bootstrap
const B = SimLev.Bootstrap
const _MISSING = B._MISSING
import ..Bootstrap: _stop, _warn, _message, _sp, _keep_count, _fmt1, _fmtstrs, _round0, _isnum, _numvec, _num1, _f1,
                    _dvec, _ivec, _mat, _matro, _get, _names, _len, _rval, _rsum, _rprod, _rpow,
                    _median, _quantile7, _weighted_mean, _wquantile,
                    _todate, _days, _is_boot_result, _is_study, _is_result, _deparse,
                    _quiet, _no_messages, _aux_type_of, _cfg_list, _as_numeric_col, _pmax, _pmin, _istrue

const _WD_RULES = ["constant" => 1, "percent" => 2, "vanguard" => 3, "guyton_klinger" => 4, "floor_ceiling" => 5,
                   "clyatt" => 6, "ratchet" => 7, "endowment" => 8, "one_over_n" => 9, "vpw" => 10, "abw" => 11,
                   "cape" => 12, "sensible" => 13, "hebeler" => 14]
const _WD_RULE_NAMES = Tuple(first.(_WD_RULES))
_rule_code(t) = last(_WD_RULES[findfirst(p -> p.first == t, _WD_RULES)])

const _WD_LABELS = Dict(
    "constant" => "Konstante reale Entnahme (Bengen/Trinity)",
    "percent" => "Fester Prozentsatz des Depots",
    "vanguard" => "Vanguard Dynamic Spending (Ceiling/Floor)",
    "guyton_klinger" => "Guyton-Klinger-Entscheidungsregeln",
    "floor_ceiling" => "Floor-and-Ceiling (Bengen 2001)",
    "clyatt" => "Clyatt 95-%-Regel",
    "ratchet" => "Kitces-Ratchet",
    "endowment" => "Endowment-/Yale-Regel (Tobin)",
    "one_over_n" => "1/N (Restlaufzeit)",
    "vpw" => "Variable Percentage Withdrawal (Bogleheads)",
    "abw" => "Amortisationsbasierte Entnahme (ABW)",
    "cape" => "CAPE-basierte Regel",
    "sensible" => "Sensible Withdrawals",
    "hebeler" => "Hebeler Autopilot II")

_wcore() = SimLev.WithdrawalCore

# --- Eingabeprüfung Entnahme und Planung (seit 1.6.4; Hilfen in pruefen.jl) ----------------------------
using ..SimLev: chk_bool1, chk_date1, chk_df, chk_msg, chk_name1, chk_num1, chk_scalar, chk_stop

"""Auswahl wie R `match.arg` (`nothing` oder der ganze Auswahlvektor = erste Wahl, eindeutige Präfixe werden ergänzt;
Länge 1 wie Einzelwert); alles andere mit der Meldung `auswahl` (R `.e3_choice`)."""
function _e3_match_arg(@nospecialize(x), choices, fn, arg)
    ch = String[String(c) for c in choices]
    x === nothing && return ch[1]
    SimLev.chk_nofactor(x, fn, arg)
    if x isa Union{AbstractVector,Tuple} && length(x) == length(ch) && all(v -> v isa AbstractString, x) &&
       String[String(v) for v in x] == ch
        return ch[1]
    end
    x = chk_scalar(x)
    if x isa AbstractString
        v = String(x)
        i = findfirst(==(v), ch)
        if i === nothing && !isempty(v)
            hits = findall(c -> startswith(c, v), ch)
            length(hits) == 1 && (i = hits[1])
        end
        i === nothing || return ch[i]
    end
    chk_stop("auswahl", fn, arg, join(("\"$c\"" for c in ch), ", "))
end

"Datumsspalte kein Faktor (R `.e3_datecol`)."
function _e3_datecol(@nospecialize(data), fn)
    data isa RFrame && "date" in names(data) && data["date"] isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, "date")
    return data
end

"""Zahlenspalte (kein Faktor, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte (
R `.e3_numcol`). `v` ist die Spalte."""
function _e3_numcol(@nospecialize(v), col, fn)
    v isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
    k, a = SimLev._column(v)
    (k == :numeric || all(z -> z === missing || (z isa AbstractFloat && isnan(z)), a)) ||
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return nothing
end

"Vektor nicht leerer Namen (Spalten), mindestens einer; Ergebnis als `Vector{String}` (R `.e3_names`)."
function _e3_names(@nospecialize(x), fn, arg)
    SimLev.chk_nofactor(x, fn, arg)
    v = x isa AbstractString ? Any[x] : x isa Union{AbstractVector,Tuple} ? Any[e for e in x] : nothing
    (v === nothing || isempty(v) || !all(c -> c isa AbstractString && !isempty(c), v)) && chk_stop("e3.namen", fn, arg)
    return String[String(c) for c in v]
end

"Spalte `date` (Tage seit 1970) aufsteigend und ohne NA (R `.e3_dates_sorted`)."
function _e3_dates_sorted(d, fn, land = nothing)
    bad = any(isnan, d) || any(i -> d[i] < d[i-1], 2:length(d))
    if bad
        land === nothing && chk_stop("e3.datum", fn)
        chk_stop("e3.datum_land", fn, land)
    end
    return d
end

"""Zahlen wie R `is.numeric` (kein Text, keine Wahrheitswerte): Feld aus Zahlen (`missing`/NaN als NA erlaubt);
`RFrame` mit Zahlenspalten."""
function _e3_numarray(@nospecialize(x))
    x isa RFrame && return all(c -> SimLev._column(c)[1] == :numeric, x.cols)
    x isa Real && return !(x isa Bool)
    x isa Union{AbstractArray,Tuple} || return false
    # seit 1.6.5 wie Python (numpy) und R c(...): Zahlenfeld (auch mit missing) numerisch; ein gemischtes Feld
    # numerisch, wenn es mindestens eine Zahl und sonst nur Zahlen, Wahrheitswerte oder missing enthält
    T = nonmissingtype(eltype(x))
    T <: Real && !(T <: Bool) && return true
    return all(v -> v === missing || v isa Real, x) && any(v -> v isa Real && !(v isa Bool), x)
end


"periods (seit 1.6.5; R `.chk_periods`): nothing oder ganze Zahl >= 1, ausschließend zu years."
function _chk_periods(years, periods, fn; null_years::Bool = false, default_years = 30, ppy = 12)
    periods === nothing && return nothing
    periods = SimLev.chk_int1(periods, fn, "periods")
    SimLev.chk_max(periods, SimLev.SL_MAX_JAHRE * ppy, fn, "periods")
    bad = null_years ? years !== nothing : (years === nothing || Float64(_f1(years)) != Float64(default_years))
    bad && SimLev.chk_stop("b1.years_periods", fn)
    return periods
end

_is_rule(x) = x isa RList && SimLev.inherits(x, "withdrawal_rule")
_is_wp(x) = x isa RList && SimLev.inherits(x, "withdrawal_paths")
_is_horizon(x) = x isa RList && SimLev.inherits(x, "SimLevHorizon")

"R-Zahlwert eines Arguments (Int → Float64)."
_num(x) = x isa Bool ? x : x isa Integer ? Float64(x) : x

# ═══════════════════════════════════════════════════════════════════════════
# Regeln
# ═══════════════════════════════════════════════════════════════════════════

"""
    withdrawal_rule(type = "constant"; rate = 4, ceiling = nothing, floor = nothing, cut = 10, raise = 10,
                    cpr_years = 15, inflation_cap = Inf, skip_inflation = true, smoothing = nothing,
                    exp_return = nothing, stock_share = 60, age = 65, max_age = 100, fv = 0, cape_a = 1.75,
                    cape_b = 0.5, ratchet_threshold = 1.5, ratchet_gap = 3, extra = 10, floor95 = 95,
                    min_real = 0, max_real = Inf, max_rate = 100)

Entnahmeregel definieren.

Erzeugt eine validierte Entnahmeregel für `withdrawal_simulation()` und `withdrawal_max_rate()`. Die
Jahresentnahme wird zu Beginn jedes Planjahres festgelegt (Guyton & Klinger 2006; Suarez et al. 2015) und bei
unterjährigen Perioden gleichmäßig ausgezahlt (Jahresbetrag / Perioden je Jahr). Alle Beträge sind
Netto-Konsum; Steuern werden zusätzlich aus dem Depot verkauft. Alle Raten und Schranken werden in Prozent
angegeben (`rate = 4` bedeutet 4 % des Depots); welche Argumente eine Regel nutzt, zeigt die Tabelle unter
Details. Jedes Argument muss eine einzelne Zahl ohne `NA` im zulässigen Bereich sein (Prozentsätze wie
`floor`, `cut`, `smoothing`, `floor95`, `extra`, `max_rate` 0 bis 100, `ceiling`, `raise`, `inflation_cap` >=
0, `min_real <= max_real`, bei `vpw` `age < max_age` und `max_rate > 0`); sonst bricht die Funktion mit einer
Meldung ab. Schranken zwischen 0 und 0,2 lösen eine Warnung aus (vermutlich Anteil statt Prozent).

# Argumente
- `type`: Regel (Zeichenkette, Standard `"constant"`):

  - "constant": Bengen (1994) / Trinity-Studie: W_1 = rate · P_1, danach W_t-1(1+π) (real konstant).
  - "percent": Fester Prozentsatz des aktuellen Depots: rate · P.
  - "vanguard": Vanguard Dynamic Spending: rate · P, die Veränderung gegenüber W_t-1(1+π) (also real) begrenzt
    auf +`ceiling` Prozent / -`floor` Prozent (Standard 5 / 2,5).
  - "guyton_klinger": Guyton & Klinger (2006): Erstentnahme rate · P_1, Anfangsrate WR_0 = W_1 / P_1. Danach
    W_t-1 mit Inflationsausgleich (höchstens `inflation_cap` Prozent). Withdrawal-Rule (`skip_inflation`):
    kein Inflationsausgleich, wenn die nominale Depotrendite des Vorjahres negativ war und die inflationierte
    Entnahme eine Rate über WR_0 ergäbe. Capital-Preservation-Rule: Kürzung um `cut` Prozent, wenn die
    aktuelle Rate W / P über WR_0 (1 + ceiling/100) liegt und noch mehr als `cpr_years` Restjahre bleiben.
    Prosperity-Rule: sonst Erhöhung um `raise` Prozent, wenn die Rate unter WR_0 (1 - floor/100) liegt.
    Standard 20 / 20 / 10 / 10, 15 Jahre.
  - "floor_ceiling": Bengen (2001): rate · P, begrenzt auf das (1 - `floor`/100)- bis (1 +
    `ceiling`/100)-fache der realen Erstentnahme in heutigen Preisen (Standard 15 / 20).
  - "clyatt": Clyatt: max(rate · P, floor95/100 · W_t-1), nominal (ohne Inflationsausgleich).
  - "ratchet": Kitces: real konstant wie `"constant"`; Erhöhung um `raise` Prozent (10), wenn das reale Depot
    das `ratchet_threshold`-fache (1,5) des realen Startdepots übersteigt, höchstens alle `ratchet_gap` (3)
    Jahre (frühestens im Jahr 1 + `ratchet_gap`).
  - "endowment": Yale/Tobin: λ W_t-1(1+π) + (1-λ) rate · P mit λ = `smoothing`/100 (Standard 70).
  - "one_over_n": P / Restjahre; leert das Depot planmäßig bis zum Ende der Simulation.
  - "vpw": Bogleheads VPW: P · PMT(r, n) mit n = `max_age` - Alter im Planjahr (`age` im ersten Jahr) und r =
    `exp_return`/100, höchstens `max_rate` Prozent des Depots; bei n ≤ 1 das ganze Depot.
  - "abw": Amortisation: reale vorschüssige Annuität (P_real - fv / (1+r)^n) · PMT(r, n) über n = Restjahre
    mit r = `exp_return`/100 und Zielvermögen `fv`; nicht negativ.
  - "cape": (cape_a/100 + cape_b / CAPE) · P mit dem CAPE zu Beginn des Planjahres (CAPE <= 0: nur `cape_a`).
    Standard `cape_a` = 1,75, `cape_b` = 0,5 (ERN); CAPE-Reihe nötig (Argument `cape` in
    `withdrawal_cohorts()` bzw. `withdrawal_paths()`).
  - "sensible": Erstes Jahr rate · P_1; danach diese Erstentnahme real (inflationiert) plus `extra` Prozent
    (10) des realen Depotzuwachses seit der Vorjahresentnahme (nur Zuwächse).
  - "hebeler": Autopilot II: λ W_t-1(1+π) + (1-λ) PMT(r, n) · P mit λ = `smoothing`/100 (Standard 75), r =
    `exp_return`/100, n = Restjahre; im ersten Jahr nur die Annuität, im letzten Planjahr höchstens das Depot
    (seit 1.7.0).
- `rate`: Entnahmerate in Prozent (4 = 4 % des Depots; Standard 4; zulässig 0 bis 100): Anfangsrate
  (`constant`, `guyton_klinger`, `ratchet`, `sensible`) bzw. laufende Rate auf das aktuelle Depot (`percent`,
  `vanguard`, `floor_ceiling`, `clyatt`, `endowment`). Von `one_over_n`, `vpw`, `abw`, `cape` und `hebeler`
  nicht genutzt. Werte zwischen 0 und 0,2 lösen bei allen neun Regeln, die `rate` nutzen (`constant`,
  `percent`, `vanguard`, `guyton_klinger`, `floor_ceiling`, `clyatt`, `ratchet`, `endowment` und `sensible`), eine
  Warnung aus (vermutlich Anteil statt Prozent).
- `ceiling`, `floor`: Obere bzw. untere Schranke in Prozent (>= 0), Bedeutung je Regel: `vanguard` = maximale
  reale Erhöhung / Senkung gegenüber dem Vorjahr (Standard 5 / 2,5); `guyton_klinger` = Abstand der
  Leitplanken von der Anfangsrate (20 / 20); `floor_ceiling` = Korridor um die reale Erstentnahme (20 / 15).
  `nothing` = diese Regel-Standards; andere Regeln ignorieren die Werte (gespeichert als 0).
- `cut`, `raise`: Kürzung bzw. Erhöhung der Entnahme in Prozent (>= 0, Standard 10 / 10): `cut` für
  `guyton_klinger`, `raise` für `guyton_klinger` und `ratchet`.
- `cpr_years`: Guyton-Klinger: Anzahl Jahre (Standard 15). Die Capital-Preservation-Rule greift nur, solange
  mehr als `cpr_years` Restjahre (einschließlich des aktuellen) bleiben. Seit 1.6.4 höchstens 100.
- `inflation_cap`: Guyton-Klinger: maximaler Inflationsausgleich je Jahr in Prozent (Standard `Inf` =
  unbegrenzt, wie in der Fassung von 2006).
- `skip_inflation`: Logisch, Guyton-Klinger: Withdrawal-Rule aktiv (Standard `true`; siehe `type`).
- `smoothing`: Glättungsgewicht der Vorjahresentnahme in Prozent (0 bis 100) für `endowment` und `hebeler`.
  `nothing` = 75 bei `hebeler`, sonst 70.
- `exp_return`: Erwartete reale Rendite in Prozent p. a. für `vpw`, `abw` und `hebeler`. `nothing` = 5 x
  `stock_share`/100 + 1,9 x (1 - `stock_share`/100), beim Standard `stock_share = 60` also 3,76.
- `stock_share`: Aktienquote in Prozent (60 = 60 %, Standard 60); nur für den Standardwert von `exp_return`
  verwendet.
- `age`, `max_age`: Alter bei Rentenbeginn und Planungsalter in Jahren (Standard 65 / 100), nur `vpw`.
- `fv`: `abw`: reales Zielvermögen am Ende als Geldbetrag in Kaufkraft des Startzeitpunkts (Standard 0 = Depot
  aufbrauchen).
- `cape_a`, `cape_b`: CAPE-Regel: Konstante in Prozent (Standard 1.75 = 1,75 %) und Faktor auf 1 / CAPE als
  Anteil (Standard 0.5; bei CAPE 25 also 0.5 / 25 = 0.02 = 2 %).
- `ratchet_threshold`: `ratchet`: Faktor auf das reale Startdepot (Standard 1.5 = 150 %), ab dem erhöht wird;
  eine Zahl > 0 (seit 1.7.0 ist 0 ein Fehler).
- `ratchet_gap`: `ratchet`: Mindestabstand zwischen Erhöhungen in Jahren (Standard 3). Seit 1.6.4 höchstens 100.
- `extra`: `sensible`: Anteil des realen Depotzuwachses in Prozent (Standard 10).
- `floor95`: `clyatt`: Mindestanteil der Vorjahresentnahme in Prozent (Standard 95).
- `min_real`, `max_real`: Absolute Unter- bzw. Obergrenze der Jahresentnahme als Geldbetrag in Kaufkraft des
  Startzeitpunkts, für alle Regeln (Standard 0 und `Inf` = keine Grenze).
- `max_rate`: `vpw`: Höchstsatz in Prozent des Depots (Standard 100).

# Rückgabe
Objekt der Klasse `withdrawal_rule` (Liste) mit `type` und allen Parametern in Prozent-Konvention, wobei
`ceiling`, `floor`, `smoothing` und `exp_return` bereits mit den Standardwerten gefüllt sind (`stock_share`
wird nicht gespeichert). Ausgabe mit `print()`.

# Details
Bezeichnungen: P = nominaler Depotwert zu Beginn des Planjahres vor der Entnahme, P_1 = Startdepot, W_t-1 =
nominale Entnahme des Vorjahres, π = Inflation des Vorjahres, Restjahre = verbleibende Planjahre der
Simulation einschließlich des aktuellen Jahres, PMT(r, n) = vorschüssige Annuität je Geldeinheit Kapital (r /
((1 - (1+r)^-n)(1+r)), bei n ≤ 1 gleich 1). Nach jeder Regel werden `min_real` und `max_real` angewendet.

Genutzte Argumente je Regel (Standardwerte von `ceiling`, `floor` und `smoothing` in Klammern; `min_real` und
`max_real` gelten für alle Regeln):
- Regel | genutzte Argumente
- `constant` | `rate`
- `percent` | `rate`
- `vanguard` | `rate`, `ceiling` (5), `floor` (2.5)
- `guyton_klinger` | `rate`, `ceiling` (20), `floor` (20), `cut`, `raise`, `cpr_years`, `inflation_cap`,
  `skip_inflation`
- `floor_ceiling` | `rate`, `ceiling` (20), `floor` (15)
- `clyatt` | `rate`, `floor95`
- `ratchet` | `rate`, `raise`, `ratchet_threshold`, `ratchet_gap`
- `endowment` | `rate`, `smoothing` (70)
- `one_over_n` | keine (nur Restjahre)
- `vpw` | `exp_return` bzw. `stock_share`, `age`, `max_age`, `max_rate`
- `abw` | `exp_return` bzw. `stock_share`, `fv` (Restjahre)
- `cape` | `cape_a`, `cape_b`; CAPE-Reihe in den Pfaden nötig
- `sensible` | `rate`, `extra`
- `hebeler` | `exp_return` bzw. `stock_share`, `smoothing` (75) (Restjahre)

Die Restjahre (`one_over_n`, `abw`, `hebeler` und die Capital-Preservation-Rule von `guyton_klinger`) sind
kein Argument der Regel: Sie ergeben sich in `withdrawal_simulation()` aus der Zahl der Planjahre (Pfadlänge
bzw. `years`). Eine zufällige Laufzeit je Pfad (`horizon` in `withdrawal_simulation()`, Objekt aus
`withdrawal_horizon()`) ändert nur die Auswertung (Erfolg, Konsum und Endvermögen bis zum Horizont); die Regel
rechnet weiter mit den Restjahren der vollen Pfadlänge.

# Quellen und Abweichungen
- `constant`: Nach Bengen (1994) und der Trinity-Studie (Cooley, Hubbard & Walz 1998): Erstentnahme rate · P_1,
  danach real konstant. Umsetzung wie unter `type`; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
- `percent`: Fester Anteil des aktuellen Depots (ohne eigene Literaturquelle); Umsetzung wie unter `type`.
- `vanguard`: Nach Vanguard Dynamic Spending (Daga u. a. 2021): Rate auf das aktuelle Depot, die reale Veränderung
  gegenüber der Vorjahresentnahme begrenzt. Umsetzung wie unter `type`; ein Abgleich mit der Quelle im Einzelnen ist
  nicht dokumentiert.
- `guyton_klinger`: Nach Guyton & Klinger (2006): Withdrawal-, Capital-Preservation- und Prosperity-Rule wie unter
  `type`. Umsetzung wie unter `type`; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
- `floor_ceiling`: Nach Bengen (2001): Rate auf das aktuelle Depot zwischen Unter- und Obergrenze der realen
  Erstentnahme. Umsetzung wie unter `type`; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
- `ratchet`: Nach Kitces (2015): real konstant, Erhöhung um `raise` Prozent, wenn das reale Depot
  `ratchet_threshold` mal das Startdepot übersteigt. Umsetzung wie unter `type`; ein Abgleich mit der Quelle im
  Einzelnen ist nicht dokumentiert.
- `vpw`: Nach Bogleheads Wiki, Variable percentage withdrawal: Annuität des Depots über die Jahre bis `max_age`.
  Umsetzung wie unter `type`; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
- `clyatt`: Nach Clyatt (2005): jedes Jahr `rate` des aktuellen Depots, mindestens `floor95` Prozent der
  Vorjahresentnahme, nominal; Kürzungen in Folgejahren verketten sich (95 % von 95 %). Keine Abweichung.
- `endowment`: Angelehnt an die Yale-Regel (Swensen 2009, Kap. 3, mit Verweis auf Tobin 1974): Gewicht mal
  Vorjahresentnahme plus (1 - Gewicht) mal Zielrate mal Vermögen; Yale früher 70 %, heute 80 %. Abweichend:
  Yale wendet die Zielrate auf den Wert zum Ende des vorigen Geschäftsjahres an und schreibt die Summe beider
  Teile mit der Inflation fort; SimLev nimmt das Depot zu Beginn des Planjahres und inflationiert nur die
  Vorjahresentnahme.
- `one_over_n`: Nach Bogleheads Wiki, Withdrawal methods (1/N): Depot geteilt durch die Restjahre. Abweichend:
  das Wiki empfiehlt 1/N eher als Höchstbetrag; SimLev entnimmt genau 1/N.
- `abw`: Angelehnt an die jährlich neu berechnete virtuelle Annuität (ARVA) von Waring & Siegel (2015): Rate
  einer vorschüssigen Annuität mit dem aktuellen Depot über die Restjahre. Abweichend: feste erwartete
  Realrendite `exp_return` statt der aktuellen Marktzinsen; reales Zielvermögen `fv` als eigene Ergänzung.
- `cape`: Nach Jeske (2017): Rate = a + b / CAPE auf das aktuelle Depot; 1,75 % und 0,5 sind eine der dort
  gerechneten Varianten. Abweichend: dort monatlich mit den Werten vom Ende des Vormonats, in SimLev jährlich
  mit dem CAPE zu Beginn des Planjahres; CAPE <= 0 ergibt nur a (eigene Festlegung).
- `sensible`: Angelehnt an Ponzo (o. J.), Sensible Withdrawals: Grundentnahme plus ein Anteil (dort Beispiele
  10 und 25 %) des Zuwachses, wenn das Depot nach der Grundentnahme stärker als die Inflation gewachsen ist.
  Abweichend bzw. dort offen: SimLev setzt die Grundentnahme als inflationierte Erstentnahme rate · P_1, misst
  den Zuwachs als reales Depot vor der Entnahme minus reales Depot nach der Vorjahresentnahme und begrenzt den
  Zusatz nicht.
- `hebeler`: Angelehnt an Hebelers Retirement Autopilot (Hebeler 2001); Gewichtung 75 % inflationierte
  Vorjahresentnahme plus 25 % Annuität nach Steiner (2015). Abweichend: Hebeler rechnet die Annuität über die
  Lebenserwartung (IRS-Tabellen) mit einem niedrigen Realzins, SimLev über die Restjahre der Simulation mit
  `exp_return`.

# Literatur
Bengen (1994, 2001); Cooley, Hubbard & Walz (1998); Guyton & Klinger (2006), Journal of Financial Planning
19(3); Vanguard (2021), Sustainable spending rates in turbulent markets; Bogleheads Wiki, Variable percentage
withdrawal; Kitces (2015); Suarez, Suarez & Walz (2015), Financial Services Review 24; Clyatt, B. (2005), Work
Less, Live More: The New Way to Retire Early, Nolo, Berkeley; Swensen, D. F. (2009), Pioneering Portfolio
Management, Fully Revised and Updated, Free Press, Kap. 3; Tobin, J. (1974), What is permanent endowment
income?, American Economic Review 64(2), 427-432; Bogleheads Wiki, Withdrawal methods,
https://www.bogleheads.org/wiki/Withdrawal_methods; Waring, M. B. & Siegel, L. B. (2015), The only spending
rule article you will ever need, Financial Analysts Journal 71(1), 91-107, doi:10.2469/faj.v71.n1.2; Jeske, K.
(2017), The ultimate guide to safe withdrawal rates - Part 18: Flexibility and the mechanics of CAPE-based
rules, earlyretirementnow.com, 30.08.2017; Ponzo, P. (o. J.), Sensible withdrawals, gummy-stuff,
https://www.financialwisdomforum.org/gummy-stuff/sensible_withdrawals.htm; Hebeler, H. K. (2001), J.K.
Lasser's Your Winning Retirement Plan, Wiley; Steiner, K. (2015), Bud Hebeler's Autopilot withdrawal rule,
Blog How much can I afford to spend in retirement?, 22.01.2015.

# Beispiel
```julia
using SimLev
println(withdrawal_rule("vanguard"; rate = 5, ceiling = 5, floor = 2.5))
```
"""
function withdrawal_rule(type_pos = nothing; type = type_pos, type_ = type, rate = 4, ceiling = nothing, floor = nothing, cut = 10, raise = 10,
                         cpr_years = 15, inflation_cap = Inf, skip_inflation = true, smoothing = nothing,
                         exp_return = nothing, stock_share = 60, age = 65, max_age = 100, fv = 0, cape_a = 1.75,
                         cape_b = 0.5, ratchet_threshold = 1.5, ratchet_gap = 3, extra = 10, floor95 = 95,
                         min_real = 0, max_real = Inf, max_rate = 100, kwargs...)
    if !isempty(kwargs)
        k, v = first(kwargs)
        _stop(string("unused argument (", k, " = ", _deparse(v), ")"))
    end
    t = _e3_match_arg(type_, _WD_RULE_NAMES, "withdrawal_rule", "type")
    # Länge 1 wie Einzelwert
    (rate, ceiling, floor, cut, raise, cpr_years, inflation_cap, skip_inflation, smoothing, exp_return, stock_share,
     age, max_age, fv, cape_a, cape_b, ratchet_threshold, ratchet_gap, extra, floor95, min_real, max_real, max_rate) =
        map(chk_scalar, (rate, ceiling, floor, cut, raise, cpr_years, inflation_cap, skip_inflation, smoothing,
                         exp_return, stock_share, age, max_age, fv, cape_a, cape_b, ratchet_threshold, ratchet_gap,
                         extra, floor95, min_real, max_real, max_rate))
    function chk(x, arg; lo = -Inf, hi = Inf, what = "", inf_ok = false, null_ok = false, lo_open = false)
        x === nothing && null_ok && return
        v = _numvec(x)
        if v === nothing || length(v) != 1 || isnan(v[1]) || (!inf_ok && !isfinite(v[1])) || v[1] < lo || v[1] > hi ||
           (lo_open && v[1] == lo)
            _stop(chk_msg("b1.m_chk", arg, what))
        end
    end
    v = _numvec(rate)
    if v === nothing || length(v) != 1 || !isfinite(v[1]) || v[1] < 0 || v[1] > 100
        _stop(chk_msg("b1.m_chk_2"))
    end
    # seit 1.6.5 für alle Regeln, die rate nutzen
    0 < rate < 0.2 && t in ("constant", "percent", "vanguard", "guyton_klinger", "floor_ceiling", "clyatt", "ratchet",
                             "endowment", "sensible") &&
        _warn(chk_msg("m.chk"))
    chk(ceiling, "ceiling"; lo = 0, what = "NULL oder eine Zahl >= 0 in Prozent (z. B. 20)", null_ok = true)
    chk(floor, "floor"; lo = 0, hi = 100, what = "NULL oder eine Zahl von 0 bis 100 in Prozent (z. B. 20)", null_ok = true)
    chk(cut, "cut"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 10)")
    chk(raise, "raise"; lo = 0, what = "eine Zahl >= 0 in Prozent (z. B. 10)")
    chk(cpr_years, "cpr_years"; lo = 0, what = "eine Zahl von Jahren >= 0 (z. B. 15)")
    SimLev.chk_max(cpr_years, SimLev.SL_MAX_JAHRE, "withdrawal_rule", "cpr_years")   # seit 1.6.4
    chk(inflation_cap, "inflation_cap"; lo = 0, what = "eine Zahl >= 0 in Prozent oder Inf (unbegrenzt)", inf_ok = true)
    if !(skip_inflation isa Bool)
        _stop(chk_msg("b1.m_chk_3"))
    end
    chk(smoothing, "smoothing"; lo = 0, hi = 100, what = "NULL oder eine Zahl von 0 bis 100 in Prozent (z. B. 70)", null_ok = true)
    chk(exp_return, "exp_return"; lo = -99.99, what = "NULL oder eine Zahl in Prozent p. a. über -100 (z. B. 3.5)", null_ok = true)
    chk(stock_share, "stock_share"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 60)")
    chk(age, "age"; lo = 0, what = "ein Alter in Jahren >= 0 (z. B. 65)")
    chk(max_age, "max_age"; lo = 0, what = "ein Alter in Jahren >= 0 (z. B. 100)")
    if t == "vpw" && age >= max_age
        SimLev.chk_stop("ut2.vpw_alter", "withdrawal_rule('vpw')")
    end
    chk(fv, "fv"; lo = 0, what = "ein Geldbetrag >= 0 (reales Zielvermögen)")
    chk(cape_a, "cape_a"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 1.75)")
    chk(cape_b, "cape_b"; lo = 0, what = "eine Zahl >= 0 (Faktor auf 1 / CAPE, z. B. 0.5)")
    chk(ratchet_threshold, "ratchet_threshold"; lo = 0, what = "ein Faktor > 0 (z. B. 1.5 = 150 %)", lo_open = true)   # seit 1.6.7: 0 abgelehnt
    chk(ratchet_gap, "ratchet_gap"; lo = 0, what = "eine Zahl von Jahren >= 0 (z. B. 3)")
    SimLev.chk_max(ratchet_gap, SimLev.SL_MAX_JAHRE, "withdrawal_rule", "ratchet_gap")   # seit 1.6.4
    chk(extra, "extra"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 10)")
    chk(floor95, "floor95"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 95)")
    chk(min_real, "min_real"; lo = 0, what = "ein Geldbetrag >= 0")
    chk(max_real, "max_real"; lo = 0, what = "ein Geldbetrag >= 0 oder Inf", inf_ok = true)
    if min_real > max_real
        _stop(chk_msg("b1.m_chk_4"))
    end
    chk(max_rate, "max_rate"; lo = 0, hi = 100, what = "eine Zahl von 0 bis 100 in Prozent (z. B. 100)")
    if t == "vpw" && max_rate == 0
        _stop(chk_msg("b1.m_chk_5"))
    end
    frac = Pair{String,Float64}["ceiling" => ceiling === nothing ? NaN : Float64(ceiling),
                                "floor" => floor === nothing ? NaN : Float64(floor), "cut" => Float64(cut),
                                "raise" => Float64(raise), "smoothing" => smoothing === nothing ? NaN : Float64(smoothing),
                                "inflation_cap" => Float64(inflation_cap), "extra" => Float64(extra),
                                "floor95" => Float64(floor95), "max_rate" => Float64(max_rate), "cape_a" => Float64(cape_a)]
    # seit 1.6.5: auch cape_a; smoothing und floor95 schon bei Werten > 0 und <= 1
    frac = [p for p in frac if !isnan(p.second) && 0 < p.second &&
            (p.first in ("smoothing", "floor95") ? p.second <= 1 : p.second < 0.2)]
    if !isempty(frac)
        a = _fmtstrs(Float64[p.second for p in frac])
        b = _fmtstrs(Float64[100 * p.second for p in frac])
        _warn(chk_msg("m.chk_2", join([string(p.first, " = ", s) for (p, s) in zip(frac, a)], ", "), join([string(p.first, " = ", s) for (p, s) in zip(frac, b)], ", ")))
    end
    dflt = t == "vanguard" ? (5.0, 2.5) : t == "guyton_klinger" ? (20.0, 20.0) : t == "floor_ceiling" ? (20.0, 15.0) : (0.0, 0.0)
    ceiling = ceiling === nothing ? dflt[1] : ceiling
    floor = floor === nothing ? dflt[2] : floor
    smoothing = smoothing === nothing ? (t == "hebeler" ? 75.0 : 70.0) : smoothing
    # seit 1.6.7 im Kern (research_vec op 57 Art 0)
    exp_return = exp_return === nothing ? _wd_rv(0, Float64[], [stock_share], 1)[1] : exp_return
    return RList("type" => t, "rate" => _num(rate), "ceiling" => _num(ceiling), "floor" => _num(floor), "cut" => _num(cut),
                 "raise" => _num(raise), "cpr_years" => _num(cpr_years), "inflation_cap" => _num(inflation_cap),
                 "skip_inflation" => skip_inflation, "smoothing" => _num(smoothing), "exp_return" => _num(exp_return),
                 "age" => _num(age), "max_age" => _num(max_age), "fv" => _num(fv), "cape_a" => _num(cape_a),
                 "cape_b" => _num(cape_b), "ratchet_threshold" => _num(ratchet_threshold), "ratchet_gap" => _num(ratchet_gap),
                 "extra" => _num(extra), "floor95" => _num(floor95), "min_real" => _num(min_real),
                 "max_real" => _num(max_real), "max_rate" => _num(max_rate); class = ["withdrawal_rule", "list"])
end

"`as.integer(x)` einer Zahl für den Druck wie R (seit 1.6.4): außerhalb des int-Bereichs NA mit der Warnung
von R (bis dahin Abbruch „invalid format '%d'“)."
function _as_integer(x)
    f = Float64(x)
    isnan(f) && return missing
    if !(-2147483648.0 < f < 2147483648.0)
        @warn "NAs introduced by coercion to integer range"
        return missing
    end
    return Int(trunc(f))
end

function _print_rule(io::IO, x)
    print(io, "Entnahmeregel\n-------------\n")
    t = x["type"]
    print(io, _sp("  Typ:       %s (%s)\n", t, _WD_LABELS[t]))
    t in ("one_over_n", "vpw", "abw", "cape", "hebeler") || print(io, _sp("  Rate:      %.2f %%\n", x["rate"]))
    ex = if t == "vanguard"
        _sp("  Ceiling/Floor (real): +%.2f %% / -%.2f %%\n", x["ceiling"], x["floor"])
    elseif t == "guyton_klinger"
        _sp("  Guardrails: +%.0f %% / -%.0f %%, Kürzung %.0f %%, Erhöhung %.0f %%, CPR bis %d J. vor Ende\n",
            x["ceiling"], x["floor"], x["cut"], x["raise"], _as_integer(x["cpr_years"]))
    elseif t == "floor_ceiling"
        _sp("  Korridor:  -%.0f %% / +%.0f %% um reale Erstentnahme\n", x["floor"], x["ceiling"])
    elseif t == "endowment"
        _sp("  Glättung:  %.0f %%\n", x["smoothing"])
    elseif t == "hebeler"
        _sp("  Glättung:  %.0f %%, erwartete Realrendite %.2f %%\n", x["smoothing"], x["exp_return"])
    elseif t == "vpw"
        _sp("  Alter %s bis %s, erwartete Realrendite %.2f %%\n", _wd_fmt_betrag(x["age"]), _wd_fmt_betrag(x["max_age"]), x["exp_return"])
    elseif t == "abw"
        _sp("  Erwartete Realrendite %.2f %%, Zielvermögen %.0f\n", x["exp_return"], x["fv"])
    elseif t == "cape"
        _sp("  Rate = %.2f %% + %.2f / CAPE\n", x["cape_a"], x["cape_b"])
    elseif t == "ratchet"
        _sp("  +%.0f %% bei Depot > %.2f x Start, alle %d Jahre\n", x["raise"], x["ratchet_threshold"], _as_integer(x["ratchet_gap"]))
    elseif t == "sensible"
        _sp("  Zusatz: %.0f %% des realen Vorjahresgewinns\n", x["extra"])
    elseif t == "clyatt"
        _sp("  Mindestens %.0f %% der Vorjahresentnahme\n", x["floor95"])
    else
        ""
    end
    print(io, ex)
    if x["min_real"] > 0 || isfinite(x["max_real"])
        # seit 1.6.5: ohne Exponent und ohne Rundung auf ganze Zahlen
        print(io, _sp("  Grenzen:   %s bis %s (real)\n", _wd_fmt_betrag(x["min_real"]), _wd_fmt_betrag(x["max_real"])))
    end
    nothing
end

"Rechnungen der Entnahme im Kern (seit 1.6.7; `research_vec` op 57, Arten in `core/research_core_impl.h`)."
_wd_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(57, Float64[Float64(v) for v in x],
                                                            Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

"Parametervektor für den Kern (Reihenfolge = enum in withdrawal_core.cpp)."
function _wd_param_vector(rule)
    r = rule
    f(k) = Float64(r[k])
    return Float64[f("rate") / 100, f("ceiling") / 100, f("floor") / 100, f("cut") / 100, f("raise") / 100, f("cpr_years"),
                   f("inflation_cap") / 100, f("smoothing") / 100, f("exp_return") / 100, f("cape_a") / 100, f("cape_b"),
                   f("ratchet_threshold"), f("ratchet_gap"), f("extra") / 100, f("min_real"), f("max_real"), f("age"),
                   f("max_age"), f("fv"), f("floor95") / 100, _istrue(r["skip_inflation"]) ? 1.0 : 0.0, f("max_rate") / 100]
end

"Perioden je Jahr (`.wd_ppy`)."
function _wd_ppy(frequency)
    frequency == "year" && return 1
    frequency == "quarter" && return 4
    frequency == "month" && return 12
    _stop(chk_msg("b1.m_wd_ppy"))
end

"Letzte Zeile je Kalenderperiode (1-basiert), R: `.period_ends` (seit 1.6.7 im Kern `sl_kal_period_last`)."
_period_ends(dates, frequency) = SimLev.SLib.kal_period_last(Float64[_days(x) for x in _todate(dates, "dates")],
                                                           frequency in ("year", "quarter") ? frequency : "month")

# ═══════════════════════════════════════════════════════════════════════════
# withdrawal_paths-Objekte, Kohorten, Wertindex
# ═══════════════════════════════════════════════════════════════════════════

_dfnames(data) = data isa RFrame ? names(data) : something(_names(data), String[])
_dfcol(data, nm) = data isa RFrame ? data[nm] : _get(data, nm)

_as_matrix(x) = x isa RFrame ? reduce(hcat, [_dvec(c) for c in x.cols]) : x isa AbstractVector ? reshape(_dvec(x), :, 1) :
                x isa Number ? fill(Float64(x), 1, 1) : _mat(x)

"""
    withdrawal_cohorts(data; price = "value", inflation = nothing, years = 30, frequency = "year", step = "month",
                       wrap = false, cape = nothing, base_rate = nothing, inflation_type = "level",
                       periods = nothing)

Historische Entnahme-Kohorten bilden.

Erzeugt rollierende Start-Kohorten (wie Bengen 1994 und die Trinity-Studie) aus einer historischen Kursreihe:
Für jeden Startmonat bzw. jedes Startjahr entsteht ein Pfad über `years` Jahre. Eingabe ist ein Tabelle
(RFrame) mit Spalte `date` und einer Kursspalte (Niveau, keine Renditen) oder ein gespeichertes Ergebnis von
`simulation()`. Die Reihe wird auf Monatsenden verdichtet (letzter Wert je Kalendermonat, fehlende Werte
fortgeschrieben); die Monatsrenditen werden zur gewählten `frequency` aufmultipliziert. Die Daten müssen jeden
Kalendermonat zwischen erstem und letztem Datum enthalten (Tages-, Wochen- oder Monatsdaten); sonst, etwa bei
Jahresdaten, bricht die Funktion ab. Das Ergebnis geht direkt an `withdrawal_simulation()`,
`withdrawal_max_rate()` oder `withdrawal_perfect_rate()`.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date oder umwandelbar) und der Kursspalte `price` (ggf.
  auch Spalten für `inflation`, `cape`, `base_rate`), oder ein `SimLevResult`: dann wird dessen
  zeitgewichteter Wertindex `result_index()` verwendet, `price` ignoriert, und nur `nothing` oder ein
  Prozentsatz für `inflation` ist erlaubt (keine `cape`- oder `base_rate`-Spalten).
- `price`: Name der Kursspalte des Portfolios (Total-Return-Niveau, nach Kosten), z. B. eine Backcast-Reihe.
  Standard `"value"`.
- `inflation`: `nothing` (Standard; keine Inflation), Zahl = konstante Inflation in Prozent p. a. (2 = 2 % p.
  a., tagesgenau über 365.25 Tage je Jahr umgerechnet) oder Zeichenkette = Name einer Preisindex-Spalte
  (CPI-Niveau, z. B. HVPI) bzw. einer Ratenspalte (siehe `inflation_type`).
- `years`: Länge jeder Kohorte in Jahren (Standard 30; intern 12 x `years` Monate). Seit 1.6.4 eine ganze Zahl von 1 bis 100, auch bei `"quarter"` und `"month"` (vorher
  jede Zahl, die ganze Perioden ergab, z. B. 2.5).
- `periods`: Seit 1.6.5: Kohortenlänge in Perioden der gewählten `frequency` (ganze Zahl von 1 bis 100 x Perioden je
  Jahr) statt `years`; erlaubt Längen, die keine ganzen Jahre sind (z. B. 30 Monate). `years` muss dann beim Standard
  30 bleiben, sonst Fehler. `nothing` (Standard) = `years` gilt.
- `frequency`: Periodenlänge der Entnahme-Simulation: `"year"` (Standard), `"quarter"` oder `"month"`.
- `step`: Abstand der Kohortenstarts: `"month"` (Standard; jede Kohorte beginnt einen Monat später) oder
  `"year"` (alle 12 Monate).
- `wrap`: Logisch (Standard `false`). `true`: Kohorten über das Datenende hinaus durch Fortsetzung am
  Datenanfang verlängern (wie FI Calc, Option "loop"), so dass jeder Startzeitpunkt gemäß `step` eine Kohorte
  ergibt; `false`: nur Kohorten, die vollständig in den Daten liegen. Seit 1.7.0 ist eine Kohorte, die länger als
  die Daten ist, mit `wrap = true` ein Fehler.
- `cape`: Optional Name einer Spalte mit CAPE-Werten (für die Regel `"cape"` in `withdrawal_rule()`);
  verwendet wird der Wert zu Beginn jeder Periode.
  Seit 1.6.4 ohne NA: CAPE für jeden Tag angeben (vorher fortgeschrieben bzw. als fehlend gerechnet).
- `base_rate`: Optional Name einer Spalte mit dem Basiszins in Prozent (2.5 = 2,5 %) für die Vorabpauschale
  (Wert zu Beginn jeder Periode); sonst gilt `base_rate` aus `withdrawal_simulation()`.
  Seit 1.6.4 ohne NA: Basiszins für jeden Tag angeben, Jahre ohne Basiszins als 0.
- `inflation_type`: Behandlung einer Spalte in `inflation`: `"level"` (Reihe ist ein Preisindex-Niveau;
  Inflation = Verhältnis der Monatsendwerte) oder `"rate_pa"` (Reihe ist eine Inflationsrate in Prozent pro
  Jahr, 2 = 2 % p. a., nicht je Datenperiode, kein Anteil; je Zeile über die Kalendertage seit der Vorzeile
  aufgezinst, Π (1 + r/100)^Tage/365.25). Stammt `data` aus `bootstrap_data()` und ist die Spalte in
  `bootstrap_config()` ausdrücklich als `aux_type = "rate"` gekennzeichnet (Attribut `aux_type` des Tabelle
  (RFrame)), ergibt sich `"rate_pa"` daraus; `inflation_type` kann dann entfallen und muss, wenn angegeben,
  dazu passen (sonst Fehler). Ohne Attribut gilt `inflation_type` (Standard `"level"`, bisheriges Verhalten).
  Das Attribut geht bei Umformungen wie `transform()`, `merge()`, `cbind()` oder Speichern als CSV verloren;
  dann `inflation_type = "rate_pa"` angeben. Bei Zahl oder `nothing` in `inflation` ohne Wirkung.

# Eingaben
Seit 1.6.4 geprüft: `data` nur als Tabelle; `inflation` als Zahl endlich und > -100; genannte Spalten
(`price`, `inflation`, `cape`, `base_rate`) müssen in `data` stehen und Zahlen enthalten (kein Text, keine
Kategorie; eine Spalte nur aus NA gilt als Zahlenspalte); `wrap` nur TRUE oder FALSE.

# Rückgabe
Objekt der Klasse `withdrawal_paths` (Liste) mit `returns` (Matrix Perioden x Kohorten der
Brutto-Periodenrenditen), `inflation` (gleiche Form, Brutto-Inflation je Periode; ohne Inflation 1), `cape`
und `base_rate` (Matrizen der Werte zu Periodenbeginn oder `nothing`), `frequency`, `start_dates` (Datum des
Monatsendwerts, ab dem jede Kohorte läuft), `historical = true`, `wrap` und `source` (Name der Kursspalte).

# Beispiel
```julia
using SimLev, Dates, Random
dts = [Date(1990, 1, 1) + Month(k) for k in 0:359]
d = RFrame("date" => dts, "depot" => 100 .* cumprod(exp.(0.005 .+ 0.04 .* randn(MersenneTwister(1), 360))))
coh = withdrawal_cohorts(d; price = "depot", inflation = 2, years = 20, step = "year")
ws = withdrawal_simulation(coh, withdrawal_rule("constant"; rate = 4))
println(size(coh["returns"]))
```
"""
function withdrawal_cohorts(data; price = "value", inflation = nothing, years = 30, frequency = nothing, step = nothing,
                            wrap = false, cape = nothing, base_rate = nothing, inflation_type = _MISSING, periods = nothing)
    fn = "withdrawal_cohorts"
    it_given = inflation_type !== _MISSING
    frequency = _e3_match_arg(frequency, ("year", "quarter", "month"), fn, "frequency")
    step = _e3_match_arg(step, ("month", "year"), fn, "step")
    inflation_type = _e3_match_arg(it_given ? inflation_type : nothing, ("level", "rate_pa"), fn, "inflation_type")
    wrap = chk_bool1(wrap, fn, "wrap")
    # Länge 1 wie Einzelwert; ein Faktor bleibt Faktor (Meldung e3.faktor unten)
    inflation = inflation isa SimLev.RFmt.RFactor ? inflation : chk_scalar(inflation)
    years = chk_scalar(years)
    if _is_result(data)
        if inflation isa AbstractString || cape !== nothing || base_rate !== nothing
            SimLev.chk_stop("rs.ergebnis_zusatz", fn)
        end
        data = result_index(data)
        price = "value"
    end
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Namen, Inflation als Zahl > -100 oder Spaltenname,
    # genannte Spalten vorhanden und numerisch
    chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    for (a, v) in (("price", price), ("inflation", inflation), ("cape", cape), ("base_rate", base_rate))
        SimLev.chk_nofactor(v, fn, a)
    end
    price = chk_name1(price, fn, "price")
    if inflation isa AbstractString || (inflation isa AbstractVector && !isempty(inflation) && all(v -> v isa AbstractString, inflation))
        chk_name1(inflation, fn, "inflation")
    elseif inflation !== nothing && _numvec(inflation) !== nothing
        chk_num1(inflation, fn, "inflation"; lo = -100, lo_open = true)
    elseif inflation !== nothing
        chk_stop("zahl_oder_spalte", fn, "inflation")
    end
    cape = chk_name1(cape, fn, "cape"; null_ok = true)
    base_rate = chk_name1(base_rate, fn, "base_rate"; null_ok = true)
    nms = _dfnames(data)
    ("date" in nms && price in nms) || SimLev.chk_stop("rs.date_kurs", fn)
    xcols = String[c for c in (inflation isa AbstractString ? inflation : nothing, cape, base_rate) if c !== nothing]
    SimLev.chk_cols(data, xcols, fn)
    _e3_datecol(data, fn)
    for k in vcat(String(price), xcols)
        _e3_numcol(_dfcol(data, k), k, fn)
    end
    # seit 1.6.4 CAPE und Basiszins ohne NA
    cape === nothing || SimLev.chk_col_nona(data, cape, fn, chk_msg("hinweis.cape"))
    base_rate === nothing || SimLev.chk_col_nona(data, base_rate, fn, chk_msg("hinweis.basiszins"))
    at = data isa RFrame ? get(SimLev.attrs(data), "aux_type", nothing) : nothing
    attr_rate = inflation isa AbstractString && at !== nothing && _aux_type_of(at, inflation) == "rate"
    if attr_rate && it_given && inflation_type != "rate_pa"
        _stop(chk_msg("m.withdrawal_cohorts", inflation))
    end
    infl_rate = inflation isa AbstractString && (attr_rate || inflation_type == "rate_pa")
    dd = _todate(_dfcol(data, "date"), "withdrawal_cohorts: data\$date")
    any(d -> d === missing, dd) && chk_stop("spalte_na", fn, "date", "")   # seit 1.6.4 (R bisher Rohfehler)
    o = sortperm(_days.(dd); alg = MergeSort)
    # seit 1.6.7 Lückenregel: Zeilen vor dem ersten Kurs (und dem ersten Wert einer Inflationsspalte) entfallen mit
    # Hinweis (bis 1.6.6 rückwärts gefüllt; R withdrawal_cohorts)
    ok0 = .!isnan.(_as_numeric_col(_dfcol(data, String(price)))[o])
    inflation isa AbstractString && (ok0 .&= .!isnan.(_as_numeric_col(_dfcol(data, inflation))[o]))
    f0 = findfirst(ok0)
    if f0 !== nothing && f0 > 1
        B._message(chk_msg("kal.wd_vor", fn, f0 - 1, SimLev.fmt_date(Int(_days(dd[o[f0]])))))
        o = o[f0:end]
    end
    dates = dd[o]
    col(name) = _as_numeric_col(_dfcol(data, name))[o]
    # seit 1.6.7 im Kern (sl_wd_monthly, core/slc_wd.cpp): Monatsenden (letzter Wert je Kalendermonat, fehlende Werte
    # fortgeschrieben), Prüfungen als Codes (Monatslücke, seit 1.6.5 Kurs- und Indexniveau endlich und > 0, Monatsfaktor
    # der Rate), Preisindex und Monatsquotienten; die Meldungen stehen hier
    im = inflation === nothing ? 0 : infl_rate ? 2 : inflation isa AbstractString ? 1 : 3
    ends, mret, minf, mcape, mbrate, code, bad, jd = SimLev.SLib.wd_monthly(Float64[_days(x) for x in dates],
        _dvec(col(price)), im, inflation isa AbstractString ? _dvec(col(inflation)) : nothing,
        im == 3 ? Float64(_f1(inflation)) : 0.0, cape === nothing ? nothing : _dvec(col(cape)),
        base_rate === nothing ? nothing : _dvec(col(base_rate)))
    mdates = dates[ends]
    if code == 1
        _stop(chk_msg("m.withdrawal_cohorts_2", string(mdates[bad]), string(mdates[bad+1]), jd ? " (Jahresdaten? Dann Jahresrenditen als Matrix Jahre x Kohorten an withdrawal_simulation() übergeben)" : ""))
    end
    (code == 2 || code == 3) && SimLev.chk_stop("b1.niveau", fn, code == 2 ? price : inflation, string(mdates[bad]))
    code == 4 && SimLev.chk_stop("rs.rate_monat", fn, inflation)
    ppy = _wd_ppy(frequency)
    mpp = 12 ÷ ppy
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (bis 1.6.3
    # jede Zahl > 0, die ganze Perioden ergab, z. B. 2.5 bei Monaten)
    years = SimLev.chk_jahre(years, fn, "years")
    # seit 1.6.5: Kohortenlänge wahlweise in Perioden von frequency (periods; years dann nur 30)
    periods = _chk_periods(years, periods, fn; ppy = ppy)
    len_m = periods === nothing ? Int(_round0(Float64(years) * 12)) : Int(_f1(periods)) * mpp
    # seit 1.6.7: mit wrap keine Kohorte, die länger als die Daten ist (sie liefe mehrfach durch dieselben Renditen)
    (Bool(wrap) && len_m > length(mret)) && SimLev.chk_stop("b9.wrap_lang", fn, len_m, length(mret))
    # seit 1.6.7 im Kern (sl_wd_cohorts): Starts je Monat bzw. alle 12 Monate (ohne wrap nur vollständige), Monate je
    # Kohorte modulo nm, Produkt je Periode, CAPE und Basiszins zu Periodenbeginn
    starts, Rm, Im, Cm, Bm = SimLev.SLib.wd_cohorts(mret, minf, mcape, mbrate, len_m, mpp, step == "year", Bool(wrap))
    # seit 1.6.4 ohne volle Monatsrendite die Meldung (bis dahin "wrong sign in 'by' argument")
    isempty(starts) && SimLev.chk_stop("rs.kohorte_kurz", fn)
    return RList("returns" => Rm, "inflation" => Im, "cape" => Cm,
                 "base_rate" => Bm, "frequency" => frequency, "start_dates" => mdates[starts],
                 "historical" => true, "wrap" => Bool(wrap), "source" => price; class = "withdrawal_paths")
end

_report_items(rep) = rep === nothing ? Any[] : rep isa AbstractDict ? collect(values(rep)) : rep isa NamedTuple ? collect(values(rep)) :
                     rep isa AbstractVector ? collect(rep) : Any[]

"""
    result_index(x; base = 100)

Zeitgewichteter Wertindex eines Simulationsergebnisses.

Bildet aus einem `SimLevResult` den um Ein- und Auszahlungen bereinigten Wertindex (Basis der TTWROR). Damit
lässt sich jedes gespeicherte Ergebnis von `simulation()` als Renditequelle für `withdrawal_simulation()`
verwenden. Verwendet wird der von `simulation()` gespeicherte Index `twr_index`: an Tagen ohne Zahlung I_t =
I_t-1 W_t / W_t-1; an Tagen mit Zahlung wird der Vortagesbestand zum Schlusskurs vor der Zahlung bewertet
(siehe `simulation()`, Abschnitt Kennzahlen), sodass die Zahlung die Rendite nicht verzerrt. W_t ist der
Depotwert. Für ältere Ergebnisse ohne `twr_index` gilt I_t = I_t-1 (W_t - F_t) / W_t-1 mit F_t = Summe der
Ein- und Auszahlungen aller Assets am Tag t; nicht endliche Tagesfaktoren (z. B. bei Depotwert 0) werden dabei
als 1 gesetzt.

# Argumente
- `x`: Objekt der Klasse `SimLevResult` (Ergebnis von `simulation()`).
- `base`: Startwert des Index (einzelne endliche Zahl > 0, Standard 100).

# Eingaben
Seit 1.6.4 geprüft: `base` ist eine einzelne endliche Zahl > 0.

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Simulationstag und den Spalten `date` (Date), `value` (Index, beginnt bei
`base`), `worth` (Depotwert) und `flows` (Summe der Ein-/Auszahlungen je Tag, Geldbetrag).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 400
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["ETF"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
res = simulation(d, create_strategy(ETF = asset_config("etf")); dca = dca_plan(100, 1))
println(result_index(res))
```
"""
function result_index(x; base = 100)
    x = SimLev.as_rframe(x)
    _is_result(x) || SimLev.chk_stop("klasse", "result_index", "x", "simulation()")
    base = chk_num1(base, "result_index", "base"; lo = 0, lo_open = true)   # Startwert des Index (seit 1.6.4 geprüft)
    w = _dvec(_get(x, "worth")); n = length(w)
    # seit 1.6.5: ein Tag mit mehreren Assets ergibt die Summe der Zahlungen (bis 1.6.4 Rohfehler)
    fls = Vector{Float64}[_dvec(_get(a, "flows")) for a in _report_items(_get(x, "report"))]
    twr = _get(x, "twr_index")
    tw = twr !== nothing && _len(twr) == n ? _dvec(twr) : Float64[]
    # seit 1.6.7 im Kern (research_vec op 37): Summe der Zahlungen je Tag (long double wie R), Index der Engine bzw. bei
    # älteren Ergebnissen ohne twr_index Zahlung zum Tagesende, base * Index
    F = isempty(fls) ? Float64[] : reduce(vcat, fls)
    o = SimLev.SignalsCore.research_vec(37, vcat(w, F, tw), Float64[n, length(fls), length(tw), 0, Float64(base)], 2n)
    idx = o[1:n]; fl = o[n+1:2n]
    dts = _get(x, "dates")
    dts = eltype(dts) <: Integer ? [Date(1970, 1, 1) + Day(d) for d in dts] : _todate(dts, "dates")
    return RFrame("date" => dts, "value" => idx, "worth" => w, "flows" => fl)
end

"Periodenenden als Jahrestage ab Startdatum (1-basierte Zeilen), R: `.anniv_ends` (seit 1.6.7 im Kern `sl_kal_anniv_ends`)."
function _anniv_ends(dates, frequency, who = nothing)
    # seit 1.6.7 mit who: Abbruch, wenn Zeilen gröber als frequency sind (Ziele fallen auf dieselbe Zeile; bis 1.6.6
    # still zusammengelegt)
    e, nz = SimLev.SLib.kal_anniv_ends(Float64[_days(x) for x in _todate(dates, "dates")],
                                       frequency == "year" ? 12 : frequency == "quarter" ? 3 : 1; zus = true)
    (who !== nothing && nz > 0) && SimLev.chk_stop("kal.pfad_grob", who, frequency, nz)
    return e
end

function _aux_kind(cfg, inflation, it_given, inflation_type)
    sets = _cfg_list(cfg, "aux_type_set")
    (!(inflation isa AbstractString) || !(inflation in sets)) && return nothing
    k = _aux_type_of(_get(cfg, "aux_type"), inflation)
    it = k == "level" ? "level" : "rate_pa"
    if it_given && inflation_type != it
        SimLev.chk_stop("rs.infl_typ", "withdrawal_paths", inflation, k, it)
    end
    return k
end

function _is_result_list(x)
    (x isa RList || x isa RFrame) && return false
    # seit 1.6.5: auch ein Tupel von Ergebnissen (wie Python)
    vals = x isa AbstractDict || x isa NamedTuple ? collect(values(x)) : x isa Union{AbstractVector,Tuple} ? collect(x) : nothing
    vals === nothing && return false
    return !isempty(vals) && all(_is_result, vals)
end

# `vapply(X, f, numeric(L))` als Matrix L x length(X) (R: `vmat` in `withdrawal_paths`); seit 1.6.4 auch bei L = 1
# eine Zeile (bis 1.6.3 wie `as.matrix` eine Spalte, Pfade und Perioden vertauscht)
_vapply_mat(vecs, L) = L == 1 ? reshape(Float64[v[1] for v in vecs], 1, :) :
                       (isempty(vecs) ? zeros(L, 0) : reduce(hcat, [_dvec(v) for v in vecs]))

"""
    withdrawal_paths(x; column = nothing, strategy = nothing, inflation = nothing, inflation_type = "level",
                     frequency = "year", dates = nothing, start = "2000-01-01", cape = nothing)

Pfade in Perioden-Renditen für Entnahmen umwandeln.

Wandelt fertige Simulationen in die Periodenmatrizen von `withdrawal_simulation()` um, damit sich eine
Entnahmephase auf bereits gerechnete Pfade setzen lässt. Perioden beginnen am Startdatum der Pfade und enden
an den Jahrestagen (bzw. Quartals- oder Monatstagen) danach, je vom Startdatum gezählt und auf das Monatsende
begrenzt (Start 31.01.: 29.02., 31.03., 30.04. ...); eine unvollständige letzte Periode entfällt.

# Argumente
- `x`: `SimLevBootstrapStudy`, Liste von `SimLevResult` oder `bootstrap_result` (siehe oben).
- `column`: Nur bei `bootstrap_result` (dort Pflicht): Name der Kursspalte im Pfad (Index oder Hebelprodukt).
- `strategy`: Nur bei `SimLevBootstrapStudy`: Strategiename. `nothing` (Standard) = erste gespeicherte
  Strategie.
- `inflation`: `nothing` (Standard; keine Inflation, Faktor 1), Zahl = konstante Inflation in Prozent p. a. (2
  = 2 % p. a., über die Kalendertage der Perioden umgerechnet) oder Zeichenkette = Name einer Zusatzreihe: bei
  `bootstrap_result` eine Spalte der Pfade (aus `aux` in `bootstrap_config()`; Behandlung nach `aux_type` bzw.
  `inflation_type`), bei Studien eine mit `keep_aux` gespeicherte Reihe (deren gespeicherte Periodenfaktoren
  werden direkt als Brutto-Inflation verwendet; nicht endliche Faktoren oder Werte <= 0 sind ein Fehler). Eine
  Reihe mit `aux_type = "rate"` gilt dabei immer als Inflationsrate in Prozent pro Jahr (2 = 2 % p. a.; nicht
  je Datenperiode, kein Anteil), je Pfadzeile über die Kalendertage aufgezinst, Π (1 + r/100)^Tage/365.25. Bei
  Ergebnislisten nur `nothing` oder eine Zahl.
- `inflation_type`: Behandlung einer Zusatzreihe in `inflation`: `"level"` (Reihe ist ein Preisindex-Niveau;
  Inflation = Verhältnis des kumulierten Niveaus an den Periodenenden, d. h. die historischen
  Zeilenverhältnisse der gezogenen Zeilen) oder `"rate_pa"` (Reihe ist eine Inflationsrate in Prozent pro
  Jahr, 2 = 2 % p. a., nicht je Datenperiode, kein Anteil; je Pfadzeile über die Kalendertage aufgezinst, Π (1
  + r/100)^Tage/365.25). Ist die Art der Reihe in `bootstrap_config()` mit `aux_type` ausdrücklich angegeben,
  ergibt sich die Behandlung daraus (`"level"` bzw. `"rate"` -> `"rate_pa"`); `inflation_type` kann dann
  entfallen und muss, wenn angegeben, dazu passen (sonst Fehler). Ohne Angabe in `aux_type` gilt das bisherige
  Verhalten: bei `bootstrap_result` entscheidet `inflation_type` (Standard `"level"`; verwendet wird die
  Niveau-Variante im Pfad, Attribut `aux_level` aus `bootstrap()`); bei Studien werden die mit `keep_aux`
  gespeicherten Faktoren (Niveau-Variante) unverändert verwendet, ein ausdrückliches `inflation_type =
  "rate_pa"` ist dort ein Fehler (die Rate lässt sich aus den gespeicherten Faktoren nicht gewinnen; `aux_type
  = [<Name> = "rate"]` angeben und die Studie neu rechnen).
- `frequency`: Periodenlänge: `"year"` (Standard), `"quarter"` oder `"month"`. Bei Studien gilt stattdessen
  die gespeicherte Frequenz.
- `dates`, `start`: Nur bei `bootstrap_result`: Kalender der Pfadzeilen. `dates` = Date-Vektor (oder in Date
  umwandelbar) mit genau einem Datum je Pfadzeile, streng aufsteigend; `nothing` (Standard) = seit 1.7.0 eine
  Pfadzeile je Handelstag im Kalender der Daten ab `start` (Standard `"2000-01-01"`; ohne Datum der Daten Montag bis
  Freitag; bis 1.6.6 Kalendertage), mit Hinweis; siehe `bootstrap_data()`. Liegen die Zeilen weiter auseinander als
  `frequency`, bricht die Funktion seit 1.7.0 ab (bis 1.6.6 still zusammengelegt).
- `cape`: Nur bei `bootstrap_result`: optional Name einer Pfadspalte mit CAPE-Werten (Wert zu Periodenbeginn)
  für die Regel `"cape"`.

# Eingaben
Seit 1.6.4 geprüft: `start` ist ein einzelnes Datum (Datum oder Text `"JJJJ-MM-TT"`, keine Zahl); `inflation`
als Zahl > -100; `cape` muss eine Spalte der Pfade sein; Namen sind einzelne, nicht leere Texte.

# Rückgabe
Objekt der Klasse `withdrawal_paths` (Liste) mit `returns` (Matrix Perioden x Pfade der
Brutto-Periodenrenditen), `inflation` (gleiche Form, Brutto-Inflation je Periode), `cape` (Matrix oder
`nothing`), `base_rate = nothing`, `frequency`, `start_dates = nothing`, `historical = false`, `weights`
(Pfadgewichte oder `nothing`) und `source` (Spaltenname, `"study:"` mit angehängtem Strategienamen oder
`"results"`).

# Details
Akzeptierte Eingaben `x`:

- `SimLevBootstrapStudy`: Ergebnis von `bootstrap_study()`, das mit `keep_returns = "year"`, `"quarter"` oder
  `"month"` gerechnet wurde. Verwendet die gespeicherten zeitgewichteten Periodenrenditen der Strategie
  `strategy` und deren Frequenz (`frequency` wird ignoriert); Pfade mit fehlenden Werten entfallen; die
  Pfadgewichte der Studie werden übernommen.
- Liste von `SimLevResult`: z. B. gespeicherte Läufe von `simulation()` auf Bootstrap-Pfaden; je Element ein
  Pfad über dessen zeitgewichteten Wertindex (`result_index()`). Alle Ergebnisse müssen gleich viele Tage
  haben; der Kalender des ersten Ergebnisses gilt.
- `bootstrap_result`: Ergebnis von `bootstrap()`; `column` wählt die Kursspalte der Pfade, die Pfadgewichte
  werden übernommen.

Ein einzelnes `SimLevResult` wird hier nicht angenommen (dafür `withdrawal_cohorts()`). Bereits fertige
`withdrawal_paths` (aus `withdrawal_cohorts()` oder `bootstrap_pooled()`) und Renditematrizen werden direkt an
`withdrawal_simulation()` übergeben; `withdrawal_simulation()` ruft diese Funktion für Studien und
Ergebnislisten auch selbst auf.

# Beispiel
```julia
using SimLev, Random
d = RFrame("us" => 1 .+ 3e-4 .+ 0.01 .* randn(MersenneTwister(2), 1500), "infl" => fill(2.0, 1500))
cfg = bootstrap_config((us = "us",); aux = (infl = "infl",))
b = bootstrap(d, cfg; method = "stationary", n = 20, params = (L = 50,), path_length = 3653, seed = 1, progress = false)
wp = withdrawal_paths(b; column = "us", inflation = "infl", inflation_type = "rate_pa")
println(size(wp["returns"]))   # 10 Jahre x 20 Pfade
```
"""
function withdrawal_paths(x; column = nothing, strategy = nothing, inflation = nothing, inflation_type = _MISSING,
                          frequency = nothing, dates = nothing, start = "2000-01-01", cape = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    x = SimLev.as_rframe(x)
    fn = "withdrawal_paths"
    it_given = inflation_type !== _MISSING
    frequency = _e3_match_arg(frequency, ("year", "quarter", "month"), fn, "frequency")
    inflation_type = _e3_match_arg(it_given ? inflation_type : nothing, ("level", "rate_pa"), fn, "inflation_type")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Namen, Startdatum (Date oder "JJJJ-MM-TT"); Länge 1 wie
    # Einzelwert
    for (a, v) in (("column", column), ("strategy", strategy), ("cape", cape), ("inflation", inflation), ("start", start),
                   ("dates", dates))
        SimLev.chk_nofactor(v, fn, a)
    end
    column = chk_name1(column, fn, "column"; null_ok = true)
    strategy = chk_name1(strategy, fn, "strategy"; null_ok = true)
    cape = chk_name1(cape, fn, "cape"; null_ok = true)
    start = chk_date1(start, fn, "start")
    inflation = chk_scalar(inflation)
    if inflation !== nothing
        okv = (inflation isa AbstractString && !isempty(inflation)) || (_isnum(inflation) && isfinite(Float64(inflation)))
        okv || SimLev.chk_stop("ut2.inflation_pfade", "withdrawal_paths")
        inflation isa AbstractString || chk_num1(inflation, fn, "inflation"; lo = -100, lo_open = true)
    end
    function infl_from(n_per, n_paths, ends_dates)
        inflation === nothing && return ones(n_per, n_paths)
        inflation isa AbstractString && return nothing
        # seit 1.6.7 im Kern (sl_wd_infl_const): (1 + inflation / 100)^(Tage der Periode / 365.25)
        f = SimLev.SLib.wd_infl_const(Float64[x isa Real ? Float64(x) : Float64(_days(x)) for x in ends_dates], inflation)
        return reshape(Float64[f[(i-1)%length(f)+1] for i in 1:n_per*n_paths], n_per, n_paths)
    end
    mk(R, I, C, w, src, freq) = RList("returns" => _as_matrix(R), "inflation" => _as_matrix(I),
                                      "cape" => C === nothing ? nothing : _as_matrix(C), "base_rate" => nothing,
                                      "frequency" => freq, "start_dates" => nothing, "historical" => false,
                                      "weights" => w, "source" => src; class = "withdrawal_paths")
    # 1) Gespeicherte Bootstrap-Studie
    if _is_study(x)
        rets = _get(x, "returns")
        rets === nothing && SimLev.chk_stop("rs.studie_renditen", fn)
        rn = collect(String, keys(rets))
        strategy = strategy === nothing ? rn[1] : strategy
        strategy in rn || SimLev.chk_stop("rs.strategie", fn, strategy, join(rn, ", "))
        freq = x["returns_frequency"]
        R = _mat(rets[strategy])
        ok = Bool[!any(isnan, view(R, :, j)) for j in 1:size(R, 2)]
        if inflation isa AbstractString
            ar = _get(x, "aux_returns")
            (ar === nothing || _get(ar, inflation) === nothing) && SimLev.chk_stop("rs.aux_gespeichert", fn, inflation)
            kind = _aux_kind(x["config"], inflation, it_given, inflation_type)
            if kind === nothing && it_given && inflation_type == "rate_pa"
                _stop(chk_msg("m.mk", inflation, inflation))
            end
            I0 = _mat(ar[inflation])
            r = vec(I0[:, ok])
            bad = .!isfinite.(r) .| (r .<= 0)
            if any(bad)
                _stop(chk_msg(kind == "rate" ? "m.aux_rate_faktoren" : "m.aux_niveau", inflation))
            end
            I = I0
        else
            I = infl_from(size(R, 1), size(R, 2), x["returns_dates"])
        end
        w = _get(x, "path_weights")
        return mk(R[:, ok], I[:, ok], nothing, w === nothing ? nothing : _dvec(w)[ok], "study:" * strategy, freq)
    end
    # 2) Liste von simulation()-Ergebnissen
    if !_is_boot_result(x) && _is_result_list(x)
        inflation isa AbstractString && SimLev.chk_stop("rs.liste_infl", fn)
        lst = x isa AbstractDict || x isa NamedTuple ? collect(values(x)) : collect(x)
        idx = [result_index(r) for r in lst]
        ends = _anniv_ends(idx[1]["date"], frequency, fn)
        length(ends) < 2 && SimLev.chk_stop("rs.ergebnisse_kurz", fn)
        vecs = Vector{Float64}[]
        for d in idx
            SimLev.nrow(d) != SimLev.nrow(idx[1]) && SimLev.chk_stop("rs.ergebnisse_laenge", fn)
            push!(vecs, SimLev.SLib.wd_path_periods(nothing, Int64.(ends), 0, _dvec(d["value"]))[1])
        end
        R = _vapply_mat(vecs, length(ends) - 1)
        return mk(R, infl_from(size(R, 1), size(R, 2), idx[1]["date"][ends]), nothing, nothing, "results", frequency)
    end
    # 3) bootstrap()-Pfade
    _is_boot_result(x) || SimLev.chk_stop("ut2.pfade_x", "withdrawal_paths")
    column === nothing && SimLev.chk_stop("ut2.pfade_column", "withdrawal_paths")
    P1 = x["paths"][1]
    cn = something(B._colnames(P1), String[])
    column in cn || SimLev.chk_stop("rs.spalte_pfad", fn, column, join(cn, ", "))
    cape === nothing || cape in cn || chk_stop("e3.pfadspalte", fn, cape, "cape", join(cn, ", "))
    nr = B._nrow(P1)
    if dates === nothing
        # seit 1.6.7 Tage der Pfadzeilen aus dem Kern (sl_kal_pfadtage: eine Pfadzeile = ein Handelstag im Kalender der
        # Daten, sonst Montag bis Freitag; bis 1.6.6 Kalendertage ab start)
        day = Float64[_days(d) for d in B._seq_dates(start, nr, B._get(x, "calendar"), fn)]
    else
        dates = _todate(dates, "dates")
        # seit 1.6.7 wie R und Python zuerst die Länge, dann fehlende Daten und Reihenfolge (bis 1.6.6 bei fehlendem
        # Datum und falscher Länge die Meldung ut2.dates_streng)
        length(dates) != nr && SimLev.chk_stop("rs.dates_pfade", fn, length(dates), nr)
        any(d -> d === missing, dates) && SimLev.chk_stop("ut2.dates_streng", "withdrawal_paths")   # bisher MethodError
        dv = _days.(dates)
        any(diff(dv) .<= 0) && SimLev.chk_stop("ut2.dates_streng", "withdrawal_paths")
        day = Float64.(dv)
    end
    ends, nz = SimLev.SLib.kal_anniv_ends(day, frequency == "year" ? 12 : frequency == "quarter" ? 3 : 1; zus = true)
    ends = Int64.(ends)
    nz > 0 && SimLev.chk_stop("kal.pfad_grob", fn, frequency, nz)
    length(ends) < 2 && SimLev.chk_stop("rs.pfade_kurz", fn)
    # seit 1.6.7 im Kern (sl_wd_path_periods): Quotient an den Periodenenden (0), Rate p. a. als Niveau über die
    # Kalendertage (1), Wert zu Periodenbeginn (2); bad = ein Wert nicht endlich oder <= 0
    per(v, mode = 0) = SimLev.SLib.wd_path_periods(day, ends, mode, _dvec(v))
    pcol(P, c) = P isa RFrame ? _dvec(P[c]) : _pcol_mat(P, c)
    n_per = length(ends) - 1
    R = _vapply_mat([per(pcol(P, column))[1] for P in x["paths"]], n_per)
    I = infl_from(size(R, 1), size(R, 2), day[ends])
    if I === nothing
        inflation in cn || SimLev.chk_stop("rs.aux_pfad", fn, inflation, join(cn, ", "))
        kind = _aux_kind(_get(x, "config", RList()), inflation, it_given, inflation_type)
        kind === nothing || (inflation_type = kind == "level" ? "level" : "rate_pa")
        vecs = Vector{Float64}[]
        for P in x["paths"]
            if inflation_type == "rate_pa"
                r, bad = per(pcol(P, inflation), 1)
                bad && SimLev.chk_stop("rs.rate_periode", fn, inflation)
                push!(vecs, r)
                continue
            end
            lv = P isa NamedMat ? get(P.attrs, "aux_level", nothing) : P isa RFrame ? get(SimLev.attrs(P), "aux_level", nothing) : nothing
            v = if kind == "level"
                pcol(P, inflation)
            elseif lv !== nothing && inflation in something(B._colnames(lv), String[])
                pcol(lv, inflation)
            elseif _get(x, "method") in ("wild", "reset")
                pcol(P, inflation)
            else
                _stop(chk_msg("m.per", inflation, _get(x, "method")))
            end
            r, bad = per(v)
            bad && SimLev.chk_stop("rs.niveau", fn, inflation)
            push!(vecs, r)
        end
        I = _vapply_mat(vecs, n_per)
    end
    C = nothing
    if cape !== nothing
        cv = [per(pcol(P, cape), 2)[1] for P in x["paths"]]
        C = _vapply_mat(cv, n_per)   # seit 1.6.4 auch bei einer Periode Perioden x Pfade
    end
    return mk(R, I, C, _get(x, "weights"), column, frequency)
end

# ═══════════════════════════════════════════════════════════════════════════
# Perfect Withdrawal Rate
# ═══════════════════════════════════════════════════════════════════════════

"""Spalte `c` eines Pfads (NamedMat/Matrix) als Vektor; seit 1.6.3 bei `NamedMat{Float64}` ohne Kopie der ganzen
Matrix (bis 1.6.2 `_mat(P)[:, j]`, gleiche Werte)."""
function _pcol_mat(P, c)
    j = findfirst(==(c), B._colnames(P))
    (P isa NamedMat{Float64} && j !== nothing) && return P.data[:, j]
    return _mat(P)[:, j]
end

# Randformen von withdrawal_paths-Objekten (seit 1.6.7): Tabelle wie as.matrix, Feld mit mehr als zwei Dimensionen
_wpr_mat(x) = _mat(x isa RFrame ? _as_matrix(x) : x)
_wpr_feld(x) = x isa AbstractArray && ndims(x) > 2
_wpr_dim(x, M) = _wpr_feld(x) ? (size(x, 1), size(x, 2)) : size(M)

"Reale Jahresrenditen aus Perioden-Matrizen (R: `.annual_real`)."
function _annual_real(wp)
    ppy = _wd_ppy(_get(wp, "frequency"))
    Rx = _get(wp, "returns"); Ix = _get(wp, "inflation")
    R = _wpr_mat(Rx); I = _wpr_mat(Ix)
    # seit 1.6.7 im Kern (op 57 Art 14): Quotienten je Periode und Produkt je Jahr (wie wd_annual_prod). Renditen und
    # Inflation gleicher Form (bis 1.6.6 rechnete Julia mit Ausdehnung der Achsen, R mit Wiederverwendung); immer
    # Jahre x Pfade (seit 1.6.4). Randformen seit 1.6.7 in allen Sprachen gleich: Tabellen wie Matrizen (bis 1.6.6
    # abgelehnt), Felder mit mehr als zwei Dimensionen mit der Meldung von withdrawal_perfect_rate() (bis 1.6.6 als ein
    # Pfad gelesen); Zeilen und Spalten wie R NROW/NCOL
    dR = _wpr_dim(Rx, R); dI = _wpr_dim(Ix, I)
    dR != dI && SimLev.chk_stop("rs.infl_passt", "withdrawal_perfect_rate", dI[1], dI[2], dR[1], dR[2])
    (_wpr_feld(Rx) || _wpr_feld(Ix)) && _stop(chk_msg("m.wpr_matrix"))
    nr, nc = size(R)
    ny = ppy == 1 ? nr : nr ÷ ppy
    return reshape(_wd_rv(14, vcat(vec(R), vec(I)), [nr, nc, ppy], ny * nc), ny, nc)
end

"""
    withdrawal_perfect_rate(real_returns; legacy = 0)

Perfect Withdrawal Rate (PWR) je Pfad in Prozent.

Exakte konstante reale Entnahmerate, die ein Depot bei gegebener Renditefolge genau aufbraucht bzw. das
Zielvermögen hinterlässt (Suarez, Suarez & Walz 2015; Entnahme jeweils zu Jahresbeginn): PWR = (R_n - K_E/K_S)
· S_n, R_n = Π (1+r_i), S_n = 1 / Σ_i=1^n Π_j=i^n (1 + r_j)

# Argumente
- `real_returns`: Numerische Matrix (Jahre x Pfade) realer Brutto-Jahresrenditen (z. B. 1.05 = +5 % real; ein
  Vektor gilt als ein Pfad) oder ein `withdrawal_paths`-Objekt: dann werden `returns / inflation` je Periode
  zu Jahren aufmultipliziert (ein unvollständiges letztes Jahr entfällt).
- `legacy`: Reales Zielvermögen am Ende als Anteil des Startvermögens (K_E / K_S; 0 = aufbrauchen (Standard),
  0.5 = 50 % erhalten; >= 0). Renditen müssen Brutto-Renditen sein (1.05, nicht 0.05); eine Matrix mit Median
  unter 0.5, negativen oder nicht endlichen Werten ist ein Fehler.

# Rückgabe
Numerischer Vektor der PWR je Pfad in Prozent des Startvermögens (4 = 4 % je Jahr).
Randfälle: Die PWR ist negativ, wenn das Zielvermögen nur mit Einzahlungen erreichbar wäre (z. B. legacy 0,5 und
Totalverlust im 2. von 5 Jahren; Hinweis); bei legacy = 0 hat die Rendite des letzten Jahres keinen Einfluss (das
Depot ist zu dessen Beginn aufgebraucht). Ist Produkt oder Summe der Renditen nicht als Zahl darstellbar (Überlauf),
ist die PWR NA (Hinweis).

# Details
Die PWR hängt nur von der realen Renditefolge ab (keine Steuern, Verkaufskosten oder weiteren Einkommen).

# Beispiel
```julia
using SimLev, Random
R = exp.(0.03 .+ 0.12 .* randn(MersenneTwister(1), 30, 5))   # 30 Jahre, 5 Pfade, real
println(withdrawal_perfect_rate(R))
```
"""
function withdrawal_perfect_rate(real_returns; legacy = 0)
    _is_wp(real_returns) && (real_returns = _annual_real(real_returns))
    R = try
        # RFrame aus Zahlenspalten wie R as.matrix(data.frame) (bisher abgelehnt)
        (_numvec(real_returns) === nothing && !(real_returns isa RFrame && _e3_numarray(real_returns))) ? nothing : _as_matrix(real_returns)
    catch
        nothing
    end
    msg_a = chk_msg("m.wpr_matrix")
    # Liste aus Matrizen (R list(m)) bzw. Feld mit mehr als zwei Dimensionen ist keine Matrix (seit 1.6.4, wie R)
    (R === nothing || isempty(R) || (real_returns isa AbstractArray && ndims(real_returns) > 2) ||
     (real_returns isa AbstractVector && any(e -> e isa AbstractArray, real_returns))) && _stop(msg_a)
    lv = _numvec(legacy)
    lg_ok = lv !== nothing && length(lv) == 1 && isfinite(lv[1]) && lv[1] >= 0
    # Prüfungen (nicht endlich, Median, negativ) und PWR je Spalte im Kern (core/withdrawal_core_impl.h, wd_pwr)
    out, st, _ = _wcore().wd_pwr(R, lg_ok ? Float64(lv[1]) : 0.0)
    st == 1 && _stop(msg_a)
    if st == 2
        _stop(chk_msg("m.withdrawal_perfect_rate", _fmt1(_median(vec(R)); digits = 4)))
    end
    st == 3 && _stop(chk_msg("b1.m_withdrawal_perfect_rate"))
    if !lg_ok
        chk_stop("e.legacy_anteil")   # seit 1.6.5 aus der Tabelle
    end
    # seit 1.6.5: Totalverlust im letzten Jahr mit legacy > 0: PWR NA mit Hinweis
    na_ = 0
    if Float64(lv[1]) > 0
        na_ = count(==(0.0), R[size(R, 1), :])
        na_ > 0 && _message(SimLev.chk_msg("b1.pwr_legacy", "withdrawal_perfect_rate", na_))
    end
    # seit 1.6.7: negative PWR (Ziel nur mit Einzahlungen erreichbar) und Überlauf (NA) mit Hinweis
    neg_ = count(v -> !isnan(v) && v < 0, out)
    neg_ > 0 && _message(SimLev.chk_msg("b9.pwr_negativ", "withdrawal_perfect_rate", neg_))
    ov_ = count(isnan, out) - na_
    ov_ > 0 && _message(SimLev.chk_msg("b9.pwr_ueberlauf", "withdrawal_perfect_rate", ov_))
    return out
end

# ═══════════════════════════════════════════════════════════════════════════
# Lots der Ansparphase
# ═══════════════════════════════════════════════════════════════════════════

_lots_df(a) = _get(a, "lots")
_lcol(L, nm) = L === nothing ? Float64[] : _dvec(L isa RFrame ? L[nm] : _get(L, nm))
_lrows(L) = L === nothing ? 0 : L isa RFrame ? SimLev.nrow(L) : length(_lcol(L, "units"))
function _last_worth(report, nm)
    r = _get(report, nm)
    wv = _dvec(_get(r, "worth", Float64[]))
    return isempty(wv) ? wv : wv[end:end]
end
_list_names(ol) = ol === nothing ? String[] : collect(String, something(_names(ol), String[]))

"""Lots je Asset für den Kern (R: `.wd_lots_in`): Namen, Zahl der Lots, Stück, Preis, Vorabpauschale
hintereinander, letzter Wert je Asset (NA ohne Wert)."""
function _wd_lots_in(ol, report)
    nms = _list_names(ol)
    Ls = Any[_lots_df(_get(ol, nm)) for nm in nms]
    nl = Int32[_lrows(L) for L in Ls]
    col(k) = (v = Vector{Float64}[_lcol(L, k) for L in Ls if _lrows(L) > 0]; isempty(v) ? Float64[] : reduce(vcat, v))
    wv = Float64[(w = _last_worth(report, nm); length(w) == 1 ? Float64(w[1]) : SimLev.NA) for nm in nms]
    return nms, nl, col("units"), col("price"), col("vp"), wv
end

"Am Ende der Ansparphase gehaltene Assets (R: `.wd_held`; seit 1.6.7 im Kern, `wd_lots` nur die Auswahl)."
function _wd_held(ol, report, sv; tol = 1e-12)
    nms, nl, u, p, v, wv = _wd_lots_in(ol, report)
    held = SimLev.WithdrawalCore.wd_lots(nl, u, p, v, wv, sv, tol; only_held = true)[1]
    return String[nm for (nm, h) in zip(nms, held) if h]
end

"""Offene Lots als FIFO-Bestand für den Kern (R: `.wd_lots`; seit 1.6.7 im Kern `wd_lots`: negativer Geldbestand vom
ältesten Lot des wertgrößten Assets abgezogen, dann die nächsten Lots und Assets; Gruppen lückenlos)."""
function _wd_lots(ol, report, sv; tol = 1e-12)
    nms, nl, u, p, v, wv = _wd_lots_in(ol, report)
    _, n, basis, vp, group = SimLev.WithdrawalCore.wd_lots(nl, u, p, v, wv, sv, tol)
    return RList("n" => n, "basis" => basis, "vp" => vp, "group" => group)
end

"Ist eine Ordergebühr gesetzt (Zahl oder Liste(fixed, percent, min, max))?"
function _wd_fee_set(f)
    f === nothing && return false
    v = Any[]
    if f isa Union{RList,NamedTuple,AbstractDict}
        for k in something(_names(f), String[])
            k in ("fixed", "percent", "min") || continue
            x = _get(f, k)
            x === nothing && continue
            append!(v, x isa AbstractVector ? collect(x) : [x])
        end
    else
        append!(v, f isa AbstractVector ? collect(f) : [f])
    end
    out = Float64[]
    for z in v
        push!(out, z isa Bool ? Float64(z) : z isa Real ? Float64(z) : z isa AbstractString ? something(tryparse(Float64, strip(z)), NaN) : NaN)
    end
    return any(z -> isfinite(z) && z != 0, out)
end

# ═══════════════════════════════════════════════════════════════════════════
# withdrawal_simulation()
# ═══════════════════════════════════════════════════════════════════════════

_dflt(x, d) = x === _MISSING ? d : x
_sv_get(r, path...) = (v = r; for k in path; v = _get(v, k); end; v)

"Steuerangaben der Person prüfen (R: `.wd_tax_mode`): `nothing` → \"none\", `tax_profile()` → \"person\"."
function _wd_tax_mode(tax)
    tax === nothing && return "none"
    (tax isa RList && SimLev.inherits(tax, "SimLevTaxProfile")) ||
        _stop(chk_msg("b1.m_wd_tax_mode"))
    pst = tax["private_sale_threshold"]
    un = ["private_sale_threshold" => !(pst isa Real && pst == 1000),
          "base_rate" => tax["base_rate"] !== nothing, "harvest" => tax["harvest"] !== nothing]
    bad = [p.first for p in un if p.second]
    isempty(bad) || _stop(chk_msg("b1.m_wd_tax_mode_2", join(bad, ", ")))
    return "person"
end

const _WD_TARIFF_COLS = SimLev._ENGINE_ROWS   # 25 Spalten der Jahreszeilen (eine Liste, seit 1.6.3)

"Tarifparameter für den Kern (R: `.wd_tariff_par`, `core/tariff_core_impl.h`)."
function _wd_tariff_par(tt, church_k::Float64, use_gp)
    z = tt["zones"]; so = tt["soli"]
    out = Float64[use_gp === true ? 1.0 : 0.0, church_k, _wd_rv(13, Float64[], [church_k], 1)[1], Float64(so["freigrenze"]),
                  Float64(so["satz"]), Float64(so["milderung"]), Float64(length(z["ab"]))]
    for c in ("ab", "bezug", "teiler", "a", "b", "c")
        append!(out, Float64[Float64(v) for v in z[c]])
    end
    append!(out, SimLev._tariff_par_ext(tt))   # seit 1.6.6: Tarifwährung und Tabellenstufen (vier Werte mehr)
    return out
end

"""zvE je Planjahr für den Tarifweg der Entnahme (R: `.wd_zve`): Zahl für alle Planjahre, Vektor ohne Namen der
Länge `ny`, nach Kalenderjahren benannt nur mit `year1`; Länge `ny + 1` (Folgejahr ggf. NA)."""
function _wd_zve(x, ny::Int, year1)
    who = "withdrawal_simulation"
    form = "eine Zahl (zvE in EUR für alle Planjahre), ein Vektor ohne Namen mit einem Wert je Planjahr (Länge $ny)" *
           (year1 === nothing ? "" : " oder nach Kalenderjahren benannt (Vektor bzw. data.frame mit den Spalten year und taxable_income; Planjahr 1 = $year1)")
    zv = SimLev._blk_check_taxable_income(x, Int[], "income_tariff"; plan_ok = true)   # eine Fassung
    zv.all !== nothing && return fill(Float64(zv.all), ny + 1)
    if haskey(zv, :plan)
        v = zv.plan
        length(v) == ny && return vcat(Float64.(v), NA)
        _stop(chk_msg("m.wd_zve", who, length(v), ny, form))
    end
    year1 === nothing &&
        _stop(chk_msg("b1.m_wd_zve", who, form))
    zv = SimLev._blk_check_taxable_income(x, collect(year1:(year1 + ny - 1)), who)
    return Float64[get(zv.by_year, string(y), NA) for y in year1:(year1 + ny)]
end

"""Jahreszeilen des Tarifwegs als RFrame (R: `.wd_tariff_years`): `path`, `year` (Planjahr) und die Spalten von
`tax_report["tariff_years"]` aus `simulation()`, nach Pfad und Jahr."""
function _wd_tariff_years(M::Matrix{Float64}, ny::Int)
    C = _wcore().wd_tariff_compact(M, ny)           # Spalten mit Jahr NA entfallen (Kern)
    cols = Pair{String,Any}["path" => Int[Int(v) for v in C[:, 1]]]
    for (j, c) in enumerate(_WD_TARIFF_COLS)
        col = C[:, j + 1]
        push!(cols, c => (c == "year" ? Int[Int(v) for v in col] : c == "guenstiger" ? Bool[v != 0 for v in col] : col))
    end
    return RFrame(cols...; class = ["data.frame"])
end

"""
    withdrawal_simulation(x, rule = withdrawal_rule("constant"); start_value = 1e6, inflation = 0,
                          frequency = "year", strategy = nothing, years = nothing, timing = "start",
                          income = nothing, tax = nothing, partial_exemption = 30, base_rate = 3.20,
                          vorabpauschale = true, sale_cost = 0, cost_basis = 100, loss_carryforward = 0, gamma = 2,
                          keep_paths = true, horizon = nothing, periods = nothing)

Entnahme-Simulation über viele Pfade.

Simuliert eine Entnahmeregel auf historischen Kohorten (`withdrawal_cohorts()`), Bootstrap-Pfaden
(`withdrawal_paths()`, `bootstrap_pooled()`), gespeicherten Ergebnissen von `simulation()` bzw.
`bootstrap_study()` oder einer beliebigen Renditematrix. Je Pfad entstehen Erfolg, Erschöpfungsjahr, reales
Endvermögen, Konsumkennzahlen, Steuern und die Perfect Withdrawal Rate. Der Rechenkern ist in C++
implementiert.

# Argumente
- `x`: Renditequelle, eine der folgenden:

  - `withdrawal_paths`: aus `withdrawal_cohorts()`, `withdrawal_paths()` oder `bootstrap_pooled()`; Inflation
    und Frequenz stammen aus dem Objekt (`inflation` und `frequency` werden ignoriert).
  - Matrix: (Perioden x Pfade) von Brutto-Periodenrenditen nach Produktkosten (1.05 = +5 Prozent); keine
    negativen Werte, Median >= 0.5.
  - `SimLevResult`: historische Kohorten über dessen Verlauf, Länge `years` (Standard 30 Jahre).
  - `SimLevWrapperNav`: Anteilswert eines Fonds-Wrappers aus `wrapper_nav()`: historische Kohorten über die
    Spalte `nav` wie `withdrawal_cohorts(x, price = "nav")`, Länge `years` (Standard 30 Jahre). Nur das ganze
    Objekt: Ein Ausschnitt (`x[i, ]`, `head()`, `subset()`) ist ein gewöhnlicher `data.frame`; Tabellen mit
    Spalte `date` ergeben einen Fehler mit Hinweis auf `withdrawal_cohorts(x, price = "nav")`.
  - Liste von `SimLevResult` oder `SimLevBootstrapStudy`: (mit `keep_returns`; Strategie über `strategy`) je
    Element bzw. Studienpfad ein Pfad.
- `rule`: Objekt aus `withdrawal_rule()` (Standard: konstante reale Entnahme mit 4 %).
- `start_value`: Startvermögen als Geldbetrag > 0 (Standard 1e6) oder ein `SimLevResult` der Ansparphase: dann
  gilt dessen letzter Depotwert (Stück x Schlusskurs ohne Spread plus Cash) als Startvermögen (ein Endwert <=
  0, etwa durch eine offene Steuerschuld `tax_report["open_tax_debt"]`, ist ein Fehler) und, sofern
  `cost_basis` nicht angegeben ist, wird `cost_basis` daraus abgeleitet (siehe dort). Mit Steuern (`tax =
  tax_profile()`) wird gewarnt, wenn die am Ende gehaltenen Assets eine andere Teilfreistellung als
  `partial_exemption` haben (Regime `"capital_gains"` zählt als 0 %) oder das Regime `"private_sale"` (§ 23
  EStG) haben, das die Entnahmephase nicht abbildet. Mit Steuern werden außerdem die Lots (FIFO, siehe
  Details) und nicht angegebene `partial_exemption`, `loss_carryforward` und `sale_cost` aus dem Ergebnis
  übernommen (siehe dort); was übernommen wurde, meldet ein Hinweis (`message()`) und steht im Ergebnis unter
  `adopted`. Ausdrückliche Angaben haben immer Vorrang.
- `inflation`: Inflation für Eingaben ohne eigene Inflationsreihe: Zahl = konstante Inflation in Prozent p. a.
  (Standard 0; 2 = 2 % p. a.) bei Matrix-, Ergebnis-, Ergebnislisten- und Studien-Eingabe; bei Matrix-Eingabe
  auch eine Matrix gleicher Dimension mit Brutto-Periodeninflation (z. B. 1.002 je Monat); bei Studien auch
  der Name einer mit `keep_aux` gespeicherten Zusatzreihe (Behandlung wie in `withdrawal_paths()` ohne
  `inflation_type`: eine Reihe mit `aux_type = "rate"` in `bootstrap_config()` gilt als Inflationsrate in
  Prozent pro Jahr, 2 = 2 % p. a., nicht je Datenperiode, kein Anteil, über die Kalendertage aufgezinst; ohne
  Angabe in `aux_type` wie bisher die gespeicherte Niveau-Variante). `nothing` wie 0. Bei `withdrawal_paths`
  ohne Wirkung.
- `frequency`: Periodenlänge der Zeilen bei Matrix-Eingabe bzw. der erzeugten Perioden bei Ergebnis- und
  Ergebnislisten-Eingabe: `"year"` (Standard), `"quarter"` oder `"month"`. Bei `withdrawal_paths` und Studien
  gilt die gespeicherte Frequenz.
- `strategy`: Bei `SimLevBootstrapStudy`: Name der Strategie (`nothing` = erste gespeicherte).
- `years`: Optional Anzahl Jahre (seit 1.6.4 eine ganze Zahl von 1 bis 100,
  auch bei unterjähriger frequency): Kürzung auf die
  ersten `years` Jahre (`years` x Perioden je Jahr Zeilen). Bei einem `SimLevResult` zugleich die
  Kohortenlänge (`nothing` = 30). `nothing` (Standard) = volle Pfadlänge.
- `timing`: Zeitpunkt der Entnahme innerhalb jeder Periode: `"start"` (Standard; vor der Rendite) oder `"end"`
  (nach der Rendite).
- `income`: Optional weitere Einkommen (z. B. gesetzliche Rente): Liste von Listen `(start = Jahr, end = Jahr,
  amount = Betrag)`; ein einzelnes `RList("start" => …, "end" => …, "amount" => …)` wird automatisch verpackt.
  `start`/`end` sind Planjahre (Standard 1 bzw. letztes Jahr, `start <= end`; Jahre nach dem Pfadende
  entfallen), `amount` ist ein realer Jahresbetrag in Kaufkraft des Startzeitpunkts. Einkommen mindern die
  Depotentnahme (Entnahme = max(0, Regelbetrag - Einkommen)) und zählen im Konsum (`spending`) mit.
  Seit 1.6.4 sind start und end ganze Planjahre (end auch Inf); vorher wurden gebrochene Werte gerundet.
  Seit 1.6.4 ist start ein ganzes Planjahr ≥ 1; wer kein Einkommen hat, lässt den Eintrag weg (vorher lief start =
  Inf als nie und start ≤ 0 als Planjahr 1).
- `tax`: Steuerdaten der Person: `nothing` (Standard; keine Steuern) oder ein Objekt aus `tax_profile()`
  (vereinfachte deutsche Besteuerung, siehe Details). Ausgewertet werden `rate` (Abgeltungsteuer inkl.
  Solidaritätszuschlag in Prozent, Standard 26.375), `church_tax` (Kirchensteuer in Prozent; der Satz der
  Abgeltungsteuer folgt dann § 32d Abs. 1 EStG wie in `simulation()`), `guenstigerpruefung` mit `income =
  income_rate()` (Günstigerprüfung wie in `simulation()`: einmal je Lauf; ist der Grenzsteuersatz
  einschließlich Soli und Kirchensteuer niedriger als die Abgeltungsteuer, gilt er für alle Verkäufe und
  Vorabpauschalen aller Pfade und Planjahre; ohne `income` Warnung und Abgeltungsteuer; `income_rate()` ohne
  `guenstigerpruefung = true` wirkt nicht) und `sparer_pauschbetrag` (Sparer-Pauschbetrag je Planjahr als
  nominaler Geldbetrag, Standard 1000; 2000 bei Zusammenveranlagung; 0 = ohne). Bei `start_value` =
  `SimLevResult` mit `tax_report["next_year"]` steht im ersten Planjahr nur dieser Betrag minus
  `next_year["sparer_pauschbetrag_used"]` zur Verfügung (siehe Details, Kalender; bei gleichem Pauschbetrag
  wie in der Ansparphase `next_year["sparer_pauschbetrag_remaining"]`). Angaben, die die Entnahmephase nicht
  abbildet (`private_sale_threshold` ungleich 1000, `base_rate`, `harvest`), ergeben einen Fehler; der
  Basiszins kommt aus `base_rate` dieser Funktion. Mit `income = income_tariff(taxable_income, tariff)`
  rechnet die Entnahmephase den Tarifweg wie `simulation()`: unterjährig Abgeltungsteuer, nach jedem Planjahr
  je Pfad eine Veranlagung (siehe Details, Tarifweg). `taxable_income` ist das zu versteuernde Einkommen ohne
  die Erträge der Entnahme, nominal in EUR genau wie angegeben (ohne Fortschreibung mit der Inflation): eine
  Zahl gilt für alle Planjahre, ein Vektor ohne Namen braucht einen Wert je Planjahr; nach Kalenderjahren
  benannt (Vektor oder Tabelle (RFrame) wie in `simulation()`) nur mit einem `SimLevResult` als `start_value`
  (Planjahr 1 = `tax_report["next_year"]\$year`), sonst Fehler. `income` dieser Funktion zählt nicht zum zvE;
  einen steuerpflichtigen Teil (etwa einer Rente) selbst in `taxable_income` einrechnen. Kirchensteuer und
  Günstigerprüfung werden nicht aus der Ansparphase (`start_value` = `SimLevResult`) übernommen, sondern hier
  ausdrücklich in `tax_profile()` angegeben. Die Bestandsmerkmale (`partial_exemption`, `vorabpauschale`,
  `cost_basis`, `loss_carryforward`, `sale_cost`) sind eigene Argumente. Wie in `simulation()` sind
  `partial_exemption`, `sale_cost`, `cost_basis`, `loss_carryforward` und `gamma` einzelne endliche Zahlen im
  zulässigen Bereich (sonst Fehler); Werte zwischen 0 und 1 bei `partial_exemption` und `cost_basis` sowie
  zwischen 0 und 0,05 bei `inflation` (Zahl) und `base_rate` (Zahl) lösen eine Warnung aus (vermutlich Anteil
  statt Prozent).
- `partial_exemption`: Teilfreistellung in Prozent (Standard 30 für Aktienfonds; 15 für Mischfonds). Nicht
  angegeben und `start_value` ein `SimLevResult` mit `open_lots`: die gemeinsame Teilfreistellung der am Ende
  gehaltenen Assets (Regime `"capital_gains"` = 0), sofern alle denselben Wert haben und keines das Regime
  `"private_sale"` hat und keine Fonds neben anderen Regimen gehalten werden; sonst 30 mit Warnung. Als
  gehalten gelten Assets mit Endwert > 1e-12 x Depotwert (Stückreste ohne Wert zählen nicht).
- `base_rate`: Basiszins für die Vorabpauschale in Prozent (Standard 3.20 für 2026; negative Werte zählen als
  0): Skalar oder Matrix (Perioden x Pfade, gleiche Dimension wie die Renditen vor einer Kürzung mit `years`),
  maßgeblich ist der Wert der ersten Periode jedes Planjahres. Enthält `x` eine Basiszins-Reihe (Argument
  `base_rate` in `withdrawal_cohorts()`), wird diese verwendet.
  Seit 1.6.4 ohne NA (auch in einer Reihe aus withdrawal_cohorts()); Jahre ohne Basiszins als 0 angeben.
  Seit 1.7.0 wie simulation() und § 18 Abs. 4 InvStG der Wert vom Jahresanfang (bis 1.6.6 der letzten Periode).
- `vorabpauschale`: Logisch: Vorabpauschale berücksichtigen (Standard `true`; nur mit `tax = tax_profile()`
  wirksam). Nicht angegeben und `start_value` ein `SimLevResult` mit `open_lots`, in dem kein gehaltenes Asset
  das Regime `"investment_fund"` hat (nur ETN/Zertifikate, `"capital_gains"`, bzw. `"private_sale"`): `false`,
  da `simulation()` dort keine Vorabpauschale erhebt. Bei Fonds neben anderen Regimen Warnung, keine
  Übernahme.
- `sale_cost`: Verkaufskosten in Prozent des Verkaufsbetrags (Standard 0; z. B. halber Spread). Nicht
  angegeben und `start_value` ein `SimLevResult` mit `open_lots`: der halbe Spread (`spread`) der am Ende
  gehaltenen Assets, sofern alle denselben Spread haben (sonst 0 mit Warnung; ohne Spread-Angabe im Ergebnis
  0). Ordergebühren bildet die Entnahmephase nicht ab; waren sie in der Ansparphase gesetzt, warnt die
  Funktion.
- `cost_basis`: Anschaffungskosten in Prozent des Startwerts (Standard 100 = frisch gekauft; kleiner bei
  Altbestand mit stillen Reserven), einschließlich bereits versteuerter Vorabpauschalen, die beim Verkauf nach
  § 19 InvStG angerechnet werden. Mit `cost_basis` rechnet die Entnahmephase mit Durchschnittskosten: jede
  Entnahme verbraucht den Anteil Entnahme / Depotwert der Basis. Ein ausdrücklich angegebener Wert gilt immer
  (auch bei einem `SimLevResult`; dann ohne FIFO-Lots). Ist `start_value` ein `SimLevResult` und `cost_basis`
  nicht angegeben:

  - nur Cash am letzten Tag: (z. B. `liquidate = true`): 100, alle Gewinne sind bereits versteuert.
  - mit offenen Lots: (Element `open_lots`, nur Ergebnisse mit `simulation(tax = tax_profile())`): mit `tax =
    tax_profile()` die Lots selbst (FIFO, siehe Details); ihre Summe entspricht 100 x (Anschaffungskosten
    `units` x `price` plus anzurechnende Vorabpauschalen `vp` aller Assets plus Cash) / Endwert. Ein Verkauf
    ergibt dieselbe Steuer wie in `simulation()` beim Verkauf derselben Stückzahl, wenn `sale_cost` dem halben
    Spread entspricht, keine Ordergebühr anfällt, alle Assets die Teilfreistellung `partial_exemption` haben
    und Topf und Sparer-Pauschbetrag gleich stehen.
  - sonst: (Ergebnis ohne Steuern oder älter): die Näherung 100 x (Startwert brutto + Summe der Einzahlungen)
    / Endwert, mit Warnung bei `tax = tax_profile()`. Sie behandelt bereits realisierte (und versteuerte)
    Gewinne, Vorabpauschalen und Cash wie stille Reserven und überschätzt die spätere Steuer dann.
- `loss_carryforward`: Anfangsbestand des Verlusttopfs als nominaler Geldbetrag (Standard 0; Betrag nach
  Teilfreistellung wie in `simulation()`). Nicht angegeben und `start_value` ein `SimLevResult` mit
  `open_lots`: der allgemeine Verlusttopf (Topf für Fonds und sonstige Kapitalerträge) zu Beginn des ersten
  Planjahres, `tax_report["next_year"]\$loss_carryforward_capital` (ältere Ergebnisse ohne `next_year`:
  `tax_report["loss_carryforward_capital"]`); der Verlustvortrag für private Veräußerungsgeschäfte wird nicht
  übernommen.
- `gamma`: Relative Risikoaversion (CRRA, Zahl, Standard 2) für das Sicherheitsäquivalent der realen
  jährlichen Konsumreihe (`gamma = 1`: geometrisches Mittel).
- `keep_paths`: Vermögensmatrix `wealth` zurückgeben: `true` (Standard) = alle Pfade, `false` oder 0 = keine,
  ganze Zahl k >= 1 = die ersten k Pfade (Spalten; k größer als die Pfadzahl: alle). Gerechnet werden immer
  alle Pfade; `plot()` zeichnet den Vermögensfächer dann nur aus den behaltenen Pfaden (Titel mit „erste k von
  n Pfaden“). Bei historischen Kohorten sind das die frühesten Starts.
- `horizon`: Optional Laufzeit je Pfad: Objekt aus `withdrawal_horizon()` (zufällige Laufzeit in Jahren je
  Pfad) oder eine Zahl > 0 = feste Laufzeit in Jahren. `nothing` (Standard) = volle Pfadlänge. Dann gilt ein
  Pfad als erfolgreich, wenn das Vermögen bis zu seinem Horizont reicht; reales Endvermögen, Steuern,
  Konsumkennzahlen und PWR (diese nur bei Jahresperioden, sonst `NA`) beziehen sich auf den jeweiligen
  Horizont; Endvermögen und Steuern enthalten dabei die Abrechnung der Vorabpauschale des Horizontjahres wie
  am Pfadende (ein Pfad mit H Jahren und Horizont H auf längeren Pfaden ergeben dasselbe) (`paths["horizon"]`,
  Erfolg über die volle Pfadlänge in `paths["success_full"]`). Horizonte über der Pfadlänge werden mit Warnung
  gekürzt. Die Regel selbst rechnet weiter mit den Restjahren der vollen Pfadlänge. Nicht zu verwechseln mit
  `horizon` in `planning_goal()` (Perioden).
  Seit 1.6.4 als Zahl eine ganze Zahl von Jahren von 1 bis 100.
- `periods`: Seit 1.6.5: Kürzung auf die ersten `periods` Zeilen (Perioden der Daten, ganze Zahl von 1 bis 1200) statt
  `years`; erlaubt Längen, die keine ganzen Jahre sind (z. B. 10 Quartale; das letzte Planjahr ist dann
  unvollständig). Nur eines von `years` und `periods` angeben, sonst Fehler. Bei einem `SimLevResult` zugleich die
  Kohortenlänge in Perioden. `nothing` (Standard) = `years` gilt.

# Eingaben
Seit 1.6.4 geprüft: Renditen müssen endlich sein (NA wird vor dem Median gemeldet); eine Inflationsmatrix
muss endliche Zahlen > 0 enthalten; `base_rate` als Matrix nur Zahlen.

# Rückgabe
Objekt der Klasse `SimLevWithdrawal` (Liste):

- `paths`: Tabelle (RFrame) mit einer Zeile je Pfad: `success` (logisch: alle geplanten Entnahmen voll bezahlt
  bzw. planmäßig vollständig geleert, siehe Details), `depletion_year` (Planjahr der ersten Unterdeckung,
  sonst `NA`), `terminal_real` (reales Endvermögen), `terminal_nominal` (nominales Endvermögen am Pfadende),
  `first_withdrawal` (realer Konsum im ersten Planjahr), `mean_spending`, `min_spending`, `total_spending`
  (Mittel, Minimum, Summe des realen Jahreskonsums), `spending_drawdown` (größter Rückgang des realen Konsums
  gegenüber dem bisherigen Höchststand, als Anteil 0 bis 1), `ce_spending` (Sicherheitsäquivalent nach
  `gamma`); Mittel, Minimum, Rückgang und Sicherheitsäquivalent nur über volle Planjahre (ein unvollständiges
  letztes Planjahr zählt nur in `total_spending`; ohne volles Jahr `NA`), `taxes` (Summe der Steuern, real)
  und `pwr` (Perfect Withdrawal Rate in Prozent; wie die Zeile SWR der Ausgabe für jährliche Entnahme zu
  Jahresbeginn, unabhängig von `timing` und `frequency`; die Ausgabe nennt das dann mit dem Zusatz "(jährlich,
  Jahresbeginn)"); bei Kohorten zusätzlich `start` (Startdatum), mit `horizon`
  zusätzlich `horizon` (Jahre) und `success_full`.
- `spending`: Matrix Planjahre x Pfade: realer Konsum (Netto-Entnahme plus `income`).
- `planned`: Matrix Planjahre x Pfade: von der Regel geplante Jahresentnahme (real, vor Abzug von `income`).
- `wealth`: Matrix (Planjahre + 1) x Pfade: reales Vermögen zu Beginn jedes Planjahres, letzte Zeile am Ende;
  mit `keep_paths = k` nur die ersten k Spalten, `nothing` bei `keep_paths = false`.
- `rule`, `start_value`, `frequency`, `horizon`, `tax_mode` (`"person"` mit `tax`, sonst `"none"`), `gamma`,
  `timing`: Eingaben.
- `years`, `full_years`: Anzahl Planjahre (einschließlich eines unvollständigen letzten Jahres) bzw. voller
  Planjahre.
- `historical`: `true` bei historischen Kohorten.
- `adopted`: Nur bei `start_value` = `SimLevResult` und `tax = tax_profile()`: benannte Liste der aus der
  Ansparphase übernommenen Werte (`lots` = Anzahl FIFO-Lots einschließlich Cash-Position, `cost_basis` bei
  Durchschnittskosten, `partial_exemption`, `loss_carryforward`, `sale_cost`, `sparer_pauschbetrag_used_year1`
  = im ersten Planjahr bereits verbrauchter Pauschbetrag, `vorabpauschale` = `false` ohne gehaltene Fonds);
  sonst `nothing`.
- `weights`: Pfadgewichte (Standard 1 je Pfad).
- `source`: Herkunft der Renditen.
- `elapsed`: Rechenzeit in Sekunden (ab Start des Kerns).
- `tariff_years`: Nur mit dem Tarifweg (`income_tariff()`): Tabelle (RFrame) mit einer Zeile je Pfad und
  veranlagtem Planjahr, nach Pfad und Jahr: `path`, `year` (Planjahr; Planjahre + 1 = Folgejahr am Pfadende)
  und dieselben Spalten wie `tax_report["tariff_years"]` in `simulation()` (zvE, Kirchensteuer-Sonderausgaben
  und ihre Wirkung, § 23-Spalten, in der Entnahme 0, `capital_income` = K, Abgeltungsteuer, Tarif auf K,
  Belastung ohne und mit Günstigerprüfung, `guenstiger`, `settlement` > 0 Nachzahlung bzw. < 0 Erstattung,
  `refund`, `church_tax_settlement_next_year`); Beträge nominal in EUR.

Auswertung mit `print()`, `summary()` und `plot()` (siehe SimLevWithdrawal-methods).

# Details
Ablauf je Planjahr: Zu Beginn legt die Regel den Jahresbetrag fest; er wird gleichmäßig auf die Perioden des
Jahres verteilt und je nach `timing` zu Beginn oder Ende jeder Periode als Netto-Betrag entnommen (abzüglich
`income`). Ein Pfad scheitert, sobald eine geplante Entnahme nicht mehr voll bezahlt werden kann. Ausnahme
Verzehrregeln (`one_over_n`, `vpw`, `abw`, `hebeler`): Sie leeren das Depot planmäßig im letzten Planjahr bzw.
in dem Jahr, für das sie das ganze Depot vorsehen (Jahresbetrag >= Depotwert zu Jahresbeginn, z. B. `vpw` bei
Erreichen von `max_age`). Wird das Depot in einem solchen Jahr vollständig verkauft und fällt die Entnahme
dabei kleiner aus (Steuern und Kosten aus dem Erlös bezahlt, bei unterjährigen Perioden auch Kursverluste im
Jahr), ist das kein Fehlschlag, sofern der Jahresbetrag das Depot zu Jahresbeginn nicht übersteigt (sonst, z.
B. bei `hebeler` mit einer Untergrenze `min_real`, bleibt es ein Fehlschlag). Bei allen anderen Regeln zählt jede nicht voll
bezahlte Entnahme als Fehlschlag. Alle "realen" Größen sind durch die aufgelaufene Inflation geteilt, also in
Kaufkraft des Startzeitpunkts.

Seit 1.7.0: Die Regel `hebeler` entnimmt im letzten Planjahr höchstens das Depot zu Jahresbeginn (die Annuität
verzehrt es dort ganz; die geglättete Vorjahresentnahme lag bis 1.6.6 oft darüber, und der Pfad galt als gescheitert).
Das Sicherheitsäquivalent `ce_spending` rechnet Jahre ohne Konsum mit der Untergrenze 1e-9 x `start_value`; für
gescheiterte Pfade hinge es nur an dieser Untergrenze und ist darum `NA` (mit Hinweis; bis 1.6.6 eine bedeutungslose
Kleinstzahl). Mit Steuern ist `terminal_real` das Depot vor der Steuer auf stille Reserven. Mit `timing = "end"` wird
der zu Periodenbeginn festgelegte Betrag am Periodenende gezahlt; real (in Startkaufkraft) ist er um die Inflation der
Periode kleiner (Jahresperioden, 2 % Inflation: 39 216 statt 40 000). `sale_cost` wirkt auch ohne Steuer. Ohne
Inflation (`inflation = 0`, der Standard, oder eine Reihe mit lauter Faktoren 1) sind alle Beträge nominal: Ausgabe
und Grafik nennen sie dann nominal ("nominal (inflation = 0)"), es erscheint ein Hinweis, und das Ergebnis trägt
`nominal = TRUE`. Rundungsreste eines verzehrten Depots (höchstens 1e-12 x `start_value`) stehen als 0 im Endvermögen.

Besteuerung (`tax = tax_profile()`): vereinfachtes Modell eines einzelnen thesaurierenden Fondsbestands nach
heutiger Rechtslage (Modellphilosophie des Pakets): Verkaufsgewinne mit Teilfreistellung, Verlustverrechnung
vor Sparer-Pauschbetrag, Abgeltungsteuer; Vorabpauschale zum Jahresende festgesetzt; sie gilt nach § 18 Abs. 3
InvStG am ersten Werktag des Folgejahres als zugeflossen und wird daher wie in `simulation()` mit Verlusttopf
und Sparer-Pauschbetrag des Folgejahres versteuert, durch Anteilsverkauf beglichen und beim späteren Verkauf
angerechnet. Die Vorabpauschale des letzten Planjahres wird am Pfadende abgerechnet wie in `simulation()` bei
Datenende am 31.12.: die Steuer auf die VP wird vorab mit den Töpfen des Folgejahres (neuer Pauschbetrag,
Verlusttopf am Jahresende) bestimmt und per Zwangsverkauf noch im ablaufenden Jahr bezahlt (Gewinn mit dessen
Pauschbetrag und Verlusttopf); danach wird die VP-Steuer mit dem Verlusttopf nach diesem Verkauf endgültig
berechnet und die Differenz ausgeglichen (Nachzahlung per Verkauf im Folgejahr, Erstattung als Geld ins
Depot). Alle diese Steuern mindern das Endvermögen und zählen in `taxes`; ebenso beim Endvermögen am Horizont
(`horizon`). Während des Pfades wird die VP-Steuer dagegen zusammen mit der ersten Entnahme des Folgejahres
verkauft (Töpfe des Folgejahres). Ohne Lots einer Ansparphase rechnet der Kern mit Durchschnittskosten
(`cost_basis`); bei einer Einmalanlage ohne Zukäufe ist das identisch mit FIFO. Das Planjahr wird als
Steuerjahr behandelt; der Sparer-Pauschbetrag steht in jedem Planjahr neu und nominal unverändert zur
Verfügung.

FIFO mit den Lots einer Ansparphase: Ist `start_value` ein `SimLevResult` mit `open_lots` (gerechnet mit `tax
= tax_profile()`), `cost_basis` nicht angegeben und `tax = tax_profile()`, übernimmt die Entnahmephase die
einzelnen Lots: je Asset in FIFO-Reihenfolge mit Anschaffungskosten (`units` x `price`) und anzurechnender
Vorabpauschale (`vp`); der Wert eines Lots ist sein Stückanteil am Endwert des Assets. Ein Verkauf nimmt jedem
Asset seinen Wertanteil am Depot (die Entnahmephase hat nur eine Renditereihe, die Anteile bleiben daher
konstant) und innerhalb des Assets die ältesten Lots zuerst; Gewinn je Lot = Erlös x (1 - `sale_cost` / 100)
minus Anschaffungskosten minus anteilige Vorabpauschale (§ 19 InvStG), die Gewinne aller verkauften Lots
werden summiert und mit Teilfreistellung `partial_exemption`, Verlusttopf, Sparer-Pauschbetrag und Steuersatz
`rate` besteuert (wie `simulation()` je Verkauf, siehe dort `open_lots`). Cash am Ende der Ansparphase ist
eine eigene Position mit Basis = Betrag, die wie bisher mit der Depotrendite wächst und anteilig verkauft
wird. Neue Vorabpauschalen sind je Anteil für alle Lots gleich: es gibt keine Zukäufe, jedes Lot wird
ganzjährig gehalten, und alle Assets haben dieselbe Rendite (in `simulation()` hängt die VP je Stück nur vom
Kursverlauf des Jahres und der Haltedauer ab). Einkommen mindern nur die Entnahme, Umschichtungen gibt es in
der Entnahmephase nicht; die Lots werden also nur durch Verkäufe und Vorabpauschalen fortgeschrieben.

Tarifweg (`tax = tax_profile(income = income_tariff())`): Verkäufe und Vorabpauschalen werden unterjährig mit
der Abgeltungsteuer belastet. Nach jedem Planjahr folgt je Pfad eine Veranlagung wie der Jahresabschluss von
`simulation()` mit einem festen Tarif aus `tax_tariff()`: Kapitalerträge K = mit Abgeltungsteuer belastete
Bemessungsgrundlage des Planjahres (nach Teilfreistellung, Verlusttopf und Sparer-Pauschbetrag; die
Vorabpauschale zählt im Jahr ihres Zuflusses), Kirchensteuer als Sonderausgabe im Zahlungsjahr (Saldo des
Bescheids des Vorjahres; im ersten Planjahr 0), mit `guenstigerpruefung = true` der Vergleich mit dem Tarif
auf zvE + K. Der Saldo (Nachzahlung bzw. Erstattung) wird mit der ersten Entnahme des Folgejahres gezahlt bzw.
mindert sie (wie die Steuer auf die Vorabpauschale); eine Erstattung über diese Entnahme hinaus fließt als
Geld ins Depot. Am Pfadende und am Horizont wird das letzte Planjahr sofort veranlagt und abgerechnet wie in
`simulation()` am letzten Tag (der Zwangsverkauf für die Vorabpauschale zählt zu diesem Jahr); mit
Günstigerprüfung wird die Vorabpauschale des letzten Planjahres (Zufluss im Folgejahr) zusätzlich für das
Folgejahr veranlagt, sofern dafür ein zvE vorliegt (eine Zahl für alle Jahre bzw. ein benannter Wert für
dieses Kalenderjahr). Nachzahlungen werden per Verkauf, Erstattungen als Geld ins Depot abgerechnet; alle
Salden zählen in `taxes`. Ohne Kirchensteuer und ohne Günstigerprüfung ist der Saldo stets 0. Die Jahreszeilen
stehen im Ergebnis unter `tariff_years`.

Kalender: Die Entnahmephase kennt keine Kalenderjahre; ihr erstes Planjahr gilt als das Jahr nach dem letzten
Datentag der Ansparphase (`tax_report["next_year"]\$year`), jedes weitere Planjahr als ein neues Steuerjahr.
Was `simulation()` diesem Jahr schon zugerechnet hat (endet die Ansparphase am 31.12.: die dort festgesetzte
und im Folgejahr verrechnete Vorabpauschale), geht ein: im ersten Planjahr steht nur `sparer_pauschbetrag`
minus `next_year["sparer_pauschbetrag_used"]` zur Verfügung, der Verlusttopf beginnt mit
`next_year["loss_carryforward_capital"]`.

Grenzen gegenüber `simulation()`: (1) Verluste: Die Entnahmephase saldiert Gewinne und Verluste der Lots eines
Verkaufs sofort und trägt einen verbleibenden Verlust in den Topf vor; eine Erstattung bereits versteuerter
Erträge desselben Jahres gibt es nicht. `simulation()` besteuert jeden Verkauf eines Assets einzeln und
erstattet zum Jahresende Steuer auf im Jahr versteuerte Erträge, wenn später im Jahr Verluste entstehen
(unterjährige Verlustverrechnung, mit Freigabe des Pauschbetrags). Gleich sind beide, solange in einem
Planjahr alle Verkäufe Gewinne ergeben. (2) Steuersatz: die Entnahmephase rechnet mit einem festen Satz aus
`tax_profile()` (`rate` bzw. mit `church_tax` der Satz nach § 32d Abs. 1 EStG, mit `guenstigerpruefung` und
`income_rate()` gegebenenfalls der persönliche Satz). Kirchensteuer und Günstigerprüfung der Ansparphase
werden nicht übernommen; sie sind in `tax` ausdrücklich anzugeben. Mit dem Tarifweg (`income_tariff()`) gilt
unterjährig die Abgeltungsteuer und je Planjahr eine Veranlagung (siehe Tarifweg); das zvE gilt für alle Pfade
gleich, wird nicht mit der Inflation fortgeschrieben, und `income` zählt nicht dazu. (3) Ordergebühren beim
Verkauf bildet die Entnahmephase nicht ab (Warnung, wenn sie in der Ansparphase gesetzt waren). (4)
Verschiedene Teilfreistellungen, Regime `"capital_gains"` neben Fonds und `"private_sale"` (§ 23 EStG) werden
nicht getrennt besteuert (Warnung); Teilfreistellung und Vorabpauschale gelten für den ganzen Bestand. (5)
Positionen ohne Wert (Endwert <= 1e-12 x Depotwert, etwa nach Knockout) entfallen; ein Verlust aus ihrem
Verkauf entsteht in der Entnahmephase nicht.

Renditequellen: Die Entnahmephase ist bewusst von `simulation()` getrennt. Ein gespeichertes Ergebnis von
`simulation()` (etwa per `saveRDS()`) liefert über seinen zeitgewichteten Wertindex (`result_index()`) die
Renditen; bei einem Einzelergebnis werden daraus historische Kohorten gebildet (wie `withdrawal_cohorts()` mit
monatlichen Starts), eine Liste von Ergebnissen (z. B. je Bootstrap-Pfad) oder eine `bootstrap_study()` mit
`keep_returns` liefert je Element einen Pfad (über `withdrawal_paths()`). Ein `bootstrap_result` aus
`bootstrap()` zuerst mit `withdrawal_paths()` umwandeln. Wurde das Quellergebnis bereits mit Steuern (`tax =
tax_profile()`) gerechnet, enthält der Index schon Vorabpauschalen; dann hier `vorabpauschale = false` setzen
oder die Quelle ohne Steuern rechnen (bei Ergebnissen und Ergebnislisten erscheint dazu eine Warnung).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = exp.(0.05 .+ 0.15 .* randn(rng, 30, 200))   # 30 Jahre, 200 Pfade
ws = withdrawal_simulation(R, withdrawal_rule("guyton_klinger"; rate = 5); start_value = 1e6, inflation = 2)
println(ws)
```
"""
function withdrawal_simulation(x, rule_pos = _MISSING; rule = _MISSING, start_value = 1e6, inflation = 0,
                               frequency = nothing, strategy = nothing, years = nothing, timing = nothing,
                               income = nothing, tax = nothing, partial_exemption = _MISSING,
                               base_rate = 3.20, vorabpauschale = _MISSING,
                               sale_cost = _MISSING, cost_basis = _MISSING, loss_carryforward = _MISSING,
                               gamma = 2, keep_paths = true, horizon = nothing, periods = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    x = SimLev.as_rframe(x)
    rule_pos === _MISSING || (rule = rule_pos)
    rule === _MISSING && (rule = withdrawal_rule("constant"))
    ab_missing = partial_exemption === _MISSING; vp_missing = vorabpauschale === _MISSING
    sc_missing = sale_cost === _MISSING; cb_missing = cost_basis === _MISSING; lc_missing = loss_carryforward === _MISSING
    partial_exemption = _num(_dflt(partial_exemption, 30.0)); vorabpauschale = _dflt(vorabpauschale, true)
    sale_cost = _num(_dflt(sale_cost, 0.0)); cost_basis = _num(_dflt(cost_basis, 100.0))
    loss_carryforward = _num(_dflt(loss_carryforward, 0.0))
    fn = "withdrawal_simulation"
    timing = _e3_match_arg(timing, ("start", "end"), fn, "timing")
    fq0 = frequency   # (Schnittstelle wie bisher: frequency ohne match_arg-Kennzeichen)
    frequency = _e3_match_arg(fq0, ("year", "quarter", "month"), fn, "frequency")
    freq_arg = frequency
    SimLev.chk_nofactor(strategy, fn, "strategy")
    strategy = chk_name1(strategy, fn, "strategy"; null_ok = true)
    # Länge 1 wie Einzelwert; Matrizen bleiben Matrizen
    _s1(v) = v isa AbstractMatrix ? v : chk_scalar(v)
    (start_value, inflation, years, partial_exemption, sale_cost, cost_basis, loss_carryforward, gamma, vorabpauschale,
     keep_paths, horizon, base_rate) = map(_s1, (start_value, inflation, years, partial_exemption, sale_cost, cost_basis,
                                                 loss_carryforward, gamma, vorabpauschale, keep_paths, horizon, base_rate))
    tax_mode = _wd_tax_mode(tax)
    # Satz wie in simulation() (_tax_rates: Kirchensteuer, Günstigerprüfung einmal je Lauf); die Angaben stehen
    # ausdrücklich in tax_profile(), aus der Ansparphase wird nichts übernommen
    # Tarifweg (income_tariff()): unterjährig Abgeltungsteuer, Veranlagung je Planjahr und Pfad im Kern
    tariff_on = tax !== nothing && tax["income"] isa RList && SimLev.inherits(tax["income"], "SimLevIncomeTariff")
    tax_rate = if tax === nothing
        26.375 / 100
    else
        ti = tax["income"]
        ir = ti isa RList && SimLev.inherits(ti, "SimLevIncomeRate")
        SimLev._tax_rates(tax["rate"], tax["church_tax"], tax["guenstigerpruefung"], ir ? ti["marginal_rate"] : nothing,
                          ir && ti["soli_rate"] != 0, ir ? ti["soli_rate"] : 5.5,
                          "withdrawal_simulation"; tariff_on = tariff_on).effective_tax_rate
    end
    sparer_pauschbetrag = tax === nothing ? 1000 : tax["sparer_pauschbetrag"]
    if horizon !== nothing && !_is_horizon(horizon)
        if !_num1(horizon) || _f1(horizon) <= 0
            _stop(chk_msg("b1.m_withdrawal_simulation"))
        end
        SimLev.chk_jahre(horizon, fn, "horizon")       # seit 1.6.4 ganze Jahre bis 100
        horizon = withdrawal_horizon("fixed"; years = horizon)
    end
    _is_rule(rule) || SimLev.chk_stop("klasse", "withdrawal_simulation", "rule", "withdrawal_rule()")
    inflation === nothing && (inflation = 0)
    function chk(v, arg, what; lo = 0.0, hi = Inf)
        if !_num1(v) || _f1(v) < lo || _f1(v) > hi
            _stop(chk_msg("b1.m_chk_6", arg, what))
        end
    end
    function frac(v, arg; hi = 1.0, unit = "%")
        if _num1(v) && 0 < _f1(v) < hi
            _warn(chk_msg("b1.m_frac", arg, _fmt1(_num(v)), _fmt1(_num(v)), unit, _fmt1(_f1(v) * 100)))
        end
    end
    chk(partial_exemption, "partial_exemption", "eine Zahl von 0 bis 100 in Prozent (z. B. 30)"; lo = 0.0, hi = 100.0); frac(partial_exemption, "partial_exemption")
    chk(sale_cost, "sale_cost", "eine Zahl von 0 bis unter 100 in Prozent (z. B. 0.1)"; lo = 0.0, hi = 99.999)
    chk(cost_basis, "cost_basis", "eine Zahl >= 0 in Prozent des Startwerts (z. B. 100)"); frac(cost_basis, "cost_basis")
    chk(loss_carryforward, "loss_carryforward", "eine Zahl >= 0 (EUR)")
    chk(gamma, "gamma", "eine Zahl >= 0 (relative Risikoaversion, z. B. 2)")
    vorabpauschale isa Bool || _stop(chk_msg("b1.m_frac_2"))
    kp = _keep_count(keep_paths, Inf, "withdrawal_simulation")   # Anzahl behaltener Pfade, begrenzt nach ncol(R)
    infl_is_mat = inflation isa AbstractMatrix
    if (_isnum(inflation)) || (inflation isa AbstractVector && length(inflation) == 1 && _numvec(inflation) !== nothing)
        chk(inflation, "inflation", "eine Zahl in Prozent p. a. über -100 (z. B. 2) oder eine Matrix"; lo = -99.999)
        frac(inflation, "inflation"; hi = 0.05, unit = "% p. a.")
    end
    br_is_mat = base_rate isa AbstractMatrix
    br_is_mat || frac(base_rate, "base_rate"; hi = 0.05)
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (bis 1.6.3
    # jede Zahl > 0, die ganze Perioden ergab)
    years = SimLev.chk_jahre(years, fn, "years"; null_ok = true)
    # seit 1.6.5: Laufzeit wahlweise in Perioden (periods), ausschließend zu years
    periods = _chk_periods(years, periods, fn; null_years = true)
    (br_is_mat ? !_e3_numarray(base_rate) : !_num1(base_rate)) &&
        SimLev.chk_stop("ut2.base_rate", "withdrawal_simulation")
    if income isa Union{RList,NamedTuple,AbstractDict} && _get(income, "amount") !== nothing &&
       !(_get(income, "amount") isa Union{RList,NamedTuple,AbstractDict})
        income = Any[income]
    end
    if income !== nothing
        okinc = income isa AbstractVector && all(e -> e isa Union{RList,NamedTuple,AbstractDict} && _num1(_get(e, "amount")), income)
        okinc || SimLev.chk_stop("ut2.income", "withdrawal_simulation")
    end
    lots = nothing
    adopted = RList()
    spb_used1 = 0.0
    year1 = nothing
    if _is_result(start_value)
        sres = start_value
        ny1_ = _get(_get(sres, "tax_report"), "next_year")
        y1_ = ny1_ isa Union{RList,NamedTuple,AbstractDict} ? _get(ny1_, "year") : nothing
        _num1(y1_) && isfinite(_f1(y1_)) && (year1 = Int(_f1(y1_)))   # Kalenderjahr des ersten Planjahres (Tarifweg)
        acc = result_index(sres)
        sv = acc["worth"][end]
        if !isfinite(sv) || sv <= 0
            debt = _sv_get(sres, "tax_report", "open_tax_debt")
            debt === nothing && (debt = 0.0)
            extra = (_num1(debt) && _f1(debt) > 0) ? _sp(" (offene, nicht gedeckte Steuerschuld der Ansparphase: %s EUR, tax_report\$open_tax_debt)", _sp("%.2f", _f1(debt))) : ""
            _stop(chk_msg("b1.m_frac_3", _sp("%.2f", sv), extra))
        end
        ol = _get(sres, "open_lots")
        ol_names = _list_names(ol)
        has_lots = !isempty(ol_names) && all(nm -> begin
                a = _get(ol, nm); L = _lots_df(a)
                (L isa RFrame && all(c -> haskey(L, c), ("units", "price", "vp"))) && _isnum(_get(a, "cash"))
            end, ol_names)
        cb_given = !cb_missing
        report = _get(sres, "report")
        rep_names = _list_names(report)
        if !cb_given
            held = [_last_worth(report, nm) for nm in rep_names]
            held_v = Float64[length(h) == 1 ? h[1] : NaN for h in held]
            if !isempty(held_v) && all(isfinite, held_v) && all(==(0), held_v)
                cost_basis = 100.0
            elseif has_lots
                # seit 1.6.7 im Kern (op 57 Art 1): je Anlage sum(units * price) + sum(vp) + cash, Summe, 100 Basis / sv
                Ls = [_lots_df(_get(ol, nm)) for nm in ol_names]
                cash = Float64[Float64(_get(_get(ol, nm), "cash")) for nm in ol_names]
                xs = vcat((vcat((_lcol(L, k) for L in Ls)...) for k in ("units", "price", "vp"))..., cash)
                cost_basis = _wd_rv(1, xs, vcat(Float64[length(ol_names), sv], Float64[_lrows(L) for L in Ls]), 2)[2]
                tax_mode == "person" && (lots = _wd_lots(ol, report, sv))
            else
                tax_mode == "person" && _warn(SimLev.chk_msg("b1.m_frac_4"))
                inv = _get(sres, "invested")
                inv = inv === nothing ? Float64[] : _dvec(inv)
                start_gross = !isempty(inv) ? inv[1] : acc["worth"][1]
                fl = acc["flows"]
                cost_basis = _wd_rv(2, fl[2:end], [start_gross, sv], 2)[2]   # seit 1.6.7 im Kern (op 57 Art 2)
            end
        end
        if tax_mode == "person" && has_lots
            hold_n = _wd_held(ol, report, sv)
            hold = [_get(ol, nm) for nm in hold_n]
            reg = String[string(_get(a, "regime", "investment_fund")) for a in hold]
            fund = reg .== "investment_fund"
            mixed = any(fund) && !all(fund)
            if !isempty(hold) && !any(fund) && vp_missing
                vorabpauschale = false
                adopted["vorabpauschale"] = false
            end
            if mixed
                _warn(chk_msg("m.frac_2", join(hold_n[fund], ", "), join(hold_n[.!fund], ", "), _istrue(vorabpauschale) ? "TRUE" : "FALSE", partial_exemption))
            end
            if any(==("private_sale"), reg)
                _warn(chk_msg("m.frac_3", join(hold_n[reg .== "private_sale"], ", "), partial_exemption))
            end
            fs = reg .!= "private_sale"
            tfs_all = Float64[r == "investment_fund" ? Float64(_get(a, "partial_exemption", 0.0)) : 0.0 for (a, r) in zip(hold, reg)]
            tfs = tfs_all[fs]
            fs_names = hold_n[fs]
            # gleiche Teilfreistellung aller gehaltenen Fonds (seit 1.6.7 im Kern, op 57 Art 3)
            if ab_missing && !mixed && !isempty(tfs) && all(fs) && _wd_rv(3, tfs, [1e-9], 2)[1] == 1
                partial_exemption = tfs[1]
                adopted["partial_exemption"] = partial_exemption
            elseif !mixed && !isempty(tfs) && any(abs.(tfs .- partial_exemption) .> 1e-9)
                _warn(chk_msg("m.frac_4", partial_exemption, join([_sp("%s %g %%", n, t) for (n, t) in zip(fs_names, tfs)], ", ")))
            end
            tr = _get(sres, "tax_report")
            ny_ = _get(tr, "next_year")
            num1p(v) = _num1(v) && _f1(v) >= 0
            ny_is_list = ny_ isa Union{RList,NamedTuple,AbstractDict}
            lc = (ny_is_list && num1p(_get(ny_, "loss_carryforward_capital"))) ? _get(ny_, "loss_carryforward_capital") :
                 _get(tr, "loss_carryforward_capital")
            if lc_missing && num1p(lc)
                loss_carryforward = _f1(lc)
                adopted["loss_carryforward"] = _f1(lc)
            end
            ny_is_list && num1p(_get(ny_, "sparer_pauschbetrag_used")) && (spb_used1 = _f1(_get(ny_, "sparer_pauschbetrag_used")))
            spr = Float64[(s = _get(a, "spread"); _isnum(s) ? Float64(s) : NA) for a in hold]
            if sc_missing && !isempty(spr) && !any(isnan, spr)
                eq = _wd_rv(3, spr, [1e-12], 2)   # seit 1.6.7 im Kern (op 57 Art 3): gleich, halber Spread
                if eq[1] == 1
                    sale_cost = eq[2]
                    adopted["sale_cost"] = sale_cost
                else
                    _warn(chk_msg("m.num1_3", join([_sp("%s %g %%", n, s) for (n, s) in zip(hold_n, spr)], ", ")))
                end
            end
            fee_set = Bool[_wd_fee_set(_get(a, "order_fee")) for a in hold]
            if any(fee_set)
                _warn(chk_msg("m.num1_4", join(hold_n[fee_set], ", ")))
            end
        end
        _wd_rv(4, Float64[], [0.0, spb_used1], 2)[2] == 1 && (adopted["sparer_pauschbetrag_used_year1"] = spb_used1)
        if lots !== nothing
            adopted["lots"] = length(lots["n"])
        elseif !cb_given && tax_mode == "person"
            adopted["cost_basis"] = cost_basis
        end
        if length(adopted) > 0
            parts = String[]
            for (k, v) in adopted
                if k == "lots"
                    push!(parts, @sprintf("%d Lots (FIFO)", v))
                elseif v isa Bool
                    push!(parts, string(k, " = ", v ? "TRUE" : "FALSE"))
                else
                    push!(parts, string(k, " = ", _fmt1(SimLev.RFmt.signif(Float64(v), 8))))
                end
            end
            _message("Hinweis: aus der Ansparphase übernommen: " * join(parts, ", ") * ".")
        end
        start_value = sv
    end
    (!_num1(start_value) || _f1(start_value) <= 0) &&
        SimLev.chk_stop("ut2.start_value", "withdrawal_simulation")
    start_value = Float64(_f1(start_value))
    src_taxed = false
    if _is_result(x)
        tp = _sv_get(x, "tax_report", "total_taxes_paid")
        src_taxed = _num1(tp) && _f1(tp) > 0
        (_isnum(inflation)) || SimLev.chk_stop("rs.infl_prozent", "withdrawal_simulation", "SimLevResult")
        x = withdrawal_cohorts(x; inflation = inflation, years = (years === nothing || periods !== nothing) ? 30 : years,
                               frequency = freq_arg, periods = periods)
    elseif SimLev.inherits(x, "SimLevWrapperNav")   # Anteilswert eines Fonds-Wrappers (wrapper_nav()) als Kursreihe
        (_isnum(inflation)) || SimLev.chk_stop("rs.infl_prozent", "withdrawal_simulation", "SimLevWrapperNav")
        x = withdrawal_cohorts(x; price = "nav", inflation = inflation, years = (years === nothing || periods !== nothing) ? 30 : years,
                               frequency = freq_arg, periods = periods)
    elseif x isa RFrame && haskey(x, "date")   # Kurstabelle, z. B. Ausschnitt aus wrapper_nav()
        _stop(chk_msg("m.num1_5"))
    elseif _is_study(x) || _is_result_list(x)
        if !_is_study(x)
            lst = x isa AbstractDict || x isa NamedTuple ? collect(values(x)) : collect(x)
            src_taxed = any(r -> (tp = _sv_get(r, "tax_report", "total_taxes_paid"); _num1(tp) && _f1(tp) > 0), lst)
        end
        x = withdrawal_paths(x; strategy = strategy, inflation = inflation, frequency = freq_arg)
    end
    if src_taxed && tax_mode == "person" && _istrue(vorabpauschale)
        _warn(SimLev.chk_msg("b1.m_quelle_steuer"))
    end
    if !_is_wp(x)
        R = x isa Matrix{Float64} ? x :
            ((x isa AbstractArray && ndims(x) > 2) || (_numvec(x) === nothing && !(x isa RFrame && _e3_numarray(x)))) ? nothing :
            _as_matrix(x)   # RFrame wie R as.matrix; seit 1.6.5 Float64-Matrix ohne Kopie
        # Feld mit mehr als zwei Dimensionen oder Liste aus Matrizen: seit 1.6.4 abgelehnt (wie R)
        (R === nothing || isempty(R) || (x isa AbstractArray && ndims(x) > 2) ||
         (x isa AbstractVector && any(e -> e isa AbstractArray, x))) &&
            SimLev.chk_stop("ut2.wd_x", "withdrawal_simulation")
        any(v -> !isnan(v) && v < 0, R) && SimLev.chk_stop("ut2.wd_brutto", "withdrawal_simulation")
        any(isnan, R) && SimLev.chk_stop("rs.na", "withdrawal_simulation")              # seit 1.6.4 vor dem Median (wie R)
        _median(vec(R)) < 0.5 && SimLev.chk_stop("ut2.wd_brutto", "withdrawal_simulation")
        if infl_is_mat && size(inflation) != size(R)
            SimLev.chk_stop("rs.infl_dim", "withdrawal_simulation", size(R, 1), size(R, 2), size(inflation, 1), size(inflation, 2))
        end
        (infl_is_mat ? !_e3_numarray(inflation) : !_num1(inflation)) &&
            SimLev.chk_stop("ut2.wd_inflation", "withdrawal_simulation")
        # Inflation p. a. als Faktor je Periode (seit 1.6.7 im Kern, op 57 Art 5)
        I = infl_is_mat ? _matro(inflation) : fill(_wd_rv(5, Float64[], [_f1(inflation), _wd_ppy(frequency)], 1)[1], size(R))
        x = RList("returns" => R, "inflation" => I, "cape" => nothing, "base_rate" => nothing, "frequency" => frequency,
                  "historical" => false, "start_dates" => nothing, "weights" => nothing, "source" => "matrix";
                  class = "withdrawal_paths")
    end
    ppy = _wd_ppy(_get(x, "frequency"))
    R = _get(x, "returns"); I = _get(x, "inflation")
    (!(R isa AbstractMatrix) || size(R, 1) == 0 || size(R, 2) == 0) && SimLev.chk_stop("rs.keine_renditen", "withdrawal_simulation")
    # seit 1.6.5: Matrix{Float64} ohne Kopie (nur gelesen; bis 1.6.4 je Aufruf kopiert)
    R = _matro(R); I = _matro(I)
    (any(isnan, R) || any(isnan, I)) && SimLev.chk_stop("rs.na", "withdrawal_simulation")
    size(I) != size(R) && SimLev.chk_stop("rs.infl_passt", "withdrawal_simulation", size(I, 1), size(I, 2), size(R, 1), size(R, 2))
    xcape = _get(x, "cape"); xbase = _get(x, "base_rate")
    if br_is_mat
        base_rate = _mat(base_rate)
        if xbase === nothing && size(base_rate) != size(R)
            SimLev.chk_stop("rs.base_dim", "withdrawal_simulation", size(R, 1), size(R, 2), size(base_rate, 1), size(base_rate, 2))
        end
    end
    if years !== nothing || periods !== nothing           # ganze Jahre (oben geprüft): ganze Zahl von Perioden
        lz = periods === nothing ? Int(_round0(_f1(years) * ppy)) : Int(_f1(periods))
        # seit 1.6.7 Warnung, wenn die Laufzeit länger als die Pfade ist (bis 1.6.6 still gekürzt)
        lz > size(R, 1) && _warn(chk_msg("b9.laufzeit_lang", "withdrawal_simulation", lz, size(R, 1)))
        kr = min(size(R, 1), lz)
        R = R[1:kr, :]; I = I[1:kr, :]
        xcape === nothing || (xcape = _mat(xcape)[1:kr, :])
        xbase === nothing || (xbase = _mat(xbase)[1:kr, :])
        br_is_mat && (base_rate = base_rate[1:kr, :])
    end
    size(R, 1) % ppy != 0 && _warn(SimLev.chk_msg("b1.m_num1"))
    ny = cld(size(R, 1), ppy)
    nfy = size(R, 1) ÷ ppy
    rule["type"] == "cape" && xcape === nothing && SimLev.chk_stop("rs.cape", "withdrawal_simulation")
    CAPE = xcape !== nothing ? _mat(xcape) : zeros(size(R, 1), 0)
    BASE = xbase !== nothing ? _mat(xbase) : br_is_mat ? base_rate : fill(Float64(_f1(base_rate)), size(R))
    # Werte der Reihen (seit 1.6.4): Renditen endlich, Inflation als Brutto-Faktor endlich und > 0, CAPE und Basiszins
    # ohne NA (bis 1.6.3 rechnete der Kern NA als 0 bzw. "nur cape_a")
    SimLev.chk_nona(CAPE, fn, "cape", chk_msg("hinweis.cape"))
    SimLev.chk_nona(BASE, fn, "base_rate", chk_msg("hinweis.basiszins"))
    all(isfinite, R) || chk_stop("e3.werte", fn, "x (Renditen)")
    all(v -> isfinite(v) && v > 0, I) || chk_stop("e3.werte_bereich", fn, "inflation (Brutto-Faktoren je Periode)", chk_msg("bereich.gt", "0"))
    # seit 1.6.7: ohne Inflation (alle Faktoren 1, z. B. inflation = 0 als Standard) sind die Beträge nominal; Hinweis
    # und Beschriftung "nominal (inflation = 0)" statt "real, in Startkaufkraft"
    nominal = all(==(1), I)
    i_s = Float64[]; i_e = Float64[]; i_a = Float64[]
    for e in something(income, Any[])
        s0 = _get(e, "start", 1.0); e0 = _get(e, "end", _get(e, "end_", Inf))
        sv0 = _numvec(s0); ev0 = _numvec(e0)
        # seit 1.6.4 start ein ganzes Planjahr >= 1 (bis 1.6.3 lief start = Inf als "nie" und start <= 0
        # als Planjahr 1; kein Einkommen: Eintrag weglassen)
        (sv0 === nothing || length(sv0) != 1 || !isfinite(sv0[1]) || sv0[1] != trunc(sv0[1]) || sv0[1] < 1) &&
            SimLev.chk_stop("n2.einkommen_start", fn)
        # seit 1.6.4 ganze Planjahre (bis 1.6.3 start auf- und end abgerundet), end auch Inf
        # (start ist nach der ersten Prüfung ein ganzes Planjahr >= 1; seit 1.6.4 prüft die zweite nur end)
        if ev0 === nothing || length(ev0) != 1 || isnan(ev0[1]) || ev0[1] < sv0[1] || (isfinite(ev0[1]) && ev0[1] != trunc(ev0[1]))
            _stop(chk_msg("b1.m_num1_2"))
        end
        push!(i_s, sv0[1]); push!(i_e, ev0[1]); push!(i_a, Float64(_f1(_get(e, "amount"))))
    end
    # Einkommen je Planjahr (seit 1.6.7 im Kern, op 57 Art 6, ohne Umwandlung in Int wie R und Python): von start bis
    # end, nach dem Pfadende wirkt es nicht
    inc = _wd_rv(6, vcat(i_s, i_e, i_a), [ny, length(i_s)], ny)
    rp = _wd_param_vector(rule)
    kp = min(kp, Float64(size(R, 2)))
    # Tarifweg: zvE je Planjahr (nominal wie angegeben; income zählt nicht dazu) und Tarif wie in simulation()
    tariff_par = Float64[]; zve = Float64[]
    if tariff_on
        zve = _wd_zve(tax["income"]["taxable_income"], Int(ny), year1)
        tt = tax["income"]["tariff"] === nothing ? SimLev.tax_tariff() : tax["income"]["tariff"]
        ct = tax["church_tax"]
        ck = _wd_rv(12, Float64[], [ct === nothing ? NaN : Float64(ct)], 1)[1]   # Kirchensteuer als Anteil (Kern)
        tariff_par = _wd_tariff_par(tt, ck, tax["guenstigerpruefung"])
    end
    t0 = time()
    core = _wcore().wd_simulate(R, I, CAPE, BASE, ppy, _rule_code(rule["type"]), rp, timing == "start", start_value, inc,
                                tax_mode == "person", Float64(tax_rate), Float64(partial_exemption) / 100, Float64(sparer_pauschbetrag),
                                _istrue(vorabpauschale), Float64(sale_cost) / 100, Float64(cost_basis) / 100, Float64(loss_carryforward),
                                kp > 0 || horizon !== nothing,
                                lots === nothing ? Float64[] : lots["n"], lots === nothing ? Float64[] : lots["basis"],
                                lots === nothing ? Float64[] : lots["vp"], lots === nothing ? Int[] : lots["group"],
                                _wd_rv(4, Float64[], [Float64(sparer_pauschbetrag), spb_used1], 2)[1], horizon !== nothing,
                                tariff_par, zve)
    # seit 1.6.5: withdrawal_max_rate braucht ab dem zweiten Suchschritt nur die Erfolge je Pfad und die Gewichte
    if _WD_FAST[]
        succ = core["failed"] .== 0
        if horizon !== nothing
            H = min.(_draw_horizon(horizon, size(R, 2)), Int(ny))
            m = length(H)
            succ = _wd_rv(7, vcat(core["depletion_period"], H), [ppy, m, 1], 4m)[m+1:2m] .== 1   # op 57 Art 7
        end
        wf = _get(x, "weights")
        return RList("paths" => SimLev.RFrame("success" => succ),
                     "weights" => wf === nothing ? ones(size(R, 2)) : _dvec(wf))
    end
    sp = core["spending"]
    w0 = sp[1, :]
    gamma = Float64(gamma)
    ncol = size(sp, 2)
    # Konsumkennzahlen je Pfad im Kern (wd_metrics, core/withdrawal_core_impl.h): je Jahr nur über volle Planjahre
    # seit 1.6.4 mit horizon nicht für den vollen Zeitraum (die fünf Spalten werden unten mit den Kennzahlen bis
    # zum Horizont ersetzt; bis 1.6.3 hier gerechnet und verworfen); die volle PWR bleibt (Prüfung, Fehler wie bisher)
    mt = horizon === nothing ? _wcore().wd_metrics(sp, nfy, nothing, gamma, start_value) :
         RList((k => fill(NA, ncol) for k in ("mean_spending", "min_spending", "spending_drawdown", "ce_spending",
                                               "total_spending"))...)
    pwr = (ppy == 1 || size(R, 1) >= ppy) ?
          withdrawal_perfect_rate(_annual_real(RList("returns" => R, "inflation" => I, "frequency" => x["frequency"]))) : nothing
    pwr = pwr === nothing ? Union{Missing,Bool}[missing for _ in 1:ncol] :
          Float64[pwr[(i-1)%length(pwr)+1] for i in 1:ncol]
    # Erschöpfungsjahr je Pfad (seit 1.6.7 im Kern, op 57 Art 7)
    dep = _wd_rv(7, core["depletion_period"], [ppy, length(core["depletion_period"]), 0], length(core["depletion_period"]))
    cols = Pair{String,Any}["success" => core["failed"] .== 0, "depletion_year" => dep,
            "terminal_real" => core["terminal_real"], "terminal_nominal" => core["terminal_nominal"],
            "first_withdrawal" => w0, "mean_spending" => mt["mean_spending"],
            "min_spending" => mt["min_spending"], "spending_drawdown" => mt["spending_drawdown"],
            "ce_spending" => mt["ce_spending"], "total_spending" => mt["total_spending"], "taxes" => core["taxes_real"],
            "pwr" => pwr]
    paths = RFrame(cols...)
    sd = _get(x, "start_dates")
    sd === nothing || (paths["start"] = _todate(sd, "dates"))
    wealth = core["wealth"]
    if horizon !== nothing
        H = _draw_horizon(horizon, size(R, 2))
        if maximum(H) > ny
            _warn(chk_msg("m.num1_6", maximum(H), ny, ny))
            H = min.(H, ny)
        end
        m = length(H)
        dh = _wd_rv(7, vcat(core["depletion_period"], H), [ppy, m, 1], 4m)   # op 57 Art 7: Erfolg bis H, Jahr <= H
        paths["success_full"] = copy(paths["success"])
        paths["horizon"] = H
        paths["success"] = dh[m+1:2m] .== 1
        paths["depletion_year"] = dh[3m+1:4m]
        paths["terminal_real"] = Float64[core["wealth_end"][H[i]+1, i] for i in eachindex(H)]
        paths["taxes"] = Float64[core["taxes_end"][H[i]+1, i] for i in eachindex(H)]
        mt = _wcore().wd_metrics(sp, nfy, H, gamma, start_value)
        paths["mean_spending"] = mt["mean_spending"]; paths["min_spending"] = mt["min_spending"]
        paths["total_spending"] = mt["total_spending"]
        paths["spending_drawdown"] = mt["spending_drawdown"]; paths["ce_spending"] = mt["ce_spending"]
        if ppy == 1
            AR = _annual_real(RList("returns" => R, "inflation" => I, "frequency" => x["frequency"]))
            pc, st, path = _wcore().wd_pwr(AR, 0.0, H)     # PWR je Pfad bis zum Horizont (Prüfung je Pfad)
            if st != 0                                      # erster ungültiger Pfad: Fehler wie bisher
                withdrawal_perfect_rate(AR[1:H[path], path:path])
            end
            paths["pwr"] = pc
        else
            paths["pwr"] = fill(NA, length(H))
        end
        kp == 0 && (wealth = nothing)
    end
    # seit 1.6.7: Sicherheitsäquivalent gescheiterter Pfade NA mit Hinweis (bis 1.6.6 ein Wert, der nur an der
    # Untergrenze 1e-9 x start_value für Jahre ohne Konsum hing)
    ok_ = Bool.(paths["success"])
    if !all(ok_)
        ce_ = Float64.(paths["ce_spending"])
        ce_[.!ok_] .= NA
        paths["ce_spending"] = ce_
        _message(chk_msg("wd.ce_na", fn))
    end
    nominal && _message(chk_msg("wd.nominal", fn))
    w = _get(x, "weights")
    w = w === nothing ? ones(size(R, 2)) : _dvec(w)
    out = RList("paths" => paths, "spending" => sp, "planned" => core["planned"],
                 "wealth" => kp == 0 ? nothing : (kp < size(wealth, 2) ? wealth[:, 1:Int(kp)] : wealth), "rule" => rule, "start_value" => start_value,
                 "frequency" => x["frequency"], "years" => ny, "full_years" => nfy, "horizon" => horizon,
                 "historical" => _istrue(_get(x, "historical")), "weights" => w, "tax_mode" => tax_mode, "gamma" => gamma,
                 "timing" => timing, "source" => _get(x, "source"), "adopted" => length(adopted) > 0 ? adopted : nothing,
                 "nominal" => nominal, "elapsed" => time() - t0; class = "SimLevWithdrawal")
    tariff_on && (out["tariff_years"] = _wd_tariff_years(core["tariff_years"], Int(ny)))
    return out
end

"""Quelle von `withdrawal_simulation` in Renditepfade aufbereiten wie dort (Ergebnis, Wrapper-NAV, Studie, Liste von
Ergebnissen); andere Eingaben unverändert (seit 1.6.3, für die Suchschritte von `withdrawal_max_rate`: dieselben Zweige
und Argumente, die Meldungen dieser Zweige gab schon der erste Lauf aus)."""
function _wd_source(x, kw)
    x = SimLev.as_rframe(x)
    inflation = get(kw, :inflation, 0); inflation === nothing && (inflation = 0)
    years = get(kw, :years, nothing); periods = get(kw, :periods, nothing); freq_arg = get(kw, :frequency, nothing); strategy = get(kw, :strategy, nothing)
    if _is_result(x)
        return withdrawal_cohorts(x; inflation = inflation, years = (years === nothing || periods !== nothing) ? 30 : years,
                                  frequency = freq_arg, periods = periods)
    elseif SimLev.inherits(x, "SimLevWrapperNav")
        return withdrawal_cohorts(x; price = "nav", inflation = inflation, years = (years === nothing || periods !== nothing) ? 30 : years,
                                  frequency = freq_arg, periods = periods)
    elseif _is_study(x) || _is_result_list(x)
        return withdrawal_paths(x; strategy = strategy, inflation = inflation, frequency = freq_arg)
    end
    return x
end

# Argumente von withdrawal_simulation(), die withdrawal_max_rate() weiterreicht (ohne x, rule, keep_paths; R: formals)
const _WMR_ARGS = ("start_value", "inflation", "frequency", "strategy", "years", "timing", "income", "tax",
                   "partial_exemption", "base_rate", "vorabpauschale", "sale_cost", "cost_basis", "loss_carryforward",
                   "gamma", "horizon", "periods")
# withdrawal_max_rate: nur Erfolge je Pfad ab dem zweiten Suchschritt (seit 1.6.5; R .wd_reuse$fast)
const _WD_FAST = Ref(false)

"""
    withdrawal_max_rate(x, rule = withdrawal_rule("constant"); success = 0.95, lower = 0.5, upper = 20,
                        tol = 0.005, kwargs...)

Maximale Anfangsrate für eine Ziel-Erfolgsquote (Bisektion).

Bestimmt per Bisektion die höchste Entnahmerate (`rate` der Regel), bei der der (mit den Pfadgewichten
gewichtete) Anteil erfolgreicher Pfade mindestens `success` beträgt. Für die konstante Regel ohne Steuern und
Einkommen entspricht das dem Quantil der Perfect Withdrawal Rate (historisch: Minimum über alle Kohorten =
SWR). Jeder Suchschritt ruft `withdrawal_simulation()` mit `keep_paths = false` auf.

# Argumente
- `x`: Renditequelle wie in `withdrawal_simulation()`: `withdrawal_paths` (z. B. aus `withdrawal_cohorts()`,
  `withdrawal_paths()`, `bootstrap_pooled()`), Renditematrix, `SimLevResult`, Liste von `SimLevResult` oder
  `SimLevBootstrapStudy`.
- `rule`: Objekt aus `withdrawal_rule()`; dessen `rate` wird variiert (Standard:
  `withdrawal_rule("constant")`). Nur für Regeln, die `rate` nutzen; bei `one_over_n`, `vpw`, `abw`, `cape`
  und `hebeler` bricht die Funktion ab.
- `success`: Ziel-Erfolgsquote als Anteil (0.95 = 95 % der Pfade, Standard); 1 = historische SWR. Zulässig 0 <
  success <= 1 (95 statt 0.95 ist ein Fehler).
  Seit 1.7.0 gilt eine Erfolgsquote, die `success` bis auf die Rundung trifft (relativ 1e-12), als erreicht; gleiche
  Pfadgewichte wirken damit wie keine (bis 1.6.6 verfehlten sie eine Quote k / n knapp).
- `lower`, `upper`: Suchintervall für `rate` in Prozent (Standard 0.5 und 20).
- `tol`: Genauigkeit in Prozentpunkten (Standard 0.005; > 0). Es muss 0 <= lower < upper <= 100 gelten.
- `kwargs...`: weitere Argumente für `withdrawal_simulation()` (z. B. `inflation`, `tax`, `horizon`). Ein
  `horizon` aus `withdrawal_horizon()` mit `seed = nothing` wird einmal zu einem Startwert aufgelöst (ein Zug
  aus dem Zufallszustand von SimLev, `simlev_seed()`); alle Suchschritte vergleichen damit dieselben
  Laufzeiten.
  Seit 1.6.4 meldet ein unbekanntes Argument oder keep_paths (setzt die Funktion selbst) einen Fehler vor der Suche.

# Rückgabe
Rate in Prozent (Zahl; 4 = 4 %) mit Attribut `"success"` (erreichte Erfolgsquote als Anteil). `NA`, wenn schon
`lower` die Zielquote verfehlt; `upper`, wenn selbst `upper` sie erreicht.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = exp.(0.05 .+ 0.15 .* randn(rng, 30, 200))   # 30 Jahre, 200 Pfade
println(withdrawal_max_rate(R, withdrawal_rule("constant"); success = 0.9, inflation = 2))
```
"""
function withdrawal_max_rate(x, rule_pos = _MISSING; rule = _MISSING, success = 0.95, lower = 0.5, upper = 20, tol = 0.005, kwargs...)
    # seit 1.6.4: weitere Argumente vor der Suche prüfen (bis 1.6.3 MethodError); keep_paths setzt
    # withdrawal_max_rate() selbst
    SimLev.chk_dots(keys(kwargs), _WMR_ARGS, "withdrawal_max_rate"; taken = ["keep_paths"])
    x = SimLev.as_rframe(x)
    rule_pos === _MISSING || (rule = rule_pos)
    rule === _MISSING && (rule = withdrawal_rule("constant"))
    _is_rule(rule) || SimLev.chk_stop("klasse", "withdrawal_max_rate", "rule", "withdrawal_rule()")
    if rule["type"] in ("one_over_n", "vpw", "abw", "cape", "hebeler")
        _stop(chk_msg("b1.m_withdrawal_max_rate", rule["type"]))
    end
    success, lower, upper, tol = map(chk_scalar, (success, lower, upper, tol))   # Länge 1 wie Einzelwert
    if !_num1(success) || _f1(success) <= 0 || _f1(success) > 1
        hint = (_num1(success) && 1 < _f1(success) <= 100) ? "; Prozentangaben durch 100 teilen" : ""
        chk_stop("e.success_anteil", hint)   # seit 1.6.5 aus der Tabelle
    end
    if !_num1(lower) || !_num1(upper) || lower < 0 || upper > 100 || lower >= upper
        _stop(chk_msg("b1.m_num1_3"))
    end
    if !_num1(tol) || _f1(tol) <= 0
        _stop(chk_msg("b1.m_num1_4"))
    end
    lower = Float64(lower); upper = Float64(upper); success = Float64(success); tol = Float64(tol)
    # Ein Horizont mit seed = nothing wird einmal zu k aufgelöst; alle
    # Suchschritte ziehen damit dieselben Laufzeiten
    hz = get(kwargs, :horizon, nothing)
    if _is_horizon(hz) && _get(hz, "seed") === nothing && hz["type"] != "fixed"
        hz = copy(hz)
        hz["seed"] = SimLev.SLib.next_seed()
        kwargs = (; kwargs..., horizon = hz)
    end
    first = Ref(true)
    xs = Ref{Any}(nothing)   # seit 1.6.3: nach dem ersten (lauten) Lauf die Quelle einmal aufbereitet
    function f(rate)
        rl = copy(rule)
        rl["rate"] = rate
        s = if first[]
            withdrawal_simulation(x, rl; keep_paths = false, kwargs...)
        else
            xs[] === nothing && (xs[] = _quiet(() -> _no_messages(() -> _wd_source(x, kwargs))))
            _WD_FAST[] = true    # seit 1.6.5: nur Erfolge je Pfad
            try
                _quiet(() -> _no_messages(() -> withdrawal_simulation(xs[], rl; keep_paths = false, kwargs...)))
            finally
                _WD_FAST[] = false
            end
        end
        first[] = false
        return _weighted_mean(Float64.(s["paths"]["success"]), s["weights"])
    end
    mk(v, s) = RVector([v]; attrs = Dict{String,Any}("success" => s))
    # seit 1.6.7: Erfolgsquote, die die Zielquote bis auf die Rundung (relativ 1e-12, Regel _near_eq) trifft, gilt als
    # erreicht (bis 1.6.6 verfehlten gleiche Gewichte eine Quote k / n knapp; Ergebnis anders als ohne Gewichte)
    reicht(v) = v >= success || SimLev.Sensitivity._near_eq(Float64(v), Float64(success))
    s_lo = f(lower)
    reicht(s_lo) || return mk(NA, s_lo)
    s_up = f(upper)
    if reicht(s_up)
        # seit 1.6.5: Hinweis, dass das Ergebnis die Suchgrenze ist
        nie = rule["type"] == "percent" || (rule["type"] == "endowment" && _f1(rule["min_real"]) == 0)
        _warn(SimLev.chk_msg("b1.wmr_grenze", "withdrawal_max_rate", SimLev.chk_fmt(upper),
                             nie ? SimLev.chk_msg("b1.wmr_nie", rule["type"]) : ""))
        return mk(upper, s_up)
    end
    while true
        b = _wd_rv(8, [lower, upper], [tol], 2)   # seit 1.6.7 im Kern (op 57 Art 8): weiter, Mitte
        b[1] == 0 && break
        mid = b[2]
        # seit 1.6.4: Ende, wenn die Mitte keine neue Zahl mehr ist (tol unter dem Abstand benachbarter
        # Zahlen, z. B. 1e-15); bis 1.6.3 lief die Suche dann endlos
        (mid <= lower || mid >= upper) && break
        s_mid = f(mid)
        if reicht(s_mid)
            lower = mid; s_lo = s_mid
        else
            upper = mid
        end
    end
    return mk(lower, s_lo)
end

# ═══════════════════════════════════════════════════════════════════════════
# Zusammenfassung, Ausgabe, Grafik
# ═══════════════════════════════════════════════════════════════════════════

"Zusammenfassung (R: `summary.SimLevWithdrawal`)."
function _summary_wd(obj; probs = [0.05, 0.25, 0.5, 0.75, 0.95])
    probs = _dvec(SimLev.Bootstrap._check_probs(probs, "summary"))   # seit 1.6.7 (R .check_probs)
    p = obj["paths"]
    w = _dvec(obj["weights"])
    wq(v) = _wquantile(_dvec(v), w, probs)
    wm(v) = _weighted_mean(_dvec(v), w; na_rm = true)
    yrs = obj["years"]
    H = haskey(p, "horizon") ? p["horizon"] : nothing
    nfy = _get(obj, "full_years", yrs)
    spm = _mat(obj["spending"])
    function pick(y)
        j = H === nothing ? collect(1:size(spm, 2)) : findall(_wd_rv(9, H, [y], length(H)) .== 1)   # op 57 Art 9
        (y > nfy || isempty(j)) && return fill(NA, length(probs))
        return _wquantile(spm[y, j], w[j], probs)
    end
    succ = Bool.(p["success"])
    # seit 1.6.7: Laufzeiten je Pfad (kleinste, größte; op 57 Art 11) und Konsumzeilen Jahr 1, 10, 20, ... bis zum
    # letzten Jahr (bis 1.6.6 stets Jahr 1, 10, 20, 30)
    hr = H === nothing ? nothing : _wd_rv(11, H, Float64[], 5)[4:5]
    lastj = hr === nothing ? yrs : hr[2]
    jz = _wd_rv(15, Float64[], [lastj], 13)                  # op 57 Art 15: Zahl, Jahre 1, 10, 20, ..., letztes
    jahre = Int[Int(v) for v in jz[2:end][1:Int(jz[1])]]
    sby = NamedMat(permutedims(reduce(hcat, [pick(y) for y in jahre])); rownames = ["Jahr $y" for y in jahre])
    pwr = Float64[v === missing ? NA : Float64(v) for v in p["pwr"]]   # PWR ohne volle Jahre: missing wie R NA (bisher MethodError)
    # seit 1.6.7: ohne PWR (horizon mit Quartals- oder Monatsperioden, weniger als ein volles Jahr) swr NA ohne Warnung
    swr = if all(isnan, pwr)
        NA
    elseif _istrue(obj["historical"])
        o = _wd_rv(10, pwr, Float64[], 2)   # seit 1.6.7 im Kern (op 57 Art 10): min(na.rm = TRUE)
        o[2] == 1 && _warn("no non-missing arguments to min; returning Inf")
        o[1]
    else
        _wquantile(pwr, w, 0.05)[1]
    end
    return RList("rule" => obj["rule"], "n_paths" => SimLev.nrow(p), "years" => yrs, "historical" => obj["historical"],
                 "horizon_range" => hr, "nominal" => _istrue(_get(obj, "nominal")),
                 "success_rate" => wm(succ),
                 "depletion" => any(.!succ) ? _wquantile(_dvec(p["depletion_year"])[.!succ], w[.!succ], probs) : nothing,
                 "terminal_real" => wq(p["terminal_real"]),
                 "preserve_rate" => wm(_dvec(p["terminal_real"]) .>= obj["start_value"]),
                 "first_withdrawal" => wq(p["first_withdrawal"]),
                 "mean_spending" => wq(p["mean_spending"]), "min_spending" => wq(p["min_spending"]),
                 "spending_drawdown" => wq(p["spending_drawdown"]), "ce_spending" => wq(p["ce_spending"]),
                 "spending_by_year" => sby, "taxes" => wq(p["taxes"]), "pwr" => wq(pwr), "swr" => swr,
                 "probs" => probs, "start_value" => obj["start_value"], "tax_mode" => obj["tax_mode"], "gamma" => obj["gamma"],
                 # Median der Erschöpfungsjahre als 0,5-Quantil (seit 1.6.4; bis 1.6.3 das mittlere Element von probs)
                 "depletion_median" => any(.!succ) ? _wquantile(_dvec(p["depletion_year"])[.!succ], w[.!succ], [0.5])[1] : nothing,
                 "timing" => _get(obj, "timing"), "frequency" => _get(obj, "frequency");   # seit 1.6.7 (Zusatz der SWR-Zeile)
                 class = "summary.SimLevWithdrawal")
end

const _WLINE = repeat("═", 62)
_fw(s) = (r = SimLev.RFmt.format(s; width = 28); r isa AbstractString ? String(r) : String(first(r)))

function _print_summary_wd(io::IO, x)
    # Fehlwert als Gedankenstrich, rechtsbündig auf 10 Zeichen; nicht mit _sp("%10s"), das wie R bei %s
    # Bytes zählt (der Gedankenstrich hat in UTF-8 drei)
    function q(v; pct = false)
        join([isnan(z) ? " "^9 * "–" : pct ? _sp("%9.2f%%", z) : _sp("%10.0f", z) for z in _dvec(v)])
    end
    probs = _dvec(x["probs"])
    hdr = join([_sp("%10s", q_) for q_ in SimLev.Bootstrap._q_names(probs)])   # seit 1.6.7 Namensregel von R (.q_names)
    print(io, "\n", _WLINE, "\n")
    print(io, "                 SimLev Entnahme-Simulation                    \n")
    print(io, _WLINE, "\n\n")
    print(io, _sp("  Regel:            %s\n", _WD_LABELS[x["rule"]["type"]]))
    print(io, _sp("  Pfade:            %d %s über %d Jahre, Startvermögen %.0f\n", x["n_paths"],
                  _istrue(x["historical"]) ? "historische Kohorten" : "Pfade", x["years"], x["start_value"]))
    # seit 1.6.7: mit horizon die Laufzeit je Pfad (Erfolgsquote, Endvermögen und SWR gelten bis dorthin)
    hr = _get(x, "horizon_range")
    if hr !== nothing
        print(io, hr[1] == hr[2] ? _sp("  Laufzeit:         je Pfad %d Jahre\n", Int(hr[1])) :
                  _sp("  Laufzeit:         je Pfad %d bis %d Jahre\n", Int(hr[1]), Int(hr[2])))
    end
    print(io, _sp("  Steuern:          %s\n\n", x["tax_mode"] == "person" ? "deutsche Privatperson (vereinfacht)" : "keine"))
    print(io, _sp("  Erfolgsquote:     %.1f %% (Depot reicht für alle geplanten Entnahmen)\n", 100 * x["success_rate"]))
    print(io, _sp("  Kapitalerhalt:    %.1f %% (%s >= Start)\n", 100 * x["preserve_rate"],
                  _istrue(_get(x, "nominal")) ? "nominales Endvermögen" : "reales Endvermögen"))
    if _get(x, "depletion") !== nothing
        print(io, _sp("  Erschöpfung:      Median im Jahr %.0f (bei gescheiterten Pfaden)\n", x["depletion_median"]))
    end
    # seit 1.6.7: ohne PWR "nicht verfügbar" statt "NA %"
    swr_l = _istrue(x["historical"]) ? "SWR historisch (min. PWR)" : "SWR (5-%-Quantil PWR)"
    # seit 1.6.7: PWR und SWR gelten für jährliche Entnahme zu Jahresbeginn, auch bei timing = "end" oder
    # unterjährigen Perioden
    tm = _get(x, "timing"); fq = _get(x, "frequency")
    if something(tm, "start") != "start" || something(fq, "year") != "year"
        swr_l *= " (jährlich, Jahresbeginn)"
    end
    if isnan(Float64(x["swr"]))
        print(io, _sp("  %s: nicht verfügbar (ohne volles Planjahr bzw. mit horizon nur bei Jahresperioden)\n", swr_l))
    else
        print(io, _sp("  %s: %.2f %% der Startsumme\n", swr_l, x["swr"]))
    end
    # seit 1.6.7: ohne Inflation "nominal (inflation = 0)"; die Zeile "Entnahme Jahr 1" (gleich "Konsum Jahr 1") entfällt
    print(io, _sp("\n  %s%s\n", _fw(_istrue(_get(x, "nominal")) ? "nominal (inflation = 0)" : "real, in Startkaufkraft"), hdr))
    print(io, _sp("  %s%s\n", _fw("Endvermögen"), q(x["terminal_real"])))
    sby = x["spending_by_year"]
    for (i, r) in enumerate(sby.rownames)
        print(io, _sp("  %s%s\n", _fw("Konsum " * r), q(sby.data[i, :])))
    end
    print(io, _sp("  %s%s\n", _fw("Konsum Durchschnitt"), q(x["mean_spending"])))
    print(io, _sp("  %s%s\n", _fw("Konsum Minimum"), q(x["min_spending"])))
    print(io, _sp("  %s%s\n", _fw(_sp("Sicherheitsäquiv. (g=%g)", x["gamma"])), q(x["ce_spending"])))
    print(io, _sp("  %s%s\n", _fw("Max. Konsumrückgang"), q(100 .* _dvec(x["spending_drawdown"]); pct = true)))
    print(io, _sp("  %s%s\n", _fw("PWR"), q(x["pwr"]; pct = true)))
    x["tax_mode"] == "person" && print(io, _sp("  %s%s\n", _fw("Steuern gesamt"), q(x["taxes"])))
    print(io, "\n", _WLINE)   # ohne abschließenden Zeilenumbruch
end

"R `print.SimLevWithdrawal(x, ...)`: druckt `summary(x, ...)`; `probs` geht an summary, andere Schlüsselwörter ignoriert (wie R)."
function _print_wd(io::IO, x; kw...)
    _print_summary_wd(io, _summary_wd(x; (k => v for (k, v) in kw if k === :probs)...))
    return nothing
end

"Fächer des realen Vermögens und des realen Jahreskonsums als SVG (R: `plot.SimLevWithdrawal`)."
function _plot_wd(x; probs = [0.05, 0.25, 0.5, 0.75, 0.95], width = 900, height = 380)
    probs = _dvec(probs)
    isempty(probs) && chk_stop("fa.probs_leer", "plot")      # seit 1.6.4 (bis 1.6.3 BoundsError)
    w = _dvec(x["weights"])
    panels = Any[]
    # keep_paths = k < Pfade: Vermögensfächer mit den Gewichten der behaltenen Spalten, Konsum mit allen;
    # Titel mit Zusatz, ebenso als Attribut `title` der Tabelle `wealth` in `data`
    spm = _mat(x["spending"])
    title = nothing
    # seit 1.6.7: ohne Inflation Titel und y-Achse "nominal"
    nom = _istrue(_get(x, "nominal"))
    vt = nom ? "Vermögen (nominal)" : "Reales Vermögen"
    if _get(x, "wealth") !== nothing
        wm = _mat(x["wealth"])
        kk, nn = size(wm, 2), size(spm, 2)
        kk < nn && (title = _sp("%s (erste %d von %d Pfaden)", vt, kk, nn))
        push!(panels, (wm, title === nothing ? vt : title, 0, w[1:kk]))
    end
    push!(panels, (spm, nom ? "Konsum je Jahr (nominal)" : "Realer Konsum je Jahr", 1, w))
    np = length(panels)
    pw = width / np
    data = SimLev.RList()
    # Spaltennamen der Quantile seit 1.6.7 nach der Namensregel von R (.q_names: q05, q02.5; bis 1.6.6 "%g")
    qn = String[String(q_) for q_ in SimLev.Bootstrap._q_names(probs)]
    io = IOBuffer()
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\" font-size=\"12\">\n")
    print(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>\n")
    k = length(probs)
    for (pi_, (M, main, x0, wp)) in enumerate(panels)
        Qr = reduce(hcat, [_wquantile(M[i, :], wp, probs) for i in 1:size(M, 1)])
        Q = Qr ./ 1000
        xs = collect(x0:x0+size(M, 1)-1)
        # dargestellte Werte unskaliert (gezeichnet in Tausend)
        data[x0 == 0 ? "wealth" : "spending"] = SimLev.RFrame("year" => xs, (qn[i] => Float64[Qr[i, j] for j in eachindex(xs)] for i in eachindex(qn))...)
        x0 == 0 && title !== nothing && (SimLev.attrs(data["wealth"])["title"] = title)
        fin = filter(isfinite, vec(Q))
        ylo, yhi = isempty(fin) ? (0.0, 1.0) : (minimum(fin), maximum(fin))
        yhi == ylo && (yhi = ylo + 1)
        xlo, xhi = first(xs), max(last(xs), first(xs) + 1)
        ox = (pi_ - 1) * pw
        ml, mr, mt, mb = 60, 15, 35, 45
        aw, ah = pw - ml - mr, height - mt - mb
        sx(v) = ox + ml + (v - xlo) / (xhi - xlo) * aw
        sy(v) = mt + ah - (v - ylo) / (yhi - ylo) * ah
        print(io, "<text x=\"", ox + pw / 2, "\" y=\"20\" text-anchor=\"middle\" font-weight=\"bold\">", main, "</text>\n")
        print(io, "<rect x=\"", ox + ml, "\" y=\"$mt\" width=\"$aw\" height=\"$ah\" fill=\"none\" stroke=\"black\"/>\n")
        print(io, "<text x=\"", ox + ml + aw / 2, "\" y=\"", height - 10, "\" text-anchor=\"middle\">Jahr</text>\n")
        # seit 1.6.5: Achsenmarken mit Zahlen (r_pretty) und y-Beschriftung wie R (bis 1.6.4 ohne)
        for tv in SimLev.r_pretty(Float64(xlo), Float64(xhi))
            xlo <= tv <= xhi || continue
            print(io, @sprintf("<line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\" stroke=\"black\"/><text x=\"%.2f\" y=\"%.2f\" text-anchor=\"middle\">",
                               sx(tv), mt + ah, sx(tv), mt + ah + 5, sx(tv), mt + ah + 18), SimLev.r_sprintf("%g", Float64(tv)), "</text>\n")
        end
        for tv in SimLev.r_pretty(ylo, yhi)
            ylo <= tv <= yhi || continue
            print(io, @sprintf("<line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\" stroke=\"black\"/><text x=\"%.2f\" y=\"%.2f\" text-anchor=\"end\" dominant-baseline=\"middle\">",
                               ox + ml - 5, sy(tv), ox + ml, sy(tv), ox + ml - 8, sy(tv)), SimLev.r_sprintf("%g", Float64(tv)), "</text>\n")
        end
        print(io, @sprintf("<text x=\"%.2f\" y=\"%.2f\" text-anchor=\"middle\" transform=\"rotate(-90 %.2f %.2f)\">Tsd. (%s)</text>\n",
                           ox + 14, mt + ah / 2, ox + 14, mt + ah / 2, nom ? "nominal" : "Startkaufkraft"))
        for i in 1:(k ÷ 2)
            up = [string(@sprintf("%.2f", sx(xs[j])), ",", @sprintf("%.2f", sy(Q[i, j]))) for j in eachindex(xs) if isfinite(Q[i, j])]
            dn = [string(@sprintf("%.2f", sx(xs[j])), ",", @sprintf("%.2f", sy(Q[k+1-i, j]))) for j in reverse(eachindex(xs)) if isfinite(Q[k+1-i, j])]
            print(io, "<polygon fill=\"#2C6E9B\" fill-opacity=\"0.18\" stroke=\"none\" points=\"", join(vcat(up, dn), " "), "\"/>\n")
        end
        mid = cld(k, 2)
        pts = [string(@sprintf("%.2f", sx(xs[j])), ",", @sprintf("%.2f", sy(Q[mid, j]))) for j in eachindex(xs) if isfinite(Q[mid, j])]
        print(io, "<polyline fill=\"none\" stroke=\"#2C6E9B\" stroke-width=\"2\" points=\"", join(pts, " "), "\"/>\n")
    end
    print(io, "</svg>\n")
    svg = String(take!(io))
    return (svg, data)
end

# ═══════════════════════════════════════════════════════════════════════════
# Laufzeitmodell
# ═══════════════════════════════════════════════════════════════════════════

"""
    withdrawal_horizon(type = "fixed"; years = nothing, prob = nothing, min = nothing, max = nothing,
                  mean = nothing, sd = nothing, mode = nothing, seed = 1)

Laufzeit der Entnahmephase nach eigenen Annahmen.

Beschreibt, wie lange die Entnahmephase dauern soll - fest oder als Verteilung nach eigenen Vorgaben. Jeder
Pfad von `withdrawal_simulation()` erhält eine eigene Laufzeit, gezogen mit festem Startwert (gleiche
Laufzeiten bei wiederholten Aufrufen; mit `seed = nothing` je Aufruf andere, außer innerhalb von
`withdrawal_max_rate()`).

# Argumente
- `type`: Verteilung: `"fixed"` (Standard), `"uniform"`, `"discrete"`, `"normal"`, `"triangular"` oder
  `"sample"` (siehe oben). Fehlende Pflichtparameter führen zu einem Fehler.
- `years`: Laufzeit(en) in Jahren: feste Laufzeit (`fixed`), mögliche Laufzeiten (`discrete`) bzw. Stichprobe
  (`sample`). Bei `discrete` und `sample` ist auch ein einzelner Wert erlaubt (dann immer diese Laufzeit).
  Seit 1.6.4 ganze Zahlen von 1 bis 100 (vorher wurden gebrochene Laufzeiten abgeschnitten).
- `prob`: `discrete`: Wahrscheinlichkeiten je Eintrag von `years` (gleiche Länge, >= 0, Summe > 0; werden
  normiert).
- `min`, `max`: Untere und obere Grenze in Jahren (`uniform`, `normal`, `triangular`); `min <= max`.
  Seit 1.6.4 ganze Zahlen von 1 bis 100.
- `mean`, `sd`: `normal`: Mittelwert und Standardabweichung in Jahren.
- `mode`: `triangular`: häufigster Wert in Jahren.
- `seed`: Startwert für die Ziehung der Laufzeiten (Standard 1; ganze Zahl mit |seed| < 2^53); der
  Zufallszustand von SimLev bleibt dann unverändert. `nothing` = bei jeder Ziehung wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), jede Ziehung ist anders;
  `withdrawal_max_rate()` löst `nothing` einmal auf und nutzt in allen Suchschritten dieselben Laufzeiten.
  `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevHorizon` (Liste mit `type`, `seed` und den benötigten Parametern) zur Übergabe an das
Argument `horizon` von `withdrawal_simulation()` bzw. `withdrawal_max_rate()`. Ausgabe mit `print()` (siehe
SimLevWithdrawal-methods).

# Details
- fixed: `years`: feste Laufzeit.
- uniform: `min`, `max`: ganzzahlig gleichverteilt.
- discrete: `years`, `prob`: eigene Wahrscheinlichkeiten je Laufzeit, z. B. `years = [25, 30, 35, 40], prob =
  [.3, .4, .2, .1]`.
- normal: `mean`, `sd`, `min`, `max`: gerundet und auf `[min, max]` begrenzt.
- triangular: `min`, `mode`, `max` mit `min <= mode <= max`.
- sample: `years`: eigene Stichprobe von Laufzeiten, aus der mit Zurücklegen gezogen wird.

Gezogene Laufzeiten sind ganze Jahre (bei `normal` und `triangular` gerundet) und sind
mindestens 1 Jahr. Laufzeiten über der Pfadlänge kürzt `withdrawal_simulation()` mit Warnung. Die
Laufzeit-Parameter `years`, `min`, `max`, `mean` und `mode` müssen > 0 sein (sonst Fehler); seit 1.6.4
sind `years`, `min` und `max` ganze Zahlen von 1 bis 100 (vorher abgeschnitten).

# Beispiel
```julia
using SimLev, Random
h = withdrawal_horizon("discrete"; years = [25, 30, 35, 40], prob = [0.3, 0.4, 0.2, 0.1])
R = exp.(0.05 .+ 0.15 .* randn(MersenneTwister(1), 40, 500))
println(withdrawal_simulation(R, withdrawal_rule("constant"; rate = 4); inflation = 2, horizon = h))
```
"""
function withdrawal_horizon(type_pos = nothing; type = type_pos, type_ = type, years = nothing, prob = nothing, min = nothing, max = nothing,
                       mean = nothing, sd = nothing, mode = nothing, seed = 1)
    t = _e3_match_arg(type_, ("fixed", "uniform", "discrete", "normal", "triangular", "sample"), "withdrawal_horizon", "type")
    min, max, mean, sd, mode, seed = map(chk_scalar, (min, max, mean, sd, mode, seed))   # Länge 1
    t == "fixed" && (years = chk_scalar(years))
    need = Dict("fixed" => ["years"], "uniform" => ["min", "max"], "discrete" => ["years", "prob"],
                "normal" => ["mean", "sd", "min", "max"], "triangular" => ["min", "mode", "max"], "sample" => ["years"])[t]
    given = Dict{String,Any}("years" => years, "prob" => prob, "min" => min, "max" => max, "mean" => mean, "sd" => sd, "mode" => mode)
    miss = [k for k in need if given[k] === nothing]
    isempty(miss) || _stop(chk_msg("m.withdrawal_horizon", t, join(miss, ", ")))
    # seit 1.6.5: Argumente, die der Typ nicht nutzt, mit Warnung und ohne Prüfung
    unused = [k for k in ("years", "prob", "min", "max", "mean", "sd", "mode") if given[k] !== nothing && !(k in need)]
    isempty(unused) || _warn(SimLev.chk_msg("b1.hz_unbenutzt", "withdrawal_horizon('$t')", join(unused, ", "), t))
    for k in need
        v = given[k]
        multi = k == "prob" || (k == "years" && t in ("discrete", "sample"))
        a = _numvec(v)
        if a === nothing || isempty(a) || any(!isfinite, a) || (!multi && length(a) != 1)
            SimLev.chk_stop(multi ? "e2.zahlen_endlich" : "zahl", "withdrawal_horizon('$t')", k)
        end
    end
    for k in [k for k in need if k in ("years", "min", "max", "mean", "mode")]
        any(_numvec(given[k]) .<= 0) &&
            SimLev.chk_stop("ut2.laufzeit_pos", "withdrawal_horizon('$t')", k)
    end
    # seit 1.6.4: Laufzeiten in ganzen Jahren (bis 1.6.3 still abgeschnitten) und höchstens 100 Jahre
    fnt = "withdrawal_horizon('$t')"
    for k in [k for k in need if k in ("years", "min", "max")]
        if k == "years" && t in ("discrete", "sample")
            SimLev.chk_intvec(_numvec(given[k]), fnt, k)
        else
            SimLev.chk_int1(given[k], fnt, k)
        end
        SimLev.chk_max(_numvec(given[k]), SimLev.SL_MAX_JAHRE, fnt, k)
    end
    if t == "discrete"
        yv, pv = _numvec(years), _numvec(prob)
        (length(yv) != length(pv) || any(pv .< 0) || _rsum(pv) <= 0) &&
            _stop(chk_msg("b1.m_withdrawal_horizon"))
    end
    "min" in need && "max" in need && _f1(min) > _f1(max) && SimLev.chk_stop("rs.min_max", fnt)
    t == "normal" && (_f1(mean) < _f1(min) || _f1(mean) > _f1(max)) && _warn(SimLev.chk_msg("b1.hz_mean", fnt))   # seit 1.6.5
    if t == "triangular" && (mode < min || mode > max)
        SimLev.chk_stop("ut2.mode", "withdrawal_horizon('triangular')")
    end
    t == "normal" && sd < 0 && SimLev.chk_stop("ut2.sd", "withdrawal_horizon('normal')")
    seed === nothing || SimLev.SLib.check_seed(seed, "withdrawal_horizon")          # ganze Zahl, |seed| < 2^53
    out = RList("type" => t, "seed" => seed; class = "SimLevHorizon")
    for k in need
        out[k] = _rval(given[k])
    end
    return out
end

"`seq(a, b)` (Schritt 1; seit 1.6.7 C-Kern `sl_r_seq_colon` über `RStats.seq_colon`)."
_seq_from_to(a, b) = SimLev.RStats.seq_colon(a, b)

"Laufzeiten ziehen (R: `.draw_horizon`); ganzzahlig, mindestens 1."
function _draw_horizon(h, n)
    n = Int(n)
    # seit 1.6.7 im Kern (core/slc_wd.cpp, sl_wd_draw_horizon); Hauptstrom aus h["seed"], "fixed" zieht nicht
    t = h["type"]
    ty = findfirst(==(t), ("fixed", "uniform", "discrete", "normal", "triangular", "sample")) - 1
    g(k) = (v = _get(h, k); v === nothing ? 0.0 : Float64(_f1(v)))
    par = Float64[g("min"), g("max"), t == "normal" ? g("mean") : g("mode"), g("sd")]
    yv = _get(h, "years")
    vals = yv === nothing ? Float64[] : _dvec(yv)
    prob = t == "discrete" ? _dvec(h["prob"]) : nothing
    rs = t == "fixed" ? nothing : SimLev.SLib.main_stream(_get(h, "seed"), "withdrawal_horizon")
    return Int[Int(v) for v in SimLev.SLib.wd_draw_horizon(ty, par, vals, prob, n, rs)]
end

"Betrag oder Alter in der Anzeige (seit 1.6.5; R `.wd_fmt_betrag`)."
function _wd_fmt_betrag(v)
    v = Float64(v)
    return (isfinite(v) && v == round(v) && abs(v) < 1e15) ? _sp("%.0f", v) : _sp("%.15g", v)
end

function _print_horizon(io::IO, x)
    # seit 1.6.5: mit seed = nothing Zufallszustand nach der Anzeige zurücksetzen (angezeigte Zahlen wie
    # bisher; bis 1.6.4 verbrauchte schon das Anzeigen Zufallszahlen)
    if x["seed"] === nothing && x["type"] != "fixed"
        G = SimLev.SLib._G
        SimLev.SLib._global_check()
        old = G.s
        d = try
            _draw_horizon(x, 20000)
        finally
            G.s = old
        end
    else
        d = _draw_horizon(x, 20000)
    end
    k = _wd_rv(11, d, Float64[], 5)   # seit 1.6.7 im Kern (op 57 Art 11): Mittel, Median, 0,9-Quantil, Bereich
    print(io, _sp("Laufzeit der Entnahmephase (%s): Mittel %.1f Jahre, Median %g, 90 %%-Quantil %g, Bereich %g bis %g\n",
                  x["type"], k[1], k[2], k[3], k[4], k[5]))
end

function __init__()
    SimLev.register_print!("withdrawal_rule", _print_rule)
    SimLev.register_print!("SimLevWithdrawal", _print_wd)
    SimLev.register_print!("summary.SimLevWithdrawal", _print_summary_wd)
    SimLev.register_print!("SimLevHorizon", _print_horizon)
    # Argumente ohne Namen wie R summary(object, probs) (seit 1.6.5; bis 1.6.4 still übergangen)
    SimLev.register_summary!("SimLevWithdrawal", (x, args...; kw...) -> _summary_wd(x; (Symbol(k) => v for (k, v) in zip(("probs",), args))..., kw...))
    SimLev.register_plot!("SimLevWithdrawal", SimLev._plot_method(_plot_wd, "SimLevWithdrawal"))
end

end # module
