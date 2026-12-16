# ─────────────────────────────────────────────────────────────────────────────
# Ergebnisobjekt der Simulation (R-Klasse `SimLevResult`) mit print und summary
# (print.SimLevResult, summary.SimLevResult, print.summary.SimLevResult)
# ─────────────────────────────────────────────────────────────────────────────

# ── Ergebnisobjekt (R-Klasse SimLevResult) ─────────────────────────────────

"""
Text von `print(summary(result))` aus dem R-Paket (ohne abschließenden Zeilenumbruch).

# Argumente
- `x`: Ergebnis von `summary(result)` (`SimLevSummary`).
"""
function format_summary(x)
    inherits(x, "summary.SimLevResult") || chk_stop("klasse", "format_summary", "x", "summary(<SimLevResult>)")   # seit 1.6.4
    s = x["statistics"]
    n_days = x["n_days"]
    ext = _is_true(get(x, "external_flows", false))
    io = IOBuffer()
    ln(t) = println(io, t)
    ln(""); ln(_RULE); ln("                    SimLev Zusammenfassung                    "); ln(_RULE); ln("")
    ln(r_sprintf("  Zeitraum:         %s (%.1f Jahre)", _n_tage(n_days), x["n_years"]))
    sc = get(x, "start_capital", nothing)
    (sc !== nothing && !_isna(sc)) && ln(r_sprintf("  Startkapital:     %.2f EUR", sc))
    ln(r_sprintf("  Depotwert Starttag: %.2f EUR", x["start_value"]))
    ln(r_sprintf("  Ende:             %.2f EUR", x["end_value"]))
    pct(v, metric, suffix = "") = _isna(v) ? _undef_text(x, metric) : r_sprintf("%+.2f%%%s", v * 100, suffix)
    if ext
        ln(r_sprintf("  Eingezahlt:       %.2f EUR (Start + Sparraten)", x["invested"]))
        ln(r_sprintf("  Gesamtrendite (zeitgewichtet): %+.2f %%", x["total_return_twr"] * 100))
        ln(r_sprintf("  Gewinn je eingezahltem EUR:    %+.2f %% (Endwert %.2f EUR / Eingezahlt %.2f EUR - 1)",
                     x["return_on_invested"] * 100, x["end_value"], x["invested"]))
        ln("  CAGR:             " * pct(x["cagr"], "cagr", " (geldgewichtet, XIRR)"))
        ln("  TTWROR:           " * pct(x["ttwror"], "ttwror", " (zeitgewichtet)"))
    else
        ln(r_sprintf("  Gesamtrendite:    %+.2f%%", x["total_return"] * 100))
        ln("  CAGR:             " * pct(x["cagr"], "cagr"))
        ln("  TTWROR:           " * pct(x["ttwror"], "ttwror"))
    end
    ln("")
    fmt(v, p = false) = _isna(v) ? "–" : (p ? r_sprintf("%.2f%%", v * 100) : r_sprintf("%.3f", v))
    rows = ["Sharpe" => fmt(s["sharpe"]), "Sortino" => fmt(s["sortino"]), "Calmar" => fmt(s["calmar"]),
            "Omega" => fmt(s["omega"]), "Gain/Pain" => fmt(s["gain_to_pain"]), "Serenity" => fmt(s["serenity"]),
            "Martin" => fmt(s["martin_ratio"]), "Max. DD" => fmt(s["max_drawdown"], true),
            "Mittl. DD/Tag" => fmt(s["average_drawdown"], true), "Ulcer" => fmt(s["ulcer_index"]),
            "Längster DD" => r_sprintf("%d d", s["longest_drawdown"]),
            "Mittl. Erholung" => (_isna(s["avg_recovery_time"]) ? "–" : r_sprintf("%.0f d", s["avg_recovery_time"]))]
    for (k, v) in rows
        ln("  " * rpad(k, 16) * " " * v)
    end
    ext && ln("  (Drawdowns zeitgewichtet; Calmar, Serenity, Martin mit TTWROR)")
    n_days < 365 && ln("  " * chk_msg("e.kurz_jahr", _n_tage(n_days)))   # seit 1.6.5
    tr = get(x, "tax_report", nothing)   # seit 1.7.0: gezahlte Steuern, sobald mit tax_profile() gerechnet wurde
    if tr !== nothing && (get(x, "tax_profile", false) === true || tr["total_taxes_paid"] > 0)
        ln(r_sprintf("  %s %.2f EUR", rpad("Gezahlte Steuern", 16), tr["total_taxes_paid"]))
    end
    ln("")
    print(io, _RULE)
    return String(take!(io))
end

register_print!("summary.SimLevResult", (io, x) -> print(io, format_summary(x)))

"""
    summary(result::SimLevResult; verbose = false, io = stdout)

Zusammenfassung wie R's `summary.SimLevResult`: gibt ein `SimLevSummary`
(R-Klasse `summary.SimLevResult`) zurück, dessen Druckausgabe der R-Methode
entspricht; mit `verbose = true` wird sie zusätzlich auf `io` gedruckt.
Ebenso über das generische `r_summary(result)`.
"""
function Base.summary(x::SimLevResult; verbose::Bool = false, io::IO = stdout)
    res = _summary_result(x)
    verbose && println(io, format_summary(res))
    return res
end
