# ─────────────────────────────────────────────────────────────────────────────
# simulation(), Phasen 1–2: Eingabeprüfung (sim_validate.R), Datenvorbereitung,
# Zentralstruktur, Termine und Ablaufplan (sim_prepare.R)
# ─────────────────────────────────────────────────────────────────────────────

function _frac_warn_col(fr::_Frame, col::String, arg::String, hi::Float64)
    @nospecialize
    _fis_numeric(fr, col) || return nothing
    v = [x for x in fr.cols[col] if !isnan(x) && x != 0]
    isempty(v) && return nothing
    m = r_median(v)
    if isfinite(m) && 0 < m < hi
        @warn chk_msg("e.prozent_spalte", arg, col, r_format1(m), r_format1(m), r_format1(m * 100))
    end
    return nothing
end

"""
    _tax_rates(rate, church_tax, guenstigerpruefung, marginal_rate, include_soli, soli_rate, who;
               details = false, tariff_on = false, io = stdout)

Steuersätze aus Abgeltungsteuer, Kirchensteuer und Günstigerprüfung (R: `.tax_rates`). Gemeinsamer
Helfer von `simulation()` (`_sim_check_inputs`) und `withdrawal_simulation()`: Satz der Abgeltungsteuer mit
Kirchensteuer (§ 32d Abs. 1 EStG), Prozentangaben als Anteile und effektiver Satz der Günstigerprüfung (einmal
je Lauf mit dem Grenzsteuersatz aus `income_rate()`). Rechenfolge, Warnungen und Druck wie in R; Meldungen
beginnen mit `who`. Ergebnis: NamedTuple `tax_rate`, `marginal_tax_rate`, `soli_rate_income_tax` (Anteile),
`effective_tax_rate`, `church_k`, `soli_factor_income`.
"""
function _tax_rates(rate, church_tax, guenstigerpruefung, marginal_rate, include_soli, soli_rate, who::AbstractString;
                    details::Bool = false, tariff_on::Bool = false, io::IO = stdout)
    # seit 1.7.0 im Kern (sim_tax_rates); Fall 0 keine Prüfung, 1 ohne Grenzsteuersatz, 2 persönlicher Satz
    # günstiger, 3 Abgeltungsteuer bleibt
    o = Vector{Float64}(undef, 8)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_sim_tax_rates(Float64(rate), church_tax === nothing ? NaN : Float64(church_tax),
            guenstigerpruefung === true ? 1.0 : 0.0, marginal_rate === nothing ? NaN : Float64(marginal_rate),
            include_soli === true ? 1.0 : 0.0, Float64(soli_rate), tariff_on ? 1.0 : 0.0, o, length(o)))
    tax_rate = o[1]; effective_tax_rate = o[4]
    mtr = marginal_rate === nothing ? nothing : o[2]
    soli_rate = o[3]; church_k = o[5]; soli_factor_income = o[6]
    if o[8] == 1
        @warn chk_msg("m.tax_rates_2", who, r_as_character(r_round(tax_rate * 100, 2)))
    elseif o[8] == 2
        details && print(io, r_sprintf("═══ Günstigerprüfung aktiv ═══\n  Persönlicher Steuersatz: %.2f%%\n  Effektiver Steuersatz: %.2f%% (statt %.2f%% Abgeltungsteuer)\n  Ersparnis: %.2f Prozentpunkte\n\n",
                                       mtr * 100, effective_tax_rate * 100, tax_rate * 100, (tax_rate - effective_tax_rate) * 100))
    elseif o[8] == 3
        details && print(io, r_sprintf("═══ Günstigerprüfung geprüft ═══\n  Persönlicher Steuersatz: %.2f%%\n  Abgeltungsteuer: %.2f%% → bleibt günstiger\n\n",
                                       o[7] * 100, tax_rate * 100))
    end
    return (tax_rate = tax_rate, marginal_tax_rate = mtr, soli_rate_income_tax = soli_rate,
            effective_tax_rate = effective_tax_rate, church_k = church_k, soli_factor_income = soli_factor_income)
end

# Prüf-Cache je Studie (seit 1.5.1; R .sim_study_env, Python _StudyCache): Studien (bootstrap_study, param_search,
# sensitivity_*, planning_lumpsum_vs_dca) rufen simulation() vielfach mit denselben Daten auf. Solange eine Studie
# läuft, merkt sich simulation() je Art den zuletzt gesehenen Schlüssel von Prüfungen, die ohne Meldung durchgingen
# (eindeutige Tage); Meldungen und Warnungen entstehen weiter je Lauf, Fehler brechen vor dem Merken ab.
const _STUDY_ON = Ref(false)
const _STUDY_M = Dict{String,Any}()
const _STUDY_LOCK = ReentrantLock()
# Studienkern (seit 1.6.5; sim_prepared.jl): Vorlagen, einmal gesehene und nie gemerkte Schlüssel
const _PREP = Any[]
const _SEEN = Any[]
const _NEVER = Any[]

function _sim_study()
    lock(_STUDY_LOCK) do
        _STUDY_ON[] && return false
        _STUDY_ON[] = true; empty!(_STUDY_M); empty!(_PREP); empty!(_SEEN); empty!(_NEVER)
        return true
    end
end

function _sim_study_end(own::Bool)
    own || return nothing
    lock(_STUDY_LOCK) do
        _STUDY_ON[] = false; empty!(_STUDY_M); empty!(_PREP); empty!(_SEEN); empty!(_NEVER)
    end
    nothing
end

function _memo_get(what::String, key::Vector{Float64})
    _STUDY_ON[] || return nothing
    lock(_STUDY_LOCK) do
        e = get(_STUDY_M, what, nothing)
        (e === nothing || !isequal(e[1], key)) && return nothing
        return e[2]
    end
end

function _memo_set(what::String, key::Vector{Float64}, val)
    _STUDY_ON[] || return nothing
    lock(_STUDY_LOCK) do
        _STUDY_M[what] = (copy(key), val)
    end
    nothing
end

"""Anteilswert eines Wrapper-Assets innerhalb einer Studie merken (seit 1.6.3; R `.sim_memo_quiet`, Python
`_StudyCache`): nur ohne `details` (dann liest `simulation()` nur Datum und Anteilswert und gibt das Objekt nicht
heraus), nur wenn die innere Rechnung ohne Meldung und ohne Warnung blieb, Fehler nie. Schlüssel: die ganze Eingabe
(Spaltennamen, Arten, Werte mit `===`, aufgefüllte Tage), der Wrapper und die Splits (Inhalt mit `===` je Wert) und die
Texte; höchstens die letzten vier Einträge."""
function _wrapper_nav_memo(d::_Frame, wrapper, sp, tag::String, who::String, details::Bool)
    @nospecialize
    (_STUDY_ON[] && !details && (d.filled_attr === nothing || d.filled_attr isa Matrix{Bool})) ||
        return _wrapper_nav_calc(d, wrapper, sp, tag, who)
    hit = lock(_STUDY_LOCK) do
        for e in get(_STUDY_M, "wrapper_nav", Any[])
            (e[4] == tag && e[5] == who && _deep_same(e[2], wrapper) && _deep_same(e[3], sp) && _same_frame(e[1], d)) &&
                return e[6]
        end
        nothing
    end
    hit === nothing || return hit
    nav, still = _wrapper_nav_calc_q(d, wrapper, sp, tag, who)
    still && lock(_STUDY_LOCK) do
        if _STUDY_ON[]
            v = get!(() -> Any[], _STUDY_M, "wrapper_nav")
            length(v) >= 4 && popfirst!(v)
            # seit 1.6.5: Abzug des Inhalts (deepcopy) statt der Objekte selbst; ein an Ort und Stelle
            # geänderter Wrapper bzw. geänderte Daten sind sonst `===` gleich und lieferten den alten Anteilswert
            push!(v, (deepcopy(d), deepcopy(wrapper), deepcopy(sp), tag, who, nav))
        end
    end
    return nav
end

"Gleiche Eingabe für die innere Rechnung (Namen, Arten, aufgefüllte Tage, Spalten Wert für Wert mit `===`)."
function _same_frame(a::_Frame, b::_Frame)
    a === b && return true
    (a.names == b.names && a.kinds == b.kinds) || return false
    fa, fb = a.filled_attr, b.filled_attr
    (fa === nothing) == (fb === nothing) || return false
    fa === nothing || (fa isa Matrix{Bool} && fb isa Matrix{Bool} && fa == fb) || return false
    for nm in a.names
        _deep_same(a.cols[nm], b.cols[nm]) || return false
    end
    return true
end

"Tiefer Vergleich mit `===` an den Blättern (gleiche Typen, Längen, Schlüsselfolgen und Bits)."
# typisierte Schleife für Felder aus Bitwerten (Kurse, Daten, Wahrheitswerte); `===` vergleicht die Bits
_same_bits(a::Array{T}, b::Array{T}) where {T} = (size(a) == size(b) && all(i -> a[i] === b[i], eachindex(a, b)))
function _deep_same(a, b)
    a === b && return true
    typeof(a) === typeof(b) || return false
    # seit 1.6.5: Werte ohne Felder (Zahlen, Text) direkt; bis dahin galten zwei verschiedene Texte als gleich
    # (String hat keine Felder, der Zweig für Strukturen unten fand keinen Unterschied)
    isbits(a) && return false   # a === b oben schon falsch
    a isa AbstractString && return a == b
    a isa Array && isbitstype(eltype(a)) && return _same_bits(a, b)
    if a isa AbstractArray
        size(a) == size(b) || return false
        for i in eachindex(a, b)
            (a[i] === b[i] || _deep_same(a[i], b[i])) || return false   # `===` zuerst: ohne Aufruf je Wert
        end
        return true
    elseif a isa RList
        # Felder über getfield (getproperty von RList liest Einträge)
        return getfield(a, :keys) == getfield(b, :keys) && getfield(a, :class) == getfield(b, :class) &&
               _deep_same(getfield(a, :vals), getfield(b, :vals)) && _deep_same(getfield(a, :attrs), getfield(b, :attrs))
    elseif a isa AbstractDict
        length(a) == length(b) || return false
        for (k, v) in a
            haskey(b, k) || return false
            _deep_same(v, b[k]) || return false
        end
        return true
    elseif a isa Union{Tuple,NamedTuple}
        return length(a) == length(b) && all(i -> _deep_same(a[i], b[i]), 1:length(a))
    elseif isstructtype(typeof(a)) && !(a isa Function)
        # seit 1.6.5: Typen ohne Felder (Symbol u. a.) sind nach `a === b` oben verschieden; bis dahin galten
        # zwei verschiedene Symbole als gleich (die Schleife fand keinen Unterschied)
        fieldcount(typeof(a)) == 0 && return false
        for f in fieldnames(typeof(a))
            da, db = isdefined(a, f), isdefined(b, f)
            da == db || return false
            da && (_deep_same(getfield(a, f), getfield(b, f)) || return false)
        end
        return true
    end
    return false
end

"""
    @study function f(...) ... end

Studie mit Prüf-Cache (seit 1.5.1): der Rumpf läuft zwischen `_sim_study()` und `_sim_study_end()` (auch bei
Fehlern); geschachtelte Studien teilen den Cache der äußeren.
"""
macro study(fdef)
    body = fdef.args[2]
    # erste Zeilenangabe des Rumpfs bleibt vorn (Ort der Methode wie ohne Makro, für Stapel und Schnittstellenprüfung)
    ln = body.args[1] isa LineNumberNode ? body.args[1] : LineNumberNode(__source__.line, __source__.file)
    # ein führendes `@nospecialize` (ohne Argumente) bleibt am Anfang des Rumpfs (seit 1.6.3; sonst stünde es im try)
    head = Any[ln]
    k = findfirst(a -> !(a isa LineNumberNode), body.args)
    if k !== nothing && body.args[k] isa Expr && body.args[k].head === :macrocall &&
       body.args[k].args[1] === Symbol("@nospecialize") && length(body.args[k].args) == 2
        push!(head, body.args[k]); deleteat!(body.args, k)
    end
    fin = Expr(:block, :($(SimLev)._sim_study_end(own_cache)))
    fdef.args[2] = Expr(:block, head..., :(own_cache = $(SimLev)._sim_study()), Expr(:try, body, false, false, fin))
    return esc(:(Base.@__doc__ $fdef))
end

"""
Felder eines Assets der Strategie prüfen (seit 1.6.4; R `.sim_check_asset_fields`): Listen-Assets gehen durch
dieselben Regeln wie `asset_config()`. Meldungen mit "simulation: Asset '<name>'".
"""
function _sim_check_asset_fields(a::AbstractDict, nm::AbstractString)
    w = "simulation: Asset '$nm'"
    get(a, "share", nothing) === nothing && chk_stop("fehlt", w, "share")
    s = chk_scalar(a["share"])   # bei 1 < share <= 100 wertfreier Hinweis (seit 1.6.4)
    _chk_finite(s) && 1 < Float64(s) <= 100 && chk_stop("ke.zahl_bereich_prozent", w, "share", chk_range_text(0, 1, true, false))
    chk_num1(a["share"], w, "share"; lo = 0, hi = 1, lo_open = true)
    chk_num1(get(a, "spread", nothing), w, "spread"; lo = 0, null_ok = true)
    get(a, "spread", nothing) === nothing || _pruef_spread(Float64(chk_scalar(a["spread"])), w)   # seit 1.7.0 Grenze 200, Warnung über 20
    chk_num1(get(a, "partial_exemption", nothing), w, "partial_exemption"; lo = 0, hi = 100, null_ok = true)
    get(a, "deliverable", nothing) === nothing || chk_bool1(a["deliverable"], w, "deliverable")   # Feld fehlt: Standard FALSE
    st = get(a, "start", nothing)
    if st !== nothing
        # seit 1.7.0 nach der Regel von .to_date() wie asset_config(start) (bis 1.6.6 wie as.Date: Text mit Anhang hinter
        # dem Tag still angenommen)
        ok = _is_date_like(st) && _start_date(st, "$w: start") !== nothing
        ok || chk_stop("datum", w, "start")
    end
    chk_name1(get(a, "signal_buy", nothing), w, "signal_buy"; null_ok = true)
    chk_name1(get(a, "signal_sell", nothing), w, "signal_sell"; null_ok = true)
    return nothing
end

"""Handelstage nach der Regel auto der Indikatoren (Kern trading_mask, Modus auto, Regel "nur mit Wert"): eine Zeile
zählt, wenn mindestens eine der Kursspalten `cols` dort handelt (seit 1.7.0; R .sim_check_inputs)."""
function _sim_handel_auto(cols, day)
    IN = SimLev.Indicators
    d = Vector{Float64}(day)
    handel = falses(length(d))
    for v in cols
        mk, _, _ = IN._mask(Vector{Float64}(v), nothing, d, IN._MASK["auto"], IN._HANDEL["wert"])
        handel .|= mk .!= 0
    end
    return handel
end

"""Tage ohne eigenen Handel je Anlage (seit 1.7.0; Zeilen x Anlagen, true = handelt nicht): Tage ohne Handel des
Depots, NA im Kurs und das Attribut filled der Spalte; `nothing`, wenn alle Anlagen an jedem Handelstag des Depots
handeln (Kern wie bisher) oder nur eine Anlage (R `.sim_nohandel`)."""
function _sim_nohandel(fr::_Frame, nms::Vector{String}, pre_filled, fc, fa_m, fa_cols)
    length(nms) < 2 && return nothing
    n = length(pre_filled)
    nhm = Matrix{Bool}(undef, n, length(nms))
    need = false
    for (k, nm) in enumerate(nms)
        isna = _isna_vec(fr.cols[nm])
        jf = nm in fc ? findfirst(==(nm), fa_cols) : nothing
        for i in 1:n
            nhm[i, k] = pre_filled[i] || isna[i] || (jf !== nothing && fa_m[i, jf] === true)
            need |= nhm[i, k] && !pre_filled[i]
        end
    end
    return need ? nhm : nothing
end

"""Tage ohne eigenen Handel je Anlage (`_sim_nohandel`, Datenzeilen) auf das Kalenderraster: fill_src Quellzeile je
Tag (0-basiert, -1 ohne Datenzeile: handelt nicht; R `.sim_nohandel_raster`)."""
function _sim_nohandel_raster(nh0::Matrix{Bool}, fill_src)
    nhg = trues(length(fill_src), size(nh0, 2))
    for (j, s) in enumerate(fill_src)
        s >= 0 && (nhg[j, :] .= @view nh0[s + 1, :])
    end
    return Matrix{Bool}(nhg)
end

function _sim_check_inputs(data, strategy, start_value, details, dca_mode, dca_value, dca_days,
                           balance_mode, balance_days, balance_thresh, balance_thresh_type, tax_mode, tax_rate,
                           marginal_tax_rate, use_guenstigerpruefung, private_sale_threshold, sparer_pauschbetrag,
                           use_sparer_pauschbetrag, include_soli_on_income_tax, soli_rate_income_tax, base_rate,
                           fractions, risk_free, split_mode, split_thresh, event_col, church_tax,
                           order_fee, dca_fee, harvest_mode, taxable_income, tariff, io::IO; liquidate = false)
    @nospecialize
    tax_mode = _match_arg(tax_mode, ("none", "person"))
    # seit 1.6.4 nur RFrame wie R data.frame (bis 1.6.3 auch NamedTuple, Dict und Paare), Meldung
    # ohne Klasse und mit der Umwandlung; der interne Rahmen _Frame (Aufrufe innerhalb von SimLev) gilt als Tabelle
    (data isa RFrame || data isa _Frame) ||
        chk_stop("a.m_sim_check_inputs", chk_msg("tabelle.formen"))
    (strategy === nothing || length(strategy) == 0) &&
        chk_stop("a.m_sim_check_inputs_2")
    names_d = data isa RFrame ? names(data) : String[]
    dup = [nm for (i, nm) in enumerate(names_d) if nm in names_d[1:i-1]]
    if !_is_mapping(strategy) || any(p -> isempty(p.first), _kvpairs(strategy isa Union{AssetConfig,Strategy} ? collect(strategy) : strategy))
        chk_stop("a.m_sim_check_inputs_3")
    end
    # seit 1.6.4 doppelte Namen wie R (bis 1.6.3 rechnete ein Pair-Vektor mit doppeltem Namen still)
    snames = [p.first for p in _kvpairs(strategy isa Union{AssetConfig,Strategy} ? collect(strategy) : strategy)]
    sdup = findfirst(i -> snames[i] in snames[1:i-1], eachindex(snames))
    sdup === nothing || chk_stop("a.m_sim_check_inputs_4", snames[sdup])
    isempty(dup) || chk_stop("a.m_sim_check_inputs_5", dup[1])
    rollen = SimLev.DataPrep._rollen(data)   # seit 1.7.0: Rollen vor der Umwandlung (Signalspalten mit Rolle "ereignis")
    fr = _to_frame(data)
    # seit 1.6.4: .filled ist der interne Name der aufgefüllten Tage (bis 1.6.3 schaltete eine solche Spalte den
    # Handel still ab bzw. brach mit MethodError ab)
    ".filled" in fr.names && chk_stop("spalte_intern", "simulation", ".filled")
    filled_attr = fr.filled_attr
    strat = Pair{String,Dict{String,Any}}[]
    for (nm, a) in _kvpairs(strategy isa Strategy ? collect(strategy) : strategy)
        _is_mapping(a) || chk_stop("a.m_sim_check_inputs_6", nm)
        # seit 1.6.4: Feldnamen von Listen-Assets
        (a isa AssetConfig || (a isa RList && inherits(a, "asset_config"))) || _asset_list_fields(a, nm, "simulation")
        # seit 1.6.4 Felder als Vektor der Länge 1 wie Einzelwerte
        push!(strat, nm => Dict{String,Any}(k => chk_scalar(v) for (k, v) in _kvpairs(a isa AssetConfig ? collect(a) : a)))
    end
    cls_ok = ["etf", "etn", "etc", "certificate", "etn_standard", "etn_deliverable"]
    for (nm, a) in strat
        ac = get(a, "asset_class", nothing)
        if !(ac isa AbstractString) || !(ac in cls_ok)
            chk_stop("a.m_sim_check_inputs_7", nm, join(cls_ok[1:4], ", "))
        end
        tr_ = get(a, "tax_regime", nothing)
        if tr_ !== nothing && (!(tr_ isa AbstractString) || !(tr_ in VALID_REGIMES))
            chk_stop("a.m_sim_check_inputs_21", nm)
        end
        at = get(a, "trading", nothing)
        if !(at isa AbstractString) || !(at in ("bnh", "signal"))
            chk_stop("a.m_sim_check_inputs_9", nm)
        end
        w = get(a, "wrapper", nothing)
        if w !== nothing   # Fonds-Wrapper (wra_wrapper.jl)
            _is_wrapper(w) || chk_stop("a.m_sim_check_inputs_10", nm)
            at == "bnh" || chk_stop("a.m_sim_check_inputs_11", nm)
        end
        _sim_check_asset_fields(a, nm)
    end
    haskey(fr, "date") || chk_stop("a.date_fehlt", "simulation")   # seit 1.6.5 mit Hinweis
    # Fonds-Wrapper: Asset-Name ist keine Kursspalte; gebraucht werden die inneren Spalten (_strategy_columns)
    wraps = _strategy_wrappers(strat)
    coll = [w for w in wraps if w in fr.names]
    isempty(coll) || chk_stop("a.m_sim_check_inputs_12", coll[1])
    miss = [nm for nm in _strategy_columns(strat) if !haskey(fr, nm)]
    if !isempty(miss)
        error(chk_msg("m.sim_check_inputs_5", (length(miss) == 1 ? "Kursspalte" : "Kursspalten"), join(("'$m'" for m in miss), ", "), (length(miss) == 1 ? "fehlt" : "fehlen"), join((nm for nm in fr.names if nm != "date"), ", ")))
    end
    _fnrow(fr) < 1 && chk_stop("a.m_sim_check_inputs_14")
    kind = fr.kinds["date"]
    kind == :factor && chk_stop("spalte_faktor", "simulation", "date")   # seit 1.6.4 (bis 1.6.3 still Text)
    if kind == :character
        raw = fr.cols["date"]
        dd = Float64[v === missing ? NA : (z = _r_strptime_ymd(v); z === nothing ? NA : Float64(z)) for v in raw]
        bad = findfirst(i -> isnan(dd[i]) && raw[i] !== missing, eachindex(raw))
        bad === nothing || chk_stop("m.sim_check_inputs", bad)
        _fset!(fr, "date", dd, :date)
        _message("Hinweis: Spalte 'date' wurde von Text in Date umgewandelt.")
    elseif kind == :posixct
        fr.kinds["date"] = :date
        _message("Hinweis: Spalte 'date' wurde von Datum-Uhrzeit in Date umgewandelt.")
    end
    fr.kinds["date"] == :date || chk_stop("a.m_sim_check_inputs_15")
    dvals = fr.cols["date"]::Vector{Float64}
    i_na = findfirst(isnan, dvals)
    i_na === nothing || chk_stop("m.sim_check_inputs_2", i_na)
    chk_tage_ab1(dvals, "simulation: date")   # seit 1.7.0 kein Tag vor dem 01.01.0001
    fa_m, fa_cols, fa_n = _filled_matrix(filled_attr)
    resorted = false
    if _is_unsorted(dvals)
        o = sortperm(dvals; alg = MergeSort)
        _ftake!(fr, o)
        resorted = true
        fa_m !== nothing && size(fa_m, 1) == length(o) && (fa_m = fa_m[o, :])
        _message("Hinweis: 'data' war nicht aufsteigend nach Datum sortiert und wurde sortiert.")
    end
    dvals = fr.cols["date"]::Vector{Float64}
    dates_ok = _memo_get("dates", dvals) !== nothing   # Studie: einmal je Datumsspalte ohne Meldung (seit 1.5.1)
    dup_first, n_dup = dates_ok ? (nothing, 0) : _date_dups(dvals)
    dup_first === nothing && !dates_ok && _memo_set("dates", dvals, true)
    dup_first === nothing || chk_stop("m.sim_check_inputs_3", fmt_date(Int(dup_first)), n_dup)
    # Fonds-Wrapper: Anteilswert je Wrapper-Asset aus den inneren Spalten (sim_wrapper.jl) als Kursspalte mit dem
    # Asset-Namen anhängen (NA vor dem Beginn und an Tagen ohne inneren Kurs); danach ist das Asset ein
    # gewöhnliches Asset ohne wrapper. splits gelten für die inneren Spalten, nicht für den Anteilswert.
    wrapper_navs = nothing
    if !isempty(wraps)
        d_in = _fcopy(fr)
        if fa_m !== nothing && size(fa_m, 1) == _fnrow(fr)
            d_in.filled_attr = fa_cols === nothing ? Matrix{Bool}(fa_m) :
                               RFrame((String(c) => Vector{Bool}(fa_m[:, j]) for (j, c) in enumerate(fa_cols))...)
        elseif resorted
            d_in.filled_attr = nothing
        end
        sp = _is_true(split_mode) && split_thresh !== nothing ?
             RList("thresh" => _num_vec(split_thresh); class = ["SimLevSplitRule"]) : nothing
        sd = Dict(strat)
        wrapper_navs = RList()
        for nm in wraps
            wrapper_navs[nm] = _wrapper_nav_memo(d_in, sd[nm]["wrapper"], sp, "Wrapper '$nm'", "simulation: Wrapper '$nm'",
                                                 details == true)
        end
        dkey = Dict{Float64,Int}(z => i for (i, z) in enumerate(fr.cols["date"]::Vector{Float64}))
        for nm in wraps
            v = fill(NA, _fnrow(fr))
            nv = wrapper_navs[nm]
            for (z, x) in zip(nv["date"], nv["nav"])
                v[dkey[Float64(to_days(z))]] = x
            end
            _fset!(fr, nm, v, :numeric)
            delete!(sd[nm], "wrapper")
        end
    end
    nrow_ = _fnrow(fr)
    if filled_attr !== nothing && fa_n != nrow_
        @warn chk_msg("m.sim_check_inputs_4", fa_n, nrow_)
        fa_m = nothing
    end
    pre_filled = falses(nrow_)
    fc = String[]
    if fa_m !== nothing && size(fa_m, 1) == nrow_ && fa_cols !== nothing
        fc = [nm for (nm, _) in strat if nm in fa_cols]
        if !isempty(fc)
            real = zeros(Int, nrow_)
            for nm in fc
                isna = _isna_vec(fr.cols[nm])
                j = findfirst(==(nm), fa_cols)
                for i in 1:nrow_
                    real[i] += (!fa_m[i, j] && !isna[i]) ? 1 : 0
                end
            end
            pre_filled = BitVector(real .== 0)
        end
    end
    all_na = trues(nrow_)
    for (nm, _) in strat
        all_na .&= _isna_vec(fr.cols[nm])
    end
    all_na[1] && chk_stop("a.m_sim_check_inputs_16")
    pre_filled = pre_filled .| all_na
    # seit 1.7.0 ohne passendes Attribut filled die Regel auto der Indikatoren (Kern trading_mask, Modus auto, Regel
    # "nur mit Wert") je Anlage: eine Zeile, an der keine Anlage handelt, gilt als aufgefüllter Tag (R .sim_check_inputs)
    if !(fa_m !== nothing && size(fa_m, 1) == nrow_ && fa_cols !== nothing && !isempty(fc)) && nrow_ > 1 &&
       all(nm -> _fis_numeric(fr, nm), (nm for (nm, _) in strat))
        neu = .!_sim_handel_auto([fr.cols[nm]::Vector{Float64} for (nm, _) in strat], dvals) .& .!pre_filled
        if any(neu)
            pre_filled = pre_filled .| neu
            _message(chk_msg("kal.sim_auto", "simulation", count(neu)))
        end
    end
    # seit 1.7.0: Tage ohne eigenen Handel je Anlage (Attribut filled der Spalte, NA im Kurs, Tage ohne Handel des
    # Depots); nur wenn eine Anlage ab ihrem ersten Kurs an einem Handelstag des Depots nicht handelt (sonst nothing
    # wie bisher; R .sim_check_inputs). Die Regel auto der Indikatoren gilt nur für das Depot.
    nohandel = _sim_nohandel(fr, String[nm for (nm, _) in strat], pre_filled, fc, fa_m, fa_cols)
    for (nm, a) in strat
        _fis_numeric(fr, nm) || chk_stop("a.m_sim_check_inputs_17", nm)
        v = fr.cols[nm]::Vector{Float64}
        bad = findfirst(x -> !isnan(x) && !(isfinite(x) && x > 0), v)
        if bad !== nothing
            chk_stop("a.m_sim_check_inputs_18", nm, fmt_date(Int(dvals[bad])))
        end
        # seit 1.6.4: Kurse von 1e-100 bis 1e100 (sonst läuft die Stückzahl Geld / Kurs über)
        bad = findfirst(x -> !isnan(x) && (x < 1e-100 || x > 1e100), v)
        bad !== nothing && chk_stop("fa.kurs_bereich", "simulation", nm, fmt_date(Int(dvals[bad])))
        ok = findall(!isnan, v)
        isempty(ok) && chk_stop("a.m_sim_check_inputs_19", nm)
        if length(ok) < length(v)
            if ok[1] > 1
                st0 = get(a, "start", nothing)
                st_new = max(Int(dvals[ok[1]]), st0 === nothing ? Int(dvals[1]) : _date_or_fail(st0))
                a["start"] = st_new
                _message("Hinweis: '$nm' hat erst ab $(fmt_date(Int(dvals[ok[1]]))) Kurse; das Asset wird wie mit start = $(fmt_date(st_new)) behandelt.")
            end
            n_gap = count(isnan, v) - (ok[1] - 1)
            n_gap > 0 && _message("Hinweis: '$nm': $n_gap fehlende Kurse (NA) per LOCF gefüllt.")
            fr.cols[nm] = SimLev.SLib.kal_spalte(v, 1)   # LOCF im Kern (sl_kal_spalte wie R .fill_na(v, "locf"))
        end
    end
    # seit 1.7.0 Signal- und Ereignisspalten wie logische: NA heißt kein Signal (Hinweis), 0/1 als true/false (an
    # aufgefüllten Tagen false, nie fortgeschrieben); andere Spalten prüft später chk_col_signal (R .sim_check_inputs)
    sig_cols = Any[]
    for (_, a) in strat
        get(a, "trading", nothing) == "signal" || continue
        for c in (get(a, "signal_buy", nothing), get(a, "signal_sell", nothing))
            c !== nothing && !(c in sig_cols) && push!(sig_cols, c)
        end
    end
    event_col !== nothing && !(event_col in sig_cols) && push!(sig_cols, event_col)
    for cc in sig_cols
        (cc isa AbstractString && haskey(fr, cc)) || continue
        k = get(fr.kinds, cc, :none)
        v = fr.cols[cc]
        if k == :numeric
            vv = Float64[x === missing ? NaN : Float64(x) for x in v]
            na = isnan.(vv)
            all(i -> na[i] || vv[i] == 0 || vv[i] == 1, eachindex(vv)) || continue
            wahr = [!na[i] && vv[i] == 1 for i in eachindex(vv)]
        elseif k == :logical
            na = [x === missing for x in v]
            wahr = [x === true for x in v]
        else
            continue
        end
        any(na) && _message(chk_msg("kal.signal_na", "simulation", cc, count(na), fmt_date(Int(dvals[findfirst(na)]))))
        if k == :numeric || any(na)
            _fset!(fr, cc, Vector{Union{Missing,Bool}}(wahr), :logical)
        end
    end
    # seit 1.7.0: Kauf-/Verkaufsspalten mit der Rolle "ereignis" (Einzeltag-Signale, series_roles()): ein Signal an einem
    # Tag ohne Handel gilt am nächsten Handelstag (Kern sl_kal_termin, lag 0; ohne Handelstag danach entfällt es)
    for cc in unique(sig_cols)
        (cc isa AbstractString && cc != something(event_col, "") && haskey(fr, cc)) || continue
        i = findfirst(==(String(cc)), rollen.names)
        (i !== nothing && rollen.values[i] == "ereignis" && get(fr.kinds, cc, :none) == :logical) || continue
        wahr = Bool[x === true for x in fr.cols[cc]]
        w = findall(i2 -> wahr[i2] && pre_filled[i2], eachindex(wahr))
        isempty(w) && continue
        nr_ = length(wahr)
        eff = SimLev.SLib.kal_termin(Int[p ? 0 : 1 for p in pre_filled], nr_, 1, w, 0)
        wahr[w] .= false
        for e in eff
            e <= nr_ && (wahr[e] = true)
        end
        _fset!(fr, cc, Vector{Union{Missing,Bool}}(wahr), :logical)
    end
    if start_value === nothing || start_value === missing || (_is_num(start_value) && isnan(Float64(start_value)))
        start_value = 10000.0
        _message("Hinweis: start_value ist NULL oder NA; verwendet wird der Standardwert 10000 EUR.")
    end
    (!_is_num(start_value) || start_value <= 0) &&
        chk_stop("a.m_sim_check_inputs_20")
    start_value == Inf && chk_stop("zahl", "simulation", "start_value")   # seit 1.6.4 endlich (bis 1.6.3 Depot 0)
    start_value = Float64(start_value)
    # Steuer-, Kosten-, Termin- und Split-Angaben haben die Bausteine geprüft (die Prüfungen des flachen Wegs
    # sind entfallen); fractions und risk_free prüft simulation() selbst
    tax_rate = Float64(tax_rate)
    church_tax !== nothing && (church_tax = Float64(church_tax))
    # seit 1.6.4 liquidate und details wie fractions (bis 1.6.3 nur `== true`)
    for (lg, v) in (("fractions", fractions), ("liquidate", liquidate), ("details", details))
        v isa Bool || chk_stop("a.m_frac_warn", lg)
    end
    # seit 1.6.4 risk_free: nothing, eine endliche Zahl oder ein Spaltenname mit Zahlen
    if risk_free !== nothing
        ((_is_num(risk_free) && isfinite(Float64(risk_free))) || (risk_free isa AbstractString && !isempty(risk_free))) ||
            chk_stop("zahl_oder_spalte", "simulation", "risk_free")
        # Spalte: nur Zahlen (bis 1.6.3 Text und Wahrheitswerte umgewandelt)
        if risk_free isa AbstractString && haskey(fr, risk_free)
            chk_col_type(fr, String(risk_free), "simulation", "numerisch")
            # seit 1.6.5: keine Lücken und Zinsen > -100 %
            chk_col_nona(fr, String(risk_free), "simulation")
            ib = findfirst(v -> v !== missing && Float64(v) <= -100, fr.cols[String(risk_free)])
            ib === nothing || chk_stop("a.rf_spalte", "simulation", String(risk_free), ib)
        end
        (_is_num(risk_free) && Float64(risk_free) <= -100) && chk_stop("a.rf_zahl", "simulation")   # seit 1.6.5 (M8)
    end
    sparer_pauschbetrag = Float64(sparer_pauschbetrag)
    private_sale_threshold = Float64(private_sale_threshold)
    if _is_num(risk_free) && isfinite(Float64(risk_free)) && 0 < risk_free < 0.05
        @warn chk_msg("e.prozent_anteil", "simulation", "risk_free", r_format1(risk_free), r_format1(risk_free),
                      r_format1(risk_free * 100))
    end
    risk_free isa AbstractString && haskey(fr, risk_free) && _frac_warn_col(fr, String(risk_free), "risk_free", 0.05)
    # taxable_income und tax_tariff nur aus income_tariff() in tax_profile(), also nur mit tax_mode = "person"
    tariff_on = taxable_income !== nothing && tax_mode == "person"
    tariff_env = nothing
    if tariff_on
        y0, y1 = year_of(Int(minimum(dvals))), year_of(Int(maximum(dvals)))
        zv = _blk_check_taxable_income(taxable_income, collect(y0:y1))   # eine Fassung
        tt = if tariff === nothing
            tax_tariff()
        elseif inherits(tariff, "SimLevTaxTariff")
            tariff
        elseif tariff isa AbstractString
            tax_tariff(tariff)
        else
            chk_stop("a.m_frac_warn_2")
        end
        tariff_env = TariffEnv()
        tariff_env.tariff = tt
        tariff_env.zve_all = zv.all
        tariff_env.zve = zv.by_year
        tariff_env.church_k = (church_tax !== nothing && church_tax > 0) ? church_tax / 100 : 0.0
        tariff_env.use_gp = use_guenstigerpruefung
    end
    is_private(a) = get(a, "tax_regime", nothing) == "private_sale" || get(a, "asset_class", nothing) == "etn_deliverable" ||
                    (get(a, "asset_class", nothing) in ("etn", "etc") && _is_true(get(a, "deliverable", nothing)))
    has_private_sale = any(p -> is_private(p.second), strat)
    if has_private_sale && marginal_tax_rate === nothing && tax_mode == "person" && !tariff_on
        @warn chk_msg("a.m_is_private")
    end
    # Kirchensteuer, Prozent-Konvention und Günstigerprüfung: _tax_rates() (unten, nach der Gewichtssumme)
    bth = balance_thresh === nothing ? nothing : Float64(balance_thresh) / 100
    balance_thresh_type = _match_arg(balance_thresh_type, ("absolute", "relative"))
    fee_order = _fee_spec(order_fee, "simulation", "order_fee")
    fee_dca = dca_fee === nothing ? fee_order : _fee_spec(dca_fee, "simulation", "dca_fee")
    fees_on = fee_order !== nothing || fee_dca !== nothing
    if _truthy_mode(dca_mode)
        dca_value = Float64(dca_value)
    end
    shares = Float64[(s = get(a, "share", nothing); s === nothing ? NA : Float64(s)) for (_, a) in strat]
    total_weight = r_sum(shares; na_rm = true)
    if abs(total_weight - 1.0) > SL_ANTEIL_TOL
        # seit 1.6.4 ohne die Eingabewerte (bis 1.6.3 "Aktuelle Gewichte: A=0.300, ..."); die Summe bleibt
        error(chk_msg("m.frac_warn_2", total_weight))
    end
    # Steuersätze (Kirchensteuer, Prozent -> Anteil, Günstigerprüfung) im gemeinsamen Helfer (seit 1.1.0 auch für
    # withdrawal_simulation()); Rechenfolge, Warnungen und Druck wie bisher an dieser Stelle
    tr = _tax_rates(tax_rate, church_tax, use_guenstigerpruefung, marginal_tax_rate, include_soli_on_income_tax,
                    soli_rate_income_tax, "simulation"; details = details == true, tariff_on = tariff_on, io = io)
    tax_rate = tr.tax_rate; mtr = tr.marginal_tax_rate; effective_tax_rate = tr.effective_tax_rate
    soli_factor_income = tr.soli_factor_income; church_k = tr.church_k
    cfg = Cfg(tax_mode, start_value, mtr, effective_tax_rate, soli_factor_income, church_k, tariff_env,
              private_sale_threshold, sparer_pauschbetrag, use_sparer_pauschbetrag, fractions, fee_order, fee_dca, fees_on,
              order_fee, dca_mode, dca_value, dca_days, balance_mode, balance_days, bth, balance_thresh_type, base_rate,
              risk_free, harvest_mode, split_mode, event_col, BitVector(pre_filled), strat,
              String[w for w in wraps], details == true ? wrapper_navs : nothing, nothing, 0, nohandel, 0.0)
    return cfg, fr
end

function _sim_prepare_data(fr::_Frame, pre_filled::BitVector, base_rate_flex, base_rate_data)
    @nospecialize
    dates = fr.cols["date"]::Vector{Float64}
    start_date = Int(dates[1])
    stopp_date = Int(dates[end])
    flex = _is_true(base_rate_flex) && base_rate_data isa AbstractString && haskey(fr, base_rate_data)
    # Basiszins-Spalte (seit 1.6.4): kein Faktor, nur Zahlen (wie risk_free und F5:
    # Text ist ein Fehler; nur NA zählt als Zahlenspalte) und kein NA (bis 1.6.3 zählte
    # NA als 0), auch nicht in einer Spalte nur aus NA
    if flex
        k = fr.kinds[base_rate_data]
        k == :factor && chk_stop("spalte_faktor", "simulation", base_rate_data)
        (k == :numeric || (k == :logical && all(_isna_val, fr.cols[base_rate_data]))) ||
            chk_stop("spalte_typ", "simulation", base_rate_data, chk_msg("typ.numerisch"))
        chk_col_nona(fr, String(base_rate_data), "simulation", chk_msg("hinweis.basiszins"))
    end
    flex && _frac_warn_col(fr, String(base_rate_data), "base_rate", 0.05)
    expected_days = (stopp_date - start_date) + 1
    nr = _fnrow(fr)
    fill_src = nothing   # seit 1.6.5: Quellzeilen des Kalenderrasters für den Studienkern
    if nr != expected_days
        # seit 1.6.5: Hinweis nur bei Lücken über 5 Kalendertage (R .sim_prepare_data)
        dd0 = Int[Int(z) for z in dates]
        big = [i for i in 1:length(dd0)-1 if dd0[i+1] - dd0[i] > 5]
        if !isempty(big)
            k = big[argmax([dd0[i+1] - dd0[i] for i in big])]
            _message(chk_msg("a.locf_luecken", string(nr), string(expected_days), string(length(big)),
                             string(dd0[k+1] - dd0[k]), fmt_date(dd0[k])))
        end
        n = expected_days
        # Zeile je Kalendertag und Zahlenspalten mit LOCF seit 1.6.0 im Kern (sl_cal_index, sl_cal_fill_real)
        src0 = SimLev.SLib.cal_index(Float64[Float64(Int(z)) for z in dates], Float64(start_date), n)
        src = Int[s + 1 for s in src0]                     # 1-basiert, 0 = kein Kurs
        new_cols = Dict{String,AbstractVector}("date" => Float64.(start_date:stopp_date))
        new_kinds = Dict{String,Symbol}("date" => :date)
        nms = ["date"; [nm for nm in fr.names if nm != "date"]]
        for nm in nms[2:end]
            k = fr.kinds[nm]
            new_cols[nm] = _fill_column(src0, src, fr.cols[nm], k); new_kinds[nm] = k
        end
        filled = trues(n)
        for j in 1:n
            src[j] > 0 && (filled[j] = pre_filled[src[j]])
        end
        new_cols[".filled"] = filled; new_kinds[".filled"] = :filled
        push!(nms, ".filled")
        fr.names, fr.cols, fr.kinds = nms, new_cols, new_kinds
        fill_src = src0
    elseif any(pre_filled)
        _fset!(fr, ".filled", BitVector(pre_filled), :filled)
    end
    return start_date, stopp_date, fill_src
end

"""Eine Spalte auf das Kalenderraster (src0 Quellzeilen 0-basiert bzw. -1, src 1-basiert bzw. 0): Zahlen und Daten LOCF
im Kern, logisch Wert der Quellzeile (fehlend als false) bzw. false, sonst Wert bzw. nothing; seit 1.6.5 eigene
Funktion (auch für die getauschten Spalten des Studienkerns)."""
function _fill_column(src0, src::Vector{Int}, v::AbstractVector, k::Symbol)
    n = length(src)
    if k in (:numeric, :date, :posixct)
        return SimLev.SLib.cal_fill_real(src0, Vector{Float64}(v), k == :numeric)
    elseif k == :logical
        out = Vector{Union{Missing,Bool}}(undef, n)
        for j in 1:n
            out[j] = src[j] > 0 ? (v[src[j]] === missing ? false : v[src[j]]) : false
        end
        return out
    end
    out = Vector{Any}(nothing, n)
    for j in 1:n
        src[j] > 0 && (out[j] = v[src[j]])
    end
    return out
end

function _signal_col(fr::_Frame, col)
    @nospecialize
    col === nothing && return Signal(true, Float64[])   # keine Spalte: leerer Zeiger, der Kern liest FALSE (seit 1.6.1)
    v = fr.cols[col]
    k = fr.kinds[col]
    k == :numeric && return Signal(false, copy(v))
    k == :logical && return Signal(true, _signal_logical(v))
    return Signal(false, _signal_other(v))
end

# Funktionsgrenze (seit 1.5.2): die Schleifen werden je Spaltentyp übersetzt (fr.cols ist Dict{String,AbstractVector})
_signal_logical(v::AbstractVector) = Float64[x === missing ? NA : (x ? 1.0 : 0.0) for x in v]
# andere Spaltenarten: wahr, wenn ein Wert vorliegt und nicht FALSE/0 ist
_signal_other(v::AbstractVector) = Float64[_isna_val(x) ? NA : ((x === false || x == 0) ? 0.0 : 1.0) for x in v]
# Basiszins-Spalte als Vektor (seit 1.6.4): Funktionsgrenze, die Schleife wird je Spaltentyp übersetzt (vorher
# im @nospecialize-Rumpf von _sim_build_state je Element dynamisch, je Asset neu); gleiche Werte (NA als 0)
_br_vec(col::AbstractVector) = Float64[_isna_val(x) ? 0.0 : Float64(x) for x in col]
# Sortier- und Doppeltprüfung der Tage (seit 1.6.4) als eigene Funktionen mit festem Typ: vorher eine Closure
# über das neu zugewiesene dvals (Box) bzw. ein Set{Float64}
_is_unsorted(v::Vector{Float64}) = any(i -> v[i+1] < v[i], 1:length(v)-1)
"""Erster doppelter Tag und Zahl der doppelten Zeilen (wie die Prüfung über Set{Float64}, also isequal): bei nach isless
sortierten Tagen über den Nachbarvergleich (gleiche Tage stehen nebeneinander). −0.0 ist nur nach `<` sortiert
(−0.0 == 0.0), nicht nach isless; dann wie bisher über das Set."""
function _date_dups(v::Vector{Float64})
    dup_first = nothing
    n_dup = 0
    if any(x -> x == 0 && signbit(x), v)
        seen = Set{Float64}()
        for z in v
            if z in seen
                n_dup += 1
                dup_first === nothing && (dup_first = z)
            end
            push!(seen, z)
        end
        return dup_first, n_dup
    end
    for i in 2:length(v)
        if isequal(v[i], v[i-1])
            n_dup += 1
            dup_first === nothing && (dup_first = v[i])
        end
    end
    return dup_first, n_dup
end

function _sim_build_state(fr::_Frame, strategy, start_date::Int, stopp_date::Int,
                          sparer_pauschbetrag::Float64, use_spb::Bool, base_rate, base_rate_flex, base_rate_data)
    @nospecialize
    n = _fnrow(fr)
    totals = Totals(0.0, 0.0, 0.0, 0.0, 0.0, sparer_pauschbetrag, use_spb ? sparer_pauschbetrag : 0.0,
                    0.0, year_of(start_date), 0.0, 0.0, 0.0, 0.0)
    names_ = String[]; assets = AssetInfo[]; status = Status[]; market = Market[]; trades = Trades[]; report = Report[]
    br_col = nothing   # Basiszins-Spalte einmal je Lauf (seit 1.6.4), je Asset eine Kopie wie bisher
    for (name, a) in strategy
        ac = get(a, "asset_class", nothing)
        deliverable = _is_true(get(a, "deliverable", nothing))
        regime = get(a, "tax_regime", nothing)
        if regime === nothing
            regime = ac == "etf" ? "investment_fund" :
                     ac in ("etn", "etc") ? (deliverable ? "private_sale" : "capital_gains") :
                     ac == "etn_deliverable" ? "private_sale" : "capital_gains"
        end
        st_raw = get(a, "start", nothing)
        bonus = get(a, "partial_exemption", nothing)
        push!(names_, name)
        push!(assets, AssetInfo(get(a, "trading", ""), st_raw === nothing ? start_date : _date_or_fail(st_raw),
                                regime, (bonus === nothing ? 0.0 : Float64(bonus)) / 100))
        if get(a, "trading", nothing) == "signal"
            sb, ss = get(a, "signal_buy", nothing), get(a, "signal_sell", nothing)
            (sb === nothing || !haskey(fr, sb)) &&
                chk_stop("a.m_sim_build_state", sb === nothing ? "NULL" : sb, name)
            (ss === nothing || !haskey(fr, ss)) &&
                chk_stop("a.m_sim_build_state_2", ss === nothing ? "NULL" : ss, name)
            # seit 1.6.4 nur true/false oder 0/1 mit NA (bis 1.6.3 jeder Text als wahr, jede Zahl
            # ungleich 0 als wahr)
            chk_col_signal(fr, sb, "simulation")
            chk_col_signal(fr, ss, "simulation")
        end
        push!(status, Status(0.0))   # setzt der Kern
        local br::Vector{Float64}
        if _truthy_mode(base_rate_flex)
            if base_rate_data === nothing || !haskey(fr, base_rate_data)
                base_rate_data === nothing && chk_stop("a.m_sim_build_state_3")
                chk_stop("a.m_sim_build_state_4", base_rate_data, base_rate_data, join(fr.names, ", "))
            end
            br_col === nothing && (br_col = _br_vec(fr.cols[base_rate_data]))
            br = copy(br_col)
        else
            br = fill(base_rate === nothing ? 0.0 : Float64(base_rate), n)
        end
        spread_a = get(a, "spread", nothing)
        push!(market, Market(br, copy(fr.cols[name]::Vector{Float64}), _signal_col(fr, get(a, "signal_buy", nothing)),
                             _signal_col(fr, get(a, "signal_sell", nothing)),
                             (spread_a === nothing ? 0.0 : Float64(spread_a)) / 100))
        push!(trades, Trades(Lot[], SellEntry[], TaxEntry[]))
        push!(report, Report(zeros(n), zeros(n), zeros(n), zeros(n), zeros(n)))
    end
    return Sim(names_, assets, status, market, trades, report, totals)
end

"""Angaben der Termine und Tages-Flags (wie `.sim_build_calendar` in R): Kalender, Terminpläne (`_sched_spec`),
Ereignis-Spalte und die Prüfungen; Termine, Splits, Flags, Aktivierung, Freibetrag und Startgewichte rechnet
der Kern (core/slk_sim_prepare.h, Eingabe über `_sim_engine_input`)."""
function _sim_build_calendar(fr::_Frame, sim::Sim, strategy, start_date::Int, stopp_date::Int,
                             dca_mode, dca_span, dca_unit, dca_days, dca_value, dca_anchor, dca_start, dca_skip,
                             balance_mode, balance_span, balance_unit, balance_days, balance_anchor, balance_start,
                             balance_skip, event_col, event_mode, event_weight)
    @nospecialize
    flag_date = collect(start_date:stopp_date)
    n = length(flag_date)
    flag_filled = haskey(fr, ".filled") ? BitVector(fr.cols[".filled"]) : falses(n)
    _fdrop!(fr, ".filled")
    flag_assets = [p.first for p in strategy]
    for (a, sd0, mode) in (("dca", dca_start, dca_mode), ("balance", balance_start, balance_mode))
        (!_is_true(mode) || sd0 === nothing) && continue
        sd1 = _as_date(sd0)
        # seit 1.6.4 ohne Eingabewert (der letzte Datentag bleibt als Ort in den Daten)
        sd1 === nothing && chk_stop("a.m_sim_build_calendar", a)
        sd1 > stopp_date && error(chk_msg("a.m_sim_build_calendar_2", "start von " * (a == "dca" ? "dca_plan()" : "rebalance_plan()"), fmt_date(stopp_date)))
    end
    balance = _sched_spec(balance_mode, balance_span, balance_unit, balance_days, flag_date, nothing, balance_anchor,
                         balance_start, balance_skip)
    dca = _sched_spec(dca_mode, dca_span, dca_unit, dca_days, flag_date, dca_value, dca_anchor, dca_start, dca_skip)
    event_mode = _match_arg(event_mode, ("additional", "replace"))
    flag_event = nothing
    ew = nothing
    if event_col !== nothing
        haskey(fr, event_col) || chk_stop("a.m_sim_build_calendar_3", event_col)
        # seit 1.6.5 wie Signalspalten: TRUE/FALSE oder 0/1, NA erlaubt
        chk_col_signal(fr, String(event_col), "simulation")
        flag_event = _as_logical_col(fr, String(event_col))
        if event_weight !== nothing
            (_is_mapping(event_weight) && !any(p -> isempty(p.first), _kvpairs(event_weight))) ||
                chk_stop("a.m_sim_build_calendar_4")
            ew = _kvpairs(event_weight isa RVector ? [n_ => v for (n_, v) in zip(event_weight.names, event_weight.values)] : event_weight)
            unk = [k for (k, _) in ew if !(k in flag_assets)]
            isempty(unk) || error(chk_msg("m.sim_build_calendar", join(unk, ", ")))
            for (nm, col) in ew
                if !(col isa AbstractString) || !haskey(fr, col)
                    chk_stop("a.m_sim_build_calendar_5", col isa Union{AbstractVector,Tuple} ? join(string.(col), ",") : string(col), nm)
                end
                _fis_numeric(fr, col) || chk_stop("a.m_sim_build_calendar_6", col)
                wv = fr.cols[col][flag_event]
                any(x -> !isnan(x) && x < 0, wv) && chk_stop("a.m_sim_build_calendar_6", col)
            end
            fehlt = [nm for nm in flag_assets if !any(p -> p.first == nm, ew)]
            isempty(fehlt) || @warn chk_msg("a.m_sim_build_calendar_7", join(fehlt, ", "))
        end
    end
    for (a, name) in enumerate(flag_assets)
        st_a = sim.assets[a].start
        st_a > stopp_date && chk_stop("a.m_sim_build_calendar_8", name, fmt_date(stopp_date))
    end
    # bis 1.3.0 _sim_init_weights!: mindestens ein Asset ab dem ersten Tag handelbar
    any(a -> sim.assets[a].start <= flag_date[1], eachindex(flag_assets)) ||
        chk_stop("a.m_sim_build_calendar_9", fmt_date(flag_date[1]))
    fl = Flags(flag_date, flag_filled, flag_assets, dca, balance, flag_event, event_mode == "replace", falses(n), String[])
    return fl, ew
end

# ─────────────────────────────────────────────────────────────────────────────
# Phasen 1 und 2 als eigene Funktion (seit 1.6.6; bis 1.6.5 die Closure `phases` in
# _simulation_flat). Die Closure fing 48 Argumente mit ihren Typen; ihr Typ war je Kombination der Argumenttypen von
# simulation() ein anderer, und jede neue Kombination übersetzte sie samt _prep_probe neu (erster Aufruf einer
# Studie mit neuen sim_args, z. B. Rebalancing und Steuer). Der Behälter _Phases12 hat Felder ohne Typ: ein Typ,
# _sim_phases12 und _prep_probe einmal übersetzt (im Paket-Cache). Dieselben Aufrufe in derselben Reihenfolge wie
# die Closure, Ergebnis bitgleich.
# ─────────────────────────────────────────────────────────────────────────────

"Argumente der Phasen 1 und 2 von `_simulation_flat` (Felder ohne Typ)."
struct _Phases12
    data; strategy; start_value; details; dca_mode; dca_value; dca_days; balance_mode; balance_days
    balance_thresh; balance_thresh_type; tax_mode; tax_rate; marginal_tax_rate; use_guenstigerpruefung
    private_sale_threshold; sparer_pauschbetrag; use_sparer_pauschbetrag; include_soli_on_income_tax
    soli_rate_income_tax; base_rate; fractions; risk_free; split_mode; split_thresh; event_col; church_tax
    order_fee; dca_fee; harvest_mode; taxable_income; tax_tariff; liquidate; custody_fee; base_rate_flex
    base_rate_data; dca_span; dca_unit; dca_anchor; dca_start; dca_skip; balance_span; balance_unit
    balance_anchor; balance_start; balance_skip; event_mode; event_weight; cash_rate
end

"""Phasen 1 und 2 von `simulation()`: Eingabeprüfung, Datenvorbereitung, Zentralstruktur, Termine und Ablaufplan;
Meldungen der Prüfung an `pio`. Rückgabe `(cfg, fr, split_thresh, start_date, stopp_date, fill_src, sim, fl, ew)`."""
# @noinline: eingebettet in den Rumpf von _simulation_flat rechnete dessen vorkompilierte Fassung warm langsamer (S30
# +2 bis +3 ms je Aufruf, 1.6.6 gemessen; zur Laufzeit neu übersetzt nicht), als eigener Aufruf wie bis 1.6.5
@noinline function _sim_phases12(pio::IO, a::_Phases12)
    @nospecialize pio
    # seit 1.7.0: Geldzins (Prozent p. a., Prozent-Konvention wie risk_free); 0 wie bisher kein Zins (R .simulation_flat)
    cr = a.cash_rate === nothing ? 0 : chk_scalar(a.cash_rate)
    chk_num1(cr, "simulation", "cash_rate"; lo = -100, lo_open = true)
    cr = Float64(cr)
    if 0 < cr < 0.05
        @warn(chk_msg("e.prozent_anteil", "simulation", "cash_rate", r_format1(cr), r_format1(cr), r_format1(cr * 100)))
    end
    # seit 1.6.4 prüft _sim_check_inputs details wie fractions (bis 1.6.3: details == true)
    cfg, fr = _sim_check_inputs(a.data, a.strategy, a.start_value, a.details, a.dca_mode, a.dca_value, a.dca_days,
                                a.balance_mode, a.balance_days, a.balance_thresh, a.balance_thresh_type, a.tax_mode,
                                a.tax_rate, a.marginal_tax_rate, a.use_guenstigerpruefung, a.private_sale_threshold,
                                a.sparer_pauschbetrag, a.use_sparer_pauschbetrag, a.include_soli_on_income_tax,
                                a.soli_rate_income_tax, a.base_rate, a.fractions, a.risk_free, a.split_mode,
                                a.split_thresh, a.event_col, a.church_tax, a.order_fee, a.dca_fee, a.harvest_mode,
                                a.taxable_income, a.tax_tariff, pio; liquidate = a.liquidate)
    cfg.fee_cust = _fee_spec(a.custody_fee, "simulation", "custody_fee")   # seit 1.6.5
    st = a.split_thresh === nothing ? nothing : _num_vec(a.split_thresh)
    cfg.cash_rate = cr
    start_date, stopp_date, fill_src = _sim_prepare_data(fr, cfg.pre_filled, a.base_rate_flex, a.base_rate_data)
    # seit 1.7.0: Tage ohne eigenen Handel je Anlage auf das Kalenderraster (Tage ohne Datenzeile handeln nicht)
    cfg.nohandel !== nothing && fill_src !== nothing && (cfg.nohandel = _sim_nohandel_raster(cfg.nohandel, fill_src))
    sim = _sim_build_state(fr, cfg.strategy, start_date, stopp_date, cfg.sparer_pauschbetrag,
                           cfg.use_sparer_pauschbetrag, cfg.base_rate, a.base_rate_flex, a.base_rate_data)
    fl, ew = _sim_build_calendar(fr, sim, cfg.strategy, start_date, stopp_date, cfg.dca_mode, a.dca_span,
                                 a.dca_unit, cfg.dca_days, cfg.dca_value, a.dca_anchor, a.dca_start, a.dca_skip,
                                 cfg.balance_mode, a.balance_span, a.balance_unit, cfg.balance_days, a.balance_anchor,
                                 a.balance_start, a.balance_skip, cfg.event_col, a.event_mode, a.event_weight)
    return (cfg, fr, st, start_date, stopp_date, fill_src, sim, fl, ew)
end
