"""Il guanto diviso in quattro strati grigi, da tingere nel gioco: blender -b -P Art/negozio/guanto.py -- "(.9,.5,.5)" 0 <cartella> 480 16"""
import bpy,sys,struct,math
import numpy as np
from mathutils import Vector
from pathlib import Path
R=Path(__file__).resolve().parents[2]/'Resources'/'Weapons'/'hand.bin'
out,n,sam=sys.argv[-3],int(sys.argv[-2]),int(sys.argv[-1])
b=open(R,'rb').read();nv,ni,np_,ns=struct.unpack('<4I',b[:16]);parts=[struct.unpack('<2I',b[16+i*8:24+i*8]) for i in range(np_)];o=16+np_*8
I=np.frombuffer(b,'<u4',ni,o).reshape(-1,3);o+=ni*4;V=np.frombuffer(b,'<f4',ns*nv*6,o).reshape(ns,nv,6)[int(sys.argv[-4])]
bpy.ops.wm.read_factory_settings(use_empty=True);S=bpy.context.scene;O=[]
P=V[:,:3].copy();P=np.stack([P[:,0],-P[:,2],P[:,1]],1);print('BOX',P.min(0),P.max(0),ns)
m=bpy.data.materials.new('g');m.use_nodes=True;s=next(x for x in m.node_tree.nodes if x.type=='BSDF_PRINCIPLED');s.inputs['Base Color'].default_value=(.72,.72,.72,1);s.inputs['Roughness'].default_value=.6
hold=bpy.data.materials.new('h');hold.use_nodes=True;t=hold.node_tree;q=t.nodes.new('ShaderNodeHoldout');t.links.new(q.outputs[0],next(x for x in t.nodes if x.type=='OUTPUT_MATERIAL').inputs[0])
for i,(a,c) in enumerate(parts):
    f=I[a//3:(a+c)//3];me=bpy.data.meshes.new(str(i));u,k=np.unique(f,return_inverse=True);me.from_pydata(P[u].tolist(),[],k.reshape(-1,3).tolist());me.shade_smooth();me.materials.append(m);x=bpy.data.objects.new(str(i),me);S.collection.objects.link(x);O.append(x)
G=P[np.unique(I[parts[0][0]//3:(parts[0][0]+parts[0][1])//3])];c=Vector(((G.min(0)+G.max(0))/2).tolist());r=float(np.linalg.norm(G.max(0)-G.min(0)))*1.12
def lamp(d,size,p):
    l=bpy.data.lights.new('l','AREA');l.size=size*r;l.energy=p*r*r;x=bpy.data.objects.new('l',l);x.location=c+Vector(d)*r;x.rotation_euler=(c-x.location).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(x)
lamp((-1.2,-1,1.6),.6,70);lamp((1.6,-.6,.4),1.0,22);lamp((0,1.6,1),.5,45)
cam=bpy.data.cameras.new('c');cam.type='ORTHO';cam.ortho_scale=r*.98;co=bpy.data.objects.new('c',cam);co.location=c+Vector(eval(sys.argv[-5]))*r*3;co.rotation_euler=(c-co.location).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(co);S.camera=co
S.render.engine='CYCLES';S.cycles.samples=sam;S.cycles.use_denoising=True;S.render.film_transparent=True;S.view_settings.view_transform='Standard';S.render.resolution_x=n;S.render.resolution_y=n
w=bpy.data.worlds.new('w');S.world=w;w.use_nodes=True;next(x for x in w.node_tree.nodes if x.type=='BACKGROUND').inputs[1].default_value=.25
for i in range(4):
    for j,x in enumerate(O): x.data.materials[0]=m if i==j else hold
    S.render.filepath=f'{out}/glove{i}.png';bpy.ops.render.render(write_still=True)
