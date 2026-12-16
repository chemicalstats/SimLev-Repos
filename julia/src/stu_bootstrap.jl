# Bootstrap – Gegenstück zu r/R/boo_bootstrap.R und python/simlev/_boo_bootstrap.py
#
# Bootstrap-Pfade für Indizes, Hebelprodukte und Signale:
#   bootstrap_config  Spezifikation (Indizes, Hebelprodukte, Zusatzreihen)
#   bootstrap                         Preis-Pfade im Speicher (Klasse bootstrap_result)
#   bootstrap_validate, bootstrap_data, bootstrap_study_metrics, bootstrap_study,
#   bootstrap_probability, block_length
#
# Datenstrukturen wie in R: Pfade sind Matrizen mit Spaltennamen (NamedMat),
# die Niveau-Variante der Zusatzreihen steht im Attribut `aux_level`
# (`attrs(P)["aux_level"]`). Konfigurationen und Ergebnisse sind RList mit
# S3-Klasse; Ausgabe über register_print!/register_summary!.
#
# Bedingungen in bootstrap_probability(): Zeichenketten in R-Syntax (z. B.
# "cagr > 0 & max_drawdown <= 0.3"), ausgewertet vom gemeinsamen Auswerter
# `SimLev.RExpr` (Vorrang, NA-Logik und Funktionen wie in R). Spaltennamen der
# Ergebnistabelle sind Variablen; freie Variablen kommen aus `env` (Modul,
# NamedTuple oder Dict, Voreinstellung `Main`). Alternativ eine Julia-Funktion
# `RFrame -> Vektor`.

function _uniq(seq)
    out = eltype(seq)[]
    for s in seq
        s in out || push!(out, s)
    end
    return out
end

"`stats::quantile(x, probs, names = FALSE, type = 7)`."
function _quantile7(x, probs)
    r = SimLev.RStats.quantile(_dvec(x), _dvec(probs); names = false, type = 7)
    return _dvec(r)
end

"`f()` mit gesammelten Warnungen (an `msgs` angehängt)."
_collect_warnings(f, msgs::Vector{String}) = Base.CoreLogging.with_logger(f, _CollectLogger(msgs))

"`.par_lapply(X, FUN, cores)`: steht in Schicht 0 (`SimLev.RParallel.par_lapply`)."
_par_lapply(X, FUN, cores = 1) = SimLev.RParallel.par_lapply(X, FUN, cores)

"Läufe gleicher Schlüssel (aufsteigend) als Pfadnummern je Chunk (seit 1.6.4; vorher findall je Schlüssel)."
function _chunk_runs(keyv::Vector{Float64})
    chunks = Vector{Int}[]
    a = 1
    for i in eachindex(keyv)
        if i == length(keyv) || keyv[i+1] != keyv[i]
            push!(chunks, collect(a:i))
            a = i + 1
        end
    end
    return chunks
end

"sim_args wie R is.list: nothing, RList, NamedTuple, Dict, Paare; ein Vektor ohne Paare gilt als unbenannte Liste (Meldung
von _sim_args_set: Argument ohne Namen)."
_e2_sim_args(x) = (x isa Union{AbstractVector,Tuple} && !(x isa AbstractVector{<:Pair})) ? (isempty(x) ? RList() : ["" => first(x)]) : x

"Matrix/RFrame-Pfad als RFrame mit führender Datumsspalte."
function _path_frame(dates, P)
    cols = Pair{String,Any}["date" => dates]
    if P isa RFrame
        for c in names(P)
            push!(cols, c => P[c])
        end
    else
        M = _mat(P)
        cn = _colnames(P)
        cn === nothing && (cn = ["V$j" for j in 1:size(M, 2)])
        for (j, c) in enumerate(cn)
            push!(cols, c => M[:, j])
        end
    end
    return RFrame(cols...)
end

"Summe aller Werte eines benannten Vektors/einer Liste (NULL → 0)."
function _flach(v)
    v === nothing && return Float64[]
    if v isa AbstractDict || v isa NamedTuple
        vals = Float64[]
        for x in values(v)
            x === nothing || append!(vals, _dvec(x))
        end
        return vals
    end
    return _dvec(v)
end

"""
    bootstrap_study_metrics(res)

Standard-Kennzahlen für `bootstrap_study` (benannter Vektor).

Fasst ein Ergebnis von `simulation()` zu einem benannten Kennzahlenvektor zusammen. Standardwert des Arguments
`metrics` von `bootstrap_study()`, `sensitivity_grid()`, `sensitivity_rebalancing()` und
`sensitivity_leverage()`; eigene Kennzahlfunktionen müssen ebenfalls ein `SimLevResult` entgegennehmen und
einen benannten numerischen Vektor liefern.

# Argumente
- `res`: `SimLevResult` aus `simulation()`.

# Rückgabe
Benannter numerischer Vektor mit

- cagr, ttwror: CAGR und annualisierte TTWROR als Anteil (0.05 = 5 Prozent). Mit Sparplan (Einzahlungen nach
  dem Starttag, `res["external_flows"]`) ist `cagr` die geldgewichtete Jahresrendite (XIRR, siehe
  `simulation()`), `ttwror` die zeitgewichtete.
- final_value: Endwert des Depots (Währungseinheiten).
- max_drawdown, avg_drawdown: Maximaler und mittlerer Drawdown (Mittel über Zeilen mit Drawdown > 0), als
  positiver Anteil.
- dd_q50, dd_q90: Median und 90-Prozent-Quantil der Drawdowns über alle Zeilen, als Anteil.
- ulcer_index: Ulcer Index (Drawdowns als Anteil).
- longest_drawdown: Längste Drawdown-Phase in Zeilen der Daten.
- sharpe, sortino, calmar, omega: Kennzahlen aus `res["statistics"]`, wie in `simulation()` berechnet.
- mean, sd, skewness, kurtosis, lpm, hpm: Momente und partielle Momente der Renditen je Zeile aus
  `res["statistics"]`.
- taxes: Gezahlte Steuern gesamt (Währungseinheiten; 0 ohne Steuerbericht).
- trades: Käufe plus Verkäufe je Jahr, summiert über alle Assets.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
res = simulation(d, create_strategy(aktien = asset_config("etf")))
println(bootstrap_study_metrics(res))
```
"""
function bootstrap_study_metrics(res)
    _is_result(res) || chk_stop("klasse", "bootstrap_study_metrics", "res", "simulation()")   # seit 1.6.4
    s = _get(res, "statistics", RList())
    # seit 1.7.0 im Kern (stu_study_dq): Quantile der Drawdowns, Käufe plus Verkäufe
    dd = _dvec(_get(res, "drawdowns")); b = _flach(_get(res, "buys")); sl = _flach(_get(res, "sells"))
    x_dq = Vector{Float64}(vcat(dd, b, sl)); dq = Vector{Float64}(undef, 4)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_stu_study_dq(x_dq, length(x_dq), Float64(length(dd)), Float64(length(b)),
                                                        Float64(length(sl)), dq, length(dq)))
    dq[4] != 0 && _quantile7(dd, [0.5, 0.9])   # NA/NaN: Fehler von quantile wie bisher
    worth = _dvec(_get(res, "worth"))
    tr = _get(res, "tax_report")
    taxes = _get(tr, "total_taxes_paid")
    items = Pair{String,Any}["cagr" => _get(res, "cagr"), "ttwror" => _get(res, "ttwror"), "final_value" => worth[end],
             "max_drawdown" => _get(s, "max_drawdown"), "avg_drawdown" => _get(s, "average_drawdown"),
             "dd_q50" => dq[1], "dd_q90" => dq[2], "ulcer_index" => _get(s, "ulcer_index"),
             "longest_drawdown" => _get(s, "longest_drawdown"), "sharpe" => _get(s, "sharpe"),
             "sortino" => _get(s, "sortino"), "calmar" => _get(s, "calmar"), "omega" => _get(s, "omega"),
             "mean" => _get(s, "mean"), "sd" => _get(s, "sd"), "skewness" => _get(s, "skewness"),
             "kurtosis" => _get(s, "kurtosis"), "lpm" => _get(s, "lpm"), "hpm" => _get(s, "hpm"),
             "taxes" => taxes === nothing ? 0.0 : taxes,
             "trades" => dq[3]]
    nm = String[]; vals = Float64[]
    for (k, v) in items
        v === nothing && continue
        for z in _dvec(v)
            push!(nm, k); push!(vals, z)
        end
    end
    return RVector(vals; names = nm)
end

_is_strategy(s) = s isa SimLev.Strategy || (s isa RList && SimLev.inherits(s, "strategy"))

"`simulation()` mit den aufgelösten sim_args (R: `.sim_call`)."
_sim_call(df, strategy, args) = SimLev._sim_call(df, strategy, args)

"Logische Spalten: `NA` → `FALSE`."
function _logical_fill(v)
    v isa RVector && (v = v.values)
    v isa AbstractVector || return v
    T = eltype(v)
    if T <: Union{Missing,Bool} && T !== Missing
        return Bool[x === missing ? false : x for x in v]
    end
    if !isempty(v) && all(x -> x === missing || x isa Bool, v)
        return Bool[x === missing ? false : x for x in v]
    end
    return v
end

function _set_col!(df::RFrame, k::AbstractString, v)
    v = _logical_fill(v)
    df[String(k)] = v isa AbstractVector ? collect(v) : v
    df
end

_sim_rows(df::RFrame, rows) = SimLev.rows(df, rows)

# ── Zwischenspeicher der Chunks (chunk_dir) ───────────────────────────────
# Seit 1.6.3 eigenes Binärformat (bis 1.6.2 Julia-Quelltext, gelesen mit Meta.parse und Core.eval): Kopf
# _CHUNK_KOPF (8 Byte) und Fassung (UInt32), dann der Wert als Baum aus Kennbyte und Inhalt. Zahlen mit ihren rohen
# Bits (Float64 bitgleich, auch die NaN-Nutzlast), Längen und ganze Zahlen als Int64, Text als UTF-8 mit Länge, alles
# little-endian. Gelesen wird nur dieses Format, kein Code. Gespeichert werden dieselben Typen wie bis 1.6.2:
# nothing, Bool, ganze Zahl (als Int), Float64, Text, Date, RVector (Werte, Namen), NamedMat (Werte, Größe, Zeilen- und
# Spaltennamen, Attribute), RList (Einträge, Klasse), NamedTuple, AbstractDict (Schlüssel als Text), Matrix und Vektor
# (Elementtyp Float64, Bool, Int, String, Date oder Any wie bis 1.6.2).
# Dateiname (seit 1.6.3 je Sprache, R: .chunk_stem, .chunk_pruefen): <Stamm>_jl.bin, Stamm
# chunk_<Nr>_seed<Seed>[_<keep_returns>][_keep<k>]; R schreibt <Stamm>_r.rds, Python <Stamm>_py.pkl, bis 1.6.2 alle
# drei <Stamm>.rds. Liegt zu einem Chunk ohne eigene Datei eine fremde oder alte vor (oder hat die eigene einen anderen
# Kopf): Fehler mit derselben Meldung wie in R und Python.

const _CHUNK_KOPF = collect(codeunits("SLVCHNK\0"))   # 8 Byte
const _CHUNK_FASSUNG = UInt32(1)
const _CHUNK_KENNUNG = (".rds", "_r.rds", "_py.pkl", "_jl.bin")
_chunk_stem(ci, seed, keep_returns, keep_paths) =
    @sprintf("chunk_%05d_seed%d%s%s", ci, Int(seed), keep_returns != "none" ? "_" * keep_returns : "",
             keep_paths > 0 ? @sprintf("_keep%d", Int(keep_paths)) : "")
_chunk_meldung(datei) = SimLev.chk_msg("m.chunk_fremd", datei)
"""Seit 1.6.5 (R `.chunk_tmp_weg`): verwaiste Zwischendateien `<Chunk-Datei>.tmp<Prozessnummer>` der eigenen
Sprache vor dem Rechnen entfernen, mit Hinweis."""
function _chunk_tmp_weg(d, eigen, fn)
    pat = Regex("^chunk_.*" * replace(eigen, "." => "\\.") * "\\.tmp[0-9]+\$")
    f = sort([x for x in readdir(d) if occursin(pat, x)])
    k = 0
    for x in f
        try
            rm(joinpath(d, x)); k += 1
        catch e
            e isa InterruptException && rethrow()
        end
    end
    k > 0 && _message(SimLev.chk_msg("b1.chunk_tmp", fn, k))
    return k
end

function _chunk_pruefen(d, n_chunks, seed, keep_returns, keep_paths, eigen)
    for ci in 1:n_chunks
        st = _chunk_stem(ci, seed, keep_returns, keep_paths)
        isfile(joinpath(d, st * eigen)) && continue
        for k in _CHUNK_KENNUNG
            k != eigen && isfile(joinpath(d, st * k)) && _stop(_chunk_meldung(st * k))
        end
    end
    nothing
end

# Kennbytes der Werte und Elementtypen der Vektoren
const _CK_NOTHING, _CK_BOOL, _CK_INT, _CK_F64, _CK_STR, _CK_DATE = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05
const _CK_RV, _CK_NM, _CK_RL, _CK_NT, _CK_DICT, _CK_MAT, _CK_VEC = 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c
const _CE_ANY, _CE_F64, _CE_BOOL, _CE_INT, _CE_STR, _CE_DATE = 0x00, 0x01, 0x02, 0x03, 0x04, 0x05

_cw_i64(io, v) = write(io, htol(Int64(v)))
_cw_str(io, x) = (b = codeunits(String(x)); _cw_i64(io, length(b)); write(io, b))
function _cw_pairs(io, ps)
    _cw_i64(io, length(ps))
    for (k, v) in ps
        _cw_str(io, string(k)); _chunk_write(io, v)
    end
end
function _chunk_write(io::IO, x)
    if x === nothing
        write(io, _CK_NOTHING)
    elseif x isa Bool
        write(io, _CK_BOOL, UInt8(x))
    elseif x isa Integer
        write(io, _CK_INT); _cw_i64(io, Int(x))
    elseif x isa Float64
        write(io, _CK_F64, htol(reinterpret(UInt64, x)))
    elseif x isa AbstractString
        write(io, _CK_STR); _cw_str(io, x)
    elseif x isa Date
        write(io, _CK_DATE); _cw_i64(io, Dates.value(x))
    elseif x isa RVector
        write(io, _CK_RV); _chunk_write(io, x.values); _chunk_write(io, x.names)
    elseif x isa NamedMat
        write(io, _CK_NM); _chunk_write(io, vec(x.data)); _cw_i64(io, size(x, 1)); _cw_i64(io, size(x, 2))
        _chunk_write(io, x.rownames); _chunk_write(io, x.colnames); _cw_pairs(io, collect(x.attrs))
    elseif x isa RList
        write(io, _CK_RL); _cw_pairs(io, collect(x)); _chunk_write(io, collect(String, x.class))
    elseif x isa NamedTuple
        write(io, _CK_NT); _cw_pairs(io, collect(pairs(x)))
    elseif x isa AbstractDict
        write(io, _CK_DICT); _cw_pairs(io, collect(x))
    elseif x isa AbstractMatrix
        write(io, _CK_MAT); _chunk_write(io, vec(collect(x))); _cw_i64(io, size(x, 1)); _cw_i64(io, size(x, 2))
    elseif x isa AbstractVector
        T = eltype(x)
        e = T <: Float64 ? _CE_F64 : T <: Bool ? _CE_BOOL : T <: Integer ? _CE_INT : T <: AbstractString ? _CE_STR :
            T <: Date ? _CE_DATE : _CE_ANY
        write(io, _CK_VEC, e); _cw_i64(io, length(x))
        if e == _CE_F64
            for v in x
                write(io, htol(reinterpret(UInt64, Float64(v))))
            end
        elseif e == _CE_BOOL
            for v in x
                write(io, UInt8(v))
            end
        elseif e == _CE_INT
            for v in x
                _cw_i64(io, Int(v))
            end
        elseif e == _CE_STR
            for v in x
                _cw_str(io, v)
            end
        elseif e == _CE_DATE
            for v in x
                _cw_i64(io, Dates.value(v))
            end
        else
            for v in x
                _chunk_write(io, v)
            end
        end
    else
        chk_stop("b1.m_chunk_write", typeof(x))
    end
    nothing
end

_cr_i64(io) = Int(ltoh(read(io, Int64)))
_cr_str(io) = String(read(io, _cr_i64(io)))
_cr_pairs(io) = [(_cr_str(io) => _chunk_read(io)) for _ in 1:_cr_i64(io)]
function _chunk_read(io::IO)
    t = read(io, UInt8)
    t == _CK_NOTHING && return nothing
    t == _CK_BOOL && return read(io, UInt8) != 0x00
    t == _CK_INT && return _cr_i64(io)
    t == _CK_F64 && return reinterpret(Float64, ltoh(read(io, UInt64)))
    t == _CK_STR && return _cr_str(io)
    t == _CK_DATE && return Date(Dates.UTD(_cr_i64(io)))
    if t == _CK_RV
        v = _chunk_read(io)
        return RVector(v; names = _chunk_read(io))
    elseif t == _CK_NM
        v = _chunk_read(io); r = _cr_i64(io); c = _cr_i64(io)
        rn = _chunk_read(io); cn = _chunk_read(io)
        m = NamedMat(reshape(v, r, c); rownames = rn, colnames = cn)
        for (k, a) in _cr_pairs(io)
            m.attrs[k] = a
        end
        return m
    elseif t == _CK_RL
        ps = _cr_pairs(io)
        return RList(ps...; class = _chunk_read(io))
    elseif t == _CK_NT
        ps = _cr_pairs(io)
        return NamedTuple{Tuple(Symbol(p.first) for p in ps)}(Tuple(p.second for p in ps))
    elseif t == _CK_DICT
        return Dict{String,Any}(_cr_pairs(io))
    elseif t == _CK_MAT
        v = _chunk_read(io); r = _cr_i64(io); c = _cr_i64(io)
        return reshape(v, r, c)
    elseif t == _CK_VEC
        e = read(io, UInt8); n = _cr_i64(io)
        e == _CE_F64 && return Float64[reinterpret(Float64, ltoh(read(io, UInt64))) for _ in 1:n]
        e == _CE_BOOL && return Bool[read(io, UInt8) != 0x00 for _ in 1:n]
        e == _CE_INT && return Int[_cr_i64(io) for _ in 1:n]
        e == _CE_STR && return String[_cr_str(io) for _ in 1:n]
        e == _CE_DATE && return Date[Date(Dates.UTD(_cr_i64(io))) for _ in 1:n]
        e == _CE_ANY && return Any[_chunk_read(io) for _ in 1:n]
    end
    chk_stop("b1.m_chunk_read", t)
end

"""Seit 1.7.0 (R: `.chunk_kenndaten`): Kenndaten des Laufs für eine Zwischendatei als ein Text (Verfahren, Zahl der
Pfade, chunk_size, Pfadlänge, Daten, Parameter je Kombination, Pfade des Chunks mit Kombination und Gewicht, Daten der
Pfadzeilen, burn_in, keep_*, Strategien); Zahlen mit 17 signifikanten Stellen."""
function _chunk_kenndaten(setup, method, ids, snames, dates, burn_in, keep_returns, keep_paths, keep_aux, chunk_size)
    g1(z) = z isa Union{Real,Bool} ? @sprintf("%.17g", Float64(z)) : string(z)
    g(v) = v isa Union{AbstractVector,Tuple} ? join([g1(z) for z in v], ",") : g1(v)
    R = _mat(setup["ex"]["ret"])
    par = [join([string(k) * "=" * g(v) for (k, v) in p], ";") for p in setup["base_p"]]
    cop = setup["combo_of_path"]; w = setup["weights"]
    teile = String["simlev-chunk-1", string(method), string(Int(setup["n_paths"])), g(chunk_size), string(Int(setup["n_out"])),
                   string(size(R, 1), "x", size(R, 2)), g(R[1, :]), g(R[end, :]), par...,
                   join(string.(Int.(ids)), ","), join([string(Int(cop[i])) for i in ids], ","),
                   g(Float64[w[i] for i in ids]), string(first(dates)), string(last(dates)), string(Int(burn_in)),
                   string(keep_returns), string(keep_paths), keep_aux === nothing ? "" : join(string.(keep_aux), ","),
                   join(snames, ",")]
    return join(teile, "|")
end

function _save_chunk(f, x)
    io = IOBuffer()
    write(io, _CHUNK_KOPF, htol(_CHUNK_FASSUNG))
    _chunk_write(io, x)
    write(f, take!(io))
    nothing
end
function _load_chunk(f)
    io = IOBuffer(read(f))
    k = length(_CHUNK_KOPF)
    (bytesavailable(io) >= k + 4 && read(io, k) == _CHUNK_KOPF && ltoh(read(io, UInt32)) == _CHUNK_FASSUNG) ||
        _stop(_chunk_meldung(basename(f)))
    return _chunk_read(io)
end

"""
    bootstrap_study(data, config; method = "stationary", n = 1000, strategies, params = RList(),
                    ess = false, ess_grid = nothing, path_length = nothing, dates = nothing,
                    start = "2000-01-01", burn_in = 0, sim_args = RList(), metrics = bootstrap_study_metrics,
                    benchmark = nothing, chunk_dir = nothing, keep_paths = 0, keep_returns = "none",
                    keep_aux = nothing, max_tries = 10, chunk_size = 25, seed = nothing, cores = "auto", progress = true)

Strategien auf Bootstrap-Pfaden auswerten.

Erzeugt Bootstrap-Pfade wie `bootstrap()`, berechnet je Pfad die Signale, simuliert alle Strategien mit
`simulation()` auf DEMSELBEN Pfad (Common Random Numbers, gepaarter Vergleich) und speichert nur Kennzahlen.
Pfade werden nach der Auswertung verworfen; der Speicherbedarf ist daher unabhängig von `n`. Entspricht der
Pipeline aus '06 Bootstraps' (Chunks, Parallelisierung), ohne die Pfade zwischenzuspeichern.

# Argumente
- `data`: Tabelle (RFrame) oder Matrix mit den in `config` genannten Spalten (Index-Spalten als
  Brutto-Renditen je Zeile oder, bei `input = "prices"`, als Kursniveaus; Zusatzreihen beliebig). Jede Zeile
  ist ein Simulationsschritt ("Tag"); eine Datumsspalte `date` wird nicht benötigt; ist sie vorhanden, liefert sie den Handelstagskalender der Pfade (ohne `dates`) und die Kalendertage je Zeile der Hebelprodukte (ohne `days`); `vol_unit = "days"` setzt sie voraus.
- `config`: Objekt aus `bootstrap_config()`.
- `method`: Verfahren (Standard `"stationary"`, seit 1.7.0 auch in `bootstrap()`, bis 1.6.6 dort `"raw"`). In
  Klammern die Einträge von `params`, die das Verfahren verwendet:

  - "raw": IID-Zeilen-Bootstrap (Efron 1979); zerstört Zeitabhängigkeit (Nullmodell): ruhige und unruhige Phasen gehen
  verloren. Keine Parameter. Bis 1.6.6 der Standard von `bootstrap()`.
  - "block": Moving Block Bootstrap (Künsch 1989) (`block_length`)
  - "circular": Circular Block Bootstrap (Politis & Romano 1992) (`block_length`)
  - "stationary": Stationärer Bootstrap (Politis & Romano 1994), geometrisch verteilte Blöcke (`L`)
  - "wild": Wild Bootstrap mit gemeinsamem Gewicht je Zeile für alle Reihen (`wild_type`); erhält die
    Chronologie
  - "regime": Volatilitätsregime-Markov-Bootstrap: Regime aus Quantilen der rollierenden Volatilität des
    Referenzindex (`n_regimes`, `vol_window`); die obere Grenze des obersten Regimes ist um 1e-10 erhöht, damit
    die größte Volatilität dazugehört. Die rollierende Volatilität der ersten Zeile ist 0 (ein Wert, also die kleinste Volatilität); die ersten `vol_window` - 1 Zeilen (bei `vol_unit = "days"` die Zeilen, deren Fenster vor dem ersten Datum beginnt) rechnen mit einem kürzeren Fenster ab der ersten Zeile. Die Übergangsmatrix zählt die Regimewechsel mit Laplace-Glättung 0,1 je
    Feld. Jeder Pfad beginnt in einem Regime aus der stationären Verteilung der Übergangsmatrix (Regime ohne Zeilen
    ausgenommen) und zieht je Tag gleichverteilt eine Zeile des aktuellen Regimes.
  - "evt": GPD-Tails des Referenzindex plus empirischer Bulk (`tail_prob`, `both_tails`). Rand nach McNeil und Frey
    (2000), in Stufen nach eigener Festlegung: GPD-ML ab 30, Momente ab 20, empirisch ab 5 Werten jenseits der Schwelle.
    Auch die Stufe "empirisch" zieht aus einer GPD (Skala = Standardabweichung der Überschreitungen, fester Formparameter 0,1), nicht aus den beobachteten Überschreitungen; bei den Stufen Momente und empirisch ist die Skala mindestens 1e-3 (absolut, in Renditeeinheiten). Die GPD-ML läuft mit projiziertem BFGS in (log sigma, xi) mit xi im Kasten [-0,999; 10] vom
    ersten Startwert mit endlicher Likelihood in der Reihenfolge PWM (Hosking, Wallis 1987), Momente, (sd, 0,1);
    endet sie an einer Kastengrenze, gilt die Momente-Stufe. Mit weniger als 5
    Werten (z. B. 60 Monatsrenditen bei `tail_prob = 0.05`) oder lauter gleichen Werten bricht SimLev seit 1.7.0 mit
    einem Rat ab (größeres `tail_prob` oder `method = "raw"`; bis 1.6.6 sehr breite Ersatzwerte bzw. eine Grenzlösung
    mit Warnung). Übrige Indizes nach `cross` in `bootstrap_config()` (seit 1.7.0; Standard "joint": unverändert aus
    dem historischen Randtag, "ratio": über das Verhältnis zum Referenzindex, bis 1.6.6 immer so); mit mehreren
    Indizes ist der Randtag seit 1.7.0 der Tag, dessen Überschreitung der gezogenen am nächsten liegt (bis 1.6.6 ein
    zufälliger Tag des Rands)
  - "tails": Empirische Tail-Schichtung des Referenzindex (`tail_prob`): zieht mit Wahrscheinlichkeit `tail_prob` eine
  Zeile aus dem linken Rand, ebenso aus dem rechten Rand, sonst aus der Mitte, je gleich verteilt über die Zeilen des Teils (ein leerer Rand fällt in die Mitte). Linker Rand sind die Zeilen unter dem `tail_prob`-Quantil (Typ 7), rechter Rand die über dem (1 - `tail_prob`)-Quantil, Mitte die übrigen. Bei zwei nicht leeren Rändern hat eine Randzeile also die Wahrscheinlichkeit `tail_prob` / (Zeilen des Rands), eine Zeile der Mitte (1 - 2 `tail_prob`) / (Zeilen der Mitte); dieselbe Verteilung wie "raw" ergibt sich nur, wenn jeder Rand genau den Anteil `tail_prob` der Zeilen hat.
  - "reset": Chronologie mit zufällig gespiegelten Segmenten (`p_break`); erhält die Chronologie. Gespiegelt wird je
  Spalte um das Spaltenmittel mu: aus der Bruttorendite v wird 2 mu - v (seit 1.7.0; bis 1.6.6 um 1, 2 - v, Pfade ohne
  Drift). Seit 1.7.1 beginnt an Tag 1 und mit Wahrscheinlichkeit `p_break` vor jedem weiteren Tag ein Segment, und
  jedes Segment, auch das erste, wird mit Wahrscheinlichkeit 1/2 gespiegelt; damit ist jeder Tag mit 1/2 gespiegelt,
  und alle Pfade ändern sich bei gleichem Seed (bis 1.7.0 begann jeder Pfad ungespiegelt und wechselte an jedem Bruch:
  Die Drift der Pfade hing am Anfang der Daten, je Datensatz bis etwa 2,8 Prozentpunkte p. a.). Sichtbar wechselt die
  Spiegelung je Tag mit Wahrscheinlichkeit `p_break`/2 (bis 1.7.0 `p_break`), die Autokorrelation der Renditen (Lag 1)
  sinkt auf das (1 - `p_break`)-Fache, die Summe der quadrierten Abweichungen vom Spaltenmittel ist in jedem Pfad die
  der Daten; mit `p_break` = 0 ist jeder Pfad die Daten oder ihr volles Spiegelbild. Simulationsstudie mit bekannter
  Wahrheit (nur simulierte Daten, echte Märkte nicht geprüft; 500 bis 5000 Tage, `p_break` 0,005 bis 0,1, je 200
  Datensätze mit 500 Pfaden): Das Mittel der Pfade trifft das Datenmittel im Rahmen des Monte-Carlo-Fehlers, auch bei
  starkem oder schwachem Datenanfang (mittlere Abweichung je Zelle höchstens 0,06 Prozentpunkte p. a.; je Datensatz
  von null nicht zu unterscheiden bei einer Auflösung von 0,15 Prozentpunkten p. a. bei 500 Tagen bis 0,06 bei 5000).
  Bei wenigen Segmenten (in der Studie 500 Tage mit `p_break` 0,005 und 0,02, n · `p_break` 2,5 und 10) lag der Median
  des größten Rückgangs der Pfade bei 93,9 bis 95,9 % dessen des Datenerzeugers, sonst bei 96,8 bis 103,1 %.
  Eine Bruttorendite ab 2 (Tagesrendite ab +100 %)
  oder ein Spiegelbild <= 0 ist seit 1.7.0 ein Fehler (bis 1.6.6 still verworfene Pfade).
  - "garch", "gjr_garch": (GJR-)GARCH(1,1) mit Filtered Historical Simulation (keine Parameter; Kopplung über
    `cross` in `bootstrap_config()`). Geschätzt per Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev (GJR mit α + γ ≥ 0, also auch γ < 0; bis Version 1.0.0 γ ≥ 0; GJR: BFGS von sieben
    Rasterpunkten; GARCH: Trust-Region-Newton mit Schranken vom besten von 20 nur ausgewerteten Startpunkten; der
    Varianzfilter der Likelihood startet mit der Stichprobenvarianz s^2), notfalls mit festen Werten für die Dynamik und Momentschätzern für omega und mu (
    alpha = 0,08, beta = 0,88, bei GJR gamma = 0,04, omega = s^2 (1 - alpha - beta - gamma/2), mu =
    Stichprobenmittel); seit 1.6.6 zusätzlich je ein Lauf von den besten Startpunkten der übrigen Startfamilien (sGARCH) bzw. von zwei ARCH-artigen Startpunkten (GJR), der nur zählt, wenn er die Likelihood um mehr als 1e-10 relativ verbessert: gewöhnliche Daten wie bisher, bei einem extremen Ausreißer das bessere innere Optimum statt der Randlösung ohne Dynamik; die Meldungen nennen den Weg "ml" bzw. "momente" (bis 0.10.0
    "rugarch"/"optim"). Seit 1.7.0: Landet die Schätzung am Rand (keine Reaktion auf Schocks, max(alpha, alpha + gamma) <= 1e-6, oder seit 1.7.1 omega <= 1e-6 × Stichprobenvarianz, bis 1.7.0 nur omega = 0; auf Reihen ohne Schwankungscluster häufig), rechnet SimLev mit konstanter Schwankung (omega = Stichprobenvarianz, alpha = beta = gamma = 0, mu = Stichprobenmittel; Weg "konstant" mit Hinweis); bis 1.6.6 lief die Randlösung weiter (Abbruch "omega muss > 0 sein" oder gekoppelte Reihen ohne Streuung). Mit omega nahe 0 hat das Modell kein Langfrist-Niveau; bis 1.7.0 standen die Pfade dann fast still (in einer Simulationsstudie Pfadvolatilität bis 1e-5 der Daten, ohne Warnung). Bei "gjr_garch" rechnen Persistenz, Startvarianz und Warnung mit dem Anteil kappa = mean(z^2 1(z < 0)) der standardisierten Residuen statt 1/2 (Persistenz alpha + beta + kappa gamma; bis 1.6.6 alpha + gamma/2 + beta, bei schiefen Residuen begannen die Pfade zu ruhig): Die Pfade ziehen diese Residuen, kappa beschreibt also ihre Dynamik. Die Schätzung selbst begrenzt alpha + beta + gamma/2 < 1 (Normalverteilung, kappa = 1/2); mit einem extremen Tag in den Daten kann die Persistenz der Pfade deshalb über 1 liegen (in der Studie bis 1,77), ihr Modell hat dann keine endliche Langfrist-Varianz. Startvarianz der Pfade ist omega / (1 - Persistenz), wenn die Langfrist-Volatilität zwischen dem 0,5- und dem 2-Fachen der Stichprobenvolatilität liegt und die Persistenz unter 0,9999, sonst seit 1.7.1 die Stichprobenvarianz (bis 1.7.0 omega / (1 - Persistenz) bis Persistenz 0,9999: in der Studie am ersten Tag bis 2,6-fache Volatilität der Daten); danach laufen die Pfade zum geschätzten Niveau. SimLev warnt einmal je Aufruf mit einer gemeinsamen Meldung: seit 1.7.1 ab einer Persistenz von 0.99 (bis 1.7.0 ab 0.999), ab Persistenz 1 mit eigenem Text (bis 1.7.0 "nahe IGARCH") und bei einer Langfrist-Volatilität außerhalb des 0,5- bis 2-Fachen. Schocks klingen dann kaum ab, und lange Pfade aus kurzen Historien werden deutlich unruhiger als die Historie (in einer Probe mit 500 Tagen Historie, 30 Jahren Pfadlänge und Persistenz ab 0.999 im Median rund 74 % mehr Volatilität, im 95-%-Quantil rund das Vierfache); die Schranke alpha + beta <= 1 - 2^-50 bleibt. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft; Persistenz 0,90 bis 0,98, je Lauf 100 Pfade zu 2500 Tagen): Eine Explosion (Pfadvolatilität über dem Doppelten der Daten oder ein Pfad über dem Fünffachen) kam bei 250 / 500 / 1250 / 2500 / 5000 Tagen Historie in 3,1 / 1,2 / 0,35 / 0,05 / 0 % der Läufe vor, gewarnt wurde in 8,7 / 7,6 / 3,4 / 1,1 / 0,05 %; ohne Warnung blieb einer von 8400 Läufen (Persistenz 0,983, ein seltener Zug). Ursache ist meist eine geschätzte Persistenz nahe 1. Mit dicken Rändern der Schocks (t-Verteilung, 5 Freiheitsgrade) oder einem extremen Tag in den Daten blieben 0,3 bis 0,5 % der Läufe ohne Warnung. Auf Reihen ohne Schwankungscluster endet die Schätzung in 43 bis 63 % der Läufe als "konstant" ("gjr_garch" 16 bis 27 %). Pfade mit einer Tagesrendite unter -100 % sind ungültig und werden neu gezogen (max_tries, knockout_rate). Mit einem extremen Tag in den Daten (in der Studie -30 %, das Residuum z liegt dann um -12 bis -20) geschieht das, wenn dieses Residuum in einem Pfad auf einen unruhigen Tag trifft: im Zellmittel bis 3,7 % der Versuche, in einzelnen Läufen bis 29 %. Die übrigen Pfade sind dann eine Auslese ohne diese Abstürze. Urteil der Studie (nur simulierte Daten): trägt eingeschränkt; die Grenze sind Ausreißer: Mit einem einzelnen extremen Tag in den Daten steigt der Anteil ungültiger Versuche (knockout_rate), und mit einem solchen Tag oder Schocks mit dicken Rändern (t-Verteilung, 5 Freiheitsgrade) explodieren vereinzelt Pfade ohne Warnung (Zahlen oben). Die Drift der
    Pfade ist der ML-Schätzwert mu (`garch_drift = "model"`, Standard) oder das Stichprobenmittel (`garch_drift =
    "sample"`); beide liegen meist innerhalb der Schätzunsicherheit, über lange Pfade aber deutlich auseinander (in
    einer Probe 4,2 % statt 8,3 % geometrische Rendite p. a.). Bei `garch_drift = "sample"` wird nur die Drift ersetzt; Residuen, kappa,
    Persistenz und Startvarianz bleiben die der Schätzung mit dem ML-Schätzwert mu. Mit `garch_resid = "raw"` kommt zur ersetzten Drift etwa mean(z) mal die mittlere Volatilität hinzu (siehe `garch_resid`). Gezogen werden die standardisierten Residuen, zentriert und auf Streuung 1 gebracht (Standard) oder seit 1.7.1 roh (`garch_resid`).
  - "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch": Markov-Switching-GARCH-Familie: eigene ML-Schätzung des
    MS-GARCH-Modells nach Haas, Mittnik und Paolella (2004), Normalverteilung mit Mittelwert 0 auf den Nettorenditen (Bruttorendite - 1, ohne Abzug des Stichprobenmittels), Varianzmodell "sGARCH" oder
    "gjrGARCH" je Regime (GJR mit α + γ ≥ 0, also auch γ < 0; BFGS mit analytischem Gradienten von 12 bzw. bei
    "gjrGARCH" 20 Startpunkten; seit 1.6.6 mit Untergrenze 0,5 der Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Sprungzustand, der im Mittel keine zwei Perioden hält), wird mit dieser Untergrenze neu geschätzt (das Regime liegt dann meist auf 0,5); bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen); "ms_ar_garch_m" zusätzlich mit AR- und GARCH-in-Mean-Termen je Regime,
    "tvtp_ms_garch" mit zeitvariablen Uebergangswahrscheinlichkeiten (`ms_n_regimes`/`ms_garch_model`,
    `ms_ar_n_regimes`/`ms_ar_garch_model` bzw. `tvtp_n_regimes`/`tvtp_garch_model`). Vorgehen in zwei Stufen: zuerst
    die ML-Schätzung des MS-GARCH (omega, alpha, beta, gamma je Regime und die Übergangsmatrix P), dann je Regime das Mittel mu_s (bei "ms_garch" seit 1.7.1 mit den geglätteten Regimewahrscheinlichkeiten der Schätzung gewichtet (Kim 1994) und alle um dieselbe Größe verschoben, so dass Summe pi_s mu_s mit der stationären Verteilung pi von P das Stichprobenmittel ist, also auch das erwartete Mittel der Pfade; bis 1.7.0 und bei den beiden anderen Verfahren das Mittel der Tage des Viterbi-Pfads, dann weicht das Pfadmittel bei zwei Regimen, phi = lambda = 0 und fester Übergangsmatrix P um (pi_2 - Anteil_2) (mu_2 - mu_1) vom Stichprobenmittel ab, wenn der Anteil des Regimes auf dem Viterbi-Pfad von pi abweicht), bei "ms_ar_garch_m" und "tvtp_ms_garch" die AR- und GARCH-in-Mean-Terme phi_s in
    [-0.5, 0.5] und lambda_s in [-5, 5] (kleinste Quadrate) und bei "tvtp_ms_garch" die zeitvariablen Übergänge (Logit
    je Übergang auf die vorhergesagte Varianz relativ zur Langfrist-Varianz des Regimes minus 1, delta in [-3, 3]).
    Regressor der zeitvariablen Übergänge ist bei der Schätzung die vorhergesagte Varianz der Mischung (Summe der Varianzpfade, gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten) geteilt durch die Langfrist-Varianz des Viterbi-Regimes des Tages, im Pfad die Varianz des aktuellen Regimes geteilt durch dessen Langfrist-Varianz, jeweils minus 1, im Pfad auf [-0.99, 10] begrenzt; delta wird nur für Regime mit mindestens 50 Viterbi-Tagen (ohne den letzten Tag) und nur für Übergänge mit mindestens 5 Wechseln auf dem Viterbi-Pfad geschätzt, sonst ist es 0. Simuliert wird seit 1.7.0 das geschätzte Modell: alle K Varianzpfade laufen parallel, h_k,t = omega_k + (alpha_k +
    gamma_k 1(eps_t-1 < 0)) eps_t-1^2 + beta_k h_k,t-1 für jedes Regime k mit demselben Schock; im aktuellen Regime s
    = s_t ist eps_t = sqrt(h_s,t) z_t mit z_t aus den standardisierten Residuen des Regimes (Rendite minus bedingtes Mittel des Viterbi-Regimes, geteilt durch die Wurzel der vorhergesagten Varianz der Mischung, also aller Varianzpfade gewichtet mit den vorhergesagten Regimewahrscheinlichkeiten; je Regime mit mindestens 10 Viterbi-Tagen danach zentriert und auf Streuung 1 gebracht) und die Rendite r_t = mu_s
    + phi_s r_t-1 + lambda_s sqrt(h_s,t) + eps_t (phi = lambda = 0 bei "ms_garch"). Die Pfade starten seit 1.7.1 aus den Daten: Start-Regime j aus der stationären Verteilung pi von P, h_k = Summe_t xs_t,j h_k,t / Summe_t xs_t,j, das Mittel des gefilterten Varianzpfads k der Schätzung (Filterstart Stichprobenvarianz wie in der Likelihood), gewichtet mit den geglätteten Wahrscheinlichkeiten xs_t,j des Regimes j (Rückwärtsschritt nach Kim 1994; das Gegenstück zu E[h_k | s = j] auf den Daten, eigene Festlegung). Dieser Start bleibt in der Größe der Daten, auch wenn die Schätzung am Rand liegt (Persistenz nahe 1, z. B. beta ≈ 1 und alpha ≈ 0). Bis 1.7.0 begannen die Pfade im stationären Zustand des Modells, h_k = E[h_k | s]; der wird bei Persistenz nahe 1 beliebig groß (in einer Simulationsstudie am ersten Tag bis 615 % Volatilität gegen 1 % der Daten, bei längeren Pfaden Abbruch „Keine gültigen Pfade“). Hat ein Pfad im Mittel mehr als die doppelte Stichprobenvolatilität (mittlere Varianz des jeweiligen Regimes über dem 4-Fachen der Stichprobenvarianz), warnt SimLev einmal je Aufruf. Grenzen (Simulationsstudie mit bekannter Wahrheit, nur simulierte Daten, echte Märkte nicht geprüft): Bei schwach getrennten Regimen (Volatilität je Regime 0,96 % und 1,21 % je Tag) sind Regimeanteile, -dauern und Persistenz auch mit 10 000 Tagen nicht bestimmbar; bei einem kurzen Regime (mittlere Dauer 5 Tage) liegt die geschätzte Persistenz in 15 bis 24 % der Fälle am Rand (≥ 0,999). SimLev gibt den Hinweis „Regime kaum getrennt“, wenn das kleinste Verhältnis der Volatilitäten zweier Regime (Wurzel aus dem Verhältnis der Startvarianzen h_k bei Start in k) unter 1,5 liegt (eigene Grenze; in der Studie bei schwach getrennten Regimen in 75 bis 90 % der Schätzungen, bei klar getrennten mit Verhältnis um 2 in höchstens 12 % bei 1250 Tagen und höchstens 1 % ab 5000 Tagen). Die Langfrist-Varianz je Regime E[h_s | s] (Normierung der zeitvariablen Übergänge) folgt aus pi: mit q_jk = E[h_k 1(s = j)] und a_k = alpha_k + gamma_k / 2
    gilt q_.k = (I - beta_k P')^-1 (omega_k pi + a_k P' d) mit d_j = q_jj, ein lineares Gleichungssystem in d;
    E[eps^2] = Summe d_j. Ohne stationäre Lösung gilt je Regime die Stichprobenvarianz. Mindestzahlen: Das Regimemittel braucht
    bei "ms_garch" eine Summe der geglätteten Wahrscheinlichkeiten von mindestens 10, bei den anderen beiden 10 Tage des
    Viterbi-Pfads, andernfalls gilt das Stichprobenmittel; AR- und GARCH-in-Mean-Terme werden nur für Regime mit
    mindestens 30 Viterbi-Tagen geschätzt (sonst 0); ein Regime mit weniger als 10 Viterbi-Tagen zieht seine
    Residuen aus allen Tagen, und seine Stichprobenvarianz (ohne stationäre Lösung) ist die aller Tage. Bis 1.6.6 lief ein einziger
    Varianzpfad mit Glättung 0,5/0,5 beim Regimewechsel und der Ein-Regime-Langfristvarianz omega / (1 - alpha - beta
    - gamma/2) (Pfade in Proben bis 271 % zu unruhig).

  Bei "wild" und "reset" muss `path_length` der Länge der Historie entsprechen.
- `n`: Anzahl Pfade (Standard 1000); bei `ess = true` das Gesamtbudget, das auf die Parameterkombinationen
  verteilt wird. Pfade, die nach `max_tries` Versuchen ungültig bleiben, fehlen im Ergebnis.
- `strategies`: Benannte, nicht leere Liste. Jedes Element ist entweder direkt eine Strategie
  (`create_strategy()`) oder eine Liste mit
  Seit 1.6.4 ohne doppelte Namen.

  - strategy: Strategie (Pflicht).
  - signal: Optional Funktion, die den Pfad-Tabelle (RFrame) (alle Zeilen einschließlich `burn_in`) erhält und
    entweder einen Tabelle (RFrame) (ersetzt den Pfad-Tabelle (RFrame)) oder eine benannte Liste von Spalten
    gleicher Länge zurückgibt, z. B. `(buy = ..., sell = ...)`; `NA` in logischen Spalten wird zu `false`.
  - args: Liste von Argumenten für `simulation()`, die `sim_args` für diese Strategie überschreiben.
  - map: Spalten-Aliase als benannter Zeichenvektor Alias -> Pfadspalte, z. B. `(letf = "eu_l2",)`.

  Die Asset-Namen der Strategien müssen Spaltennamen des Pfads (bzw. Aliase aus `map`) sein. Schlägt Signal,
  Simulation oder Kennzahlberechnung für einen Pfad fehl, fehlt diese Zeile im Ergebnis; die Funktion warnt
  mit der Anzahl und der häufigsten Fehlermeldung (alle in `errors`). Schlagen alle Kombinationen fehl, bricht
  sie mit dieser Meldung ab. Warnungen aus Signal, Simulation und Kennzahlen werden je Pfad gesammelt,
  dedupliziert und am Ende als eine Warnung ausgegeben (mit Anzahl der betroffenen Pfade; alle in `warnings`);
  bei `cores > 1` ebenso.
- `params`: Benannte Liste von Verfahrensparametern; nicht angegebene Einträge erhalten den Standardwert
  (Standard `()` = alle Standardwerte). Je Verfahren werden nur die oben genannten Einträge verwendet:

  - L: Erwartete Blocklänge in Zeilen für "stationary" (Zahl >= 1) oder `"auto"` (Standard seit 1.6.5, bis
    1.6.4 fest 20; `bootstrap_block_length()`, Spalte `stationary`; der gewählte Wert wird als Meldung ausgegeben).
  - block_length: Feste Blocklänge in Zeilen für "block" und "circular" (ganze Zahl; bei "block"
    höchstens Zeilen der Historie minus 1, bei "circular" höchstens Zeilen der Historie) oder `"auto"`
    (Standard seit 1.6.5, bis 1.6.4 fest 20; `bootstrap_block_length()`, Spalte `circular`).
  - wild_type: Gewichte beim Wild Bootstrap: 0 = Rademacher (Standard), 1 = Mammen, 2 = Standardnormal; andere
    Werte sind ein Fehler.
  - n_regimes: Anzahl Volatilitätsregime für "regime" (Standard 2).
  - vol_window: Fensterlänge der rollierenden Volatilität für "regime" (Standard 20) in der Einheit von
    `vol_unit`; seit 1.6.5 höchstens so lang wie die Historie (bis 1.6.4 still gekürzt). `n_regimes` ist seit
    1.6.5 höchstens ein Regime je 10 Renditen.
  - vol_unit: Seit 1.6.5, nur "regime": `"rows"` (Standard, Fenster in Zeilen wie bis 1.6.4) oder `"days"`
    (Fenster in Kalendertagen über die Spalte `date`; Lücken wie Wochenenden zählen mit).
  - tail_prob: Tail-Wahrscheinlichkeit je Seite als Anteil für "evt" und "tails" (Standard 0.05 = 5 Prozent).
  - both_tails: Logisch, nur "evt": auch den rechten Tail mit einer GPD modellieren (Standard `true`).
  - p_break: Wahrscheinlichkeit je Zeile als Anteil (0 bis 1), dass bei "reset" ein neues Segment beginnt
    (Standard 0.02).
  - garch_drift: Seit 1.7.0, nur "garch" und "gjr_garch": Drift der Pfade, `"model"` (Standard, der
    ML-Schätzwert mu wie bis 1.6.6) oder `"sample"` (Stichprobenmittel der Renditen; ebenso für die
    gekoppelten Reihen).
  - garch_resid: Seit 1.7.1, nur "garch" und "gjr_garch": gezogene Residuen, `"normalized"` (Standard, wie bis 1.7.0: die
    standardisierten Residuen z = (r - mu) / sigma, zentriert und auf Streuung 1 gebracht) oder `"raw"` (z ohne diesen
    Schritt, wie im Python-Paket arch; ebenso für die gekoppelten Reihen; bei "gjr_garch" rechnet kappa mit diesen
    Residuen). Persistenz, Startvarianz und Warnung rechnen auch mit "raw" mit alpha + beta + kappa gamma (bei "garch" alpha + beta), nehmen also mean(z^2) = 1 an; die bedingte Varianz der Pfade folgt dann im Mittel dem Faktor alpha mean(z^2) + beta + kappa gamma je Schritt. Mit "normalized" ist die erwartete Drift der Pfade der Wert aus `garch_drift`; mit "raw" kommt etwa mean(z)
    mal die mittlere Volatilität hinzu (in acht simulierten Reihen mit 1000 bzw. 2500 Tagen und `garch_drift = "model"`
    -0,7 bis +2,7 Prozentpunkte p. a.; das Pfadmittel lag dann in allen acht näher am Stichprobenmittel der Renditen).
  - ms_n_regimes, ms_ar_n_regimes, tvtp_n_regimes: Anzahl Regime für "ms_garch", "ms_ar_garch_m" bzw.
    "tvtp_ms_garch" (Standard je 2). Hat die Reihe weniger deutlich getrennte Regime als angefordert (z. B.
    drei Regime auf einer Reihe mit nur einem oder zwei Volatilitätszuständen), kann ein Regime entarten:
    Verweilwahrscheinlichkeit nahe 0 (Meldung "P(stay)"), kaum oder keine Tage im Regimepfad, mitunter
    Persistenz nahe 1 mit unplausibel hoher unbedingter Varianz; die Log-Likelihood liegt dann kaum über der
    mit einem Regime weniger. In diesem Fall die Anzahl Regime verkleinern.
  - ms_garch_model, ms_ar_garch_model, tvtp_garch_model: Varianzmodell je Regime: "sGARCH" (GARCH(1,1)) oder
    "gjrGARCH" (GJR-GARCH(1,1), Standard je "gjrGARCH"); andere Werte sind ein Fehler.

  Der Eintrag `garch_order` (Standard `[1, 1]`) ist vorhanden, ändert aber nichts: die GARCH-Verfahren
  schätzen immer GARCH(1,1).
- `ess`: Logisch (Standard `false`): ESS-gewichtete Gittersuche über Hyperparameter (wie im Original). Das
  Budget `n` wird invers zur effektiven Stichprobengröße (ESS) je Kombination verteilt (ESS bei n Renditen der Historie: n / `L` bei "stationary", n / `block_length` bei "block" und "circular", n / (`n_regimes` d) bei "regime" mit d = Mittel von 1 / max(1 - P_kk, 1e-6) über die Diagonale der geschätzten Übergangsmatrix, n (1 - 2 `tail_prob`) bei "evt" (unabhängig von `both_tails`) und "tails", n / (2 K) mit K Regimen bei der MS-GARCH-Familie, sonst n; mindestens 1); die Pfade erhalten
  Gewichte (Mittel 1), mit denen `bootstrap_probability()` und `summary()` rechnen. Für "raw", "garch" und
  "gjr_garch" gibt es kein Standardgitter (dann normaler Bootstrap). Die Gewichte gleichen die ESS aus, nicht den
  Anteil der Pfade: Kombinationen mit langen Blöcken (kleine ESS) erhalten mehr Pfade, beim Standardgitter von
  "stationary" mit L = 100 rund ein Drittel der Pfade und des Gewichts (in einer Probe 34,5 %). Die Pfade liegen nach
  Kombination geordnet; wer nur einen Teil auswertet, sollte gleichmäßig über alle Pfade wählen (wie seit 1.7.0
  `dependence_validate()`).
- `ess_grid`: Benannte Liste von Wertevektoren je Hyperparameter (z. B. `(L = [20, 50, 100],)`); `nothing`
  (Standard) = Standardgitter des Verfahrens (z. B. `L` bzw. `block_length` 5, 10, 20, 30, 50, 75, 100 Zeilen,
  begrenzt auf die halbe Historienlänge). Nur bei `ess = true` verwendet.
- `path_length`: Pfadlänge in Zeilen (simulierte Schritte, ganze Zahl, mindestens 1); `nothing` (Standard) =
  Anzahl verwendbarer Zeilen der Historie. Damit lassen sich z. B. 50-jährige Pfade aus 30 Jahren Historie
  erzeugen. Jeder Pfad hat `path_length + 1` Zeilen (Startzeile plus Schritte).
- `dates`, `start`: Kalender der Pfade: `dates` ist ein Datumsvektor der Länge `path_length + 1`; `nothing`
  (Standard) = seit 1.7.0 eine Pfadzeile je Handelstag im Kalender der Daten ab `start` (Standard "2000-01-01"; bis
  1.6.6 Kalendertage), siehe `bootstrap_data()`. Mit `keep_returns` bricht die Studie ab, wenn die Pfadzeilen weiter
  auseinander liegen als die Periode.
- `burn_in`: Anzahl Anfangszeilen des Pfads, die nach der Signalberechnung verworfen werden (Signal-Vorlauf,
  z. B. 730 Tage für eine 430-Tage-SMA; Standard 0). Muss kleiner als `path_length` sein.
  Seit 1.6.4 eine ganze Zahl ≥ 0.
- `sim_args`: Benannte Liste gemeinsamer Argumente für `simulation()` (Standard `()`), z. B. `(start_value =
  1000, tax = tax_profile())`: Argumente von `simulation()` außer `data` und `strategy`, also auch Bausteine
  (z. B. `dca = dca_plan(100, 1)`, `tax = tax_profile()`) und Pfade zu Parametern der Bausteine
  (`"dca.value"`, siehe `sensitivity_grid`). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
  `dca_value`) ergeben einen Fehler, der den Baustein nennt.
- `metrics`: Funktion `SimLevResult -> benannter numerischer Vektor` (Standard `bootstrap_study_metrics()`);
  die Namen werden zu Spalten von `results`.
  Seit 1.6.4 geprüft: eine Funktion.
  Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen nicht path, weight, combo,
  tries oder strategy heißen (sonst Fehler nach dem Rechnen).
- `benchmark`: Name einer Strategie aus `strategies` als Vergleich für die gepaarte Auswertung in `summary()`;
  `nothing` (Standard) = keine. Seit 1.7.0 gelten dort sd, lpm und taxes als „kleiner ist besser“, Kennzahlen ohne
  feste Richtung (skewness, kurtosis, hpm, trades, eigene) als neutral (Anteil mit größerem Wert; Spalte
  `direction`), dazu das Wilson-Intervall `p_lower`, `p_upper`.
  Gepaart wird je Pfad; ein Gleichstand (Differenz 0) zählt als nicht besser (bei "neutral" als nicht größer), Pfade mit nicht endlicher Differenz entfallen.
- `chunk_dir`: Optional (Standard `nothing`) Verzeichnis für Zwischenergebnisse je Chunk (Dateien
  `chunk_<Nr>_seed<Seed>_jl.bin` im Binärformat von SimLev, bei `keep_returns` mit Frequenz-Suffix, bei
  `keep_paths` > 0 mit Suffix `_keep<k>`, jeweils vor `_jl.bin`; R schreibt `_r.rds`, Python `_py.pkl`). Liegt zu
  einem Chunk nur eine Datei einer anderen Sprache oder der Form bis 1.6.2 (`chunk_<Nr>_seed<Seed>.rds`, in Julia
  Quelltext), bricht die Studie mit einer Meldung ab. Vorhandene Dateien werden gelesen statt neu gerechnet; so wird ein abgebrochener Lauf mit
  gleichem Seed fortgesetzt. Die Dateinamen tragen Chunk-Nummer, Seed, `keep_returns` und `keep_paths`; seit 1.7.0
  enthält jede Datei zusätzlich die Kenndaten des Laufs (Verfahren, Parameter je Kombination, Zahl der Pfade,
  `chunk_size`, Pfadlänge, Daten, Pfade des Chunks mit Kombination und Gewicht, Daten der Pfadzeilen, `burn_in`,
  `keep_aux` und Strategien). Eine Datei eines Laufs mit anderen Einstellungen oder ohne Kenndaten (geschrieben bis
  1.6.6) bricht mit einer Meldung ab (bis 1.6.6 still gelesen: z. B. mit `ess = true` und größerem `n` falsche
  Parameter je Pfad); dann ein eigenes Verzeichnis verwenden oder die Dateien löschen.
  Seit 1.6.4 ein einzelner, nicht leerer Text.
  Seit 1.6.4 werden die Dateien atomar geschrieben (temporärer Name, dann umbenannt); eine unvollständige oder
  beschädigte Datei bricht bei jedem cores mit derselben Meldung ab.
- `keep_paths`: Pfadmatrizen zusätzlich zurückgeben (Diagnose): `true` = alle Pfade, `false` oder 0 (Standard)
  = keine, ganze Zahl k >= 1 = die ersten k Pfade (k größer als die Pfadzahl: alle); `NA`, Text, Vektoren,
  negative oder nicht ganze Zahlen ergeben einen Fehler. Speicherbedarf: Alle behaltenen Pfadmatrizen bleiben
  im Ergebnis und gehen bei `cores > 1` auch durch die Prozessgrenze, ungefähr Pfade x (Pfadlänge + 1) x
  Reihen x 8 Byte (z. B. 10 000 Pfade x 7 300 Tage x 3 Reihen x 8 Byte = 1,75 GB).
- `keep_returns`: `"none"` (Standard) oder `"year"`, `"quarter"`, `"month"`: speichert je Strategie und Pfad
  die zeitgewichteten Brutto-Periodenrenditen (aus `result_index()`, Perioden ab dem ersten Tag nach
  `burn_in`). Die Studie kann dann direkt an `withdrawal_simulation()` bzw. `withdrawal_paths()` übergeben
  werden.
- `keep_aux`: Zeichenvektor mit Namen von Zusatzreihen aus `config`, deren Brutto-Inflation je Periode
  ebenfalls gespeichert wird (Inflation für die Entnahmephase, Argument `inflation` von `withdrawal_paths()`);
  nur zusammen mit `keep_returns` wirksam. Die Behandlung folgt `aux_type` in `bootstrap_config()`: `"level"`
  (Preisindex) = Periodenverhältnisse des kumulierten Niveaus in der Pfadspalte; ausdrücklich `"rate"` =
  Inflationsrate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil), je Pfadzeile über
  die Kalendertage aus `dates` aufgezinst, Π (1 + r/100)^Tage/365.25 über die Zeilen der Periode (wie
  `inflation_type = "rate_pa"` in `withdrawal_paths()`, das dann nicht erneut angegeben werden muss). Ohne
  Angabe in `aux_type` gilt die Reihe wie bisher als Niveau (Niveau-Variante des Pfads, Attribut `aux_level`,
  siehe `bootstrap()`: Verhältnis der kumulierten Zeilenverhältnisse an den Periodenenden), so dass jede
  Periode die Inflation der gezogenen Zeilen eines Preisindex enthält; eine Ratenspalte ergibt so keine
  Inflation in Prozent p. a. Sind gespeicherte Faktoren nicht endlich oder <= 0 (z. B. eine nicht
  gekennzeichnete Zinsreihe mit Vorzeichenwechsel), warnt die Funktion, und `withdrawal_paths()` bricht mit
  dieser Reihe als Inflation ab. Standard `nothing`.
  Seit 1.6.4 ohne doppelte Namen.
- `max_tries`: Versuche je Pfad (Standard 10), falls ein Pfad ungültig ist (Indexrendite <= 0 oder nicht
  endlich). Ein Totalverlust eines Hebelprodukts macht den Pfad nicht ungültig, eine nicht endliche
  Hebelrendite schon.
- `chunk_size`: Pfade je Arbeitspaket (Standard 25); Einheit der Parallelisierung und der Zwischenspeicherung.
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `seed`: Ganzzahliger Startwert (|seed| < 2^53); `nothing` (Standard) = genau einmal aus dem Zufallszustand
  von SimLev gezogen (siehe `simlev_seed()`; ganze Zahl von 0 bis 2^31 - 1, im Ergebnis unter `seed`
  gespeichert, damit reproduzierbar). Jeder Pfad i erhält einen eigenen Strom (Sprung um 2^128 Schritte je
  Pfad), so dass Pfad i unabhängig von `cores` (und bei `bootstrap_study()` von `chunk_size`) ist und
  `bootstrap()` und `bootstrap_study()` mit gleichem Seed (und gleichen Daten, Verfahren, `params`, `ess` und
  `path_length`) dieselben Pfade erzeugen. Mit angegebenem Seed bleibt der Zufallszustand von SimLev
  unverändert; mit `seed = nothing` liefern wiederholte Aufrufe, außer bei gleichem gezogenem Startwert k (einer von 2^31 Werten), verschiedene Pfade. `Random.seed!()` wirkt nicht.
- `cores`: Anzahl Läufe; parallelisiert wird über Chunks:
  `"auto"` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
  Mit `"auto"` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
  die Zahl der Aufgaben (Tasks auf Threads statt Prozesse) und der Kern-Threads je Lauf selbst (Planer,
  gleiche Regel in R, Python und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende
  Prozesse gleicher oder höherer Priorität) und der Julia-Threads, so viele, wie
  der freie Speicher trägt, und nur, wenn die Startkosten kleiner sind als der Gewinn (kleine Rechnungen
  bleiben bei einer Aufgabe; mit einem Thread, `julia` ohne `-t`, immer einer).
  Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit `cores = 1`, in
  Einheitenreihenfolge.
  Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
  `"auto"`, nimmt aber höchstens so viele Aufgaben (bis 1.6.4 immer so viele ohne Messung; höchstens Zahl der
  Julia-Threads, mit einem Thread nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
  Ausgaben, die eigene Funktionen
  (etwa `metrics`) direkt mit `println` oder `print` schreiben, erscheinen bei mehreren Aufgaben in der Reihenfolge,
  in der die Einheiten fertig werden; Warnungen (`@warn`) und SimLevs eigene Meldungen erscheinen in
  Einheitenreihenfolge (R und Python: alle Ausgaben in Einheitenreihenfolge). Das Ergebnis hängt nicht von cores ab.
  Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
  Der MS-GARCH-Fit der Vorberechnung nutzt ebenso viele Threads
  (mit `"auto"` die Kern-Threads; Ergebnis unabhängig davon).
- `progress`: Logisch: Fortschrittsmeldungen per `message()` (Standard `true`; Meldung je Chunk bei jedem `cores`,
  seit 1.6.4; bis dahin nur bei `cores = 1` und `cores = "auto"`).

# Rückgabe
Objekt der Klasse `SimLevBootstrapStudy`, eine Liste mit

- results: Tabelle (RFrame) mit einer Zeile je Pfad und Strategie: `strategy`, `path` (Pfadnummer), `weight`
  (Pfadgewicht), `combo` (ESS-Kombination), `tries` (Versuche) und den Kennzahlen aus `metrics` (bei
  `bootstrap_study_metrics()` z. B. `cagr` und `max_drawdown` als Anteil).
- method, n_paths, strategies, benchmark, config, params, seed, burn_in, path_length, elapsed: Metadaten
  (`elapsed` in Sekunden).
- ess_design, path_weights: ESS-Design (oder `nothing`) und Gewichte aller Pfade.
- paths: Liste der mit `keep_paths` behaltenen Pfadmatrizen.
- returns, aux_returns: Bei `keep_returns`: je Strategie bzw. Zusatzreihe eine Matrix (Perioden x Pfade) von
  Brutto-Periodenrenditen bzw. Brutto-Inflation (z. B. 1.05 bzw. 1.02), sonst `nothing`.
- returns_frequency, returns_dates: Frequenz und Periodenenden (Datum) der gespeicherten Renditen.
- errors: Tabelle (RFrame) der Fehler der Einzelsimulationen (`strategy`, `stage` = "Signal", "Simulation"
  oder "Kennzahlen", `message`, `n` = Anzahl Pfade, `first_path`), nach Häufigkeit sortiert; `nothing`, wenn
  keine.
- warnings: Tabelle (RFrame) der deduplizierten Warnungen (`strategy`, `message`, `n` = Anzahl Pfade mit
  dieser Warnung, `first_path`); `nothing`, wenn keine.

# Details
Ablauf je Pfad: Pfadmatrix erzeugen, mit `dates` zu einem Tabelle (RFrame) wie in `bootstrap_data()` machen
(Spalte `date` plus Pfadspalten aus `bootstrap_config()`), je Strategie optional `signal` und `map` anwenden,
die ersten `burn_in` Zeilen verwerfen, `simulation()` mit `sim_args` aufrufen und `metrics` auswerten.
Weiterverarbeitung: `summary()` und `plot()` (siehe SimLevBootstrap-methods), `bootstrap_probability()`; mit
`keep_returns` zusätzlich `withdrawal_paths()` bzw. `withdrawal_simulation()` (Entnahmephase auf den
simulierten Strategiepfaden).

# Literatur
Haas, M., Mittnik, S. & Paolella, M.S. (2004), A New Approach to Markov-Switching GARCH Models, Journal of
Financial Econometrics 2(4) (Verfahren "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch"); Hamilton, J.D. (1989),
Econometrica 57(2) (Filter); Kim, C.-J. (1994), Dynamic Linear Models with Markov-Switching, Journal of Econometrics 60(1-2), 1-22 (Glättung: Start der Pfade und Regimemittel).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
cfg = bootstrap_config((akt = "aktien",); input = "prices", letfs = [(base = "akt", leverage = 2, finance = 2)])
st = bootstrap_study(d, cfg; method = "stationary", n = 5, params = (L = 30,), path_length = 500, seed = 1,
                     progress = false,
                     strategies = (etf = create_strategy(akt = asset_config("etf")),
                                   letf = create_strategy(akt_l2 = asset_config("etf"))))
println(st["results"])
```

# Reihen ohne Schwankung (seit 1.7.0)
Läufe (Strategie und Pfad) ohne Sharpe Ratio (Pfad ohne Schwankung) nennt ein Sammelhinweis mit ihrer Zahl.
"""
SimLev.@study function bootstrap_study(data, config, method_pos = nothing, n_pos = 1000, strategies_pos = nothing;
                         method = "stationary", n = n_pos, strategies = strategies_pos,
                         params = RList(), ess = false, ess_grid = nothing, path_length = nothing, dates = nothing,
                         start = "2000-01-01", burn_in = 0, sim_args = RList(), metrics = bootstrap_study_metrics,
                         benchmark = nothing, chunk_dir = nothing, keep_paths = 0, keep_returns = nothing,
                         keep_aux = nothing, max_tries = 10, chunk_size = 25, seed = nothing, cores = "auto", progress = true)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    method_pos === nothing || (method = method_pos)   # seit 1.6.4 data nur als RFrame oder Matrix
    SimLev.DataPrep._e5_match_arg(keep_returns, ("none", "year", "quarter", "month"), "bootstrap_study", "keep_returns")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    keep_returns = _match_arg(keep_returns, ("none", "year", "quarter", "month"))
    fn = "bootstrap_study"
    _ungeordnet(strategies) && @warn SimLev.chk_msg("b1.dict_reihenfolge", fn, "strategies")   # seit 1.6.5
    # seit 1.6.4: config vor keep_aux, keep_aux nur Text ohne Doppel; einheitliche Eingabeprüfung (R gleich)
    _is_config(config) || chk_stop("klasse", "bootstrap_study", "config", "bootstrap_config()")
    if keep_aux !== nothing
        ka = keep_aux isa AbstractString ? Any[keep_aux] : keep_aux isa Union{AbstractVector,Tuple} ? collect(Any, keep_aux) : Any[keep_aux]
        (all(a -> a isa AbstractString, ka) && all(a -> a in _cfg_list(config, "aux_names"), ka)) ||
            chk_stop("ut2.keep_aux", "bootstrap_study")
        keep_aux = String[String(a) for a in ka]
        length(unique(keep_aux)) == length(keep_aux) || chk_stop("e2.doppelt", fn, "keep_aux")
    end
    t0 = time()
    snm = strategies === nothing || _is_strategy(strategies) || !(strategies isa Union{RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}}) ?
          nothing : _names(strategies)
    if strategies === nothing || snm === nothing || _len(strategies) == 0 || any(==(""), snm)
        chk_stop("ut2.strategies", "bootstrap_study")
    end
    length(unique(snm)) == length(snm) || chk_stop("e2.doppelt", fn, "strategies")   # vorher: R erste, Julia letzte
    snames = collect(String, snm)
    specs = Dict{String,Any}()
    for (k, s) in zip(snames, _values(strategies))
        if !_is_strategy(s) && (s isa Union{RList,NamedTuple,AbstractDict}) && _get(s, "strategy") !== nothing
            specs[k] = s
        else
            specs[k] = (strategy = s,)
        end
    end
    for k in snames
        SimLev.Sensitivity._e2_check_strategy(_get(specs[k], "strategy"))   # wie simulation(), vor dem Ziehen (seit 1.6.4)
    end
    benchmark = chk_scalar(benchmark)
    benchmark !== nothing && !(benchmark isa AbstractString && benchmark in snames) && chk_stop("ut2.benchmark_name", "bootstrap_study")
    _is_listlike(sim_args) || chk_stop("liste", fn, "sim_args")
    sim_args = _e2_sim_args(sim_args)
    metrics isa Function || chk_stop("e2.funktion", fn, "metrics")
    chunk_dir = chk_name1(chunk_dir, fn, "chunk_dir"; null_ok = true)
    chunk_dir !== nothing && ispath(chunk_dir) && !isdir(chunk_dir) && chk_stop("e2.verzeichnis", fn, "chunk_dir")
    burn_in = chk_int1(burn_in, fn, "burn_in"; lo = 0)
    chunk_size = chk_int1(chunk_size, fn, "chunk_size")
    chk_date1(start, fn, "start")
    start = chk_scalar(start)
    method, max_tries, cores, progress = chk_scalar(method), chk_scalar(max_tries), chk_scalar(cores), chk_scalar(progress)
    # Argumente für simulation() je Strategie einmal auflösen (Bausteine, Pfade; alte flache Namen: Fehler)
    sim_args = SimLev._sim_args_set(RList(), sim_args, "bootstrap_study")
    spec_sim = Dict{String,Any}(k => SimLev._sim_args_set(sim_args, _get(specs[k], "args"), "bootstrap_study") for k in snames)
    setup = _boot_setup(data, config, method, n, params, ess, ess_grid, path_length, cores, max_tries, progress, fn)
    cores = setup["cores"]   # begrenzt
    keep_paths = _keep_count(keep_paths, setup["n_paths"], "bootstrap_study")   # true = alle Pfade
    n_out = setup["n_out"]
    SimLev.chk_nofactor(dates, "bootstrap_study", "dates")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    # seit 1.7.0 eine Pfadzeile = ein Handelstag im Kalender der Daten, sonst Montag bis Freitag (bis 1.6.6 Kalendertage)
    dates === nothing && (dates = _seq_dates(_todate(start, "start")[1], n_out + 1, setup["cal"], fn))
    _len(dates) != n_out + 1 && chk_stop("rs.dates_studie", fn, n_out + 1)
    dates = _todate(dates, "dates")
    burn_in >= n_out && chk_stop("rs.burn_in", fn)
    seed = _seed_or_draw(seed, "bootstrap_study")
    n_paths = setup["n_paths"]
    streams = _SL().streams(seed, n_paths)                     # U_i = J^i(S_0)
    cs = Float64(chunk_size)
    keyv = Float64[ceil(i / cs) for i in 1:n_paths]
    # seit 1.6.4 über die Wechselstellen der (aufsteigenden) Schlüssel statt findall je Chunk über alle Pfade;
    # gleiche Chunks in gleicher Reihenfolge
    chunks = _chunk_runs(keyv)
    cached = Vector{Any}(nothing, length(chunks))
    kenn(ci) = _chunk_kenndaten(setup, method, chunks[ci], snames, dates, burn_in, keep_returns, keep_paths, keep_aux, cs)
    if chunk_dir !== nothing
        mkpath(chunk_dir)
        _chunk_pruefen(chunk_dir, length(chunks), seed, keep_returns, keep_paths, "_jl.bin")
        _chunk_tmp_weg(chunk_dir, "_jl.bin", fn)   # seit 1.6.5
        # seit 1.6.4: vorhandene Zwischendateien vor dem Rechnen lesen; eine unvollständige oder
        # beschädigte Datei bricht bei jedem cores mit derselben Meldung ab (R: gleiche Prüfung)
        for ci in eachindex(chunks)
            f = joinpath(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) * "_jl.bin")
            isfile(f) || continue
            x = try
                _load_chunk(f)
            catch e
                e isa InterruptException && rethrow()
                nothing
            end
            # seit 1.7.0 mit Kenndaten des Laufs (RList kenndaten, ergebnis); Dateien eines anderen Laufs oder ohne
            # Kenndaten (bis 1.6.6) brechen ab
            (x isa AbstractVector && length(x) == length(chunks[ci])) && chk_stop("b2.chunk_alt", fn, ci)
            (x isa RList && _names(x) == ["kenndaten", "ergebnis"] && x["ergebnis"] isa AbstractVector &&
             length(x["ergebnis"]) == length(chunks[ci])) || chk_stop("chunk_kaputt", fn, ci)
            x["kenndaten"] == kenn(ci) || chk_stop("b2.chunk_kenndaten", fn, ci)
            cached[ci] = x["ergebnis"]
        end
    end
    bi = Int(burn_in)
    sim_rows = collect(bi+1:n_out+1)
    dsim = dates[sim_rows]
    ret_ends = keep_returns != "none" ? SimLev.Withdrawal._anniv_ends(dsim, keep_returns, fn) : nothing
    ret_ends !== nothing && length(ret_ends) < 2 && chk_stop("rs.burn_in_kurz", fn)
    per_ret(v) = (w = _dvec(v)[ret_ends]; SimLev.SLib.ret_paar(w[2:end], w[1:end-1], 1))   # Quotienten im Kern
    at = _get(config, "aux_type")
    sets = _cfg_list(config, "aux_type_set")
    rate_set = [s for s in sets if _aux_type_of(at, s) == "rate"]
    rate_aux = _uniq(String[a for a in something(keep_aux, String[]) if a in rate_set])
    day_sim = Float64[_days(d) for d in dsim]
    function aux_level_of(P, a)
        if a in rate_aux   # seit 1.7.0 im Kern (stu_rate_level)
            v = Float64.(P[:, a][sim_rows[2:end]])
            x_rl = Vector{Float64}(vcat(v, day_sim)); o_rl = Vector{Float64}(undef, length(v) + 1)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_stu_rate_level(x_rl, length(x_rl), Float64(length(v)), o_rl,
                                                                  length(o_rl)))
            return o_rl
        end
        _aux_type_of(at, a) == "level" && return P[:, a][sim_rows]
        return P.attrs["aux_level"][:, a][sim_rows]
    end
    # seit 1.6.6: Hinweise je Pfad gesammelt und nach der Rechnung gleiche nur einmal mit Anzahl ausgegeben
    eval_path(i) = SimLev.DataPrep._hinweise_sammeln(() -> eval_path0(i))
    function eval_path0(i)
        dp = _draw_path(setup, i, streams[i], config, method, max_tries)
        dp.path === nothing && return nothing
        P = dp.path
        df0 = _path_frame(dates, P)
        rows = Dict{String,Any}()
        df_cut = nothing   # seit 1.6.3: Ausschnitt nach burn_in einmal je Pfad für Strategien ohne signal und map
        for nm in snames
            sp = specs[nm]
            plain = _get(sp, "signal") === nothing && _get(sp, "map") === nothing
            # Kopie nur, wenn signal oder map den Rahmen verändern können (simulation() liest ihn nur)
            df = plain ? df0 : copy(df0)
            wr = String[]
            fail(stage, msg) = (row = nothing, ret = nothing, err = (stage = stage, message = msg), warn = _uniq(wr))
            run(f) = _collect_warnings(f, wr)
            sig = _get(sp, "signal")
            if sig !== nothing
                sg = try
                    run(() -> sig(df))
                catch e
                    e isa UndefVarError && rethrow()
                    rows[nm] = fail("Signal", _errmsg(e)); continue
                end
                if sg === nothing
                    rows[nm] = fail("Signal", "Signal-Funktion lieferte NULL"); continue
                end
                if sg isa RFrame
                    df = sg
                else
                    for (k2, v) in zip(_names(sg), _values(sg))
                        _set_col!(df, k2, v)
                    end
                end
            end
            mp = _get(sp, "map")
            if mp !== nothing
                for (a2, col) in zip(_names(mp), _values(mp))
                    # wie R df[[a]] <- df[[col]]: fehlt col, entfällt a (seit 1.6.4; vorher KeyError)
                    if String(col) in names(df)
                        df[String(a2)] = df[String(col)]
                    elseif String(a2) in names(df)
                        df = SimLev.RFrame((c => df[c] for c in names(df) if c != String(a2))...)
                    end
                end
            end
            if bi > 0
                if plain
                    df_cut === nothing && (df_cut = _sim_rows(df0, bi+1:SimLev.nrow(df0)))
                    df = df_cut
                else
                    df = _sim_rows(df, bi+1:SimLev.nrow(df))
                end
            end
            args = spec_sim[nm]
            # seit 1.6.4 lokal: ohne `local` schrieb die Zuweisung das `res` von bootstrap_study (eine
            # gemeinsame Variable aller Aufgaben); mit cores >= 2 bekamen Pfade Kennzahlen und Renditen anderer Pfade
            local res
            res = try
                _no_messages(() -> run(() -> _sim_call(_pfad_filled(df), _get(sp, "strategy"), args)))
            catch e
                e isa UndefVarError && rethrow()
                rows[nm] = fail("Simulation", _errmsg(e)); continue
            end
            m = try
                run(() -> metrics(res))
            catch e
                e isa UndefVarError && rethrow()
                rows[nm] = fail("Kennzahlen", _errmsg(e)); continue
            end
            if m === nothing
                rows[nm] = fail("Kennzahlen", "metrics() lieferte NULL"); continue
            end
            mn = _names(m); mv = Float64[Float64(v) for v in Iterators.flatten(_dvec.(_values(m)))]
            mn === nothing && (mn = fill("", length(mv)))
            row = RVector(vcat(Float64(i), Float64(setup["weights"][i]), Float64(setup["combo_of_path"][i]), Float64(dp.tries), mv);
                          names = vcat(["path", "weight", "combo", "tries"], collect(String, mn)))
            rows[nm] = (row = row, ret = ret_ends !== nothing ? per_ret(SimLev.Withdrawal.result_index(res)["value"]) : nothing,
                        err = nothing, warn = _uniq(wr))
        end
        aux_ret = nothing
        if ret_ends !== nothing && keep_aux !== nothing && !isempty(keep_aux)
            aux_ret = Dict{String,Any}(a => per_ret(aux_level_of(P, a)) for a in keep_aux)
        end
        return (id = i, rows = rows, aux = aux_ret, path = i <= keep_paths ? P : nothing, hoch = dp.hoch === true)
    end
    function run_chunk(ci)
        f = nothing
        if chunk_dir !== nothing
            f = joinpath(chunk_dir, _chunk_stem(ci, seed, keep_returns, keep_paths) * "_jl.bin")
        end
        cached[ci] === nothing || return cached[ci]
        out = Any[eval_path(i) for i in chunks[ci]]
        if f !== nothing   # seit 1.6.4 atomar: erst unter einem temporären Namen, dann umbenennen
            tmp = f * ".tmp" * string(getpid())
            _save_chunk(tmp, RList("kenndaten" => kenn(ci), "ergebnis" => out))
            mv(tmp, f; force = true)
        end
        # seit 1.6.4 bei jedem cores (bis dahin nur bei cores = 1 und "auto")
        progress && _message(@sprintf("  Chunk %d/%d fertig (%.0f s)", ci, length(chunks), time() - t0))
        return out
    end
    progress && _message(@sprintf("Bootstrap-Studie '%s': %d Pfade x %d Strategien, %d Chunks, %s Kern(e)",
                                  method, n_paths, length(specs), length(chunks), cores == "auto" ? cores : string(Int(cores))))
    resc = _par_lapply(1:length(chunks), run_chunk, cores)
    res = Any[r for ch in resc for r in ch]
    SimLev.DataPrep._hinweise_ausgeben(Any[r === nothing ? nothing : get(r, :hinweise, nothing) for r in res])
    any(r -> r !== nothing && get(r, :hoch, false) === true, res) && _warn(SimLev.chk_msg("b1.ms_pfad_hoch", fn))
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte (R: gleiche
    # Prüfung nach dem Rechnen)
    # seit 1.6.5: je Strategie dieselben Kennzahlen in jedem Pfad; andere Reihenfolge
    # wird nach Namen eingeordnet (wie bisher in Julia), andere Menge ist ein Fehler (bis 1.6.4 still weggelassen)
    ref = Dict{String,Vector{String}}()
    for r in res
        r === nothing && continue
        for nm0 in snames
            rw = r.rows[nm0].row
            rw === nothing && continue
            mn = rw.names[5:end]
            (any(isempty, mn) || length(unique(mn)) != length(mn) ||
             any(k -> k in ("path", "weight", "combo", "tries", "strategy"), mn)) && chk_stop("kennzahl_namen", fn)
            if !haskey(ref, nm0)
                ref[nm0] = collect(String, mn)
                continue
            end
            fehlt = [k for k in ref[nm0] if !(k in mn)]
            extra = [k for k in mn if !(k in ref[nm0])]
            if !isempty(fehlt) || !isempty(extra)
                chk_stop("b1.kennzahl_pfad", fn, Int(r.id), nm0,
                         join(vcat(isempty(fehlt) ? String[] : ["fehlt " * join(fehlt, ", ")],
                                   isempty(extra) ? String[] : ["zusätzlich " * join(extra, ", ")]), "; "))
            end
        end
    end
    # Ergebnistabelle
    tcols = nothing
    strat_col = String[]
    mats = Vector{Float64}[]
    for nm in snames
        rws = [r.rows[nm].row for r in res if r !== nothing && r.rows[nm].row !== nothing]
        isempty(rws) && continue
        if tcols === nothing
            tcols = rws[1].names
        end
        for rw in rws
            push!(strat_col, nm)
            push!(mats, Float64[rw.values[findfirst(==(c), rw.names)] for c in tcols])
        end
    end
    tab = nothing
    if tcols !== nothing
        cols = Pair{String,Any}["strategy" => strat_col]
        for (j, c) in enumerate(tcols)
            push!(cols, c => Float64[m[j] for m in mats])
        end
        tab = RFrame(cols...)
    end
    function cond_tab(field)
        st = String[]; sg = Union{Missing,String}[]; ms = String[]; pa = Int[]
        for r in res
            r === nothing && continue
            for nm in snames
                v = getfield(r.rows[nm], field)
                (v === nothing || (v isa AbstractVector && isempty(v))) && continue
                if field === :err
                    push!(sg, v.stage); vv = [v.message]
                else
                    vv = collect(String, v); append!(sg, fill(missing, length(vv)))
                end
                append!(st, fill(nm, length(vv))); append!(ms, vv); append!(pa, fill(Int(r.id), length(vv)))
            end
        end
        isempty(st) && return nothing
        key = String[string(a, "\r", b === missing ? "NA" : b, "\r", c) for (a, b, c) in zip(st, sg, ms)]
        cnt = Dict{String,Int}()
        for k in key
            cnt[k] = get(cnt, k, 0) + 1
        end
        idx = findall(.!_duplicated(key))
        nvals = Int[cnt[key[i]] for i in idx]
        o = sortperm(-nvals; alg = MergeSort)
        idx = idx[o]
        cols = Pair{String,Any}["strategy" => st[idx]]
        field === :err && push!(cols, "stage" => String[x for x in sg[idx]])
        push!(cols, "message" => ms[idx]); push!(cols, "n" => Int[cnt[key[i]] for i in idx]); push!(cols, "first_path" => pa[idx])
        return RFrame(cols...)
    end
    errs = cond_tab(:err)
    warns = cond_tab(:warn)
    first_err = errs === nothing ? nothing :
                @sprintf("Strategie '%s', %s, %d-mal: %s", errs["strategy"][1], errs["stage"][1], errs["n"][1], errs["message"][1])
    if tab === nothing
        first_err === nothing && _stop(SimLev.chk_msg("m.cond_tab_3"))
        _stop(SimLev.chk_msg("m.cond_tab_4", n_paths * length(specs), SimLev.nrow(errs), first_err))
    end
    n_fail = n_paths * length(specs) - SimLev.nrow(tab)
    if n_fail > 0
        _warn(SimLev.chk_msg("m.cond_tab", n_fail, first_err === nothing ? "" : @sprintf("; häufigster Fehler (%s); alle Fehler in \$errors", first_err)))
    end
    if warns !== nothing
        k = min(3, SimLev.nrow(warns))
        txt = join([@sprintf("[Strategie '%s', %d von %d Pfaden] %s", warns["strategy"][j], warns["n"][j], n_paths, warns["message"][j]) for j in 1:k], "; ")
        _warn(SimLev.chk_msg("m.cond_tab_2", SimLev.nrow(warns), txt, SimLev.nrow(warns) > k ? @sprintf("; ... und %d weitere", SimLev.nrow(warns) - k) : ""))
    end
    # seit 1.7.0: Läufe ohne Sharpe Ratio (Pfad ohne Schwankung) -> ein Sammelhinweis je Studie
    if "sharpe" in names(tab)
        nna = count(v -> v === missing || (v isa AbstractFloat && isnan(v)), tab["sharpe"])
        nna > 0 && _message(SimLev.chk_msg("k.studie_pfade", "bootstrap_study", nna, SimLev.nrow(tab)))
    end
    returns = aux_returns = nothing
    if ret_ends !== nothing
        n_per = length(ret_ends) - 1
        function fill_mat(get)
            M = fill(NA, n_per, n_paths)
            for r in res
                r === nothing && continue
                v = get(r)
                v === nothing || (M[:, Int(r.id)] = v)
            end
            return M
        end
        returns = RList((nm => fill_mat(r -> r.rows[nm].ret) for nm in snames)...)
        if keep_aux !== nothing && !isempty(keep_aux)
            aux_returns = RList((a => fill_mat(r -> r.aux === nothing ? nothing : get(r.aux, a, nothing)) for a in keep_aux)...)
        end
        for a in something(keep_aux, String[])
            r = vec(aux_returns[a]); r = r[.!isnan.(r)]
            badv = r[.!isfinite.(r) .| (r .<= 0)]
            if !isempty(badv)
                _warn(SimLev.chk_msg(a in rate_aux ? "m.keep_aux_rate" : "m.keep_aux_niveau", a, _fmt1(badv[1]; digits = 4)))
            end
        end
    end
    elapsed = time() - t0
    progress && _message(@sprintf("Fertig: %d Ergebniszeilen in %.1f s.", SimLev.nrow(tab), elapsed))
    return RList("results" => tab, "method" => method, "n_paths" => n_paths, "strategies" => snames,
                 "benchmark" => benchmark, "config" => config, "params" => setup["base_p"][1],
                 "ess_design" => setup["design"], "seed" => seed, "burn_in" => burn_in, "path_length" => n_out,
                 "elapsed" => elapsed, "paths" => Any[r.path for r in res if r !== nothing && r.path !== nothing],
                 "returns" => returns, "aux_returns" => aux_returns,
                 "returns_frequency" => keep_returns != "none" ? keep_returns : nothing,
                 "returns_dates" => ret_ends !== nothing ? dsim[ret_ends] : nothing,
                 "path_weights" => setup["weights"], "errors" => errs, "warnings" => warns;
                 class = "SimLevBootstrapStudy")
end

"Rohwarnung und Rohfehler von R's `.wquantile` aus den Merkern des Kerns (seit 1.7.0)."
function _wq_meldung(code, laenge = 0)
    laenge != 0 && _warn(_R_LAENGE)
    code == 1 && _stop(_R_NA_BED)
    code == 2 && _stop(_R_QUANT_NA)
    return nothing
end

function _rbind_frames(fs::Vector{RFrame})
    isempty(fs) && return nothing
    nms = names(fs[1])
    cols = Pair{String,Any}[]
    for (j, k) in enumerate(nms)
        push!(cols, k => reduce(vcat, [collect(f[k]) for f in fs]))
    end
    return RFrame(cols...)
end

"""Paare (Zeile Strategie, Zeile Benchmark) mit gleichem Pfad wie `merge(d, b, by = "path")`: Pfade aufsteigend, je
Pfad alle Zeilen von d mal alle von b in Zeilenfolge. Seit 1.6.3 über ein Verzeichnis je Pfad (O(n)); bis 1.6.2
`findall` je Pfadwert (O(n²)). Nur endliche Pfadnummern ohne −0 (wie aus `bootstrap_study`), sonst der bisherige Weg."""
function _study_pairs(dpath::Vector{Float64}, bpath::Vector{Float64}, dsel, bsel)
    pairs_ = Tuple{Int,Int}[]
    if all(v -> isfinite(v) && !(v == 0 && signbit(v)), dpath) && all(v -> isfinite(v) && !(v == 0 && signbit(v)), bpath)
        gd = Dict{Float64,Vector{Int}}(); gb = Dict{Float64,Vector{Int}}()
        for (i, v) in enumerate(dpath); push!(get!(Vector{Int}, gd, v), i); end
        for (j, v) in enumerate(bpath); push!(get!(Vector{Int}, gb, v), j); end
        for pv in sort(unique(vcat(dpath, bpath)); lt = (a, b) -> a < b)
            ii = get(gd, pv, nothing); jj = get(gb, pv, nothing)
            (ii === nothing || jj === nothing) && continue
            for i in ii, j in jj
                push!(pairs_, (dsel[i], bsel[j]))
            end
        end
        return pairs_
    end
    for pv in sort(unique(vcat(dpath, bpath)); lt = (a, b) -> a < b)
        for i in findall(==(pv), dpath), j in findall(==(pv), bpath)
            push!(pairs_, (dsel[i], bsel[j]))
        end
    end
    return pairs_
end

# Argumente ohne Namen in der Reihenfolge der R-Methode (seit 1.6.5; bis 1.6.4 still übergangen)
_pos_kw(args, nms) = (Symbol(k) => v for (k, v) in zip(nms, args))

"Zusammenfassung einer Bootstrap-Studie (R: `summary.SimLevBootstrapStudy`)."
function _summary_study(obj; metrics = ["cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"],
                        probs = [0.05, 0.25, 0.5, 0.75, 0.95])
    probs = _check_probs(probs, "summary")   # seit 1.6.5
    tab = obj["results"]
    metrics = metrics isa AbstractString ? [metrics] : collect(String, metrics)
    metrics = [m for m in _uniq(metrics) if haskey(tab, m)]
    qn = _q_names(probs)
    rows = RFrame[]
    # Spalten einmal umgewandelt (seit 1.6.3; bis 1.6.2 je Strategie, Metrik und Paar, gleiche Werte)
    # (erst beim ersten Gebrauch, damit Fehler wie bisher nur bei Bedarf entstehen)
    wref = Ref{Union{Nothing,Vector{Float64}}}(nothing); mcol = Dict{String,Vector{Float64}}()
    wcol() = (wref[] === nothing && (wref[] = _dvec(tab["weight"])); wref[]::Vector{Float64})
    mc(m) = get!(() -> _dvec(tab[m]), mcol, m)
    for s in collect(String, _values(obj["strategies"]))
        sel = tab["strategy"] .== s
        for m in metrics
            x = mc(m)[sel]; w = wcol()[sel]
            q = _wquantile(x, w, probs)
            cols = Pair{String,Any}["strategy" => [s], "metric" => [m], "mean" => [_weighted_mean(x, w; na_rm = true)]]
            for (k, v) in zip(qn, q)
                push!(cols, k => [v])
            end
            push!(rows, RFrame(cols...))
        end
    end
    dist = _rbind_frames(rows)
    paired = nothing
    bm = _get(obj, "benchmark")
    if bm !== nothing
        bsel = findall(tab["strategy"] .== bm)
        bpath = _dvec(tab["path"])[bsel]
        prow = RFrame[]
        for s in [x for x in collect(String, _values(obj["strategies"])) if x != bm]
            dsel = findall(tab["strategy"] .== s)
            dpath = _dvec(tab["path"])[dsel]
            # merge(d, b, by = "path"): innerer Join, nach path sortiert
            pairs_ = _study_pairs(dpath, bpath, dsel, bsel)
            for m in metrics
                # seit 1.7.0 im Kern (boo_wprob_paired; Richtung je Kennzahl aus dem Kern)
                col = mc(m)
                a = Float64[col[i] for (i, _) in pairs_]
                ab = Float64[col[j] for (_, j) in pairs_]
                wc = wcol()
                w = Float64[wc[i] for (i, _) in pairs_]
                # seit 1.7.0 mit Wilson-Intervall (intervall 1) und Richtung 2 (neutral: Anteil größer)
                ri = _SL().bst_richtung(m; regel = 1)
                x_wp = Vector{Float64}(vcat(a, ab, w)); r = Vector{Float64}(undef, 12)
                SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_wprob_paired(x_wp, length(x_wp), Float64(length(a)),
                                                                        Float64(length(a)), Float64(ri), 1.0, r,
                                                                        length(r)))
                _wq_meldung(r[10])
                r[5] != 0 && _warn("NaNs produced")
                push!(prow, RFrame("strategy" => [s], "metric" => [m], "direction" => [("higher", "lower", "neutral")[ri + 1]],
                                   "p_better" => [r[1]], "se" => [r[3]],
                                   "diff_q05" => [r[7]], "diff_median" => [r[8]], "diff_q95" => [r[9]],
                                   "p_lower" => [r[11]], "p_upper" => [r[12]]))
            end
        end
        paired = _rbind_frames(prow)
    end
    return RList("distribution" => dist, "paired" => paired, "n_paths" => obj["n_paths"], "method" => obj["method"],
                 "benchmark" => bm, "path_length" => obj["path_length"], "burn_in" => something(_get(obj, "burn_in"), 0);
                 class = "summary.SimLevBootstrapStudy")
end

const _LINE = repeat("═", 62)

function _print_summary_study(io::IO, x)
    function fv(v, m)
        m in ("cagr", "ttwror", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "p_better") && return _sp("%8.2f%%", 100 * v)
        m in ("final_value", "taxes") && return _sp("%10.0f", v)
        m in ("mean", "sd", "lpm", "hpm") && return _sp("%9.4g", v)   # seit 1.7.0 mit 4 gültigen Stellen
        return _sp("%9.3f", v)
    end
    print(io, "\n", _LINE, "\n")
    print(io, "                 SimLev Bootstrap-Studie                       \n")
    print(io, _LINE, "\n")
    bi = _get(x, "burn_in")   # seit 1.7.0 Zeilen mit Vorlauf (bis 1.6.6 "Tage")
    vl = bi !== nothing && bi > 0 ? _sp(" (davon %d Vorlauf)", Int(bi)) : ""
    print(io, _sp("  Verfahren: %s | Pfade: %d | Pfadlänge: %d Zeilen%s\n", x["method"], x["n_paths"], Int(x["path_length"]), vl))
    d = x["distribution"]
    if d !== nothing
        qc = [c for c in names(d) if length(c) > 1 && c[1] == 'q' && isdigit(c[2])]
        for m in _uniq(collect(String, d["metric"]))
            sel = findall(d["metric"] .== m)
            lab = m == "cagr" ? "cagr (mit Sparplan geldgewichtet, XIRR)" : m
            print(io, _sp("\n  %s\n  %-14s %10s %s\n", lab, "Strategie", "Mittel", join([_sp("%10s", q) for q in qc])))
            for i in sel
                print(io, _sp("  %-14s %10s %s\n", d["strategy"][i], fv(d["mean"][i], m),
                              join([_sp("%10s", fv(d[q][i], m)) for q in qc])))
            end
        end
    end
    p = _get(x, "paired")
    if p !== nothing
        print(io, _sp("\n  Gepaarter Vergleich gegen '%s' (gleiche Pfade)\n", x["benchmark"]))
        hatr = "direction" in names(p)
        labs = [hatr && p["direction"][i] == "neutral" ? p["metric"][i] * "*" : p["metric"][i] for i in 1:SimLev.nrow(p)]
        wk = maximum([14; [length(t) for t in labs]])   # seit 1.7.0: Spalte Kennzahl so breit wie der längste Name
        print(io, _sp("  %-14s %-*s %10s %8s %17s %11s %11s %11s\n", "Strategie", wk, "Kennzahl", "P(besser)", "SE",
                      "95%-Intervall", "Diff q05", "Diff Median", "Diff q95"))
        for i in 1:SimLev.nrow(p)
            m = p["metric"][i]
            lab = labs[i]
            print(io, _sp("  %-14s %-*s %9.1f%% %7.1f%%  [%5.1f%%, %5.1f%%] %11s %11s %11s\n", p["strategy"][i], wk, lab,
                          100 * p["p_better"][i], 100 * p["se"][i], 100 * p["p_lower"][i], 100 * p["p_upper"][i],
                          fv(p["diff_q05"][i], m), fv(p["diff_median"][i], m), fv(p["diff_q95"][i], m)))
        end
        hatr && any(==("neutral"), p["direction"]) &&
            print(io, "  * ohne feste Richtung: Anteil der Pfade mit größerem Wert als der Benchmark\n")
    end
    print(io, _LINE)   # ohne abschließenden Zeilenumbruch (wie capture.output)
end

function _print_study(io::IO, x)
    print(io, _sp("SimLev Bootstrap-Studie '%s': %d Pfade, Strategien: %s, %d Ergebniszeilen, %.1f s\n",
                  x["method"], x["n_paths"], join(collect(String, _values(x["strategies"])), ", "),
                  SimLev.nrow(x["results"]), x["elapsed"]))
    _print_summary_study(io, _summary_study(x))
end

# ── Grafik (SVG) ──────────────────────────────────────────────────────────

const _DARK3 = ["#E16A86", "#50A315", "#009ADE", "#B88A00", "#00AD9A", "#C86DD7"]
_svgnum(v) = @sprintf("%.2f", v)

"""
Ungewichtete Dichten einer Kennzahl je Strategie als SVG (R: `plot.SimLevBootstrapStudy`).

Liefert `(svg, data)`; `data`: `density` (`strategy`, `x`, `density`: die gezeichneten Punkte von
der Kerndichte `.sl_kde` je Strategie im Wertebereich der Kennzahl). Gauß-Kerndichte mit Bandbreite nach
Silverman (ist min(sd, IQR/1,34) = 0, gilt der Reihe nach sd, |x_1| oder 1), auf 512 Gitterpunkten direkt summiert,
ab mehr als 1e8 / 512 Werten (rund 195 000) mit linearem Binning auf das Gitter.
"""
function _plot_study(x; metric = "cagr", width = 640, height = 420)
    tab = x["results"]
    strats = collect(String, _values(x["strategies"]))
    # seit 1.6.5: metric aus den Zahlenspalten von results; Strategien mit weniger als 2 endlichen Werten
    # fehlen mit Hinweis, sind es alle: Fehler (bis 1.6.4 innere Meldung bzw. KeyError)
    fr = SimLev._to_frame(tab)
    num = String[c for c in fr.names if fr.kinds[c] == :numeric && !(c in ("path", "weight", "combo", "tries"))]
    metric = chk_scalar(metric)
    SimLev.chk_choice(metric, "plot", "metric", num)
    dl = [_dvec(tab[metric])[tab["strategy"] .== s] for s in strats]
    okl = Bool[count(isfinite, v) >= 2 for v in dl]
    any(okl) || chk_stop("b1.plot_keine", "plot", metric)
    all(okl) || _message(SimLev.chk_msg("b1.plot_undef", "plot", metric, join(strats[.!okl], ", ")))
    allv = filter(isfinite, reduce(vcat, dl[okl]; init = Float64[]))
    dens = Any[]
    for (v, o) in zip(dl, okl)
        if !o
            push!(dens, nothing)
            continue
        end
        v = filter(isfinite, v)
        dd = _SL().kde(v)   # Gauß-Kerndichte wie .sl_kde in R (slc; nur Grafik)
        push!(dens, (_dvec(dd["x"]), _dvec(dd["y"])))
    end
    x0, x1 = isempty(allv) ? (0.0, 1.0) : (minimum(allv), maximum(allv))
    x1 == x0 && (x1 = x0 + 1)
    y1 = maximum([isempty(d[2]) ? 0.0 : maximum(d[2]) for d in dens if d !== nothing]; init = 1e-12)
    ml, mr, mt, mb = 60, 20, 40, 50
    pw, ph = width - ml - mr, height - mt - mb
    sx(v) = ml + (v - x0) / (x1 - x0) * pw
    sy(v) = mt + ph - v / y1 * ph
    io = IOBuffer()
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\" font-size=\"12\">\n")
    print(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>\n")
    print(io, "<text x=\"", width / 2, "\" y=\"22\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"bold\">",
          SimLev._esc(@sprintf("Verteilung %s (%s, %d Pfade)", metric, x["method"], x["n_paths"])), "</text>\n")
    print(io, "<rect x=\"$ml\" y=\"$mt\" width=\"$pw\" height=\"$ph\" fill=\"none\" stroke=\"black\"/>\n")
    print(io, "<text x=\"", ml + pw / 2, "\" y=\"", height - 12, "\" text-anchor=\"middle\">", SimLev._esc(metric), "</text>\n")
    print(io, "<text x=\"16\" y=\"", mt + ph / 2, "\" text-anchor=\"middle\" transform=\"rotate(-90 16 ", mt + ph / 2, ")\">Dichte</text>\n")
    rs = String[]; rx = Float64[]; ry = Float64[]
    for (i, dd) in enumerate(dens)
        col = _DARK3[(i-1)%length(_DARK3)+1]
        if dd === nothing
            print(io, "<text x=\"", width - mr - 95, "\" y=\"", mt + 16 * i + 4, "\">", SimLev._esc(strats[i] * " (nicht definiert)"), "</text>\n")
            continue
        end
        gx, gy = dd
        keep = [(a, b) for (a, b) in zip(gx, gy) if x0 <= a <= x1]
        pts = join([string(_svgnum(sx(a)), ",", _svgnum(sy(b))) for (a, b) in keep], " ")
        append!(rs, fill(strats[i], length(keep))); append!(rx, first.(keep)); append!(ry, last.(keep))
        print(io, "<polyline fill=\"none\" stroke=\"$col\" stroke-width=\"1.5\" points=\"$pts\"/>\n")
        print(io, "<line x1=\"", width - mr - 120, "\" y1=\"", mt + 16 * i, "\" x2=\"", width - mr - 100, "\" y2=\"", mt + 16 * i,
              "\" stroke=\"$col\" stroke-width=\"1.5\"/><text x=\"", width - mr - 95, "\" y=\"", mt + 16 * i + 4, "\">", SimLev._esc(strats[i]), "</text>\n")
    end
    print(io, "</svg>\n")
    svg = String(take!(io))
    return (svg, SimLev.RList("density" => SimLev.RFrame("strategy" => rs, "x" => rx, "density" => ry)))
end
