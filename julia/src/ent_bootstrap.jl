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

"Wie `_mat`, aber ohne Kopie bei `Matrix{Float64}` (nur lesende Aufrufer; seit 1.6.5)."
_matro(x::Matrix{Float64}) = x
_matro(x::NamedMat) = x.data isa Matrix{Float64} ? x.data : _mat(x)
_matro(x) = _mat(x)

# ── numerische R-Bausteine ────────────────────────────────────────────────

_rsum(x) = SimLev.r_sum(x)

"`stats::weighted.mean(x, w, na.rm)` (Standardmethode)."
function _weighted_mean(x, w; na_rm = false)
    x = _dvec(x); w = _dvec(w)
    length(w) != length(x) && _stop("'x' and 'w' must have the same length")
    x_w = Vector{Float64}(vcat(x, w)); o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ent_wmean(x_w, length(x_w), Float64(length(x)), na_rm ? 1.0 : 0.0, o, length(o)))
    return o[1]   # seit 1.7.0 im Kern (ent_wmean)
end

"`suppressWarnings(f())`."
_quiet(f) = Base.CoreLogging.with_logger(f, Base.CoreLogging.NullLogger())
"`suppressMessages(f())`: Meldungen verwerfen (nur die laufende Aufgabe, siehe `RParallel`)."
_no_messages(f) = SimLev.RParallel.suppress_messages(f)

_istrue(x) = x === true || (x isa AbstractVector && length(x) == 1 && x[1] === true)

# ═══════════════════════════════════════════════════════════════════════════
# bootstrap_study()
# ═══════════════════════════════════════════════════════════════════════════

_is_study(x) = x isa RList && SimLev.inherits(x, "SimLevBootstrapStudy")

"""
    _keep_count(x, n, who)

Anzahl behaltener Pfade aus `keep_paths` (R: `.keep_count`): `true` = alle Pfade, `false` oder 0 =
keine, ganze Zahl k ≥ 1 = die ersten k Pfade (k > n: still alle). Logisch wird vor der Ganzzahl geprüft (`Bool` ist
in Julia eine Ganzzahl). Fehler bei NA, Text, Vektor, negativen oder nicht ganzen Zahlen. Ergebnis: Anzahl in `0..n`
(Float64; `n` darf `Inf` sein).
"""
function _keep_count(x, n, who)
    x = chk_scalar(x)   # Länge 1 wie Einzelwert
    x isa Bool && return x ? Float64(n) : 0.0
    ok = x isa Real && !(x isa Bool) && isfinite(Float64(x)) && Float64(x) >= 0 && Float64(x) == _round0(Float64(x))
    ok || chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
    return min(Float64(x), Float64(n))
end

"Einfaches `deparse()` für Argumentwerte in Fehlermeldungen."
function _deparse(v)
    v === nothing && return "NULL"
    v isa Bool && return v ? "TRUE" : "FALSE"
    v isa AbstractString && return "\"" * escape_string(v) * "\""
    v isa Real && return _as_char(v)
    if v isa AbstractVector
        isempty(v) && return "NULL"
        length(v) == 1 && return _deparse(v[1])
        return "c(" * join([_deparse(x) for x in v], ", ") * ")"
    end
    return string(v)
end

"Gewichtete Quantile (gewichteter Typ 7, Akinshin 2023), R: `.wquantile`; seit 1.7.0 im Kern (ent_wquantile, mit
R's Regeln für Gewichte anderer Länge)."
function _wquantile(x, w, probs)
    x = _dvec(x); w = _dvec(w); probs = _dvec(probs)
    np_ = length(probs)
    x_q = Vector{Float64}(vcat(x, w, probs)); r = Vector{Float64}(undef, np_ + 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ent_wquantile(x_q, length(x_q), Float64(length(x)), Float64(length(w)), Float64(np_),
                                                         r, length(r)))
    _wq_meldung(r[np_ + 1], r[np_ + 2])
    return r[1:np_]
end

"""Spaltennamen der Quantile (seit 1.6.5; R `.q_names`): ganze Prozente "q05", sonst mit so vielen
Nachkommastellen wie nötig ("q02.5"); bis 1.6.4 gerundet ("q02", doppelte Namen)."""
function _q_names(probs)
    out = String[]
    for p0 in probs
        p = 100 * Float64(p0)
        if abs(p - _round0(p)) < 1e-8
            push!(out, @sprintf("q%02d", Int(_round0(p))))
            continue
        end
        d = 1
        while d < 8 && abs(p - round(p; digits = d)) >= 1e-8
            d += 1
        end
        push!(out, "q" * Printf.format(Printf.Format("%0$(d + 3).$(d)f"), p))
    end
    return out
end

"probs der Zusammenfassungen (seit 1.6.5; R `.check_probs`): Zahlen von 0 bis 1 ohne NA, doppelte einmal."
function _check_probs(probs, fn)
    vals = probs isa Union{AbstractVector,Tuple} ? collect(Any, probs) : Any[probs]
    ok = !isempty(vals) && all(v -> v isa Real && !(v isa Bool) && !isnan(Float64(v)) && 0 <= Float64(v) <= 1, vals)
    ok || chk_stop("b1.probs", fn)
    out = Float64[]
    for v in vals
        Float64(v) in out || push!(out, Float64(v))
    end
    return out
end
