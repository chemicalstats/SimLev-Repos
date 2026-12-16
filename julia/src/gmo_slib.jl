# julia/src/gmo_slib.jl – Kern-Threads außerhalb paralleler Einheiten (auto_threads)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: auto_threads, die Zahl der Kern-Threads für cores = "auto" (Starts der Modellschätzungen). Gegenstück:
# python/simlev/_gmo_lib.py.

"""Kern-Threads außerhalb paralleler Einheiten als Zahl ≥ 1 (`cores = "auto"` für die Starts des MS-GARCH-Fits, seit
1.6.4): `nthreads()`, 0 = Zahl der Prozessoren (R `.sl_auto_threads`)."""
auto_threads() = (v = nthreads(); v == 0 ? nprocs() : v)
