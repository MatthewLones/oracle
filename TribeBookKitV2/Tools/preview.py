"""CPU preview of the same GLB mesh and texture. Not a RealityKit screenshot."""
from pathlib import Path
import trimesh, numpy as np, math
from PIL import Image, ImageFilter, ImageDraw
A=Path(__file__).resolve().parents[1]/'Assets'; s=trimesh.load(A/'TribeBook.glb',force='scene'); N=760
# Simple orthographic software rasterizer with interpolated UV and normals.
def render(p=0,yaw=.43,pitch=.31, size=760, roll=0.0, transparent=False):
    N=size
    def smooth(t):
        t=np.clip(t,0,1);return t*t*(3-2*t)
    alignment=smooth(p/.30); hinge_amount=smooth((p-.13)/.58); approach=smooth((p-.08)/.70); opacity=1-smooth((p-.38)/.48)
    data=np.zeros((N,N,3),dtype=np.float32); y,x=np.mgrid[0:N,0:N]; grad=np.clip(1-0.12*((x-N*.53)**2+(y-N*.43)**2)/(N*.7)**2,.83,1)
    data[:]=np.array([246,237,227])*grad[...,None]; background=data.copy()
    depth=np.full((N,N),-np.inf); scale=N*2.42*(1+approach*.19)
    def ry(a):return np.array([[math.cos(a),0,math.sin(a)],[0,1,0],[-math.sin(a),0,math.cos(a)]])
    def rx(a):return np.array([[1,0,0],[0,math.cos(a),-math.sin(a)],[0,math.sin(a),math.cos(a)]])
    def rz(a):return np.array([[math.cos(a),-math.sin(a),0],[math.sin(a),math.cos(a),0],[0,0,1]])
    R=rz(roll*(1-alignment))@ry(yaw*(1-alignment))@rx(pitch*(1-alignment))
    light=np.array([-.6,.78,1.]);light/=np.linalg.norm(light);fill=np.array([.7,.30,.75]);fill/=np.linalg.norm(fill);rim=np.array([.35,.8,-.7]);rim/=np.linalg.norm(rim)
    pivot=np.array([-.097,0,.022]);hinge=ry(-hinge_amount*math.pi*.84)
    for node in s.graph.nodes_geometry:
        T,g=s.graph[node]; m=s.geometry[g]; pos=trimesh.transform_points(m.vertices,T); normals=m.vertex_normals @ T[:3,:3].T
        if node in ('FrontCover','InsideCover'):
            pos=(pos-pivot)@hinge.T+pivot;normals=normals@hinge.T
        pos=pos@R.T;normals=normals@R.T
        q=np.stack([N*.51+(pos[:,0]-approach*.020)*scale,N*.48-pos[:,1]*scale,pos[:,2]],axis=1)
        uv=m.visual.uv;mat=m.visual.material;tx=mat.baseColorTexture
        tex=np.asarray(tx.convert('RGB'),dtype=float) if tx is not None else None
        base=np.array(mat.baseColorFactor[:3],dtype=float); base=base*255 if base.max()<=1 else base
        nt=np.asarray(mat.normalTexture.convert('RGB'),dtype=float)/127.5-1 if mat.normalTexture is not None else None
        for f in m.faces:
            a,b,c=q[f]; x0=max(0,int(np.floor(min(a[0],b[0],c[0]))));x1=min(N-1,int(np.ceil(max(a[0],b[0],c[0])))); y0=max(0,int(np.floor(min(a[1],b[1],c[1]))));y1=min(N-1,int(np.ceil(max(a[1],b[1],c[1]))))
            if x1<x0 or y1<y0:continue
            yy,xx=np.mgrid[y0:y1+1,x0:x1+1]; den=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1]);
            if abs(den)<1e-8:continue
            w0=((b[1]-c[1])*(xx-c[0])+(c[0]-b[0])*(yy-c[1]))/den;w1=((c[1]-a[1])*(xx-c[0])+(a[0]-c[0])*(yy-c[1]))/den;w2=1-w0-w1
            z=w0*a[2]+w1*b[2]+w2*c[2];sub=depth[y0:y1+1,x0:x1+1];mask=(w0>=-2e-4)&(w1>=-2e-4)&(w2>=-2e-4)&(z>sub)
            if not mask.any():continue
            weights=np.stack([w0[mask],w1[mask],w2[mask]],axis=1);nn=weights@normals[f];nn/=np.maximum(np.linalg.norm(nn,axis=1,keepdims=True),1e-8)
            uvp=weights@uv[f]
            if nt is not None:
                # Tangent space from actual triangle UVs and transformed mesh positions.
                e1,e2=pos[f[1]]-pos[f[0]],pos[f[2]]-pos[f[0]];d1,d2=uv[f[1]]-uv[f[0]],uv[f[2]]-uv[f[0]];det=d1[0]*d2[1]-d1[1]*d2[0]
                if abs(det)>1e-10:
                    tang=(e1*d2[1]-e2*d1[1])/det;bitan=(-e1*d2[0]+e2*d1[0])/det
                    t=tang[None,:]-nn*(nn@tang)[:,None];t/=np.maximum(np.linalg.norm(t,axis=1,keepdims=True),1e-8)
                    bit=np.cross(nn,t);bit*=np.where((bit@bitan)<0,-1,1)[:,None]
                    xxn=np.clip((uvp[:,0]*(nt.shape[1]-1)).astype(int),0,nt.shape[1]-1);yyn=np.clip(((1-uvp[:,1])*(nt.shape[0]-1)).astype(int),0,nt.shape[0]-1)
                    v=nt[yyn,xxn];nn=t*v[:,0:1]+bit*v[:,1:2]+nn*v[:,2:3];nn/=np.maximum(np.linalg.norm(nn,axis=1,keepdims=True),1e-8)
            if tex is not None:
                ix=np.clip((uvp[:,0]*(tex.shape[1]-1)).astype(int),0,tex.shape[1]-1);iy=np.clip(((1-uvp[:,1])*(tex.shape[0]-1)).astype(int),0,tex.shape[0]-1);rgb=tex[iy,ix]
            else:rgb=np.broadcast_to(base[None,:],(len(nn),3))
            # Warm/cool broad studio lighting, soft highlights and subtly dark contact areas.
            lam=np.maximum(0,nn@light);fi=np.maximum(0,nn@fill);ri=np.maximum(0,nn@rim)
            illumination=.44+.65*lam+.22*fi+.15*ri
            half=light+np.array([0,0,1.]);half/=np.linalg.norm(half);spec=.05*np.maximum(0,nn@half)**12
            linear=(np.clip(rgb/255,0,1)**2.2)*illumination[:,None]+spec[:,None]*np.array([1,.94,.85])
            # Tiny geometric contact AO for the lip of the actual inset; not a fake text shadow.
            if node=='FrontCover':
                rr=np.hypot((uvp[:,0]-.5)*.206,(uvp[:,1]-.645)*.274)
                ao=1-.20*np.exp(-((rr-.0464)/.0019)**2)
                linear*=ao[:,None]
            data[y0:y1+1,x0:x1+1][mask]=np.clip(linear,0,1)**(1/2.2)*255;sub[mask]=z[mask]
    visible=np.isfinite(depth)
    # Soft blurred silhouette shadow, generated from the actual geometry.
    mask=Image.fromarray((visible*255).astype('uint8'));shadow=Image.new('L',(N,N),0);shadow.paste(mask,(-int(N*.042),int(N*.055)))
    shade=np.asarray(shadow.filter(ImageFilter.GaussianBlur(N*.035)),dtype=float)/255
    background-=shade[...,None]*np.array([53,44,35]);data[~visible]=background[~visible]
    # fade book and shadow together; no ghost behind the full-screen profile
    if opacity<1:
        plain=np.array([246,237,227])*grad[...,None];data=opacity*data+(1-opacity)*plain
    return Image.fromarray(np.clip(data,0,255).astype('uint8'),'RGB')
if __name__=='__main__':
    render(size=1120).resize((760,760),Image.Resampling.LANCZOS).save(A/'preview_closed.png')
    render(.47,size=1000).resize((760,760),Image.Resampling.LANCZOS).save(A/'preview_open.png')
    render(0,yaw=-.57,pitch=.48,roll=.10,size=1120).resize((760,760),Image.Resampling.LANCZOS).save(A/'preview_orbit.png')
    render(0,yaw=0,pitch=0,roll=0,size=1120).resize((760,760),Image.Resampling.LANCZOS).save(A/'preview_front.png')
