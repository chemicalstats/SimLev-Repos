# julia/src/r/pz_ipr.jl – Prüfzugang IPR im Modul REnv: Einheiten, die nur die Tests erreichen (aus env.jl).

# ── Prüfung ─────────────────────────────────────────────────────────────────
"`SIMLEV_STRICT_ZERO` ungleich `0`: Vorzeichen der Null wird verglichen (Voreinstellung)."
strict_zero() = get(ENV, "SIMLEV_STRICT_ZERO", "1") != "0"
"Setzt `SIMLEV_COLLATE = value`, falls nicht gesetzt; `true`, wenn gesetzt wurde."
set_collate_default!(value = "icu:root") = haskey(ENV, "SIMLEV_COLLATE") ? false : (ENV["SIMLEV_COLLATE"] = value; true)
