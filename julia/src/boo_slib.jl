# julia/src/boo_slib.jl – Ziehung auf einer Kopie des Zufallszustands (_draw)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: _draw ruft einen ziehenden Kern auf einer Kopie des globalen Zustands bzw. eines Stroms und schreibt
# den Zustand nur bei Erfolg zurück (Aufrufer boo_slib_models.jl und die Ports). Gegenstücke: r/R/boo_slc.R,
# python/simlev/_boo_lib.py.

# Ziehung auf einer Kopie des Zustands; bei Erfolg zurückschreiben
function _draw(f, stream, args...)
    if stream === nothing
        _global_check()
        lock(_LOCK) do
            tmp = Stream(_G.s)
            r = f(tmp, args...)
            _G.s = tmp.s
            r
        end
    else
        tmp = Stream(stream.s)
        r = f(tmp, args...)
        stream.s = tmp.s
        r
    end
end
