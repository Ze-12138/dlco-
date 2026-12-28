"""HSV2. Each 720p frame is independent. Integer reference for the RTL."""
from pathlib import Path
import numpy as np,cv2
from scipy.spatial import cKDTree
root=Path(__file__).resolve().parents[1]
rom=root/'src/home/rom'
N=1280*720
PAGE=84*512
YLEN=36864
LEVELS=np.array([16,25,40,64,102,162,258,412],dtype='f')
zz=np.array(sorted(range(64),key=lambda k:(k//8+k%8,k//8 if (k//8+k%8)%2 else k%8)))
T=cv2.dct(np.eye(8,dtype='f'),flags=cv2.DCT_ROWS)
basis=(T[:,zz//8].T[:,:,None]*T[:,zz%8].T[:,None,:]).reshape(64,64)
lut=np.rint(basis*1024).astype('i')
lut[0,:]=1024
def store_tables(pal):
    for name,table,bits in [('cosines',lut,12),('chroma',pal,10)]:
        with (rom/(name+'.mem')).open('w') as f:
            for row in table:
                f.write(''.join(format(int(c)&((1<<bits)-1),f'0{bits}b') for c in row[::-1])+'\n')
def palette():
    return np.array([[((int(s,2)>>(10*j))+512)%1024-512 for j in range(3)] for s in (rom/'chroma.mem').read_text().split()],dtype='i')
def components(rgb):
    thumb=cv2.resize(rgb,(80,45),interpolation=cv2.INTER_AREA).astype('i')
    return thumb-((thumb@np.array([77,150,29],dtype='i')+128)>>8)[:,:,None]
def train(path):
    cap=cv2.VideoCapture(str(path))
    a=[]
    for j in range(1081):
        if not cap.grab():break
        if j%17==0:
            a.append(components(cap.retrieve()[1][:,:,::-1]))
    cap.release()
    a=np.vstack(a).reshape(-1,3).astype('f')
    # A fixed seed and weighted histogram keep builds repeatable.
    v,counts=np.unique(a,axis=0,return_counts=True)
    rng=np.random.default_rng(722)
    centers=v[rng.choice(len(v),256,replace=False,p=np.sqrt(counts)/np.sqrt(counts).sum())]
    for _ in range(15):
        idx=cKDTree(centers).query(v)[1]
        mass=np.bincount(idx,weights=counts,minlength=256)
        for k in range(3):
            centers[:,k]=np.bincount(idx,weights=v[:,k]*counts,minlength=256)/np.maximum(mass,1)
    return np.rint(centers).astype('i')
def encode(rgb,tree):
    c=tree.query(components(rgb).reshape(-1,3))[1].astype('u1').tobytes()
    cm=np.frombuffer(c,'u1').reshape(45,80)
    c=b''.join(cm[row::2,col::2].tobytes().ljust(1024,b'\0') for row in range(2) for col in range(2))
    g=cv2.cvtColor(rgb,cv2.COLOR_RGB2GRAY)
    a=g.reshape(90,8,160,8).transpose(0,2,1,3).reshape(-1,8,8).astype('f')
    z=(T.T@a@T).reshape(-1,64)[:,zz]
    dc=np.clip(np.rint(z[:,0]/16),0,127).astype('u1')
    z[:,0]=0
    # Rank AC energy. Long runs require a second byte; allow cheap
    # low-frequency edges first, then reclaim any remaining space.
    b,k=np.nonzero(np.abs(z)>=12)
    val=z[b,k]
    strength=np.abs(val)*np.where(k<=7,1,.83)
    def select(limit):
        use=np.sort(np.argpartition(-strength,limit-1)[:limit]) if limit<len(b) else np.arange(len(b))
        bi,ki=b[use],k[use]
        run=ki-np.where(bi==np.roll(bi,1),np.roll(ki,1),0)-1
        if len(run):run[0]=ki[0]-1
        return use,bi,ki,run,len(use)+np.count_nonzero(run>=7)
    free=YLEN-len(dc)
    n=min(free,len(b))
    for it in range(5):
        use,bi,ki,run,sz=select(n)
        if sz<=free and (free-sz<60 or n==len(b)):break
        n=min(len(b),int(n*free/max(sz,1))-(16 if sz>free else 0))
    # Bound work per scan band. No data-dependent overflow or truncation.
    cost=1+(run>=7).astype('i')
    groups=bi//160
    prefix=np.cumsum(cost)
    before=np.r_[0,np.cumsum(np.bincount(groups,weights=cost,minlength=90))]
    mask=(prefix<=free)&(prefix-before[groups]<=1150)
    bi,ki,run=bi[mask],ki[mask],run[mask]
    v=val[use[mask]]
    cont=np.r_[bi[1:]==bi[:-1],False][:len(bi)]
    esc=run>=7
    grade=np.searchsorted((LEVELS[1:]+LEVELS[:-1])*.5,np.abs(v))
    symbols=((cont.astype('i')<<7)|(np.minimum(run,7)<<4)|((v<0).astype('i')<<3)|grade)
    dc[bi]|=128
    off=np.cumsum(1+np.bincount(bi,weights=1+esc.astype('i'),minlength=14400).astype('i'))
    start=np.r_[0,off[:-1]]
    idx=bi+1+np.arange(len(bi))+np.cumsum(esc)-esc
    stream=np.zeros(YLEN,dtype='u1')
    stream[start]=dc
    stream[idx]=symbols
    stream[idx[esc]+1]=ki[esc]
    return stream.tobytes()+c.ljust(4096,b'\0')
def parse(buf):
    p=0;b=0
    z=np.zeros((14400,64),'i')
    for b in range(len(z)):
        sym=buf[p];p+=1
        z[b,0]=(sym&127)*2
        k=0
        while sym&128:
            sym=buf[p];p+=1
            gap=(sym>>4)&7
            if gap==7:k=buf[p];p+=1
            else:k+=gap+1
            z[b,k]=int(LEVELS[sym&7])*(-1 if sym&8 else 1)
    return z
def reconstruct(buf,pal):
    z=parse(buf)
    y=np.clip(np.floor((z.astype('f')@lut.astype('f')+512)/1024),0,255).reshape(90,160,8,8).transpose(0,2,1,3).reshape(720,1280).astype('i')
    cm=np.empty((45,80),'u1')
    for k in range(4):
        part=cm[k//2::2,k%2::2]
        part[:]=np.frombuffer(buf,'u1',count=part.size,offset=YLEN+1024*k).reshape(part.shape)
    uv=pal[cm]
    ix=np.clip(np.arange(1280)-8,0,79*16)
    iy=np.clip(np.arange(720)-8,0,44*16)
    h=uv[:,ix//16]*(16-ix%16)[None,:,None]+uv[:,np.minimum(79,ix//16+1)]*(ix%16)[None,:,None]
    o=h[iy//16]*(16-iy%16)[:,None,None]+h[np.minimum(44,iy//16+1)]*(iy%16)[:,None,None]
    return np.clip(y[:,:,None]+((o+128)>>8),0,255).astype('u1')
def vga(rgb):
    # Ordered RGB444, 4x4 threshold map.
    d=np.tile(np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]],dtype='i'),(180,320))
    return np.minimum(15,(rgb.astype('i')*15+8+(d[:,:,None]<<4))>>8).astype('u1')*17
