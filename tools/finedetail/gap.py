import sys,json,numpy as np
S=sys.argv[1]; src=open(S+'/lab/lowfit.py').read(); exec(src[src.index('src=open'):src.index('X,v,q,s=sets')].replace('import sys,json,numpy as np',''))
def join(*ps):
    o=[sets(p) for p in ps]; nn=[np.load(p)['n'] for p in ps]; return [np.concatenate(x) for x in zip(*o)]+[np.concatenate(nn)]
X,v,q,s,n=join(S+'/low.npz',S+'/realL.npz'); h=np.load(S+'/heldAB.npz'); H=dict(zip(h['n'],zip(h['c'],h['r'])))
c=np.array([H[i][0] for i in n]); ok=~np.isnan(X).any(1); y=np.isin(v,LOW)
def table(t,z,v,q,c,r,ok):
    for vv in sorted(set(v)):
        o=[]
        for qq in ('20','27'):
            i=(v==vv)&(q==qq); u=i&(c<16); w=z[u&ok]
            o.append('q%s blurry %3.0f%% of them score>0 %3.0f%% >.5 %3.0f%% >1 %3.0f%% >2 %3.0f%%'%((qq,100*u.sum()/i.sum())+tuple(100*(w>l).sum()/max(1,u.sum()) for l in (0,.5,1,2))))
        print(t,'%-12s'%vv,' | '.join(o))
for a,b in (('A','B'),('B','A')):
    M=fit(X[ok&(s==a)],y[ok&(s==a)].astype(float)); z=X@M[0]+M[1]; k=s==b; table(a+'->'+b,z[k],v[k],q[k],c[k],None,ok[k])
M=fit(X[ok],y[ok].astype(float)); json.dump([list(M[0]),M[1]],open(S+'/lowmodel2.json','w'))
