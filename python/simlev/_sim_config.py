"""Asset-Konfiguration und Strategie-Objekte, Teilmodul.

Diese Datei enthält: _ASSET_CLASSES, _ACTION_TYPES, _VALID_REGIMES, _FIELDS, _SL_ANTEIL_TOL, _is_num1(),
  _is_date_like(), _start_days(), _to_date(), _AC_MSG_WRAPPER_SIGNAL, _is_wrapper(), _fmt15(),
  _strategy_columns(), _strategy_wrappers(), AssetConfig(), _pruef_spread(), _pruef_ohne_wirkung(),
  asset_config(), _asset_list_fields(), _call_asset_config(), Strategy(), create_strategy(), strategy_validate(),
  strategy_add_asset(), strategy_update_asset(), strategy_remove_asset(), _wrapper_assets_text().
"""
from __future__ import annotations

import datetime as _dt
import math
import warnings
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from typing import Any, Iterable, Mapping

import numpy as np

from ._r.rlist import RList, _PrintFormat
from ._r.rformat import r_deparse, r_format1, r_sprintf
from ._r.rnum import r_sum
from ._ipr_pruefen import _match_arg  # seit 1.5.2 in _util (auch für _sim_base.py)
from ._ipr_pruefen import _to_float, chk_bool1, chk_df, chk_dots, chk_msg, chk_name1, chk_scalar, chk_stop

__all__ = [
    "AssetConfig", "Strategy", "asset_config", "create_strategy", "strategy_validate", "strategy_add_asset",
    "strategy_update_asset", "strategy_remove_asset"
]


_ASSET_CLASSES = ("etf", "etn", "etc", "certificate", "etn_standard", "etn_deliverable")
_ACTION_TYPES = ("bnh", "signal")
_VALID_REGIMES = ("investment_fund", "capital_gains", "private_sale")
_FIELDS = ("asset_class", "trading", "share", "spread", "partial_exemption",
           "deliverable", "start", "tax_regime", "signal_buy", "signal_sell", "wrapper")


# Schwelle der Gewichtssumme (seit 1.7.0 eine Konstante für simulation() und summary(strategy)): |Summe - 1| <= 1e-6
_SL_ANTEIL_TOL = 1e-6


def _is_num1(x: Any) -> bool:
    return isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, (bool, np.bool_)) \
        and x == x


def _is_date_like(x: Any) -> bool:
    """Datum, Zeitpunkt oder Text, auch als Folge der Länge 1 (R: ``Date``, ``POSIXt`` oder ``character``)."""
    if isinstance(x, (list, tuple, np.ndarray)) and not isinstance(x, str):
        if len(x) != 1:
            return False
        x = list(x)[0]
    if isinstance(x, np.datetime64):
        return not np.isnat(x)
    return isinstance(x, (str, _dt.date))


def _start_days(x: Any, what: str) -> float | None:
    """Tag eines Bezugsdatums (``start``) als Tageszahl oder ``None``; seit 1.6.5
    nach der Regel von ``.to_date()`` (vierstellige Jahreszahl vorn, danach nur eine Uhrzeit; Zeitstempel ergeben den
    Kalendertag ihrer eigenen Zeitzone; ``NaT`` ist kein Datum)."""
    from ._gnu_data_prep import _days, _to_date as _dp_to_date
    if isinstance(x, (list, tuple, np.ndarray)) and not isinstance(x, str):
        if len(x) != 1:
            return None
        x = list(x)[0]
    try:
        z = float(_days(_dp_to_date(x, what, strict=False))[0])
    except (ValueError, TypeError, OverflowError):
        return None
    return None if math.isnan(z) else z


def _to_date(x: Any) -> _dt.date | None:
    z = _start_days(x, "asset_config: start")
    if z is None:
        return None
    try:
        return _dt.date(1970, 1, 1) + _dt.timedelta(days=int(z))
    except OverflowError:   # Jahr außerhalb 1 bis 9999 (Grenze von datetime.date; R und Julia nehmen es an)
        return None


# Meldung von asset_config() für wrapper mit trading = "signal" (strategy_from_weights() erkennt sie und nennt das Asset)
_AC_MSG_WRAPPER_SIGNAL = ("asset_config: mit wrapper ist nur trading = \"bnh\" möglich (keine Signale auf den Anteilswert; "
                          "Signale gehen in der inneren Strategie).")


def _is_wrapper(x: Any) -> bool:
    """``inherits(x, "SimLevWrapperConfig")`` (Fonds-Wrapper aus :func:`simlev.wrapper_config`)."""
    return "SimLevWrapperConfig" in (getattr(x, "r_class", None) or ())


def _fmt15(x: Any) -> str:
    """``format(x, digits = 15)`` (R: ``.blk_fmt``); seit 1.6.5 für 0 und 1e-4 <= |x| < 1e15 ohne
    Exponentenschreibweise (``scientific = FALSE``)."""
    v = float(x)
    if math.isfinite(v) and (v == 0 or 1e-4 <= abs(v) < 1e15):
        return r_format1(v, digits=15, scientific=False)
    return r_format1(v, digits=15)


def _strategy_columns(strategy: Mapping[str, Any]) -> list:
    """Kursspalten einer Strategie (R: ``.strategy_columns``, ``sim_wrapper.R``): je Asset sein Name, für
    Wrapper-Assets die Spalten der inneren Strategie; Reihenfolge wie in der Strategie, ohne Doppelte."""
    cols: list = []
    for nm, a in strategy.items():
        w = a.get("wrapper") if isinstance(a, Mapping) else None
        for c in (_strategy_columns(w["strategy"]) if _is_wrapper(w) else [str(nm)]):
            if c not in cols:
                cols.append(c)
    return cols


def _strategy_wrappers(strategy: Mapping[str, Any]) -> list:
    """Namen der Wrapper-Assets einer Strategie (R: ``.strategy_wrappers``)."""
    return [str(nm) for nm, a in strategy.items() if isinstance(a, Mapping) and a.get("wrapper") is not None]


class AssetConfig(RList, _PrintFormat):
    """Validierte Konfiguration eines Assets (R-Klasse ``asset_config``)."""

    r_class = ("asset_config", "list")

    def format(self) -> str:
        lines = ["Asset-Konfiguration", "-------------------",
                 "  Klasse:       %s" % self["asset_class"],
                 "  Aktion:       %s" % self["trading"],
                 r_sprintf("  Anteil:       %.1f%%", self["share"] * 100),
                 "  Steuerregime: %s" % self["tax_regime"]]
        if self["tax_regime"] == "investment_fund":   # seit 1.7.0 nach dem Steuerregime (bis 1.6.6 "etf")
            lines.append(r_sprintf("  Teilfrei.:    %.0f%%", self["partial_exemption"]))
        if self["asset_class"] in ("etn", "etc"):
            lines.append("  Lieferbar:    %s" % ("TRUE" if self["deliverable"] else "FALSE"))
        w = self.get("wrapper")
        if _is_wrapper(w):
            lines.append("  Wrapper:      %s; Fondskosten %s %% p. a., Performancegebühr %s %%"
                         % (_wrapper_assets_text(w["strategy"]), _fmt15(w["costs"]["fee"]),
                            _fmt15(w["costs"]["performance_fee"])))
        return "\n".join(lines)

    def summary(self) -> "AssetConfig":
        """``summary.asset_config``: wie ``print``."""
        return self.print()



def _pruef_spread(spread, fn):
    """Spread (seit 1.7.0; R ``.pruef_spread``): ab 200 (Prozent) wäre der Verkaufskurs null oder negativ (Abbruch),
    über 20 ungewöhnlich hoch (Warnung); asset_config() und Listen-Assets in simulation()."""
    if spread >= 200:
        chk_stop("b9.spread_max", fn)
    if spread > 20:
        _sw.warn(chk_msg("b9.spread_hoch", fn), stacklevel=3)


def _pruef_ohne_wirkung(trading, signal_buy, signal_sell, deliverable, asset_class, tax_regime):
    """Angaben ohne Wirkung (seit 1.7.0, Warnung; R ``.pruef_ohne_wirkung``): Signalspalten bei trading = "bnh";
    deliverable = True, wo es das Steuerregime nicht bestimmt (etf, certificate oder eigenes tax_regime)."""
    if trading == "bnh" and (signal_buy is not None or signal_sell is not None):
        _sw.warn(chk_msg("b9.signal_bnh"), stacklevel=3)
    if deliverable is True and (asset_class in ("etf", "certificate") or tax_regime is not None):
        _sw.warn(chk_msg("b9.deliverable_ohne", asset_class), stacklevel=3)


def asset_config(asset_class: str | Iterable[str] = _ASSET_CLASSES, trading: str | Iterable[str] = _ACTION_TYPES,
                 share: float = 1.0, spread: float = 0.0, partial_exemption: float = 0.0, deliverable: bool = False,
                 start: Any = None, tax_regime: str | None = None, signal_buy: str | None = None,
                 signal_sell: str | None = None, wrapper: Any = None) -> AssetConfig:
    """Asset-Konfiguration erstellen und prüfen.

    Erstellt und validiert die Konfiguration eines einzelnen Assets für die Simulation. Pflichtfelder werden
    geprüft, ungültige Werte sofort gemeldet. Das Ergebnis wird als ``"asset_config"``-Objekt in
    ``create_strategy`` eingesetzt.

    Args:
        asset_class: Character. Assetklasse. Zulässig: ``"etf"`` (Standard), ``"etn"``, ``"etc"``,
            ``"certificate"`` sowie die veralteten Werte ``"etn_standard"`` und ``"etn_deliverable"``, die mit
            Warnung in ``"etn"`` mit ``deliverable = False`` bzw. ``True`` umgesetzt werden.
        trading: Character. Handelsstrategie: ``"bnh"`` (Buy-and-Hold) oder ``"signal"`` (signalgesteuert). Bei
            ``"signal"`` steuern die Signalspalten nur Ein- und Ausstieg: Ohne Bestand wartet das Geld des Assets
            als Cash auf das Kaufsignal; hält das Asset Stücke (Position offen), wird neues Geld (Sparraten,
            Restcash, Umverteilungen) sofort angelegt wie bei Buy-and-Hold (nicht am Tag eines Verkaufssignals),
            unabhängig von ``rebalance``. Standard: ``"bnh"``.
        share: Numerisch (keine Zeichenkette). Zielgewicht des Assets im Portfolio **als Anteil** (größer 0 und
            höchstens 1, z. B. ``0.6`` = 60 %). Es wird nicht normiert: ``simulation`` verlangt, dass sich die
            Gewichte aller Assets auf 1 summieren. Standard: ``1``.
        spread: Numerisch. Voller Bid-Ask-Spread **in Prozent** (z. B. ``0.1`` = 0,1 %), nicht negativ. Pro Seite
            wird der halbe Spread angewandt. Standard: ``0`` (ohne Spread; wer Spreads abbilden will, gibt sie
            an). Seit 1.7.0 ab 200 ein Fehler (Verkaufskurs null oder negativ), über 20 eine Warnung;
            Signalspalten bei ``trading="bnh"`` und ``deliverable=True`` ohne Wirkung ergeben eine Warnung.
        partial_exemption: Numerisch. Teilfreistellungssatz nach § 20 Abs. 1 InvStG **in Prozent** (0 bis 100; z.
            B. ``30`` für Aktien-ETFs, ``15`` für Mischfonds; Aktienfonds legen fortlaufend mehr als 50 %, Mischfonds
            mindestens 25 % in Aktien an, § 2 Abs. 6 und 7 InvStG). Wirkt nur im Regime ``"investment_fund"``. Werte
            zwischen 0 und 1 (vermutlich ein Anteil statt Prozent, z. B. ``0.3``) werden mit Warnung angenommen.
            Standard: ``0``.
        deliverable: Logisch. Physisch lieferbar (relevant für ETC/ETN: ``True`` → ``"private_sale"``-Regime wie
            Xetra-Gold)? Standard: ``False``.
        start: Date, Character (``"JJJJ-MM-TT"``) oder ``None``. Frühestmögliches Kaufdatum für dieses Asset (für
            gestaffelte Asset-Starts); wird als ``Date`` gespeichert, ein ungültiges Datum führt zu einem Fehler,
            ebenso jede andere Angabe (z. B. eine Zahl als Tage seit 1970). In ``simulation`` erhält das Asset ab diesem Tag sein volles Zielgewicht ``share``: Am Starttag wird
            immer auf die Zielgewichte umgeschichtet (Verkauf der übrigen Assets, Erstkauf des neuen Assets; mit
            Steuern, Spreads und Gebühren wie bei jedem Rebalancing), auch ohne Rebalancing; ein zusätzlicher
            Handelsblock läuft an diesem Tag nicht. Mit ``rebalance = rebalance_plan(...)`` gilt danach dessen
            Rhythmus, ohne ``rebalance`` wird danach nicht mehr umgeschichtet (Sparraten nach Strategie-Gewichten).
            Standard: ``None`` (ab Simulationsbeginn).
        tax_regime: Character oder ``None``. Steuerregime: ``"investment_fund"`` (§§ 18–20 InvStG, ETFs),
            ``"capital_gains"`` (§ 20 EStG, keine VP), ``"private_sale"`` (§ 23 EStG, 1-Jahres-Frist). ``None`` =
            wird automatisch aus ``asset_class`` und ``deliverable`` abgeleitet. Andere Werte führen zu einem
            Fehler.
        signal_buy: Character oder ``None``. Name der Spalte in ``data`` mit dem Kaufsignal (``True``/``False``
            oder ``0``/``1``, NA erlaubt; ``True`` bzw. ``1`` = kaufen; andere Zahlen führen in ``simulation`` zu
            einem Fehler). Bei ``trading = "signal"`` Pflicht (sonst Fehler).
        signal_sell: Character oder ``None``. Name der Spalte in ``data`` mit dem Verkaufssignal
            (``True``/``False`` oder ``0``/``1``, NA erlaubt; ``True`` bzw. ``1`` = verkaufen). Bei
            ``trading = "signal"`` Pflicht (sonst Fehler).
        wrapper: ``None`` oder ein Objekt aus ``wrapper_config``: Das Asset ist dann ein Fonds-Wrapper (Zertifikat
            oder Fonds über eine innere Strategie). Sein Name ist **keine** Kursspalte; ``simulation`` rechnet die
            Kurse als Anteilswert (``wrapper_nav``) aus den inneren Spalten. Eine Spalte gleichen Namens in
            ``data`` ist ein Fehler. Mit ``wrapper`` ist nur ``trading = "bnh"`` möglich (keine Signale auf den
            Anteilswert; Signale gehen in der inneren Strategie). Die äußeren Felder (``asset_class``,
            ``tax_regime``, ``partial_exemption``, ``spread``, ``share``, ``start``) gelten für den Wrapper wie
            für ein Einzelpapier. Standard: ``None`` (kein Wrapper).

    Returns:
        Objekt der Klasse ``"asset_config"`` (benannte Liste) mit den Feldern ``asset_class``, ``trading``,
        ``share``, ``spread``, ``partial_exemption``, ``deliverable``, ``start``, ``tax_regime``, ``signal_buy``,
        ``signal_sell``, mit Wrapper zusätzlich ``wrapper``; validiert und ggf. mit abgeleitetem ``tax_regime``.
        Die Zahlen bleiben in den Einheiten der Eingabe (``share`` als Anteil, ``spread`` und
        ``partial_exemption`` in Prozent).

        ``print`` und ``summary`` geben die Konfiguration auf der Konsole aus (mit Wrapper eine Zeile mit den
        inneren Assets und den Fondskosten) und liefern ``x`` unsichtbar zurück.

    Details:
        Das ``tax_regime`` wird automatisch abgeleitet, wenn ``None``:

        - ``"etf"`` → ``"investment_fund"``
        - ``"etn"``, ``"etc"``: ``deliverable = True`` → ``"private_sale"``; sonst ``"capital_gains"``
        - ``"certificate"`` → ``"capital_gains"``

        Der ``spread`` ist der *volle* Bid-Ask-Spread; die Engine wendet den halben Spread je Seite an (Kauf:
        Briefkurs, Verkauf: Geldkurs).

    Beispiel::

        import simlev
        etf = simlev.asset_config(asset_class="etf", trading="bnh", share=0.6, spread=0.1, partial_exemption=30)
        gold = simlev.asset_config(asset_class="etc", share=0.2, deliverable=True)
        print(gold["tax_regime"])   # private_sale
    """
    asset_class = _match_arg(asset_class, _ASSET_CLASSES, "asset_class", fn="asset_config")
    trading = _match_arg(trading, _ACTION_TYPES, "trading", fn="asset_config")
    # seit 1.6.4 Vektoren der Länge 1 wie Einzelwerte (R: c(0.5) ist 0.5)
    share, spread, partial_exemption, deliverable, start, tax_regime, signal_buy, signal_sell = (
        chk_scalar(v) for v in (share, spread, partial_exemption, deliverable, start, tax_regime, signal_buy,
                                signal_sell))
    if asset_class == "etn_standard":
        _sw.warn(chk_msg("a.m_asset_config"), stacklevel=2)
        asset_class = "etn"
        deliverable = False
    elif asset_class == "etn_deliverable":
        _sw.warn(chk_msg("a.m_asset_config_2"), stacklevel=2)
        asset_class = "etn"
        deliverable = True
    for x, arg in ((share, "share"), (spread, "spread"), (partial_exemption, "partial_exemption")):
        if not _is_num1(x):
            chk_stop("a.m_num1", arg)   # seit 1.6.4 ohne Eingabewert
    if share <= 0 or share > 1:   # bei 1 < share <= 100 wertfreier Hinweis (seit 1.6.4)
        raise ValueError(chk_msg("m.num1", (chk_msg("ke.prozent_teilen") if 1 < share <= 100 else "")))
    if spread < 0:
        chk_stop("e.spread_negativ")   # seit 1.6.5 aus der Tabelle
    # seit 1.6.4: Spread endlich (bis 1.6.3 still angenommen); über die Umwandlung geprüft (10**400)
    if not math.isfinite(_to_float(spread)):
        chk_stop("zahl", "asset_config", "spread")
    _pruef_spread(spread, "asset_config")
    if partial_exemption < 0 or partial_exemption > 100:
        chk_stop("e.teilfreistellung_bereich")
    if 0 < partial_exemption < 1:
        _sw.warn(chk_msg("e.teilfreistellung_anteil", r_format1(partial_exemption), r_format1(partial_exemption),
                              r_format1(partial_exemption * 100)), stacklevel=2)
    if start is not None:
        # seit 1.6.4 nur Datum, Zeitpunkt oder Text (bis 1.6.3 auch Zahlen als Tage seit 1970)
        st = _to_date(start) if _is_date_like(start) else None
        if st is None:
            chk_stop("a.m_num1_2")
        start = st
    if trading == "signal" and (signal_buy is None or signal_sell is None):
        chk_stop("a.m_num1_3")
    if wrapper is not None:   # Fonds-Wrapper: keine Signale auf den Anteilswert
        if not _is_wrapper(wrapper):
            chk_stop("a.m_num1_4")
        if trading == "signal":
            raise ValueError(_AC_MSG_WRAPPER_SIGNAL)
    # seit 1.6.4: Signalspalten als einzelner Name, deliverable nur True/False (bis 1.6.3 ungeprüft; Text "FALSE"
    # galt als wahr)
    chk_name1(signal_buy, "asset_config", "signal_buy", null_ok=True)
    chk_name1(signal_sell, "asset_config", "signal_sell", null_ok=True)
    chk_bool1(deliverable, "asset_config", "deliverable")
    _pruef_ohne_wirkung(trading, signal_buy, signal_sell, deliverable, asset_class, tax_regime)
    if tax_regime is None:
        tax_regime = {"etf": "investment_fund",
                      "etn": "private_sale" if deliverable else "capital_gains",
                      "etc": "private_sale" if deliverable else "capital_gains",
                      "certificate": "capital_gains"}[asset_class]
    elif not isinstance(tax_regime, str) or tax_regime not in _VALID_REGIMES:   # seit 1.6.4 nur ein Text
        raise ValueError(chk_msg("a.m_num1_5", ", ".join(_VALID_REGIMES)))
    cfg = AssetConfig()
    for k, v in (("asset_class", asset_class), ("trading", trading), ("share", share),
                 ("spread", spread), ("partial_exemption", partial_exemption), ("deliverable", deliverable),
                 ("start", start), ("tax_regime", tax_regime), ("signal_buy", signal_buy),
                 ("signal_sell", signal_sell)):
        cfg[k] = v
    if wrapper is not None:   # nur mit Wrapper ein Feld (sonst Objekt wie bisher)
        cfg["wrapper"] = wrapper
    return cfg


def _asset_list_fields(a: Mapping, nm: str, fn: str) -> None:
    """Feldnamen eines Listen-Assets prüfen (seit 1.6.4; R ``.asset_list_fields``):
    unbenannte und unbekannte Felder sind ein Fehler (Schlüssel eines dict sind eindeutig). Bis dahin gab
    ``create_strategy()`` R's Rohmeldung "unused argument (foo = 1)" mit Eingabewert, ``simulation()`` übersprang
    unbekannte Felder still."""
    keys = [str(k) for k in a.keys()]
    if any(k == "" for k in keys):
        chk_stop("ut1.asset_unbenannt", fn, nm)
    bad = [k for k in keys if k not in _FIELDS]
    if bad:
        chk_stop("ut1.asset_feld", fn, bad[0], nm)


def _call_asset_config(m: Mapping[str, Any]) -> AssetConfig:
    """``do.call(asset_config, <Liste>)`` (unbekannte Felder sind ein Fehler wie in R)."""
    unknown = [k for k in m if k not in _FIELDS]
    if unknown:
        raise ValueError("unused argument%s (%s)" % ("s" if len(unknown) > 1 else "",
                                                     ", ".join("%s = %s" % (k, r_deparse(m[k])) for k in unknown)))
    return asset_config(**{k: v for k, v in m.items()})


class Strategy(RList, _PrintFormat):
    """Geordnete Sammlung benannter :class:`AssetConfig`-Objekte (R-Klasse ``strategy``)."""

    r_class = ("strategy", "list")

    def format(self) -> str:
        lines = ["Anlagestrategie (%d %s)" % (len(self), "Asset" if len(self) == 1 else "Assets"),
                 "================================", ""]
        for name, asset in self.items():
            lines.append("%s:" % name)
            w = asset.get("wrapper")
            lines.append(r_sprintf("  Klasse: %s | Anteil: %.1f%% | Steuer: %s%s", asset["asset_class"],   # seit 1.7.0
                                   asset["share"] * 100, asset["tax_regime"],
                                   (" | Wrapper: %s" % ", ".join(w["strategy"].keys())) if _is_wrapper(w) else ""))
        return "\n".join(lines)

    def summary_text(self) -> str:
        """Text von ``summary.strategy``."""
        out = ["Strategie-Übersicht: %d %s" % (len(self), "Asset" if len(self) == 1 else "Assets"), ""]
        total_share = r_sum([a["share"] for a in self.values()])
        out.append(r_sprintf("Gesamtgewicht: %.1f%%", total_share * 100))
        # seit 1.7.0 dieselbe Schwelle wie simulation() (bis 1.6.6 0.001) und die Summe im Hinweis
        if abs(total_share - 1) > _SL_ANTEIL_TOL:
            out.append(r_sprintf("  (Hinweis: Summe ist nicht 100%%; die Anteile summieren sich auf %.8g)", total_share))
        out.append("")
        out.append("Nach Steuerregime:")
        regimes = [a["tax_regime"] for a in self.values()]
        for r in dict.fromkeys(regimes):
            n = sum(1 for x in regimes if x == r)
            out.append("  %s: %d %s" % (r, n, "Asset" if n == 1 else "Assets"))
        return "\n".join(out)

    def summary(self) -> "Strategy":
        """``summary.strategy``: druckt die Übersicht und gibt die Strategie zurück."""
        print(self.summary_text())
        return self


def create_strategy(*args: Any, assets: Mapping[str, Any] | None = None, **named: Any) -> Strategy:
    """Strategie aus benannten Asset-Konfigurationen erstellen.

    Funktionen zum Erstellen, Validieren und Bearbeiten von ``"strategy"``-Objekten. Eine Strategie ist eine
    benannte Liste von ``asset_config``-Konfigurationen, die an ``simulation`` übergeben wird.

    Args:
        *args: Für ``create_strategy``: benannte ``asset_config``-Objekte (z. B. ``SPY = asset_config(...)``);
            einfache Listen werden über ``asset_config`` umgewandelt und geprüft. Jeder Name darf nur einmal
            vorkommen (sonst Fehler). Für ``strategy_update_asset``: benannte Felder, die im Asset aktualisiert
            werden. Für ``print``, ``summary``: ignoriert.
        assets: Benannte Liste von ``asset_config``-Objekten oder ``None``. Alternative zu ``...`` für
            programmatische Nutzung (nicht beides zugleich). Standard: ``None``.
        **named: Für ``create_strategy``: benannte ``asset_config``-Objekte (z. B. ``SPY = asset_config(...)``);
            einfache Listen werden über ``asset_config`` umgewandelt und geprüft. Jeder Name darf nur einmal
            vorkommen (sonst Fehler). Für ``strategy_update_asset``: benannte Felder, die im Asset aktualisiert
            werden. Für ``print``, ``summary``: ignoriert.

    Returns:
        - ``create_strategy``: Objekt der Klasse ``"strategy"``.

        - ``strategy_validate``: ``True`` wenn valide; sonst Fehler mit Beschreibung.

        - ``strategy_add_asset``, ``strategy_update_asset``, ``strategy_remove_asset``: Aktualisiertes
          ``"strategy"``-Objekt.

        - ``print``, ``summary``: Ausgabe auf der Konsole; ``x`` bzw. ``object`` unsichtbar.

    Details:
        ``create_strategy`` normiert die Zielgewichte nicht, und auch ``simulation`` normiert sie nicht: Die
        ``share``-Werte (Anteile, je größer 0 und höchstens 1) müssen sich für die Simulation auf 1 summieren,
        sonst bricht ``simulation`` mit Fehler ab. ``summary`` weist auf eine abweichende Summe hin.

        ``strategy_validate`` prüft ohne ``data``, ob ``strategy`` die Klasse ``"strategy"`` hat und jedes Element
        ein ``asset_config``-Objekt ist (Wertebereiche prüft bereits ``asset_config``). Mit ``data``: zusätzlich,
        ob jede Asset-Spalte und bei ``trading = "signal"`` die Signalspalten vorhanden sind. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) werden statt des Asset-Namens die Spalten der inneren Strategie geprüft
        (auch deren Signalspalten); eine Spalte mit dem Namen des Wrapper-Assets ist ein Fehler.

        ``strategy_update_asset`` akzeptiert Felder als ``name = wert``-Paare; nur Felder, die das Asset bereits
        hat, sowie ``wrapper`` werden übernommen (unbekannte sind seit 1.6.4 ein Fehler; ``wrapper = None`` entfernt
        einen Wrapper). Das Asset wird danach mit ``asset_config`` neu geprüft; nicht angegebene Felder bleiben
        unverändert. Ändert sich ``asset_class`` oder ``deliverable`` und wird ``tax_regime`` nicht mit angegeben,
        wird ein bisher automatisch abgeleitetes ``tax_regime`` neu abgeleitet (z. B. ``"certificate"`` ->
        ``"etf"``: ``"investment_fund"``); ein abweichend gesetztes (explizites) ``tax_regime`` bleibt erhalten.

        Die veralteten Klassen ``"etn_deliverable"``/``"etn_standard"`` setzt bereits ``asset_config`` mit Warnung
        in ``"etn"`` mit ``deliverable = True``/``False`` um.

        Eine einfache benannte Liste ohne Klasse liefert ``unclass(strategy)`` — nützlich für Systeme, die keine
        S3-Objekte erwarten.

    Hinweise (Python):
        Alternativ ein ``dict`` über ``assets=``. Einfache ``dict``-Angaben werden mit
        :func:`asset_config` geprüft; die Gewichte werden nicht normiert.

    Beispiel::

        import simlev
        st = simlev.create_strategy(MSCI=simlev.asset_config(asset_class="etf", share=0.7, partial_exemption=30),
                                    BOND=simlev.asset_config(asset_class="etf", share=0.3))
        print(st)
    """
    n_dots = len(args) + len(named)
    if assets is not None and n_dots > 0:
        chk_stop("a.m_create_strategy")
    dots: list = [(None, a) for a in args] + list(named.items())
    if assets is not None:
        if not isinstance(assets, Mapping):
            # seit 1.6.4 ohne Klasse (bis 1.6.3 Python-Typname, z. B. "int" statt "numeric")
            chk_stop("a.m_create_strategy_2")
        dots = list(assets.items())
    if not dots:
        raise ValueError(chk_msg("m.create_strategy"))
    if any(k is None or str(k) == "" for k, _ in dots):
        chk_stop("a.m_create_strategy_3")
    out = Strategy()
    for name, cfg in dots:
        name = str(name)
        if isinstance(cfg, AssetConfig):
            out[name] = cfg
        elif isinstance(cfg, Mapping):
            _asset_list_fields(cfg, name, "create_strategy")   # seit 1.6.4
            out[name] = _call_asset_config(cfg)
        else:
            chk_stop("a.m_create_strategy_5", name)
    return out


def strategy_validate(strategy: Strategy, data: Any = None) -> bool:
    """Strategie (und optional die Spalten von ``data``) prüfen; ``True`` oder Fehler.

    Funktionen zum Erstellen, Validieren und Bearbeiten von ``"strategy"``-Objekten. Eine Strategie ist eine
    benannte Liste von ``asset_config``-Konfigurationen, die an ``simulation`` übergeben wird.

    Args:
        strategy: Ein ``"strategy"``-Objekt.
        data: ``data.frame`` (``pandas.DataFrame``) oder ``None``; nur Tabellen, ein ``dict`` von Spalten vorher
            mit ``pandas.DataFrame()`` umwandeln. Falls angegeben, prüft ``strategy_validate`` ob alle Asset-Spalten
            und Signal-Spalten in ``data`` vorhanden sind.

    Returns:
        - ``create_strategy``: Objekt der Klasse ``"strategy"``.

        - ``strategy_validate``: ``True`` wenn valide; sonst Fehler mit Beschreibung.

        - ``strategy_add_asset``, ``strategy_update_asset``, ``strategy_remove_asset``: Aktualisiertes
          ``"strategy"``-Objekt.

        - ``print``, ``summary``: Ausgabe auf der Konsole; ``x`` bzw. ``object`` unsichtbar.

    Details:
        ``create_strategy`` normiert die Zielgewichte nicht, und auch ``simulation`` normiert sie nicht: Die
        ``share``-Werte (Anteile, je größer 0 und höchstens 1) müssen sich für die Simulation auf 1 summieren,
        sonst bricht ``simulation`` mit Fehler ab. ``summary`` weist auf eine abweichende Summe hin.

        ``strategy_validate`` prüft ohne ``data``, ob ``strategy`` die Klasse ``"strategy"`` hat und jedes Element
        ein ``asset_config``-Objekt ist (Wertebereiche prüft bereits ``asset_config``). Mit ``data``: zusätzlich,
        ob jede Asset-Spalte und bei ``trading = "signal"`` die Signalspalten vorhanden sind. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) werden statt des Asset-Namens die Spalten der inneren Strategie geprüft
        (auch deren Signalspalten); eine Spalte mit dem Namen des Wrapper-Assets ist ein Fehler.

        ``strategy_update_asset`` akzeptiert Felder als ``name = wert``-Paare; nur Felder, die das Asset bereits
        hat, sowie ``wrapper`` werden übernommen (unbekannte sind seit 1.6.4 ein Fehler; ``wrapper = None`` entfernt
        einen Wrapper). Das Asset wird danach mit ``asset_config`` neu geprüft; nicht angegebene Felder bleiben
        unverändert. Ändert sich ``asset_class`` oder ``deliverable`` und wird ``tax_regime`` nicht mit angegeben,
        wird ein bisher automatisch abgeleitetes ``tax_regime`` neu abgeleitet (z. B. ``"certificate"`` ->
        ``"etf"``: ``"investment_fund"``); ein abweichend gesetztes (explizites) ``tax_regime`` bleibt erhalten.

        Die veralteten Klassen ``"etn_deliverable"``/``"etn_standard"`` setzt bereits ``asset_config`` mit Warnung
        in ``"etn"`` mit ``deliverable = True``/``False`` um.

        Eine einfache benannte Liste ohne Klasse liefert ``unclass(strategy)`` — nützlich für Systeme, die keine
        S3-Objekte erwarten.

    Beispiel::

        import simlev
        st = simlev.create_strategy(MSCI=simlev.asset_config(asset_class="etf", share=0.7, partial_exemption=30),
                                    BOND=simlev.asset_config(asset_class="etf", share=0.3))
        import numpy as np, pandas as pd
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=200),
                          "MSCI": 100 * np.cumprod(1 + rng.normal(4e-4, 0.012, 200)),
                          "BOND": 50 * np.cumprod(1 + rng.normal(1e-4, 0.004, 200))})
        print(simlev.strategy_validate(st, data=d))
    """
    if not isinstance(strategy, Strategy):
        chk_stop("a.m_strategy_validate")
    for name, a in strategy.items():
        if not isinstance(a, AssetConfig):
            chk_stop("a.m_strategy_validate_2", name)
    chk_df(data, "strategy_validate", "data", null_ok=True)   # seit 1.6.4 (bis 1.6.3: Liste/Matrix je Sprache anders)
    if data is not None:
        cols = [str(c) for c in (data.columns if hasattr(data, "columns") else data.keys())]
        # Fonds-Wrapper: der Asset-Name ist keine Kursspalte, geprüft werden die Spalten der inneren Strategie
        coll = [w for w in _strategy_wrappers(strategy) if w in cols]
        if coll:
            chk_stop("a.m_strategy_validate_3", coll[0])
        missing = [n for n in _strategy_columns(strategy) if n not in cols]
        if missing:
            chk_stop("a.m_strategy_validate_4", ", ".join("'%s'" % m for m in missing), ", ".join(cols))
        for name, a in strategy.items():
            if _is_wrapper(a.get("wrapper")):   # innere Signale
                strategy_validate(a["wrapper"]["strategy"], data=data)
                continue
            if a["trading"] == "signal":
                if a["signal_buy"] not in cols:
                    chk_stop("a.m_strategy_validate_5", a["signal_buy"], name)
                if a["signal_sell"] not in cols:
                    chk_stop("a.m_strategy_validate_6", a["signal_sell"], name)
    return True


def strategy_add_asset(strategy: Strategy, name: str, asset: AssetConfig) -> Strategy:
    """Asset hinzufügen (gibt eine neue Strategie zurück); ein schon vorhandener Name ist ein Fehler (ändern mit
    ``strategy_update_asset``).

    Funktionen zum Erstellen, Validieren und Bearbeiten von ``"strategy"``-Objekten. Eine Strategie ist eine
    benannte Liste von ``asset_config``-Konfigurationen, die an ``simulation`` übergeben wird.

    Args:
        strategy: Ein ``"strategy"``-Objekt.
        name: Character. Name des Assets (muss Spalte in ``data`` entsprechen, außer bei Fonds-Wrappern).
        asset: Ein ``asset_config``-Objekt.

    Returns:
        - ``create_strategy``: Objekt der Klasse ``"strategy"``.

        - ``strategy_validate``: ``True`` wenn valide; sonst Fehler mit Beschreibung.

        - ``strategy_add_asset``, ``strategy_update_asset``, ``strategy_remove_asset``: Aktualisiertes
          ``"strategy"``-Objekt.

        - ``print``, ``summary``: Ausgabe auf der Konsole; ``x`` bzw. ``object`` unsichtbar.

    Details:
        ``create_strategy`` normiert die Zielgewichte nicht, und auch ``simulation`` normiert sie nicht: Die
        ``share``-Werte (Anteile, je größer 0 und höchstens 1) müssen sich für die Simulation auf 1 summieren,
        sonst bricht ``simulation`` mit Fehler ab. ``summary`` weist auf eine abweichende Summe hin.

        ``strategy_validate`` prüft ohne ``data``, ob ``strategy`` die Klasse ``"strategy"`` hat und jedes Element
        ein ``asset_config``-Objekt ist (Wertebereiche prüft bereits ``asset_config``). Mit ``data``: zusätzlich,
        ob jede Asset-Spalte und bei ``trading = "signal"`` die Signalspalten vorhanden sind. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) werden statt des Asset-Namens die Spalten der inneren Strategie geprüft
        (auch deren Signalspalten); eine Spalte mit dem Namen des Wrapper-Assets ist ein Fehler.

        ``strategy_update_asset`` akzeptiert Felder als ``name = wert``-Paare; nur Felder, die das Asset bereits
        hat, sowie ``wrapper`` werden übernommen (unbekannte sind seit 1.6.4 ein Fehler; ``wrapper = None`` entfernt
        einen Wrapper). Das Asset wird danach mit ``asset_config`` neu geprüft; nicht angegebene Felder bleiben
        unverändert. Ändert sich ``asset_class`` oder ``deliverable`` und wird ``tax_regime`` nicht mit angegeben,
        wird ein bisher automatisch abgeleitetes ``tax_regime`` neu abgeleitet (z. B. ``"certificate"`` ->
        ``"etf"``: ``"investment_fund"``); ein abweichend gesetztes (explizites) ``tax_regime`` bleibt erhalten.

        Die veralteten Klassen ``"etn_deliverable"``/``"etn_standard"`` setzt bereits ``asset_config`` mit Warnung
        in ``"etn"`` mit ``deliverable = True``/``False`` um.

        Eine einfache benannte Liste ohne Klasse liefert ``unclass(strategy)`` — nützlich für Systeme, die keine
        S3-Objekte erwarten.

    Beispiel::

        import simlev
        st = simlev.create_strategy(MSCI=simlev.asset_config(asset_class="etf", share=0.7, partial_exemption=30),
                                    BOND=simlev.asset_config(asset_class="etf", share=0.3))
        st = simlev.strategy_add_asset(st, "GOLD", simlev.asset_config(asset_class="etc", share=0.1, deliverable=True))
        print(list(st))
    """
    if not isinstance(strategy, Strategy):
        chk_stop("a.m_strategy_add_asset")
    if not isinstance(asset, AssetConfig):
        chk_stop("a.m_strategy_add_asset_2")
    name = chk_name1(name, "strategy_add_asset", "name")   # seit 1.6.4 (bis 1.6.3: Zahl oder None als Schlüssel)
    # seit 1.6.4 kein stilles Überschreiben: Ändern geht über strategy_update_asset()
    if name in strategy:
        chk_stop("a.m_strategy_add_asset_3")
    out = Strategy(strategy)
    out[name] = asset
    return out


def strategy_update_asset(strategy: Strategy, name: str, **updates: Any) -> Strategy:
    """Felder eines Assets ändern und mit :func:`asset_config` neu prüfen.

    Funktionen zum Erstellen, Validieren und Bearbeiten von ``"strategy"``-Objekten. Eine Strategie ist eine
    benannte Liste von ``asset_config``-Konfigurationen, die an ``simulation`` übergeben wird.

    Args:
        strategy: Ein ``"strategy"``-Objekt.
        name: Character. Name des Assets (muss Spalte in ``data`` entsprechen, außer bei Fonds-Wrappern).
        **updates: Für ``create_strategy``: benannte ``asset_config``-Objekte (z. B. ``SPY = asset_config(...)``);
            einfache Listen werden über ``asset_config`` umgewandelt und geprüft. Jeder Name darf nur einmal
            vorkommen (sonst Fehler). Für ``strategy_update_asset``: benannte Felder, die im Asset aktualisiert
            werden. Für ``print``, ``summary``: ignoriert.

    Returns:
        - ``create_strategy``: Objekt der Klasse ``"strategy"``.

        - ``strategy_validate``: ``True`` wenn valide; sonst Fehler mit Beschreibung.

        - ``strategy_add_asset``, ``strategy_update_asset``, ``strategy_remove_asset``: Aktualisiertes
          ``"strategy"``-Objekt.

        - ``print``, ``summary``: Ausgabe auf der Konsole; ``x`` bzw. ``object`` unsichtbar.

    Details:
        ``create_strategy`` normiert die Zielgewichte nicht, und auch ``simulation`` normiert sie nicht: Die
        ``share``-Werte (Anteile, je größer 0 und höchstens 1) müssen sich für die Simulation auf 1 summieren,
        sonst bricht ``simulation`` mit Fehler ab. ``summary`` weist auf eine abweichende Summe hin.

        ``strategy_validate`` prüft ohne ``data``, ob ``strategy`` die Klasse ``"strategy"`` hat und jedes Element
        ein ``asset_config``-Objekt ist (Wertebereiche prüft bereits ``asset_config``). Mit ``data``: zusätzlich,
        ob jede Asset-Spalte und bei ``trading = "signal"`` die Signalspalten vorhanden sind. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) werden statt des Asset-Namens die Spalten der inneren Strategie geprüft
        (auch deren Signalspalten); eine Spalte mit dem Namen des Wrapper-Assets ist ein Fehler.

        ``strategy_update_asset`` akzeptiert Felder als ``name = wert``-Paare; nur Felder, die das Asset bereits
        hat, sowie ``wrapper`` werden übernommen (unbekannte sind seit 1.6.4 ein Fehler; ``wrapper = None`` entfernt
        einen Wrapper). Das Asset wird danach mit ``asset_config`` neu geprüft; nicht angegebene Felder bleiben
        unverändert. Ändert sich ``asset_class`` oder ``deliverable`` und wird ``tax_regime`` nicht mit angegeben,
        wird ein bisher automatisch abgeleitetes ``tax_regime`` neu abgeleitet (z. B. ``"certificate"`` ->
        ``"etf"``: ``"investment_fund"``); ein abweichend gesetztes (explizites) ``tax_regime`` bleibt erhalten.

        Die veralteten Klassen ``"etn_deliverable"``/``"etn_standard"`` setzt bereits ``asset_config`` mit Warnung
        in ``"etn"`` mit ``deliverable = True``/``False`` um.

        Eine einfache benannte Liste ohne Klasse liefert ``unclass(strategy)`` — nützlich für Systeme, die keine
        S3-Objekte erwarten.

    Beispiel::

        import simlev
        st = simlev.create_strategy(MSCI=simlev.asset_config(asset_class="etf", share=0.7, partial_exemption=30),
                                    BOND=simlev.asset_config(asset_class="etf", share=0.3))
        st = simlev.strategy_update_asset(st, "MSCI", share=0.6, spread=0.1)
        print(st["MSCI"]["share"])
    """
    if not isinstance(strategy, Strategy):
        chk_stop("a.m_strategy_update_asset")
    name = chk_name1(name, "strategy_update_asset", "name")   # seit 1.6.4 (Länge 1 wie Einzelwert)
    if name not in strategy:
        chk_stop("a.m_strategy_update_asset_2", name, ", ".join(strategy.keys()))
    asset = dict(strategy[name])
    # seit 1.6.4: unbekannte Angaben sind ein Fehler (bis dahin nur eine Warnung)
    chk_dots(list(updates), list(asset) + ["wrapper"], "strategy_update_asset")   # wrapper: nur bei Wrapper-Assets
    if any(k in updates for k in ("asset_class", "deliverable")) and "tax_regime" not in updates:
        try:
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
                tmp = dict(asset)
                tmp["tax_regime"] = None
                derived = _call_asset_config(tmp)["tax_regime"]
        except Exception:  # noqa: BLE001
            derived = None
        if derived == asset.get("tax_regime"):
            asset["tax_regime"] = None
    for param, value in updates.items():
        asset[param] = value
    out = Strategy(strategy)
    out[name] = _call_asset_config(asset)
    return out


def strategy_remove_asset(strategy: Strategy, name: str) -> Strategy:
    """Asset entfernen (Warnung, wenn die Strategie danach leer ist).

    Funktionen zum Erstellen, Validieren und Bearbeiten von ``"strategy"``-Objekten. Eine Strategie ist eine
    benannte Liste von ``asset_config``-Konfigurationen, die an ``simulation`` übergeben wird.

    Args:
        strategy: Ein ``"strategy"``-Objekt.
        name: Character. Name des Assets (muss Spalte in ``data`` entsprechen, außer bei Fonds-Wrappern).

    Returns:
        - ``create_strategy``: Objekt der Klasse ``"strategy"``.

        - ``strategy_validate``: ``True`` wenn valide; sonst Fehler mit Beschreibung.

        - ``strategy_add_asset``, ``strategy_update_asset``, ``strategy_remove_asset``: Aktualisiertes
          ``"strategy"``-Objekt.

        - ``print``, ``summary``: Ausgabe auf der Konsole; ``x`` bzw. ``object`` unsichtbar.

    Details:
        ``create_strategy`` normiert die Zielgewichte nicht, und auch ``simulation`` normiert sie nicht: Die
        ``share``-Werte (Anteile, je größer 0 und höchstens 1) müssen sich für die Simulation auf 1 summieren,
        sonst bricht ``simulation`` mit Fehler ab. ``summary`` weist auf eine abweichende Summe hin.

        ``strategy_validate`` prüft ohne ``data``, ob ``strategy`` die Klasse ``"strategy"`` hat und jedes Element
        ein ``asset_config``-Objekt ist (Wertebereiche prüft bereits ``asset_config``). Mit ``data``: zusätzlich,
        ob jede Asset-Spalte und bei ``trading = "signal"`` die Signalspalten vorhanden sind. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) werden statt des Asset-Namens die Spalten der inneren Strategie geprüft
        (auch deren Signalspalten); eine Spalte mit dem Namen des Wrapper-Assets ist ein Fehler.

        ``strategy_update_asset`` akzeptiert Felder als ``name = wert``-Paare; nur Felder, die das Asset bereits
        hat, sowie ``wrapper`` werden übernommen (unbekannte sind seit 1.6.4 ein Fehler; ``wrapper = None`` entfernt
        einen Wrapper). Das Asset wird danach mit ``asset_config`` neu geprüft; nicht angegebene Felder bleiben
        unverändert. Ändert sich ``asset_class`` oder ``deliverable`` und wird ``tax_regime`` nicht mit angegeben,
        wird ein bisher automatisch abgeleitetes ``tax_regime`` neu abgeleitet (z. B. ``"certificate"`` ->
        ``"etf"``: ``"investment_fund"``); ein abweichend gesetztes (explizites) ``tax_regime`` bleibt erhalten.

        Die veralteten Klassen ``"etn_deliverable"``/``"etn_standard"`` setzt bereits ``asset_config`` mit Warnung
        in ``"etn"`` mit ``deliverable = True``/``False`` um.

        Eine einfache benannte Liste ohne Klasse liefert ``unclass(strategy)`` — nützlich für Systeme, die keine
        S3-Objekte erwarten.

    Beispiel::

        import simlev
        st = simlev.create_strategy(MSCI=simlev.asset_config(asset_class="etf", share=0.7, partial_exemption=30),
                                    BOND=simlev.asset_config(asset_class="etf", share=0.3))
        print(list(simlev.strategy_remove_asset(st, "BOND")))
    """
    if not isinstance(strategy, Strategy):
        chk_stop("a.m_strategy_remove_asset")
    name = chk_name1(name, "strategy_remove_asset", "name")   # seit 1.6.4 (Länge 1 wie Einzelwert)
    if name not in strategy:
        chk_stop("a.m_strategy_remove_asset_2", name, ", ".join(strategy.keys()))
    out = Strategy(strategy)
    del out[name]
    if not out:
        _sw.warn(chk_msg("a.m_strategy_remove_asset_3", name), stacklevel=2)
    return out


def _wrapper_assets_text(strategy: Mapping[str, Any]) -> str:
    """``.wrapper_assets_text``: ``"A 60 %, B 40 %"``."""
    return ", ".join("%s %s %%" % (nm, _fmt15(100 * a["share"])) for nm, a in strategy.items())


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
