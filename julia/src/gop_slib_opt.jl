# julia/src/gop_slib_opt.jl – Verweis auf das übergeordnete Modul (_P)
#
# Teil des Moduls SLib (eingebunden am Ende von slib.jl): _P ist das übergeordnete Modul SimLev, in dem RList und
# RVector stehen. Die Hüllen der Optimierer (optim und Prüfhilfen) stehen im Prüfzugang pz_gop.jl; Gegenstücke
# r/R/pz_gop.R (.sl_optim) und python/simlev/_pz_gop.py (optim).

const _P = parentmodule(@__MODULE__)
