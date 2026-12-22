# 临时资源1系列。只裁切、去底并打包生图产物，从项目根目录运行。
from pathlib import Path
from PIL import Image, ImageOps
from scipy import ndimage as nd
import numpy as np
src=Path('build/art'); dest=Path('data/ui/series1');dest.mkdir(exist_ok=True)
def read(name):return Image.open(src/(name+'.png')).convert('RGB')
def save(a,key):a.save(dest/(key+'.webp'),quality=94,method=6)
for key in ['title','shop','hall']:
 a=read(('review20-' if key=='hall' else 's1-')+key)
 if key=='shop':a=a.crop((0,0,1920,1000))
 save(ImageOps.fit(a,(1920,1080)),key)
for n in ['land','rooms','regions','terrain']:save(read('s1-'+n),n)
# 去品红底并按连通区域拆分，避免相邻法杖或披风进入角色裁切框。
pieces=Image.new('RGBA',(240*13,216)); faces=Image.new('RGBA',(256*13,256))
heads=[(87,131,109),(245,148,115),(400,155,111),(550,129,119),(707,148,111),(109,72,85),(291,80,89),(481,70,99),(702,83,96),(97,256,102),(331,290,111),(508,297,93),(701,253,110)]
for n,ids in [('heroes',[3,2,5,1,4]),('enemies',[2,4,1,3,8,11,10,7])]:
 a=read('s1-'+n);x=np.asarray(a).astype(float);r,g,b=x.transpose(2,0,1);m=~((r>157)&(b>150)&(g<90)&(r-g>99)&(b-g>99));f,_=nd.label(m)
 edge=nd.binary_dilation(~m)&m
 for k in (0,2):x[:,:,k][edge]=np.minimum(x[:,:,k][edge],g[edge]*1.3+26)
 for j,v in enumerate(ids):
  i=j+(5 if n=='enemies' else 0);im=Image.fromarray(x.astype('uint8'));im.putalpha(Image.fromarray(((f==v)*255).astype('uint8')))
  cx,cy,h=[q*2.56 for q in heads[i]];faces.paste(im.crop((cx-h/2,cy-h/2,cx+h/2,cy+h/2)).resize((256,256),Image.Resampling.LANCZOS),(i*256,0))
  im=im.crop(im.getbbox());im.thumbnail((234,184 if i not in (5,6,8,11) else 162),Image.Resampling.LANCZOS)
  pieces.paste(im,(i*240+(240-im.width)//2,192-im.height))
for im,name in [(faces,'faces'),(pieces,'units')]:
 im.save(dest/(name+'.png'));im.thumbnail((1480,170));im.save(src/'check'/(name+'.png'))
items=Image.new('RGBA',(9*160,160))
for i in range(10):
 if i==9:a=read('guild-badge-test')
 else:
  a=read('review20-items');x=i%3*512;y=i//3*512;a=a.crop((x,y,x+512,y+512))
 rgb=np.array(a,dtype=float);c=np.linalg.norm(rgb-np.median(rgb[:20,:20],axis=(0,1)),axis=2)
 mask=c>24;f,n=nd.label(mask);idx=np.bincount(f.ravel())[1:].argmax()+1;mask=f==idx
 a.putalpha(Image.fromarray((mask*255).astype('uint8')));a=a.crop(a.getbbox());a.thumbnail((152,152) if i<9 else (256,256),Image.Resampling.LANCZOS)
 if i==9:a.save(dest/'badge.png')
 else:items.paste(a,(i*160+(160-a.width)//2,(160-a.height)//2))
items.save(dest/'items.png')
