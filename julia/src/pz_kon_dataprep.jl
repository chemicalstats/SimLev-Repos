# julia/src/pz_kon_dataprep.jl – Prüfzugang KON im Modul DataPrep: Einheiten, die nur die Tests erreichen (aus kon_data_prep.jl).

# Kalender: seit 1.7.0 C-Kern sl_r_days_from_civil, sl_r_civil_from_days (slc_gka_rbase.cpp, Hinnant)
"(Jahr, Monat, Tag) → Tage seit 1970-01-01."
_civil_to_days(y::Integer, m::Integer, d::Integer) = SimLev._rb_days(y, m, d)

"""
    _add_months(x, k)

Datum plus `k` Kalendermonate, auf das Monatsende begrenzt (R:
`.add_months`); 31.01. + 1 Monat = 28.02. bzw. 29.02. Vektorisiert über `x`
und `k` (Recycling wie R). Liefert einen Datumsvektor.
"""
function _add_months(x, k)
    # seit 1.7.0 im Kern (sl_kal_add_months, core/slc_gka_kal.cpp; auch außerhalb der Jahre 0 bis 9999)
    dx = _as_date_any(x)
    kk = Float64[Float64(v) for v in (k isa AbstractVector ? k : [k])]
    return _as_dates(SimLev.SLib.kal_add_months(Vector{Float64}(dx), kk))
end
