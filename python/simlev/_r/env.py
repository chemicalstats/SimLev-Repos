"""Umgebungsschalter ``SIMLEV_*`` – die Stelle, an der Python sie liest oder setzt (Ausnahme: ``SIMLEV_THREADS``
liest ``simlev._abh_lib.nthreads`` direkt, Threads der elementweisen Kerne seit 1.6.0).

Alle übrigen Stellen (Paket, Tests, Werkzeuge) holen die Werte über diese Funktionen. Jede
Funktion liest die Umgebung bei jedem Aufruf neu; wann gelesen wird, bestimmt der Aufrufer
(z. B. die Tests beim Laden, ``_collate`` beim ersten Vergleich).

| Schalter | Zweck | Art |
|---|---|---|
| ``SIMLEV_COLLATE`` | Sortierung: ``icu:<Locale>`` (``icu:root`` wie R unter C.UTF-8) oder ``C`` (Bytes) | Nutzer |
| ``SIMLEV_ICU`` | Pfad zur ICU-Bibliothek (``libicui18n``) | Nutzer |
| ``SIMLEV_STRICT_ZERO`` | ``0``: −0 = +0 im Vergleich mit den Referenzfällen | Prüfung |
| ``SIMLEV_EXPERIMENTAL`` | ``0``: kein Hinweis „experimentell“ (seit 1.7.1) | Nutzer |

Seit 1.0.0 entfallen ``SIMLEV_NO_EXT`` (die C-Erweiterung ist
Pflicht, es gibt keine reinen Python-Kerne mehr), ``SIMLEV_LAPACK`` (keine System-LAPACK) und
``SIMLEV_R_SYS_TIME`` (feste Uhr für gosolnp), ``SIMLEV_LEGACY_TESTS`` (Tests neu aufgebaut, wirkte nicht mehr),
seit 1.4.2 ``SIMLEV_GOLDEN_DIR`` und ``SIMLEV_MODULE_DIR`` (Ordner der Fälle bis 1.4.0; die Tests lesen ``SIMLEV_FAELLE_DIR``).
Seit 1.6.3 ohne die Tabelle ``SWITCHES`` (ohne Leser; die Tabelle oben ist die Übersicht). Seit 1.7.0 entfällt
``SIMLEV_LAX_NA`` (fehlende Werte sind ein Zustand, die Vergleiche setzen NA = NaN immer).
"""
import os

__all__ = ["collate", "icu_path", "strict_zero", "set_collate_default", "experimental"]

# ── Nutzer ──────────────────────────────────────────────────────────────────

def collate():
    """``SIMLEV_COLLATE`` (leer, wenn nicht gesetzt)."""
    return os.environ.get("SIMLEV_COLLATE", "")


def icu_path():
    """``SIMLEV_ICU`` oder ``None``."""
    return os.environ.get("SIMLEV_ICU")


def experimental():
    """``SIMLEV_EXPERIMENTAL`` ungleich ``0`` (Leerraum am Rand zählt nicht): Hinweis „experimentell“ einmal je Sitzung
    (Voreinstellung; seit 1.7.1)."""
    return os.environ.get("SIMLEV_EXPERIMENTAL", "").strip(" \t\r\n") != "0"


# ── Prüfung ─────────────────────────────────────────────────────────────────

def strict_zero():
    """``SIMLEV_STRICT_ZERO`` ungleich ``0``: Vorzeichen der Null wird verglichen (Voreinstellung)."""
    return os.environ.get("SIMLEV_STRICT_ZERO", "1") != "0"


def set_collate_default(value="icu:root"):
    """Setzt ``SIMLEV_COLLATE`` auf ``value``, falls nicht gesetzt (Kollation der Referenzfälle)."""
    os.environ.setdefault("SIMLEV_COLLATE", value)

