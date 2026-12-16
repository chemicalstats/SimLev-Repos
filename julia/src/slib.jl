# SLib – Hüllen der C-Bibliothek slc (SimLev core) über ccall: Zufallszustand,
# simlev_seed(), interne Ziehungen und Verteilungen.
#
# Gegenstück zu r/R/boo_slc.R (R) und python/simlev/_gzu_lib.py (Python). Die Rechnung steht in
# deps/core/slc*.cpp (Kopien von core/), gebaut von deps/build.jl (Pkg.build) nach
# deps/usr/lib/libslc.<dlext>; deps/deps.jl nennt den Pfad (const LIBSLC). Warnungen und
# Fehlertexte kommen aus dem Kern und sind in allen drei Sprachen gleich (Warnung: @warn ohne
# Quellangabe; Fehler: error(msg)). Der Kontext sl_ctx ist für Julia undurchsichtig
# (sl_ctx_alloc/sl_ctx_free und Zugriffsfunktionen); ein Benutzerabbruch ist nur zwischen zwei
# Aufrufen möglich (interrupted = NULL), seit 1.6.5 in der t-Copula auch während des Kerns (_ctx_intr), seit 1.7.0
# in den geteilten Kernen der C-ABI mit Abbruchprüfung (Haken simlev_c_set_interrupt, gesetzt in __init__).
#
# Zufallszustand: globaler Zustand G prozessweit mit ReentrantLock (nicht je
# Task), gesetzt beim Laden (__init__) und mit simlev_seed(nothing) aus Uhrzeit, Prozessnummer
# und Zähler; Strom-Objekt Stream (32 Byte). Die Hüllen rechnen auf einer Kopie des Zustands und
# schreiben ihn nur bei Erfolg zurück. Innerhalb einer parallelen Einheit (in_unit) darf G nicht
# benutzt werden (Merker je Task). Kindprozess (seit 1.7.0): G merkt sich die Prozessnummer, unter der er gesetzt
# wurde, und ob er aus einem festen Startwert stammt (simlev_seed(s)); wird G in einem anderen Prozess benutzt und
# stammt er nicht aus einem festen Startwert, setzt _global_check dort zuerst einen neuen Zustand wie
# simlev_seed(nothing) (wie R und Python; Julia selbst forkt nicht, Distributed startet neue Prozesse).
#
# Seit 1.0.0 ziehen alle zufälligen Exporte hierüber: seed = nothing zieht genau
# einmal k = next_seed() aus G und verfährt dann wie mit seed = k; seed = s lässt G unberührt, der
# Hauptstrom ist Stream(s) (main_stream); Einheiten mit cores bekommen ihre Ströme U_i = J^i(S_0) aus
# streams() vor der Verteilung (RParallel.par_lapply setzt in jeder Aufgabe den Merker in_unit). Die
# Nachbildung von R's Zufall (RRng, Export set_seed) ist seit 1.0.0 entfallen.
module SLib

import ..SimLev   # chk_stop (Meldung ut1.seed; erst zur Laufzeit gebraucht)

include("abh_slib.jl")
include("gkx_slib.jl")
include("gzu_slib.jl")
include("gnu_slib.jl")
include("ils_slib.jl")
include("gpa_slib.jl")
include("gmo_slib.jl")
include("gla_slib_linalg.jl")
include("gmo_slib_linalg.jl")
include("gop_slib_opt.jl")   # Optimierer der C-Bibliothek slc (optim, Prüfhilfen)
include("gmo_slib_models.jl")   # Modelle (GARCH/GJR, GPD, DCC, MS-GARCH und HMM, Bootstrap-Kerne)
include("boo_slib_models.jl")
include("kon_slib_models.jl")
include("gka_slib_prep.jl")     # seit 1.6.0: Kerne für Wirtsfunktionen (core/slc_gka_prep.h, core/slc_ind_prep.h, core/slc_gpa_prep.h), Brent fmin
include("ind_slib_prep.jl")
include("boo_slib_prep.jl")
include("abh_slib_cop.jl")      # seit 1.6.6: bivariate Copula-Familien (core/slc_abh_cop.h)
include("gka_slib_kal.jl")      # seit 1.7.0: Kalender-, Füll- und Haltebausteine (core/slc_gka_kal.h, core/slc_kon_kal.h)
include("kon_slib_kal.jl")
include("ind_slib_sig.jl")      # seit 1.7.0: Signal-Bausteine (core/slc_ind_sig.h)
include("idx_slib_idx.jl")      # seit 1.7.0: Indexreihen (core/slc_idx_idx.h, core/slc_kon_idx.h)
include("kon_slib_idx.jl")
include("por_slib_pf.jl")       # seit 1.7.0: Portfolio-Schätzer (core/slc_por_pf.h)
include("boo_slib_bst.jl")      # seit 1.7.0: Hilfsrechnungen des Bootstraps (core/slc_boo_bst.h, core/slc_ueb_bst.h)
include("ueb_slib_bst.jl")
include("ueb_slib_ps.jl")       # seit 1.7.0: Parametersuche (core/slc_ueb_ps.h)
include("aus_slib_da.jl")       # seit 1.7.0: Auswertung result_analysis (core/slc_aus_da.h)
include("sim_slib_chk.jl")      # seit 1.7.0: Auslöser und Prüfung von Kursreihen (core/slc_sim_chk.h, core/slc_kon_chk.h)
include("kon_slib_chk.jl")
include("ent_slib_wd.jl")       # seit 1.7.0: Laufzeiten der Entnahme (core/slc_ent_wd.h)
include("ind_slib_ana.jl")      # seit 1.7.0: Signal-Analyse und Periodenrenditen (core/slc_ind_ana.h, core/slc_ueb_ana.h)
include("ueb_slib_ana.jl")
include("abh_slib_dep.jl")      # seit 1.7.0: Kennzahlen von Abhängigkeit und Szenarien (core/slc_abh_dep.h, slc_abh_scen.h)
include("sze_slib_dep.jl")
include("por_slib_dep.jl")
include("gre_slib_ret.jl")      # seit 1.7.0: Renditen aus Kursreihen (core/slc_gre_ret.h)
include("tak_slib_tac.jl")      # seit 1.7.0: Taktik (core/slc_tak_tac.h)
include("b_abh.jl")       # seit 1.8.0: Bindungen der Julia-Hülle je Bereich (ccall auf die C-ABI)
include("b_aus.jl")
include("b_boo.jl")
include("b_dsh.jl")
include("b_ent.jl")
include("b_gfe.jl")
include("b_gka.jl")
include("b_gkx.jl")
include("b_gla.jl")
include("b_gmo.jl")
include("b_gnu.jl")
include("b_iau.jl")
include("b_iho.jl")
include("b_ind.jl")
include("b_kon.jl")
include("b_pla.jl")
include("b_por.jl")
include("b_reg.jl")
include("b_sim.jl")
include("b_stu.jl")
include("b_sze.jl")
include("b_tak.jl")
include("b_ueb.jl")
include("pz_abh_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_boo_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gfe_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gka.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gla.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gmo.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gop.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_gzu.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_irn_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_kon_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_por_slib.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_prn.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module SLib
