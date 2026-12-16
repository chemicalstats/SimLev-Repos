# ─────────────────────────────────────────────────────────────────────────────
# Datumshelfer. Intern werden Daten wie in R als Tage seit 1970-01-01 geführt.
# ─────────────────────────────────────────────────────────────────────────────

ymd(z::Integer) = Dates.yearmonthday(from_days(z))
year_of(z::Integer) = Dates.year(from_days(z))
