"""Occhi, luci e inquadratura: blender -b <lenzuolo.blend> -P Art/negozio/volto.py -- 1300 64 <volto.png>"""
import bpy,math,sys
from mathutils import Vector
n,sam,out=int(sys.argv[-3]),int(sys.argv[-2]),sys.argv[-1];S=bpy.context.scene
for o in list(S.objects):
    if o.type in('LIGHT','CAMERA'): bpy.data.objects.remove(o)
def lamp(at,to,size,p,col):
    l=bpy.data.lights.new('l','AREA');l.size=size;l.energy=p;l.color=col;o=bpy.data.objects.new('l',l);o.location=at;o.rotation_euler=(Vector(to)-Vector(at)).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(o)
lamp((-1.7,-1.15,2.35),(0,0,1.5),.40,30,(1,.95,.88));lamp((1.5,.75,1.75),(0,0,1.45),.35,30,(1,.012,.015));lamp((.5,-2.4,.9),(0,0,1.4),1.8,2.2,(.62,.75,1));lamp((-1.2,1.3,2.2),(0,0,1.5),.5,7,(1,.05,.05))
cam=bpy.data.cameras.new('c');cam.lens=92;co=bpy.data.objects.new('c',cam);co.location=(-.10,-2.6,1.50);co.rotation_euler=(Vector((.0,0,1.38))-co.location).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(co);S.camera=co
m=bpy.data.materials['st'];t=m.node_tree;b=next(x for x in t.nodes if x.type=='BSDF_PRINCIPLED');out_=next(x for x in t.nodes if x.type=='OUTPUT_MATERIAL')
g=t.nodes.new('ShaderNodeNewGeometry');sp=t.nodes.new('ShaderNodeSeparateXYZ');t.links.new(g.outputs['Position'],sp.inputs[0])
def op(k,a,b_=None):
    q=t.nodes.new('ShaderNodeMath');q.operation=k
    for i,v in enumerate((a,b_)):
        if v is None: continue
        if isinstance(v,(int,float)): q.inputs[i].default_value=v
        else: t.links.new(v,q.inputs[i])
    return q.outputs[0]
def oval(cx,cz,rx,rz):
    x=op('DIVIDE',op('SUBTRACT',sp.outputs[0],cx),rx);z=op('DIVIDE',op('SUBTRACT',sp.outputs[2],cz),rz)
    return op('ADD',op('MULTIPLY',x,x),op('MULTIPLY',z,z))
d=op('MINIMUM',op('MINIMUM',oval(-.068,1.635,.036,.060),oval(.068,1.635,.036,.060)),oval(0,1.515,.027,.043))
d=op('MAXIMUM',d,op('MULTIPLY',sp.outputs[1],50))
r=t.nodes.new('ShaderNodeMapRange');t.links.new(d,r.inputs[0]);r.inputs[1].default_value=.93;r.inputs[2].default_value=1.10;r.inputs[3].default_value=1;r.inputs[4].default_value=0
h=t.nodes.new('ShaderNodeEmission');h.inputs[0].default_value=(.0012,.001,.001,1);x=t.nodes.new('ShaderNodeMixShader')
t.links.new(r.outputs[0],x.inputs[0]);t.links.new(b.outputs[0],x.inputs[1]);t.links.new(h.outputs[0],x.inputs[2]);t.links.new(x.outputs[0],out_.inputs[0])
S.cycles.samples=sam;S.render.resolution_x=n;S.render.resolution_y=n;S.view_settings.view_transform='Standard';S.view_settings.look='None';S.render.filepath=out
bpy.ops.render.render(write_still=True)
