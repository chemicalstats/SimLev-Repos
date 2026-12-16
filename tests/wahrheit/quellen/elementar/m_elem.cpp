// Gegenrechnung: eigene Elementarfunktionen gegen glibc, Fehler in ULP gegen __float128, Zeit
#include <cmath>
#include <cstdio>
#include <random>
#include <chrono>
#include <vector>
#include <quadmath.h>
extern "C" { double slc_elem_log1p(double); double slc_elem_expm1(double); double slc_elem_exp(double); double slc_elem_log(double);} 
static double ulp_err(double v, __float128 t){ double tr=(double)t; double u=std::nextafter(std::fabs(tr),INFINITY)-std::fabs(tr); return (double)fabsq((__float128)v-t)/u; }
int main(){
  std::mt19937_64 g(7); std::normal_distribution<double> d(0.0003,0.012); int N=2000000; std::vector<double> x(N); for(auto&v:x) v=d(g);
  struct F{const char* n; double(*own)(double); double(*lib)(double); __float128(*q)(__float128); bool lg;};
  F fs[]={{"log1p",slc_elem_log1p,::log1p,log1pq,true},{"expm1",slc_elem_expm1,::expm1,expm1q,false},{"exp",slc_elem_exp,::exp,expq,false}};
  for(auto&f:fs){ long bo=0,bl=0; double mo=0,ml=0; for(double v:x){ __float128 t=f.q((__float128)v); double tr=(double)t; double a=f.own(v), b=f.lib(v); if(a!=tr)bo++; if(b!=tr)bl++; mo=fmax(mo,ulp_err(a,t)); ml=fmax(ml,ulp_err(b,t)); }
    volatile double s=0; auto t0=std::chrono::steady_clock::now(); for(double v:x) s+=f.own(v); auto t1=std::chrono::steady_clock::now(); for(double v:x) s+=f.lib(v); auto t2=std::chrono::steady_clock::now();
    printf("%s: falsch gerundet eigen %.3f%% libm %.3f%%; max ULP eigen %.3f libm %.3f; ns eigen %.2f libm %.2f\n",f.n,100.0*bo/N,100.0*bl/N,mo,ml,std::chrono::duration<double,std::nano>(t1-t0).count()/N,std::chrono::duration<double,std::nano>(t2-t1).count()/N); }
}
