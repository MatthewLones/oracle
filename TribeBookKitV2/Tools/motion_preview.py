"""Offline motion illustration from actual GLB and shared Swift pose formulas.
The panel is a Pillow stand-in for SwiftUI; this is not an iOS recording."""
from preview import render,A
from PIL import Image,ImageDraw,ImageFont
import numpy as np
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
W,H=420,710
FONT='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'; SERIF='/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf'
def f(pt,serif=False): return ImageFont.truetype(SERIF if serif else FONT,pt)
def smooth(x): x=max(0,min(1,x)); return x*x*(3-2*x)
def frame(p):
    base=Image.new('RGB',(W,H),(245,236,226)); scene=render(float(p),size=W)
    # Blend the square rendering into a portrait-stage backdrop without a visible border.
    mask=Image.new('L',(W,W),255); ary=np.ones((W,W),float)
    for i in range(36): ary[i,:]*=i/36;ary[-i-1,:]*=i/36;ary[:,i]*=i/36;ary[:,-i-1]*=i/36
    mask=Image.fromarray((ary*255).astype('uint8'))
    base.paste(scene,(0,(H-W)//2),mask);d=ImageDraw.Draw(base)
    d.text((23,32),'Tribe',font=f(24,True),fill=(77,66,54));d.text((24,66),'A LITTLE CLOSER',font=f(10),fill=(122,111,98))
    if p<.2:d.text((W//2,H-45),'Drag to explore · Tap to open',font=f(12),fill=(125,112,99),anchor='mm')
    panel=smooth((p-.22)/.78);x=int(W*(1-panel))
    if x<W:
        card=Image.new('RGB',(W,H),(248,244,237));dr=ImageDraw.Draw(card)
        dr.text((23,38),'‹  Back',font=f(15),fill=(106,94,82));dr.line((24,78,W-24,78),fill=(223,214,202))
        photo=Image.open(A/'sample_portrait.jpg').convert('RGB').resize((82,82));m=Image.new('L',(82,82),0);ImageDraw.Draw(m).ellipse((0,0,81,81),fill=255);card.paste(photo,(24,110),m)
        dr.text((24,213),'Olivia',font=f(43,True),fill=(66,58,48));dr.text((24,270),'A LITTLE ABOUT ME',font=f(11),fill=(130,116,100));dr.line((24,301,W-24,301),fill=(223,214,202))
        for i,line in enumerate(['Curious by nature. Happiest outdoors,','with good company and nowhere','in particular to be.']):dr.text((24,326+i*26),line,font=f(15),fill=(89,79,69))
        dr.text((24,435),'Favourite things',font=f(23,True),fill=(66,58,48));dr.text((24,478),'Good coffee, long walks and',font=f(15),fill=(89,79,69));dr.text((24,504),'conversations that go on a little',font=f(15),fill=(89,79,69));dr.text((24,530),'longer than expected.',font=f(15),fill=(89,79,69))
        base.paste(card,(x,0))
    return base
if __name__=='__main__':
    ps=[smooth(i/14) for i in range(15)]
    with ProcessPoolExecutor(max_workers=4) as ex: frames=list(ex.map(frame,ps))
    frames[0].save(A/'motion_preview.gif',save_all=True,append_images=frames[1:]+frames[-2::-1],duration=[800]+[41]*13+[1250]+[33]*13+[650],loop=0,disposal=2,optimize=True)
    frames[6].save(A/'preview_transition.png')
