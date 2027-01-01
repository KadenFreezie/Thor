import sys,glob,os,numpy as np
from multiprocessing import Pool
N=128; win=np.hanning(N).astype('f4')
def one(f):
    a=np.fromfile(f,'u1')
    if a.size!=1920*1080: return None
    a=a.reshape(1080,1920).astype('f4'); c=[]
    for b in (a,a.T):
        t=np.lib.stride_tricks.sliding_window_view(b,(N,N))[::128,::128,::2].reshape(-1,N//2,N)
        u=(t-t.mean(2,keepdims=True))*win; p=(np.abs(np.fft.rfft(u,axis=2))**2).mean(1)/(win**2).sum()
        L=lambda x,y:np.log10(p[:,x:y].mean(1)+1e-3); h=L(20,29); c+=list((h-L(35,44))[h>1])
    r=0 if len(c)<16 else 1 if np.percentile(c,25)<.85 else -1 if np.percentile(c,10)>.95 else 0
    return os.path.basename(f)[:-2],len(c),r
if __name__=='__main__':
    with Pool(4) as P: R=[x for x in P.imap_unordered(one,[f for d in sys.argv[2:] for f in glob.glob(d+'/*.y')],16) if x]
    np.savez(sys.argv[1],n=[x[0] for x in R],c=[x[1] for x in R],r=[x[2] for x in R]); print(len(R))
