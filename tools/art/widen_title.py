# Carries the title art's sea and sky out round it (assets/isles/board/title_wide.webp), so the
# home page can show its island in the right half of a wide screen. Run from the repo root.
import numpy as np
from PIL import Image, ImageFilter
src=Image.open('assets/isles/board/title.webp').convert('RGB')
im=np.asarray(src).astype(np.float32)
H,W,_=im.shape
HOR=368
L,R,T,B=1800,300,400,600
def gblur(a,r): return np.asarray(Image.fromarray(np.clip(a,0,255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))).astype(np.float32)
detail=im-gblur(im,30)
def sm(a,k):
    w=np.ones(k)/k
    return np.stack([np.convolve(np.pad(a[:,c],(k//2,k-1-k//2),mode='edge'),w,'valid') for c in range(3)],1)
deep=np.array([12,16,24],np.float32)
# per-row base: sky rows from the whole row (no island up there), sea rows from the clean left columns
base=np.median(im[:,0:200],axis=1)
base[:HOR]=np.median(im[:HOR],axis=1)
base=sm(base,7)
base[HOR-3:HOR+3]=np.median(im[HOR-3:HOR+3,0:200],axis=1)
left=np.repeat(base[:,None,:],L,axis=1)
ld=np.pad(detail[:,0:240],((0,0),(L,0),(0,0)),'symmetric')[:,:L]
left[HOR:]+=ld[HOR:]
# blend the picture's left 360 columns into the plain sky (sea already matches)
X=360
w=np.linspace(0,1,X)[None,:,None]
img=im.copy()
plain=base[:,None,:]+0*img[:,:X]
img[:HOR,:X]=img[:HOR,:X]*w[:, :, :]+plain[:HOR]*(1-w)
row=np.concatenate([left,img],axis=1)
# right
rb=np.median(im[:,1900:],axis=1); rb[:HOR]=np.median(im[:HOR,1500:],axis=1); rb=sm(rb,7)
right=np.repeat(rb[:,None,:],R,axis=1)
rd=np.pad(detail[:,1700:],((0,0),(0,R),(0,0)),'symmetric')[:,-R:]
right[HOR:]+=rd[HOR:]
# the moonlit water dims gently out to the right
right[HOR:]=right[HOR:]*np.linspace(1,0.8,R)[None,:,None]+deep*np.linspace(0,0.2,R)[None,:,None]
row=np.concatenate([row,right],axis=1)
row[:HOR,-R-200:]=row[:HOR,-R-200:]*np.linspace(1,0,R+200)[None,:,None]+np.repeat(rb[:HOR,None,:],R+200,axis=1)*np.linspace(0,1,R+200)[None,:,None]
WW=row.shape[1]
# top: the sky's top colour, darkening upward; the picture's top 220 rows melt into it
topc=row[0:30].mean(axis=(0,1))
k=np.linspace(0,1,220)[:,None,None]
row[:220]=row[:220]*k+topc*(1-k)
t=np.linspace(1,0,T)[:,None,None]
top=np.broadcast_to(topc*(1-0.5*t)+deep*0.5*t,(T,WW,3)).copy()
# bottom: the last rows, blurred hard (the moon path carries on), with wave detail from clean sea, stretched (nearer, bigger)
bb=gblur(row[H-80:],120).mean(axis=0)
cleand=np.concatenate([np.pad(detail[H-200:,0:240],((0,0),(0,WW-240),(0,0)),'symmetric')],axis=1)[::-1]
cleand=np.asarray(Image.fromarray(np.clip(cleand+128,0,255).astype(np.uint8)).resize((WW,B),Image.BICUBIC)).astype(np.float32)-128
b=np.linspace(0,1,B)[:,None,None]
bot=bb[None]*(1-0.45*b)+deep*0.45*b+cleand*(1-0.3*b)
# the picture's last 160 rows ease into the extension's base (keeping their wave detail)
k=np.linspace(0,1,340)[:,None,None]
rowd=row[H-340:]-gblur(row[H-340:],30)
row[H-340:]=row[H-340:]*(1-k)+(bb[None]+rowd*0.8)*k
bot=bb[None]*(1-0.45*b)+deep*0.45*b+cleand*(1-0.3*b)
# ease the seam: the last 40 rows of the picture fade toward the extension's first row
full=np.concatenate([top,row,bot],axis=0)
# soften the seam under the picture: a soft vertical blur that peaks on it
S=T+H
band=full[S-150:S+150].copy()
soft=np.asarray(Image.fromarray(np.clip(band,0,255).astype(np.uint8)).filter(ImageFilter.BoxBlur(22))).astype(np.float32)
bump=np.exp(-((np.arange(300)-150)/55.0)**2)[:,None,None]
full[S-150:S+150]=band*(1-bump)+soft*bump
out=Image.fromarray(np.clip(full,0,255).astype(np.uint8))
out.save('assets/isles/board/title_wide.webp',quality=82,method=6)
out.resize((WW//3,full.shape[0]//3)).save('/tmp/tileref/wide_prev.png')
