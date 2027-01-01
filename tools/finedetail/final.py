import sys,json,numpy as np
S=sys.argv[1]
def load(p):
    d=np.load(p); n=[s.split('-') for s in d['n']]; return d['x'],np.array([a[2] for a in n]),np.array([a[3] for a in n])
def fit(X,y,lam=3.):
    m,sd=X.mean(0),X.std(0)+1e-6; Z=np.c_[(X-m)/sd,np.ones(len(X))]; w=np.zeros(Z.shape[1]); R=np.eye(len(w))*lam; R[-1,-1]=0
    sw=np.where(y,.5/y.mean(),.5/(1-y.mean()))
    for _ in range(40):
        p=1/(1+np.exp(-Z@w)); w-=np.linalg.solve((Z*(sw*p*(1-p))[:,None]).T@Z+R,Z.T@(sw*(p-y))+R@w)
    a=w[:-1]/sd; return a,w[-1]-(a*m).sum()
X,v,q=load(S+'/hd.npz'); ok=~np.isnan(X).any(1)
fake=np.array([x.startswith('up') for x in v]); sdv=np.isin(v,['up576','up480'])
tr=ok&(v!='up900'); H=fit(X[tr],fake[tr].astype(float)); D=fit(X[ok],sdv[ok].astype(float))
json.dump({'hd':[list(H[0]),H[1]],'sd':[list(D[0]),D[1]]},open(S+'/model.json','w'))
# the rule, fixed before the third set was looked at
def verdict(h,s,looks):
    nh=0; sh=ss=0.
    t=0; first=None
    for i in looks:
        t+=15 if i[0]<8 else 30 if i[0]<20 else 60
        j=i[1]
        if np.isnan(h[j]): continue
        first=t if first is None else first; nh+=1; sh+=h[j]; ss+=s[j]
        if nh>=12 and t-first>=240 and sh/nh>0.3: return 'sd' if ss/nh>0.3 else '720'
        if nh>=12 and sh/nh<-0.3: return 'real'
    return 'open'
if len(sys.argv)>2:
    X,v,q=load(sys.argv[2]); ok=~np.isnan(X).any(1); h=np.where(ok,X@H[0]+H[1],np.nan); s=np.where(ok,X@D[0]+D[1],np.nan)
    rng=np.random.default_rng(5); tot={'real':[], 'up':[]}
    print('photos',len(set(a.split('-')[1] for a in np.load(sys.argv[2])['n'])))
    for vv in sorted(set(v),key=lambda x:(x.startswith('up'),x)):
        for qq in ('20','27'):
            idx=np.where((v==vv)&(q==qq))[0]; g=h[idx]; g=g[~np.isnan(g)]
            r=[verdict(h,s,list(enumerate(rng.choice(idx,min(40,len(idx)),replace=False)))) for _ in range(1000)]
            c={k:100*r.count(k)/len(r) for k in ('real','720','sd','open')}
            print('%-11s q%s single frame called stretched %3.0f%% | channel: real %5.1f  from720 %5.1f  fromSD %5.1f  open %5.1f'%(vv,qq,100*(g>0).mean(),*c.values()))
