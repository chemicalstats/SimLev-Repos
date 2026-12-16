# ─────────────────────────────────────────────────────────────────────────────
# Datumshelfer. Intern werden Daten wie in R als Tage seit 1970-01-01 geführt.
# ─────────────────────────────────────────────────────────────────────────────

from_days(z::Integer) = Date(Dates.UTD(Int64(z) + _EPOCH))
ymd(z::Integer) = Dates.yearmonthday(from_days(z))
year_of(z::Integer) = Dates.year(from_days(z))
fmt_date(z::Integer) = Dates.format(from_days(z), dateformat"yyyy-mm-dd")
