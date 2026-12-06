"""Build the articulated asset. Python 3 + numpy, Pillow, trimesh. No Blender needed.
Coordinates: x right, y up, z toward front. Hinge opens around local -Y.
"""
from pathlib import Path
import numpy as np, math, zipfile, struct, json, sys
from PIL import Image, ImageDraw, ImageFont
import trimesh
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals
ROOT=Path(__file__).resolve().parents[1]; A=ROOT/'Assets'; A.mkdir(exist_ok=True)
SAGE=(201,189,172); PAPER=(245,230,206)
W,H=.206,.274; D=.060; R=.025
# Texture covers the complete front face; 1024 pixels high; UV origin lower left.
def font(size):
    for p in ['/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf','/System/Library/Fonts/NewYork.ttf']:
        if Path(p).exists():return ImageFont.truetype(p,size)
    return ImageFont.load_default(size=size)
def normal_image(height):
    dy,dx=np.gradient(height)
    v=np.stack([-dx,dy,np.ones_like(dx)],axis=-1); v/=np.linalg.norm(v,axis=-1,keepdims=True)
    return Image.fromarray(np.clip((v*.5+.5)*255+.5,0,255).astype('uint8'),'RGB')
def face_texture():
    from PIL import ImageOps, ImageFilter
    from scipy.ndimage import gaussian_filter
    w,h=768,1024
    rng=np.random.default_rng(84)
    # Slight pebble grain in height, not a high-contrast photographic texture.
    grain=gaussian_filter(rng.normal(size=(h,w)),1.45)
    grain=grain / grain.std(); grain*=.045
    broad=gaussian_filter(rng.normal(size=(h,w)),6); broad=broad/broad.std()*.055
    grain+=broad
    normal_image(grain).save(A/'leather_normal.png')
    x,y,r=w//2,int(h*.355),w*.224
    Y,X=np.mgrid[:h,:w]; dist=np.hypot(X-x,Y-y)
    # The model has a real recessed rim. The texture supplies the photo only.
    tex=np.clip(np.array(SAGE)[None,None,:]+grain[...,None]*2,0,255).astype('uint8')
    im=Image.fromarray(tex,'RGB'); dr=ImageDraw.Draw(im)
    # Inset floor radius matches the generated mesh floor; texture edge is slightly inside it.
    rr=int(r-12); photo=ImageOps.fit(Image.open(A/'sample_portrait.jpg').convert('RGB'),(rr*2,rr*2))
    mask=Image.new('L',photo.size);ImageDraw.Draw(mask).ellipse((0,0,photo.width-1,photo.height-1),fill=255)
    im.paste(photo,(x-rr,y-rr),mask)
    title=Image.new('L',(w,h),0); ImageDraw.Draw(title).text((x,int(h*.635)),'Olivia',font=font(85),fill=255,anchor='mm')
    # A shallow pressed impression; slope, not a fixed light direction.
    stamp=gaussian_filter(np.asarray(title,dtype=float)/255,1.65)
    grain*=np.clip((dist-r+5)/4,0,1)
    normal_image(grain-3.0*stamp).save(A/'cover_normal.png')
    # Darken the bottom of the press only a little, leaving lighting to the normal map.
    im=Image.fromarray(np.clip(np.asarray(im,dtype=float)*(1-.14*stamp[...,None]),0,255).astype('uint8'),'RGB')
    im.save(A/'cover_example.png'); return im
FACE=face_texture()
# Page surface uses a fine alternating stripe texture; caps are cream.
PAGES=Image.new('RGB',(64,256),PAPER); d=ImageDraw.Draw(PAGES)
for y in range(14,256,25):d.line((0,y,63,y),fill=(219,203,179),width=2)
PAGES.save(A/'page_edges.png')
# Rounded rectangle ring loft. Side and cap triangles, shared normal vertices.
def rr(w,h,r,n=16):
    out=[]
    for cx,cy,start in [(w/2-r,h/2-r,0),(-w/2+r,h/2-r,90),(-w/2+r,-h/2+r,180),(w/2-r,-h/2+r,270)]:
        # start 0 at right/top corner, CCW around rectangle
        for a in np.linspace(start,start+90,n):
            t=math.radians(a);out.append((cx+r*math.cos(t),cy+r*math.sin(t)))
    return np.array(out)
def loft(w,h,z0,z1,r,bevel,center=(0,0),uvmode='face',recess=False):
    b=min(bevel,(z1-z0)*.49,r*.9)
    rings=[]
    # quarter-round bevel from inset flat face to vertical wall
    for a in np.linspace(0,math.pi/2,7):
        inset=b*(1-math.sin(a)); z=z0+b*(1-math.cos(a))
        rings.append((inset,z))
    for a in np.linspace(math.pi/2,0,7):
        inset=b*(1-math.sin(a)); z=z1-b*(1-math.cos(a))
        rings.append((inset,z))
    v=[];uv=[];f=[]; normals=[]; N=64
    dirs=np.array([(math.cos(math.radians(t)),math.sin(math.radians(t))) for start in (0,90,180,270) for t in np.linspace(start,start+90,16)])
    angles=list(np.linspace(0,math.pi/2,7))+list(np.linspace(math.pi/2,0,7))
    for j,(inset,z) in enumerate(rings):
        p=rr(w-2*inset,h-2*inset,r-inset)+np.array(center)
        for i,(x,y) in enumerate(p):
            v.append((x,y,z))
            a=angles[j]; normals.append((dirs[i,0]*math.sin(a),dirs[i,1]*math.sin(a),(-1 if j<7 else 1)*math.cos(a)))
            uv.append(((x-center[0])/w+.5,(y-center[1])/h+.5) if uvmode=='face' else (.5,(z-z0)/(z1-z0)))
    for j in range(len(rings)-1):
        for i in range(N):
            k=(i+1)%N; a=j*N+i; b0=j*N+k; c=(j+1)*N+k; dd=(j+1)*N+i
            f.extend([(a,b0,c),(a,c,dd)])
    for j,top in [(0,False),(len(rings)-1,True)]:
        if top and recess:
            # Real sculpted cup: annulus on the front face, smoothly sloping to an inset floor.
            cc=np.array([center[0],center[1]+H*(.5-.355)])
            outer=np.asarray(v[j*N:(j+1)*N])[:,:2]
            outer_angles=np.unwrap(np.arctan2((outer-cc)[:,1],(outer-cc)[:,0])); startangle=outer_angles[0]
            M=96; angles2=startangle+np.arange(M)*2*np.pi/M; direction=np.stack([np.cos(angles2),np.sin(angles2)],axis=1)
            radius=W*.224; last=j*N; prev_angles=outer_angles; prev_n=N
            for rad,depth,slope in [(radius+.003,0,0),(radius+.0012,.00025,.32),(radius-.0006,.00135,.70),(radius-.0021,.0021,.35),(radius-.0030,.00225,0)]:
                start=len(v)
                for d in direction:
                    xy=cc+d*rad; v.append((*xy,z1-depth));
                    n=np.array([-d[0]*slope,-d[1]*slope,1.]);normals.append(n/np.linalg.norm(n))
                    uv.append(((xy[0]-center[0])/w+.5,(xy[1]-center[1])/h+.5))
                # Stitch outer rounded rectangle to equally spaced circle, then circles to circles.
                ii=jj=0; pa=np.r_[prev_angles,startangle+2*np.pi]; na=np.r_[angles2,startangle+2*np.pi]
                while ii<prev_n or jj<M:
                    a=last+ii%prev_n; b=start+jj%M
                    if ii<prev_n and (jj==M or pa[ii+1]<=na[jj+1]+1e-9):
                        f.append((a,last+(ii+1)%prev_n,b));ii+=1
                    else:
                        f.append((a,start+(jj+1)%M,b));jj+=1
                last=start;prev_angles=angles2;prev_n=M
            idx=len(v);v.append((*cc,z1-.00225));normals.append((0,0,1));uv.append((.5,.645))
            for i in range(M):f.append((idx,last+i,last+(i+1)%M))
        else:
            idx=len(v);v.append((center[0],center[1],rings[j][1]));normals.append((0,0,1 if top else -1));uv.append((.5,.5 if uvmode=='face' else float(top)))
            for i in range(N):
                a=j*N+i; b0=j*N+(i+1)%N; f.append((idx,a,b0) if top else (idx,b0,a))
    m=trimesh.Trimesh(vertices=v,faces=f,process=False);m.vertex_normals=np.asarray(normals);return m,np.asarray(uv)
# spine is a rounded half-cylinder, extending left of the book, front/back covers join it visually.
def spine():
    v=[]; f=[]; uv=[]; n=24; x=-W/2+.010; radius=.033
    for y in [-H/2+.006,H/2-.006]:
        for i in range(n+1):
            a=math.pi*i/n; v.append((x-.014*math.sin(a),y,radius*math.cos(a)));uv.append((i/n,(y+H/2)/H))
    for i in range(n):f.extend([(i,i+1,n+2+i),(i,n+2+i,n+1+i)])
    # close interior face and end caps; fix winding robustly.
    f.extend([(0,n,n+1+n),(0,n+1+n,n+1)])
    for j in (0,n+1):
        for i in range(1,n):f.append((j,j+i,j+i+1))
    m=trimesh.Trimesh(vertices=v,faces=f,process=False);m.fix_normals();return m,np.array(uv)
parts=[]
def add(name,geom,color,texture=None,hinged=False):
    mesh,uv=geom; parts.append(dict(name=name,mesh=mesh,uv=uv,color=color,texture=texture,hinged=hinged))
# Front hinge at left cover edge, z = front of page block. Hinge children local.
PIVOT=np.array([-W/2+.006,0,.022])
add('BackCover',loft(W,H,-.035,-.021,R,.0065),SAGE)
add('PageBlock',loft(W-.020,H-.016,-.021,.021,.012,.003,center=(.004,0),uvmode='pages'),PAPER,'page_edges.png')
add('Spine',spine(),SAGE)
add('FrontCover',loft(W,H,-.001,.014,R,.0065,center=(-PIVOT[0],0),recess=True),SAGE,'cover_example.png',True)
add('InsideCover',loft(W-.012,H-.012,-.0024,-.0008,R-.004,.0005,center=(-PIVOT[0],0)),(224,212,191),None,True)
# Explicit named nodes in GLB (alternative pipeline) and USD.
s=trimesh.Scene(); s.graph.update(frame_to='TribeBook',frame_from='world',matrix=np.eye(4));T=np.eye(4);T[:3,3]=PIVOT
s.graph.update(frame_to='FrontHinge',frame_from='TribeBook',matrix=T)
for p in parts:
    m=p['mesh'].copy(); m.vertex_normals=p['mesh'].vertex_normals.copy(); tex=Image.open(A/p['texture']) if p['texture'] else None
    normal=Image.open(A/('cover_normal.png' if p['name']=='FrontCover' else 'leather_normal.png')) if p['name'] in ('FrontCover','BackCover','Spine') else None
    mat=PBRMaterial(normalTexture=normal,name=p['name']+'Mat',baseColorFactor=[255,255,255,255] if tex else list(p['color'])+[255],baseColorTexture=tex,roughnessFactor=.76,metallicFactor=0.)
    m.visual=TextureVisuals(uv=p['uv'],material=mat)
    s.add_geometry(m,node_name=p['name'],geom_name=p['name'],parent_node_name='FrontHinge' if p['hinged'] else 'TribeBook')
(A/'TribeBook.glb').write_bytes(s.export(file_type='glb',include_normals=True))
# Author portable ASCII USD without requiring OpenUSD. USDZ ZIP members stored and 64-byte aligned.
def srgb(x):
    x=x/255;return x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4
def vec(v):return '('+', '.join(f'{float(x):.7g}' for x in v)+')'
def arr(seq):return '['+', '.join(seq)+']'
def mat_usd(p):
    nm=p['name']+'Mat'; c=vec([srgb(x) for x in p['color']]);tx=p['texture']; root=f'/TribeBook/Looks/{nm}'
    normal='cover_normal.png' if p['name']=='FrontCover' else 'leather_normal.png' if p['name'] in ('BackCover','Spine') else None
    lines=[f'def Material "{nm}" {{',f' token outputs:surface.connect = <{root}/Surface.outputs:surface>', ' def Shader "Surface" {','  uniform token info:id = "UsdPreviewSurface"',f'  color3f inputs:diffuseColor = {c}' if not tx else f'  color3f inputs:diffuseColor.connect = <{root}/Texture.outputs:rgb>','  float inputs:roughness = 0.76','  float inputs:metallic = 0']
    if normal:lines += [f'  normal3f inputs:normal.connect = <{root}/NormalTexture.outputs:rgb>']
    lines+=['  token outputs:surface',' }']
    for name,file,raw in [('Texture',tx,False),('NormalTexture',normal,True)]:
        if not file:continue
        lines += [f' def Shader "{name}" {{','  uniform token info:id = "UsdUVTexture"',f'  asset inputs:file = @{file}@', '  token inputs:sourceColorSpace = "raw"' if raw else '  token inputs:sourceColorSpace = "sRGB"','  token inputs:wrapS = "clamp"','  token inputs:wrapT = "clamp"',f'  float2 inputs:st.connect = <{root}/ST.outputs:result>']
        if raw:lines+=['  float4 inputs:scale = (2, 2, 2, 1)','  float4 inputs:bias = (-1, -1, -1, 0)']
        lines+=['  float3 outputs:rgb',' }']
    if tx or normal:lines += [' def Shader "ST" {','  uniform token info:id = "UsdPrimvarReader_float2"','  string inputs:varname = "st"','  float2 outputs:result',' }']
    return '\n'.join(lines+['}'])
def mesh_usd(p):
    m=p['mesh'];nm=p['name'];vs=m.vertices;fs=m.faces;uv=p['uv'];norm=m.vertex_normals
    return '\n'.join([f'def Mesh "{nm}" ( prepend apiSchemas = ["MaterialBindingAPI"] ) {{', ' uniform token subdivisionScheme = "none"',' uniform token orientation = "rightHanded"',' bool doubleSided = false',f' point3f[] points = {arr(map(vec,vs))}',f' int[] faceVertexCounts = {arr("3" for _ in fs)}',f' int[] faceVertexIndices = {arr(str(int(i)) for i in fs.flat)}', f' normal3f[] normals = {arr(map(vec,norm))} ( interpolation = "vertex" )',f' texCoord2f[] primvars:st = {arr(map(vec,uv))} ( interpolation = "vertex" )',f' float3[] extent = {arr(map(vec,[vs.min(0),vs.max(0)]))}',f' rel material:binding = </TribeBook/Looks/{nm}Mat>','}'])
text='#usda 1.0\n(\n defaultPrim = "TribeBook"\n metersPerUnit = 1\n upAxis = "Y"\n)\ndef Xform "TribeBook" {\n def Scope "Looks" {\n'+'\n'.join(map(mat_usd,parts))+'\n }\n'+'\n'.join(mesh_usd(p) for p in parts if not p['hinged'])+'\n def Xform "FrontHinge" {\n double3 xformOp:translate = '+vec(PIVOT)+'\n uniform token[] xformOpOrder = ["xformOp:translate"]\n'+'\n'.join(mesh_usd(p) for p in parts if p['hinged'])+'\n }\n}\n'
(A/'TribeBook.usda').write_text(text)
with zipfile.ZipFile(A/'TribeBook.usdz','w',compression=zipfile.ZIP_STORED) as z:
    for name in ['TribeBook.usda','cover_example.png','page_edges.png','cover_normal.png','leather_normal.png']:
        info=zipfile.ZipInfo(name); info.compress_type=zipfile.ZIP_STORED
        base=z.fp.tell()+30+len(name.encode()); padding=(-base)%64
        if 0<padding<4:padding+=64
        if padding:info.extra=struct.pack('<HH',0x1986,padding-4)+b'\0'*(padding-4)
        z.writestr(info,(A/name).read_bytes())
# Verify structure and transforms via GLB round-trip; check package bytes and alignment.
loaded=trimesh.load(A/'TribeBook.glb',force='scene'); assert 'FrontHinge' in loaded.graph.nodes
with zipfile.ZipFile(A/'TribeBook.usdz') as z:
    assert z.testzip() is None
    for info in z.infolist():
        off=info.header_offset+30+len(info.filename.encode())+len(info.extra);assert off%64==0 and info.compress_type==0
report={'triangles':sum(len(p['mesh'].faces) for p in parts),'mesh_count':len(parts),'pivot_metres':PIVOT.tolist(),'dimensions_metres':loaded.extents.tolist(),'glb_nodes':list(loaded.graph.nodes),'checks':['GLB round trip','USDZ zip integrity','64-byte member alignment'],'not_checked':['OpenUSD parser / usdchecker','RealityKit import','iOS GPU timing']}
(A/'asset_report.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
