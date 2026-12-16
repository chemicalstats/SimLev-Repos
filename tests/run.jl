# Tests der Julia-Fassung (tests/ nach Zweck gegliedert; gegen das gebaute Paket julia/):
#   julia --project=julia tests/run.jl [gleichlauf] [fehler] [ausgabe] [schnittstelle]     (aus der Repo-Wurzel)
# Ohne Liste alle Gruppen. gleichlauf, fehler, ausgabe: Szenarien und Tabellen aus tests/<gruppe>/faelle (Herkunft der
# Erwartung R; strikt NA ≠ NaN); ausgabe zusätzlich die SVG-Grafiken, die es nur in Python und Julia gibt
# (ausgabe/grafik.jl); fehler zusätzlich Strg-C im Kern (fehler/prozess.jl) und Kalender und Rollen
# (fehler/kalender.jl), Bootstrap-Modelle (fehler/bootstrap_modelle.jl), Rückrechnung und Numerik
# (fehler/rueckrechnung_numerik.jl), Engine mit Geld und Steuer (fehler/engine_geld_steuer.jl) und Termine je
# Anlage mit Geldzins (fehler/engine_kalender_je_anlage.jl), Ernte und Steuer auf Zinsen
# (fehler/engine_ernte_zins.jl), Reihen ohne Schwankung (fehler/konstante_verlaeufe.jl), Signale und Taktik (fehler/signale_taktik.jl), Entnahme und Planung (fehler/entnahme_planung.jl), Abhängigkeit (fehler/abhaengigkeit.jl), seit 1.7.1 Copula- und Vine-Wahl gegen rvinecopulib und VineCopula (fehler/copula_pakete.jl), Regime, Szenarien und Parametersuche (fehler/regime_szenario_parameter.jl), Meldungen und Sprachgleichheit (fehler/meldungen_sprachen.jl), Dashboard und Druckausgaben (fehler/ausgabe_dashboard.jl), Hilfe-Punkte der Entnahme (fehler/hilfe_entnahme.jl), Prüfschalter SIMLEV_TEST_PARALLEL (fehler/pruefschalter.jl), seit 1.7.1 Beschleunigung (fehler/beschleunigung.jl); schnittstelle: eingefrorene
# Schnittstelle
# (schnittstelle/api.jl). methodik läuft nur in R
# (die Ports sichern die Szenarien von gleichlauf). Test, Logging und Zlib_jll sind Standardbibliotheken.
# Den Abgleich mit dem aktuellen R (alle Generatorfälle, Zufallsprüfungen) macht tests/werkzeuge/gleichlauf/run.sh.
using SimLev
using Test
using Dates
using Logging

include(joinpath(@__DIR__, "lib", "faelle.jl"))

const ALLE = ["gleichlauf", "fehler", "ausgabe", "schnittstelle"]
const WAHL = isempty(ARGS) ? ALLE : ARGS
for g in WAHL
    g in ALLE || error("tests/run.jl: unbekannte Gruppe $g (erlaubt: $(join(ALLE, ", ")))")
end

@testset "SimLev" begin

for g in filter(in(WAHL), ["gleichlauf", "fehler", "ausgabe"])
    @testset "$g (tests/$g/faelle)" begin
        ps = bereiche(faelle_dir(g))
        @test !isempty(ps)
        for p in ps
            store, cases = lies_bereich(p)
            b = replace(basename(p), ".jsonl.gz" => "")
            @testset "$b" begin
                for c in cases
                    errs = pruefe_fall(c, store)
                    isempty(errs) || println("FAIL $g/$b/$(kennung(c))\n    ", first(join(errs, "\n"), 1500))
                    @test isempty(errs)
                end
            end
        end
    end
end

if "ausgabe" in WAHL
    @testset "ausgabe: Grafiken (SVG)" begin
        include(joinpath(@__DIR__, "ausgabe", "grafik.jl"))
    end
end

"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "prozess.jl"))   # Strg-C im Kern (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "kalender.jl"))   # Kalender und Rollen (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "bootstrap_modelle.jl"))   # Bootstrap-Modelle (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "rueckrechnung_numerik.jl"))   # Rückrechnung, Numerik (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "engine_geld_steuer.jl"))   # Engine: Geld, Steuer (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "engine_kalender_je_anlage.jl"))   # Engine: Termine je Anlage, Geldzins (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "engine_ernte_zins.jl"))   # Engine: Ernte, Steuer auf Zinsen (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "beschleunigung.jl"))   # Beschleunigung, experimentell (seit 1.7.1)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "pruefplan_faelle.jl"))   # Fälle für Einheiten ohne eigenen Test (Prüfplan)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "konstante_verlaeufe.jl"))   # Reihen ohne Schwankung (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "signale_taktik.jl"))   # Sharpe, Optimierung, Signale, Taktik, Auslöser (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "entnahme_planung.jl"))   # Entnahme und Planung (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "abhaengigkeit.jl"))   # Abhängigkeit (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "copula_pakete.jl"))   # Copula-Wahl wie rvinecopulib/VineCopula (seit 1.7.1)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "regime_szenario_parameter.jl"))   # Regime, Szenarien, Parametersuche (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "meldungen_sprachen.jl"))   # Meldungen, Sprachgleichheit, R-Nachbildung (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "ausgabe_dashboard.jl"))   # Dashboard und Druckausgaben (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "hilfe_entnahme.jl"))   # Hilfe-Punkte der Entnahme (seit 1.7.0)
"fehler" in WAHL && include(joinpath(@__DIR__, "fehler", "pruefschalter.jl"))   # Prüfschalter SIMLEV_TEST_PARALLEL

"schnittstelle" in WAHL && include(joinpath(@__DIR__, "schnittstelle", "api.jl"))

end
