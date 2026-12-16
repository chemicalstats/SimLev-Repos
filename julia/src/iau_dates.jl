# ─────────────────────────────────────────────────────────────────────────────
# Datumshelfer. Intern werden Daten wie in R als Tage seit 1970-01-01 geführt.
# ─────────────────────────────────────────────────────────────────────────────

days_from_civil(y::Integer, m::Integer, d::Integer) = Dates.value(Date(y, m, d)) - _EPOCH
