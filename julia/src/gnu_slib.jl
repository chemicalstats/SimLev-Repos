# julia/src/gnu_slib.jl – Rückgabecode des Benutzerabbruchs (_SL_EINTR)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: die Konstante _SL_EINTR (6), mit der die Kerne einen Abbruch melden, und _fv (Zahlenvektor als
# neues Float64-Feld). Gegenstück: r/R/gnu_slc.R.

const _SL_EINTR = Cint(6)

_fv(x) = vec(collect(Float64, x))      # seit 1.6.4 eine Kopie (bis 1.6.3 zwei), neues Feld wie bisher
