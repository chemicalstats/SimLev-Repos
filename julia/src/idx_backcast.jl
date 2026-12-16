# Backcast – Gegenstück zu r/R/kon_backcast.R und python/simlev/_kon_backcast.py
#
# Verlängert die Historie eines ETF/ETP (auch gehebelt oder invers) über
# dessen Auflegung hinaus:
#   1. backcast_fit()  passt die Modellparameter auf dem Überlappungszeitraum
#                      von Produkt und Basisindex an,
#   2. backcast()      rechnet das Produkt zurück und verkettet mit der echten
#                      Kursreihe.
#
# Strukturmodell:
#   r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
#       - spread * m(L) * T_t / rate_basis - drag * T_t / 365
# PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.

"""
    _resolve_series(x, data, what; default = 0)

Zeitreihe aus flexibler Nutzerangabe auflösen (R: `.resolve_series`):
`nothing` (→ `default`), Skalar, Vektor der Länge `nrow(data)`, Spaltenname
in `data`, `RFrame(date, value)` als Stufenfunktion oder benannter Vektor mit
Datumsnamen (Wert gilt ab diesem Datum). Liefert einen Float64-Vektor der
Länge `nrow(data)`.
"""
# seit 1.7.0 vorher = false (Lückenregel, nie rückwärts füllen): vor dem ersten Datum einer Tabelle bzw. dem ersten Wert
# einer Spalte NA (bis 1.6.6 und mit vorher = true der erste Wert)
function _resolve_series(x, data, what; default = 0, vorher::Bool = true)
    data = SimLev.as_rframe(data)
    n = DP._nrow(data)
    x === nothing && return fill(Float64(default), n)
    # seit 1.6.5: Vektor von Paaren "Datum" => Zahl ist ein benannter Vektor (bis 1.6.4 als Tabelle gedeutet)
    x = _pairs_as_named(x)
    # seit 1.6.5: Stufentabelle bzw. benannter Vektor braucht die Spalte date in data (R .resolve_series)
    ((x isa RFrame || DP._is_named_numeric(x)) && !("date" in DP._names(data))) && SimLev.chk_stop("spalten", what, "'date'")
    xf = DP._as_frame(x)
    if xf isa RFrame
        ncol(xf) < 2 && chk_stop("c.m_resolve_series", what)
        nm = names(xf)
        dcol = "date" in nm ? "date" : nm[1]
        vcol = [k for k in nm if k != dcol][1]
        fd = DP._to_date(xf[dcol], "$(what): Datum")
        # seit 1.6.4 abgelehnt wie in R und Python (bis 1.6.3 wurde die Zeile still übergangen)
        i0 = findfirst(isnan, DP._days(fd))
        i0 === nothing || SimLev.chk_stop("ut3.datum_fehlt", what, i0)
        return _step_series(fd, DP._as_numeric(xf[vcol]), DP._to_date(DP._col(data, "date"), what); vorher = vorher)
    end
    xs = x isa RVector ? x.values : x
    if xs isa AbstractString || (xs isa AbstractVector && length(xs) == 1 && xs[1] isa AbstractString)
        c = xs isa AbstractString ? String(xs) : String(xs[1])
        c in DP._names(data) || chk_stop("a.m_cpi_level", what, c)
        v = DP._as_numeric(DP._col(data, c))
        # seit 1.7.0 Rolle stufe (sl_kal_spalte), LOCF; mit vorher = false ohne Rückwärtsfüllen
        any(isnan, v) && (v = SimLev.SLib.kal_spalte(Vector{Float64}(v), vorher ? 1 : 2; rolle = 1))
        return v
    end
    if DP._is_named_numeric(x)
        nms, vals = DP._named_parts(x)
        nd = DP._names_as_dates_optional(nms)
        if length(vals) >= 1 && !any(isnan, nd)
            return _step_series(nd, vals, DP._to_date(DP._col(data, "date"), what); vorher = vorher)
        end
        xs = vals
    end
    if _isnumval(xs)
        a = xs isa AbstractVector ? DP._as_numeric(xs) : [Float64(xs)]
        length(a) == 1 && return fill(a[1], n)
        length(a) == n && return a
    end
    chk_stop("m.resolve_series", what, n)
end

"""
    _step_series(from, value, dates)

Stufenfunktion: Wert gilt ab Datum (vor dem ersten Datum: erster Wert).
`from` und `dates` als Datumsvektor oder Float64-Tage.
"""
function _step_series(from, value, dates; vorher::Bool = true)
    f = DP._days(from)
    v = DP._as_numeric(value)
    o = DP._stable_order(f)
    f = f[o]; v = v[o]
    k = SimLev.SLib.kal_asof(Vector{Float64}(f), Vector{Float64}(DP._days(dates)), vorher)   # seit 1.7.0 im Kern
    # seit 1.7.0 mit vorher = false vor dem ersten Datum NA
    return Float64[k[i] <= 0 ? NA : (k[i] <= length(v) ? Float64(v[k[i]]) : NA) for i in eachindex(k)]
end

"""
    _fill_na(v, method = "locf"; keep_leading = false)

Fehlende Werte füllen (R: `.fill_na`): `"locf"`, `"linear"`,
`"stine"` (Stineman-Interpolation der inneren Lücken, seit 1.0.0; Stützstellen sind die Positionen der
vorhandenen Werte) oder `"none"`; seit 1.7.0 im Kern (`SLib.kal_spalte`). Mit `keep_leading = true` bleiben führende NA erhalten, sonst wird
rückwärts gefüllt. Liefert eine Float64-Kopie.
"""
function _fill_na(v, method = ("locf", "linear", "stine", "none"); keep_leading::Bool = false)
    method = DP._match_arg(method, ("locf", "linear", "stine", "none"))
    return _fill_na_m(DP._as_numeric(v), method, keep_leading)
end
# seit 1.7.0 im Kern (sl_kal_spalte, core/slc_gka_kal.cpp; Rolle kurs, Füllung je Verfahren)
function _fill_na_m(v, method::String, keep_leading::Bool)
    method == "none" && return v
    SimLev.SLib.kal_spalte(Vector{Float64}(v), (method == "locf" ? 1 : method == "linear" ? 3 : 5) + (keep_leading ? 1 : 0))
end
