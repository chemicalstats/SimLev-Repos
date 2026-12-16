# julia/src/gnu_slib.jl – Rückgabecode des Benutzerabbruchs (_SL_EINTR)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: die Konstante _SL_EINTR (6), mit der die Kerne einen Abbruch melden. Gegenstück: r/R/gnu_slc.R.

const _SL_EINTR = Cint(6)
