import sys,json,numpy as np
S=sys.argv[1]; src=open(S+'/lab/final.py').read(); exec(src[src.index('def load'):src.index('X,v,q=load')])
def sets(p): d=np.load(p); n=[s.split('-') for s in d['n']]; return d['x'],np.array([a[2] for a in n]),np.array([a[3] for a in n]),np.array([a[0] for a in n])
LOW=['up720','up720bic','up720sharp','up720bil','up720noise','up576','up480']; HI=['up1080bic','up1080bil','up1080noise','up1080sharp','up1440']
X,v,q,s=sets(S+'/low.npz'); ok=~np.isnan(X).any(1); use=ok&np.isin(v,LOW+HI)
def pick(w): return use&w
def ev(t,M,X,v,q,ok,lims=(0,.3),k=6):
    z=X@M[0]+M[1]; rng=np.random.default_rng(4)
    for vv in LOW+HI:
        o=[]
        for qq in ('20','27'):
            i=np.where(ok&(v==vv)&(q==qq))[0]
            if len(i)<k: continue
            m=np.array([z[rng.choice(i,k,replace=False)].mean() for _ in range(3000)])
            o.append('q%s frame>0 %3.0f%% channel '%(qq,100*(z[i]>0).mean())+'/'.join('%.1f'%(100*(m>l).mean()) for l in lims))
        print(t,'%-12s'%vv,' | '.join(o))
if sys.argv[2]=='cv':
    for a,b in (('A','B'),('B','A')): ev(a+'->'+b,fit(X[use&(s==a)],np.isin(v[use&(s==a)],LOW).astype(float)),X,v,q,ok&(s==b))
else:
    M=fit(X[use],np.isin(v[use],LOW).astype(float)); json.dump([list(M[0]),M[1]],open(S+'/lowmodel.json','w'))
    X,v,q,s=sets(S+'/lowC.npz'); ev('third set',M,X,v,q,~np.isnan(X).any(1),(float(sys.argv[3]),))
