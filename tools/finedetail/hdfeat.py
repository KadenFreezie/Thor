import sys,glob,os,numpy as np
from multiprocessing import Pool
Y,OUT=sys.argv[1:3]; N=128; win=np.hanning(N).astype('f4'); W,H=1344,640
B=[(a,a+4) for a in range(6,62,4)]
def one(f):
    a=np.fromfile(f,'u1')
    if a.size!=W*H: return None
    a=a.reshape(H,W).astype('f4'); o=[]
    for d in (0,1):
        b=a if d==0 else a.T
        t=np.lib.stride_tricks.sliding_window_view(b,(N,N))[::64,::64,::2].reshape(-1,N//2,N)
        u=(t-t.mean(2,keepdims=True))*win; p=(np.abs(np.fft.rfft(u,axis=2))**2).mean(1)/(win**2).sum()
        l=np.stack([np.log10(p[:,x:min(y,65)].mean(1)+1e-3) for x,y in B],1)
        k=l[:,4]>0.7                                  # texture around a third of the way
        if k.sum()<8: o+= [np.full(len(B)+1,np.nan)]; continue
        m=l[k]; o.append(np.r_[(m-m[:,:3].mean(1,keepdims=True)).mean(0),m[:,:3].mean()])
    return os.path.basename(f)[:-2],np.concatenate(o)
if __name__=='__main__':
    os.environ['OPENBLAS_NUM_THREADS']='1'
    fs=sorted(glob.glob(Y+'/*.y'))
    with Pool(4) as P: r=[x for x in P.imap_unordered(one,fs,16) if x]
    np.savez(OUT,n=np.array([x[0] for x in r]),x=np.array([x[1] for x in r]))
    print(len(fs),len(r))
