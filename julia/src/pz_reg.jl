# julia/src/pz_reg.jl – Prüfzugang REG im Modul Regimes: Einheiten, die nur die Tests erreichen (aus reg_regimes.jl).

"Viterbi-Pfad aus Log-Emissionen, Log-Übergangsmatrix und Log-Startverteilung (`.hmm_viterbi`)."
function _hmm_viterbi(lB, lA, lp0)
    lB = _fmat(lB); lA = _fmat(lA); lp0 = _fvec(lp0)
    # seit 1.6.5 über den Kern (sl_hmm_viterbi, erstes Maximum); seit 1.7.0 mit NA/NaN in allen Sprachen die Meldung
    # rs.viterbi_na (bis 1.6.6 je Sprache ein anderer Weg)
    (any(isnan, lB) || any(isnan, lA) || any(isnan, lp0)) && SimLev.chk_stop("rs.viterbi_na", "regime_hmm")
    return Int[Int(v) for v in SimLev.SLib.hmm_viterbi(lB, lA, lp0)]
end
