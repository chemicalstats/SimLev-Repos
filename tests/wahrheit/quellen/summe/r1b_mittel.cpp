// dritter Weg fuer das Mittel: Regel-Summe (S, C getrennt), m0 = (S+C)/n, ein Korrekturschritt am REST DER SUMME
// r = ((S - m0*n) + C)/n mit fehlerfreiem Produkt (Dekker/Veltkamp, ohne FMA), auf [min,max] begrenzt. Kein zweiter Durchgang.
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
#define TWOSUM(s,c,v) { double t_=(s)+(v); double z_=t_-(s); (c)+=((s)-(t_-z_))+((v)-z_); (s)=t_; }
static inline void zweiprod(double a,double b,double*p,double*e){ *p=a*b; double ca=134217729.0*a,ah=ca-(ca-a),al=a-ah, cb=134217729.0*b,bh=cb-(cb-b),bl=b-bh; *e=((ah*bh-*p)+ah*bl+al*bh)+al*bl; }
NI static double m_regel(int64_t n,const double*x){ return slc_mean(n,x); }
NI static double m_neu(int64_t n,const double*x){ const int L=4; double s[L],c[L],lo[L],hi[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;lo[k]=INFINITY;hi[k]=-INFINITY;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++){ double v=x[i+k]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  for(int k=0;i<n;i++,k++){ double v=x[i]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  double S=s[0],C=c[0],a=lo[0],b=hi[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; a=lo[k]<a?lo[k]:a; b=hi[k]>b?hi[k]:b; }
  if(!std::isfinite(S)){ double m=0; for(i=0;i<n;i++) m+=x[i]/(double)n; return m; }
  double m=(S+C)/(double)n; return m<a?a:(m>b?b:m); }
// dritter Weg, eine Bahn (Summe bitgleich zur Regel) und 4 Bahnen
static inline double abschluss(double S,double C,double lo,double hi,int64_t n){ double dn=(double)n,m0=(S+C)/dn,p,e; zweiprod(m0,dn,&p,&e); double r=((S-p)-e)+C; double m=m0+r/dn; if(!std::isfinite(m)) m=m0; return m<lo?lo:(m>hi?hi:m); }
NI static double m_rest1(int64_t n,const double*x){ slc_acc a; slc_acc_init(&a,0.0); double lo=INFINITY,hi=-INFINITY; for(int64_t i=0;i<n;i++){ double v=x[i]; slc_acc_add(&a,v); lo=v<lo?v:lo; hi=v>hi?v:hi; }
  if(!std::isfinite(a.s)){ slc_acc_init(&a,0.0); for(int64_t i=0;i<n;i++) slc_acc_add(&a,x[i]/(double)n); double m=slc_acc_val(&a); return m<lo?lo:(m>hi?hi:m); }
  return abschluss(a.s,a.c,lo,hi,n); }
NI static double m_rest4(int64_t n,const double*x){ const int L=4; double s[L],c[L],lo[L],hi[L]; for(int k=0;k<L;k++){s[k]=0;c[k]=0;lo[k]=INFINITY;hi[k]=-INFINITY;} int64_t i=0;
  for(;i+L<=n;i+=L) for(int k=0;k<L;k++){ double v=x[i+k]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  for(int k=0;i<n;i++,k++){ double v=x[i]; TWOSUM(s[k],c[k],v); lo[k]=v<lo[k]?v:lo[k]; hi[k]=v>hi[k]?v:hi[k]; }
  double S=s[0],C=c[0],a=lo[0],b=hi[0]; for(int k=1;k<L;k++){ TWOSUM(S,C,s[k]); C+=c[k]; a=lo[k]<a?lo[k]:a; b=hi[k]>b?hi[k]:b; }
  if(!std::isfinite(S)){ slc_acc t; slc_acc_init(&t,0.0); for(i=0;i<n;i++) slc_acc_add(&t,x[i]/(double)n); double m=slc_acc_val(&t); return m<a?a:(m>b?b:m); }
  return abschluss(S,C,a,b,n); }
static __float128 q_sum(int64_t n,const double*x){ __float128 s=0,c=0; for(int64_t i=0;i<n;i++){ __float128 v=x[i],t=s+v; c+=(fabsq(s)>=fabsq(v))?((s-t)+v):((v-t)+s); s=t; } return s+c; }
static uint64_t st=0x0F1E2D3C4B5A6978ULL; static double u01(){ st^=st<<13; st^=st>>7; st^=st<<17; return (st>>11)*(1.0/9007199254740992.0); }
static double gauss(){ double u=u01(),v=u01(); if(u<1e-300)u=1e-300; return sqrt(-2*log(u))*cos(6.283185307179586*v); }
static double rel(double v,__float128 q){ return q==0? fabs(v) : (double)fabsq(((__float128)v-q)/q); }
typedef double (*fn)(int64_t,const double*); struct V{const char*name;fn f;}; static V mv[]={{"regel",m_regel},{"neu_blau",m_neu},{"rest_1bahn",m_rest1},{"rest_4bahnen",m_rest4}};
static double zeit_us(fn f,int64_t n,const double*x){ int wd=(int)std::max<int64_t>(1,4000000/n); double t[9]; volatile double sink=0;
  for(int r=0;r<9;r++){ timespec a,b; clock_gettime(CLOCK_MONOTONIC,&a); for(int w=0;w<wd;w++) sink+=f(n,x); clock_gettime(CLOCK_MONOTONIC,&b); t[r]=((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/wd/1e3; }
  std::sort(t,t+9); return t[4]; }
int main(int argc,char**argv){ bool zeit=argc>1&&!strcmp(argv[1],"zeit");
  if(!zeit){
    for(int typ=0;typ<3;typ++) for(int64_t n: {20LL,252LL,2520LL,25200LL}){ int R=n<=252?20000:(n<=2520?4000:600); long f[4]={0,0,0,0},d14=0; double e[4]={0,0,0,0}; std::vector<double> x(n);
      for(int r=0;r<R;r++){ double p=100; for(int64_t i=0;i<n;i++){ double q=3e-4+1e-2*gauss(); p*=exp(q); x[i]= typ==0?q:(typ==1?p:(i%2?-1:1)*1e8*(1+u01())+q); }
        __float128 qm=q_sum(n,x.data())/n; double w[4]; for(int j=0;j<4;j++){ w[j]=mv[j].f(n,x.data()); if((double)qm!=w[j])f[j]++; e[j]=std::max(e[j],rel(w[j],qm)); } if(w[2]!=w[3])d14++; }
      const char*tn[]={"renditen","kurse","ausloeschung_1e8"}; printf("mittel\t%s\tn=%lld\tlaeufe=%d",tn[typ],(long long)n,R); for(int j=0;j<4;j++) printf("\tnicht_korrekt_gerundet_%s=%ld\tmaxfehler=%.2e",mv[j].name,f[j],e[j]); printf("\trest_1bahn!=rest_4bahnen=%ld\n",d14); }
    { long tot=0,b[4]={0,0,0,0}; for(int n=1;n<=3000;n++) for(double c: {0.1,0.07,1.0/3,123.456,7e-4,-0.013,1e15/3,5e-324,1.7e308,2.2250738585072014e-308,1e-310}){ std::vector<double> x(n,c); tot++; for(int j=0;j<4;j++) if(mv[j].f(n,x.data())!=c) b[j]++; }
      printf("konstant\tfaelle=%ld",tot); for(int j=0;j<4;j++) printf("\tungleich_c_%s=%ld",mv[j].name,b[j]); printf("\n"); }
    { long tot=0,aus[4]={0,0,0,0}; for(int rep=0;rep<200000;rep++){ int n=2+(int)(u01()*40); double base=(u01()<0.5?100:0.01)*(1+u01()); std::vector<double> x(n); double lo=INFINITY,hi=-INFINITY; for(int i=0;i<n;i++){ x[i]=base+(u01()<0.7?0:1)*base*2.2e-16*(double)(int)(u01()*4); lo=std::min(lo,x[i]); hi=std::max(hi,x[i]); } tot++;
        for(int j=0;j<4;j++){ double m=mv[j].f(n,x.data()); if(m<lo||m>hi) aus[j]++; } }
      printf("mittel_in_min_max\tfaelle=%ld",tot); for(int j=0;j<4;j++) printf("\tausserhalb_%s=%ld",mv[j].name,aus[j]); printf("\n"); }
    { double f[][5]={{1,NAN,2,3,4},{1,INFINITY,2,3,4},{1,INFINITY,-INFINITY,3,4},{1.7e308,1.7e308,-1.7e308,1e300,1e300},{1e308,-1e308,1e308,-1e308,1e308},{1e300,1e300,1e300,-1e300,2e300}}; const char*nm[]={"nan","inf","inf-inf","ueberlauf","wechsel_1e308","gross_1e300"};
      for(int j=0;j<6;j++){ printf("sonder\t%s",nm[j]); for(int k=0;k<4;k++) printf("\t%s=%g",mv[k].name,mv[k].f(5,f[j])); printf("\n"); } }
  } else { for(int64_t n: {2520LL,25200LL,1260000LL}){ std::vector<double> x(n); for(int64_t i=0;i<n;i++) x[i]=3e-4+1e-2*gauss(); printf("zeit_us\tmittel\tn=%lld",(long long)n); for(auto&v:mv) printf("\t%s=%.2f",v.name,zeit_us(v.f,n,x.data())); printf("\n"); } }
  return 0; }
