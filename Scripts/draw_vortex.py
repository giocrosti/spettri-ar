"""Il vortice degli ingressi: due spirali grigie che il gioco colora e fa girare.

python Scripts/draw_vortex.py Resources/StoreArt anteprima.png
"""
import numpy as np, sys
from PIL import Image, ImageFilter
N=512; S=2
n=N*S
y,x=np.mgrid[0:n,0:n]; x=(x+.5)/n*2-1; y=(y+.5)/n*2-1
r=np.hypot(x,y); a=np.arctan2(y,x)
rng=np.random.default_rng(7)
def swirl(arms,twist,sharp,seed):
    rng=np.random.default_rng(seed); out=np.zeros_like(r)
    # Somma di bracci di frequenze intere: gira senza giunte.
    lr=np.log(r+.05)
    for k,amp in [(arms,1),(arms*2+1,.55),(arms*3+2,.38),(arms*5+1,.22)]:
        p=rng.uniform(0,6.28); w=twist*k/arms
        out+=amp*np.cos(k*a+w*lr*arms/arms+p+.5*np.sin(3*lr+p))
    out/=2.15; out=np.clip(.5+.5*out,0,1)**sharp
    return out
def fade(lo,hi,v): t=np.clip((v-lo)/(hi-lo),0,1); return t*t*(3-2*t)
rim=1-fade(.62,.985,r); eye=fade(.05,.42,r)
base=swirl(3,7.5,2.6,3)*rim*eye
base=np.clip(base*1.25+.10*rim*eye,0,1)
wisp=swirl(2,9.5,6.0,11)*(1-fade(.45,.9,r))*fade(.06,.30,r)
def img(v): return Image.fromarray((np.clip(v,0,1)*255).astype('uint8')).resize((N,N),Image.LANCZOS)
out=sys.argv[1]
b=img(base); w=img(wisp)
b.convert('RGB').save(out+'/vortex.png',optimize=True)
Image.merge('RGBA',[Image.new('L',(N,N),255)]*3+[w]).save(out+'/vortex_wisp.png',optimize=True)
# Anteprima: porte e finestra nei sei colori
hues=[(.8,.04,.05),(.58,.16,.95),(.16,.85,.42),(1,.42,.06),(.35,.75,1),(.93,.9,.82)]
sheet=Image.new('RGB',(1500,620),(120,112,100))
def panel(W,H,h,t):
    v=np.asarray(b.rotate(t).resize((W,H)),float)/255; u=np.asarray(w.rotate(t*1.7).resize((W,H)),float)/255
    c=np.array(h); c1=np.minimum(c*1.05+.02,1); c2=np.minimum(c*.6+.4,1)
    im=v[...,None]*c1; im=im*(1-u[...,None]*.6)+c2*u[...,None]*.6
    return Image.fromarray((np.clip(im,0,1)*255).astype('uint8'))
for i,h in enumerate(hues):
    p=panel(180,410,h,-20*i); X=20+i*205
    sheet.paste(tuple(int(q*255) for q in h),(X-5,45,X+185,460)); sheet.paste(p,(X,50))
p=panel(210,190,hues[0],-50); sheet.paste((204,10,13),(1265,45,1485,245)); sheet.paste(p,(1270,50))
sheet.save(sys.argv[2])
