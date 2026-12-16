// Summe, Mittel, Varianz - Regel des Kerns gegen Bahnen-Summe (einfach / fehlerfrei kompensiert).
// Wahrheit: (a) konstruierte Faelle mit analytisch bekannter Summe, (b) kompensierte Summe in __float128.
#include <cstdio>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <algorithm>
#include <time.h>
#include <quadmath.h>
static inline double sl_na() { return NAN; }
#define SL_NOTHROW
#include "slk_gnu_la.h"
#define NI __attribute__((noinline))
// --- Verfahren ---
NI static double s_naiv(int64_t n,const double*x){ double s=0; for(int64_t i=0;i<n;i++) s+=x[i]; return s; }
NI static double s_regel(int64_t n,const double*x){ slc_acc a; slc_acc_init(&a,0.0); for(int64_t i=0;i<n;i++) slc_acc_add(&a,x[i]); return slc_acc_val(&a); }
// einfache Summe in 8 Bahnen (Bahn k: Elemente i = k mod 8), Zusammenfuehrung paarweise in fester Folge
NI static double s_bahn8(int64_t n,const double*x){ double s[8]={0,0,0,0,0,0,0,0}; int64_t i=0;
  for(;i+8<=n;i+=8) for(int k=0;k<8;k++) s[k]+=x[i+k];
  for(int k=0;i<n;i++,k++) s[k]+=x[i];
  return ((s[0]+s[1])+(s[2]+s[3]))+((s[4]+s[5])+(s[6]+s[7])); }
// fehlerfreie Summe (TwoSum nach Knuth, ohne Verzweigung), Sum2 nach Ogita/Rump/Oishi 2005, in L Bahnen
#define TWOSUM(s,c,v) { double t_=(s)+(v); double z_=t_-(s); (c)+=((s)-(t_-z_))+((v)-z_); (s)=t_; }
NI static double s_sum2(int64_t n,const double*x){ double s=0,c=0; for(int64_t i=0;i<n;i++) TWOSUM(s,c,x[i]); return std::isfinite(s)?s+c:s; }
template<int L> NI static double s_sum2b(int64_t n,const double*x){ double s[L],c[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++) TWOSUM(s[k],c[k],x[i+k]);
  for(int k=0;i<n;i++,k++) TWOSUM(s[k],c[k],x[i]);
  double S=s[0],C=c[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; }
  return std::isfinite(S)?S+C:S; }
// Mittel: Sum2 in 4 Bahnen / n, auf [min,max] begrenzt (konstante Reihe genau, Mittel nie ausserhalb der Daten)
NI static double m_neu(int64_t n,const double*x){ const int L=4; double s[L],c[L],lo[L],hi[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;lo[k]=INFINITY;hi[k]=-INFINITY;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++){ double v=x[i+k]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  for(int k=0;i<n;i++,k++){ double v=x[i]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  double S=s[0],C=c[0],a=lo[0],b=hi[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; a=lo[k]<a?lo[k]:a; b=hi[k]>b?hi[k]:b; }
  if(!std::isfinite(S)){ double m=0; for(i=0;i<n;i++) m+=x[i]/(double)n; return m; }   // Ueberlauf: wie bisher Summe von x/n
  double m=(S+C)/(double)n; return m<a?a:(m>b?b:m); }
NI static double m_regel(int64_t n,const double*x){ return slc_mean(n,x); }
NI static double m_sn(int64_t n,const double*x){ return s_regel(n,x)/(double)n; }
// Varianz: korrigiertes Zwei-Durchgang-Verfahren (Chan/Golub/LeVeque 1983): (S2 - S1^2/n)/(n-1), d = x - m, 4 Bahnen einfach
NI static double v_neu(int64_t n,const double*x){ double m=m_neu(n,x); double q[4]={0,0,0,0},e[4]={0,0,0,0}; int64_t i=0;
  for(;i+4<=n;i+=4) for(int k=0;k<4;k++){ double d=x[i+k]-m; q[k]+=d*d; e[k]+=d; }
  for(int k=0;i<n;i++,k++){ double d=x[i]-m; q[k]+=d*d; e[k]+=d; }
  double Q=(q[0]+q[1])+(q[2]+q[3]),E=(e[0]+e[1])+(e[2]+e[3]); double v=(Q-E*E/(double)n)/(double)(n-1); return v<0?0:v; }
NI static double v_neu2(int64_t n,const double*x){ double m=m_neu(n,x); double q[4]={0,0,0,0},qc[4]={0,0,0,0},e[4]={0,0,0,0}; int64_t i=0;
  for(;i+4<=n;i+=4) for(int k=0;k<4;k++){ double d=x[i+k]-m,dd=d*d; TWOSUM(q[k],qc[k],dd); e[k]+=d; }
  for(int k=0;i<n;i++,k++){ double d=x[i]-m,dd=d*d; TWOSUM(q[k],qc[k],dd); e[k]+=d; }
  double Q=q[0],C=qc[0]; for(int k=1;k<4;k++){ TWOSUM(Q,C,q[k]); C+=qc[k]; } double E=(e[0]+e[1])+(e[2]+e[3]); double v=((Q+C)-E*E/(double)n)/(double)(n-1); return v<0?0:v; }
NI static double v_regel(int64_t n,const double*x){ double m=slc_mean(n,x); return slc_var_m(n,x,m); }
NI static double v_naiv(int64_t n,const double*x){ double m=s_naiv(n,x)/(double)n,q=0; for(int64_t i=0;i<n;i++){ double d=x[i]-m; q+=d*d; } return q/(double)(n-1); }
// --- Wahrheit in __float128 (kompensiert) ---
static __float128 q_sum(int64_t n,const double*x){ __float128 s=0,c=0; for(int64_t i=0;i<n;i++){ __float128 v=x[i],t=s+v; c+=(fabsq(s)>=fabsq(v))?((s-t)+v):((v-t)+s); s=t; } return s+c; }
static __float128 q_var(int64_t n,const double*x){ __float128 m=q_sum(n,x)/n,s=0; for(int64_t i=0;i<n;i++){ __float128 d=(__float128)x[i]-m; s+=d*d; } return s/(n-1); }
static uint64_t st=0x9E3779B97F4A7C15ULL; static double u01(){ st^=st<<13; st^=st>>7; st^=st<<17; return (st>>11)*(1.0/9007199254740992.0); }
static double gauss(){ double u=u01(),v=u01(); if(u<1e-300)u=1e-300; return sqrt(-2*log(u))*cos(6.283185307179586*v); }
static double rel(double v,__float128 q){ return q==0? fabs(v) : (double)fabsq(((__float128)v-q)/q); }
typedef double (*fn)(int64_t,const double*);
static double zeit_us(fn f,int64_t n,const double*x){ int wd=(int)std::max<int64_t>(1,4000000/n); double t[9]; volatile double sink=0;
  for(int r=0;r<9;r++){ timespec a,b; clock_gettime(CLOCK_MONOTONIC,&a); for(int w=0;w<wd;w++) sink+=f(n,x); clock_gettime(CLOCK_MONOTONIC,&b); t[r]=((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/wd/1e3; }
  std::sort(t,t+9); return t[4]; }
int main(int argc,char**argv){ bool zeit=argc>1&&!strcmp(argv[1],"zeit");
  struct V{const char*name;fn f;}; V sv[]={{"naiv",s_naiv},{"regel",s_regel},{"bahn8",s_bahn8},{"sum2",s_sum2},{"sum2b4",s_sum2b<4>},{"sum2b8",s_sum2b<8>}};
  V mv[]={{"regel",m_regel},{"S_durch_n",m_sn},{"neu",m_neu}}; V vv[]={{"naiv",v_naiv},{"regel",v_regel},{"neu",v_neu},{"neu2",v_neu2}};
  if(!zeit){
    // (a) bekannte Wahrheit: Paare (a,-a) gemischt + k Terme j*2^-30 mit bekannter ganzzahliger Summe
    for(double amp: {1e0,1e4,1e8,1e12,1e16}) for(int64_t n: {25200LL,1260000LL}){ std::vector<double> x; x.reserve(n); int64_t np=(n-200)/2; for(int64_t i=0;i<np;i++){ double a=amp*(0.5+u01()); x.push_back(a); x.push_back(-a); }
      long long tot=0; while((int64_t)x.size()<n){ long long j=1+(long long)(u01()*1000000); tot+=j; x.push_back(ldexp((double)j,-30)); }
      for(int64_t i=n-1;i>0;i--){ int64_t j=(int64_t)(u01()*(i+1)); std::swap(x[i],x[j]); }
      __float128 wahr=ldexpq((__float128)tot,-30); double A=0; for(double v:x) A+=fabs(v); printf("summe_bekannt\tbetrag=%.0e\tn=%lld\tkond=%.1e",amp,(long long)n,A/(double)wahr);
      for(auto&v:sv) printf("\t%s=%.2e",v.name,rel(v.f(n,x.data()),wahr)); printf("\n"); }
    // (a2) schlecht konditioniert ohne exakte Paare: zweite Haelfte = -a(1+delta), Wahrheit __float128 kompensiert
    for(double dl: {1e-4,1e-8,1e-12,1e-15}) for(int64_t n: {25200LL,1260000LL}){ std::vector<double> x(n); for(int64_t i=0;i<n/2;i++){ double a=ldexp(0.5+u01(),(int)(u01()*40)); x[2*i]=a; x[2*i+1]=-a*(1+dl*(0.5+u01())); }
      for(int64_t i=n-1;i>0;i--){ int64_t j=(int64_t)(u01()*(i+1)); std::swap(x[i],x[j]); }
      __float128 wahr=q_sum(n,x.data()); double A=0; for(double v:x) A+=fabs(v); printf("summe_kond\tdelta=%.0e\tn=%lld\tkond=%.1e",dl,(long long)n,A/fabs((double)wahr));
      for(auto&v:sv) printf("\t%s=%.2e",v.name,rel(v.f(n,x.data()),wahr)); printf("\n"); }
    // (b) Finanzreihen: Renditen, Kurse, Auslöschung ±Betrag (anderer Zufall als r1_summe.cpp)
    for(int typ=0;typ<3;typ++) for(int64_t n: {2520LL,25200LL,1260000LL}){ std::vector<double> x(n); double p=100;
      for(int64_t i=0;i<n;i++){ double r=3e-4+1e-2*gauss(); if(typ==0) x[i]=r; else if(typ==1){ p*=exp(r*0.3); x[i]=p; } else x[i]=(i%2?-1:1)*1e8*(1+u01())+r; }
      __float128 qs=q_sum(n,x.data()),qv=q_var(n,x.data()),qm=qs/n; const char*tn[]={"renditen","kurse","ausloeschung"};
      printf("summe\t%s\tn=%lld",tn[typ],(long long)n); for(auto&v:sv) printf("\t%s=%.2e",v.name,rel(v.f(n,x.data()),qs)); printf("\n");
      printf("mittel\t%s\tn=%lld",tn[typ],(long long)n); for(auto&v:mv) printf("\t%s=%.2e",v.name,rel(v.f(n,x.data()),qm)); printf("\n");
      printf("varianz\t%s\tn=%lld",tn[typ],(long long)n); for(auto&v:vv) printf("\t%s=%.2e",v.name,rel(v.f(n,x.data()),qv)); printf("\n"); }
    // (c) konstante Reihe und Mittel in [min,max]
    long tot=0,b_sn=0,b_neu=0,b_reg=0,aus_sn=0,aus_neu=0,aus_reg=0; for(int n=2;n<=3000;n++) for(double c: {0.1,0.07,1.0/3,123.456,7e-4,-0.013,1e15/3}){ std::vector<double> x(n,c); tot++;
      if(m_sn(n,x.data())!=c) b_sn++; if(m_neu(n,x.data())!=c) b_neu++; if(m_regel(n,x.data())!=c) b_reg++; }
    long tot2=0; for(int rep=0;rep<200000;rep++){ int n=2+(int)(u01()*40); double base=(u01()<0.5?100:0.01)*(1+u01()); std::vector<double> x(n); double lo=INFINITY,hi=-INFINITY; for(int i=0;i<n;i++){ x[i]=base+ (u01()<0.7?0:1)*base*2.2e-16*(double)(int)(u01()*4); lo=std::min(lo,x[i]); hi=std::max(hi,x[i]); } tot2++;
      double a=m_sn(n,x.data()),b=m_neu(n,x.data()),c=m_regel(n,x.data()); if(a<lo||a>hi) aus_sn++; if(b<lo||b>hi) aus_neu++; if(c<lo||c>hi) aus_reg++; }
    printf("konstant\tfaelle=%ld\tungleich_c_S_durch_n=%ld\tregel=%ld\tneu=%ld\n",tot,b_sn,b_reg,b_neu);
    printf("mittel_in_min_max\tfaelle=%ld\tausserhalb_S_durch_n=%ld\tregel=%ld\tneu=%ld\n",tot2,aus_sn,aus_reg,aus_neu);
    // (d) Sonderwerte
    { double a[5]={1,INFINITY,2,3,4},b[5]={1,INFINITY,-INFINITY,3,4},c[5]={1,NAN,2,3,4},d[4]={1.7e308,1.7e308,-1.7e308,1e300}; printf("sonder\tinf=%g/%g\tinf-inf=%g/%g\tnan=%g/%g\tueberlauf_mittel=%g/%g\n",s_sum2b<4>(5,a),s_regel(5,a),s_sum2b<4>(5,b),s_regel(5,b),s_sum2b<4>(5,c),s_regel(5,c),m_neu(4,d),m_regel(4,d)); }
  } else {
    for(int64_t n: {2520LL,25200LL,1260000LL}){ std::vector<double> x(n); for(int64_t i=0;i<n;i++) x[i]=3e-4+1e-2*gauss();
      printf("zeit_us\tsumme\tn=%lld",(long long)n); for(auto&v:sv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n");
      printf("zeit_us\tmittel\tn=%lld",(long long)n); for(auto&v:mv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n");
      printf("zeit_us\tvarianz\tn=%lld",(long long)n); for(auto&v:vv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n"); } }
  return 0; }
