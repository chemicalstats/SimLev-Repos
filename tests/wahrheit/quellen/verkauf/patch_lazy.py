# Prototyp: sell_count liest die Lots nur so weit, wie der Verkauf reicht (gleiche Neumaier-Vorsummen, gleiche Folge)
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
a = s.index("    // Lot-Tabelle (offene Lots ab front): seit 1.6.4 in feste Puffer")
b = s.index("    // Steuer auf den Gewinn nur in RG_FUND und RG_CG (RG_NONE, RG_PS")
new = r'''    const std::vector<Lot>& LB = buys[a];
    const bool fund = regime == RG_FUND;
    const int lb_n = (int) LB.size();
    int lz_i = front[a];
    int nl = 0;
    bool lz_done = false;
    Neumaier su, sc, sv;
    {
      const std::size_t cap = (std::size_t) std::max(lb_n - front[a] + 1, 0);
      if (prices.size() < cap) {
        const std::size_t c2 = std::max(cap, 2 * prices.size());
        prices.resize(c2);
      }
      if (cu.size() < cap) cu.resize(prices.size());
      if (cc.size() < cap) cc.resize(prices.size());
      if (fund && vpu.size() < cap) vpu.resize(prices.size());
      if (fund && cv.size() < cap) cv.resize(prices.size());
    }
    auto lz_skip = [&]() {
      while (lz_i <= lb_n && !(LB[lz_i - 1].remaining > 0)) ++lz_i;
      if (lz_i > lb_n) lz_done = true;
    };
    auto lz_extend = [&]() {
      const Lot& l = LB[lz_i - 1];
      const double rem = l.remaining;
      prices[nl] = l.price;
      su.add(rem);
      cu[nl] = su.value();
      sc.add(rem * l.price);
      cc[nl] = sc.value();
      if (fund) {
        const double lot_vp = l.has_vp ? l.vp : 0.0;
        const double v = lot_vp > 0 ? (lot_vp / rem) : 0.0;
        vpu[nl] = v;
        sv.add(rem * v);
        cv[nl] = sv.value();
      }
      ++nl;
      ++lz_i;
      lz_skip();
    };
    // bis die Vorsumme sicher ueber u liegt (Abstand 1e-9 relativ, weit ueber dem Fehler der Summe) oder alle Lots gelesen
    auto lz_need = [&](double u) {
      while (!lz_done && !(nl > 0 && cu[nl - 1] > u + 1e-9 * std::fabs(u))) lz_extend();
    };
    lz_skip();
    if (lz_done) return;
    lz_extend();
    auto ff = [&](double units_) -> double {
      if (units_ <= 0) return 0.0;
      lz_need(units_);
      if (lz_done && units_ >= cu[nl - 1]) return cc[nl - 1] / cu[nl - 1];
      int lot = 0;
      while (lot < nl && cu[lot] < units_) ++lot;
      const int lot_idx = std::min(lot + 1, nl);
      if (lot_idx == 1) return prices[0];
      const double prev_cost = cc[lot_idx - 2];
      const double prev_units = cu[lot_idx - 2];
      const double rem = units_ - prev_units;
      return (prev_cost + (rem * prices[lot_idx - 1])) / units_;
    };
    auto fvp = [&](double sell) -> double {
      if (!fund || sell <= 0) return 0.0;
      lz_need(sell);
      if (lz_done && sell >= cu[nl - 1]) return cv[nl - 1];
      int lot = 0;
      while (lot < nl && cu[lot] < sell) ++lot;
      if (lot >= nl) lot = nl - 1;
      const double prev_u = lot > 0 ? cu[lot - 1] : 0.0, prev_v = lot > 0 ? cv[lot - 1] : 0.0;
      return prev_v + ((sell - prev_u) * vpu[lot]);
    };
'''
s = s[:a] + new + s[b:]
def rep(old, neu, cnt=1):
    global s
    assert s.count(old) == cnt, (old, s.count(old))
    s = s.replace(old, neu)
rep("        const double fp = fifo_fast(sell, cu, cc, prices);\n        const double gain = (p - fp) * sell;", "        const double fp = ff(sell);\n        const double gain = (p - fp) * sell;")
rep("      const int ns = taxed ? nl : 1;\n      bool found = false;\n      for (int j = 0; j < ns && !found; ++j) {",
    "      bool found = false;\n      for (int j = 0; !found; ++j) {\n        if (taxed) {\n          while (!lz_done && nl < j + 2) lz_extend();\n          if (j >= nl) break;\n        } else if (j >= 1) break;")
rep("          V0 = (any_vp && j > 0) ? cv[j - 1] : 0.0;", "          V0 = (fund && j > 0) ? cv[j - 1] : 0.0;")
rep("          lv = any_vp ? vpu[j] : 0.0;", "          lv = fund ? vpu[j] : 0.0;")
rep("          x1 = (j == nl - 1) ? total_shares : std::min(cu[j], total_shares);", "          x1 = (lz_done && j == nl - 1) ? total_shares : std::min(cu[j], total_shares);")
rep("    out_fp = fifo_fast(sell, cu, cc, prices);", "    out_fp = ff(sell);")
open(p, "w", encoding="utf-8").write(s)
