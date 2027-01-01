import sys,glob,os,numpy as np
from multiprocessing import Pool
N=128; win=np.hanning(N).astype('f4'); W,H=1920,1080; B=[(a,a+4) for a in range(6,62,4)]
def one(f):
    a=np.fromfile(f,'u1')
    if a.size!=W*H: return None
    a=a.reshape(H,W).astype('f4'); o=[]
    for d in (0,1):
        b=a if d==0 else a.T
        t=np.lib.stride_tricks.sliding_window_view(b,(N,N))[::128,::128,::2].reshape(-1,N//2,N)
        u=(t-t.mean(2,keepdims=True))*win; p=(np.abs(np.fft.rfft(u,axis=2))**2).mean(1)/(win**2).sum()
        l=np.stack([np.log10(p[:,x:y].mean(1)+1e-3) for x,y in B],1); k=l[:,1]>0.7     # texture that even 720p holds
        if k.sum()<8: o.append(np.full(15,np.nan)); continue
        m=l[k]; c=m[:,:2].mean(1,keepdims=True); o.append(np.r_[(m-c).mean(0),c.mean()])
    return os.path.basename(f)[:-2],np.concatenate(o)
if __name__=='__main__':
    fs=[f for d in sys.argv[2:] for f in glob.glob(d+'/*.y')]
    with Pool(4) as P: r=[x for x in P.imap_unordered(one,fs,16) if x]
    np.savez(sys.argv[1],n=np.array([x[0] for x in r]),x=np.array([x[1] for x in r])); print(len(r))
