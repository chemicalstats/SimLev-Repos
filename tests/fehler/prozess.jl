# Strg-C im Kern (Julia-Hülle, nicht über Python prüfbar): die geteilten Kerne mit Abbruchprüfung (hier pbo_cscv von
# overfit_pbo) fragen den Abbruchhaken und enden mit InterruptException während der Rechnung, nicht erst nach dem
# Kern. overfit_pbo mit S = 20 rechnet C(20, 10) = 184756 Aufteilungen (ohne Abbruch mehrere Sekunden); ein
# Unterprozess schickt nach 1 s SIGINT, die Prüfung verlangt die Ausnahme vor 4 s. In Skripten beendet Strg-C Julia
# ohne Base.exit_on_sigint(false); der Test schaltet das darum ab (danach bleibt Strg-C eine InterruptException).
@testset "fehler: Strg-C im Kern (overfit_pbo)" begin
    if Sys.isunix()
        R = [0.01 * sin(0.37 * i + 1.13 * j) + 0.002 * cos(0.011 * i * j) for i in 1:2000, j in 1:200]
        overfit_pbo(R[1:200, 1:4]; S = 4, frequency = "day")   # übersetzen vor der Zeitmessung
        Base.exit_on_sigint(false)
        pid = getpid()
        t0 = time()
        p = run(`sh -c "sleep 1; kill -INT $pid"`; wait = false)
        r = try
            overfit_pbo(R; S = 20, frequency = "day")
            "fertig"
        catch e
            e isa InterruptException ? "Unterbrechung" : "Fehler: " * sprint(showerror, e)
        end
        t = time() - t0
        wait(p)
        @test r == "Unterbrechung"
        @test t < 4
    end
end
