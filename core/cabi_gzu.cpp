/* core/cabi_gzu.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GZU (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"

/* Abbruchhaken setzen (seit 1.7.0; NULL: ohne Abbruch im Kern) */
SIMLEV_C_EXPORT void simlev_c_set_interrupt(int (*f)(void*)) { cabi::intr_hook() = f; }
