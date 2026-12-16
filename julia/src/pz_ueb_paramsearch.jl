# julia/src/pz_ueb_paramsearch.jl – Prüfzugang UEB im Modul ParamSearch: Einheiten, die nur die Tests erreichen (aus ueb_param_search.jl).

"`seq(from, to, length.out = n)` für Doubles (seq.default; seit 1.7.0 C-Kern `sl_r_seq_out` über `RStats.seq_out`)."
_seq_len_out(frm, to, len) = SL.RStats.seq_out(frm, to, len)
