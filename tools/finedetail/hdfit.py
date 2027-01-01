import sys,numpy as np
d=np.load(sys.argv[1]); n=[s.split('-') for s in d['n']]; X=d['x']; s=np.array([a[0] for a in n]); ph=np.array([a[0]+a[1] for a in n]); v=np.array([a[2] for a in n]); q=np.array([a[3] for a in n])
fake=np.array([x.startswith('up') for x in v]); use=v!='up900'; ok=~np.isnan(X).any(1)
print('frames',len(X),'no texture',(~ok).sum())
def fit(X,y,lam=3.):
    m,sd=X.mean(0),X.std(0)+1e-6; Z=np.c_[(X-m)/sd,np.ones(len(X))]; w=np.zeros(Z.shape[1]); R=np.eye(len(w))*lam; R[-1,-1]=0
    sw=np.where(y,.5/y.mean(),.5/(1-y.mean()))
    for _ in range(40):
        p=1/(1+np.exp(-Z@w)); g=Z.T@(sw*(p-y))+R@w; Hh=(Z*(sw*p*(1-p))[:,None]).T@Z+R; w-=np.linalg.solve(Hh,g)
    return lambda T: np.c_[(T-m)/sd,np.ones(len(T))]@w
def show(t,tr,te):
    f=fit(X[tr],fake[tr].astype(float)); z=f(X[te]); y=fake[te]
    print(t,'frame accuracy %.1f%% (real right %.1f%%, fake right %.1f%%)'%(50*((z<0)[~y].mean()+(z>0)[y].mean()),100*(z<0)[~y].mean(),100*(z>0)[y].mean()))
    for vv in sorted(set(v)):
        k=(v[te]==vv); 
        if k.any(): print('   %-10s called stretched q20 %3.0f%% q27 %3.0f%%'%(vv,100*(z[k&(q[te]=='20')]>0).mean(),100*(z[k&(q[te]=='27')]>0).mean()))
    return z
A=ok&use&(s=='A'); Bb=ok&(s=='B')
show('train A, test B',A,Bb); show('train B, test A',ok&use&(s=='B'),ok&(s=='A'))
# a way of stretching it never saw
for hold in ('up720sharp','up720noise','up720bil','up720int','real1440'):
    f=fit(X[A&(v!=hold)],fake[A&(v!=hold)].astype(float)); z=f(X[Bb&(v==hold)]); print('never saw',hold,'-> called stretched %.0f%%'%(100*(z>0).mean()))
