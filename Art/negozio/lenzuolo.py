"""La stoffa del volto nel menu, simulata su una testa: blender -b -P Art/negozio/lenzuolo.py -- 500 24 <uscita.png>

Lascia accanto <uscita>.blend, da cui parte volto.py."""
import bpy,math,sys,random
from mathutils import noise,Vector
out=sys.argv[-1];S=bpy.context.scene
bpy.ops.wm.read_factory_settings(use_empty=True);S=bpy.context.scene
def ball(at,scale):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48,ring_count=32,location=at);o=bpy.context.object;o.scale=scale
    m=o.modifiers.new('c','COLLISION');o.collision.thickness_outer=.012;o.collision.cloth_friction=18;o.hide_render=True;return o
ball((0,0,1.60),(.155,.18,.21));ball((0,.03,1.10),(.33,.17,.27));ball((-.27,-.02,.93),(.13,.14,.36));ball((.27,-.02,.93),(.13,.14,.36))
bpy.ops.mesh.primitive_grid_add(x_subdivisions=230,y_subdivisions=230,size=3.1,location=(0,0,1.86));c=bpy.context.object
for v in c.data.vertices: v.co.z+=.02*noise.noise(Vector((v.co.x*3,v.co.y*3,1)))
c.rotation_euler=(0,0,math.radians(38))
m=c.modifiers.new('cl','CLOTH');q=m.settings;q.quality=7;q.mass=.25;q.tension_stiffness=18;q.compression_stiffness=18;q.shear_stiffness=8;q.bending_stiffness=.35;q.air_damping=1.4
m.collision_settings.distance_min=.008;m.collision_settings.collision_quality=3
m.point_cache.frame_end=70
S.frame_end=70
for f in range(1,71): S.frame_set(f)
bpy.context.view_layer.objects.active=c;bpy.ops.object.modifier_apply(modifier='cl')
s=c.modifiers.new('s','SUBSURF');s.levels=1;s.render_levels=1;bpy.ops.object.shade_smooth()
mat=bpy.data.materials.new('st');mat.use_nodes=True;b=next(n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
b.inputs['Base Color'].default_value=(.80,.79,.76,1);b.inputs['Roughness'].default_value=.85;b.inputs['Sheen Weight'].default_value=.25;b.inputs['Subsurface Weight'].default_value=.12
nt=mat.node_tree;w=nt.nodes.new('ShaderNodeTexNoise');w.inputs['Scale'].default_value=900;bm=nt.nodes.new('ShaderNodeBump');bm.inputs['Strength'].default_value=.10;bm.inputs['Distance'].default_value=.002;nt.links.new(w.outputs[0],bm.inputs['Height']);nt.links.new(bm.outputs[0],b.inputs['Normal'])
c.data.materials.append(mat)
def lamp(at,to,size,p,col):
    l=bpy.data.lights.new('l','AREA');l.size=size;l.energy=p;l.color=col;o=bpy.data.objects.new('l',l);o.location=at;o.rotation_euler=(Vector(to)-Vector(at)).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(o)
lamp((-1.5,-1.9,2.5),(0,0,1.4),.7,75,(1,.98,.95));lamp((1.6,.9,1.7),(0,0,1.4),.5,95,(1,.03,.03));lamp((.9,-2.2,.7),(0,0,1.3),1.6,7,(.7,.8,1))
cam=bpy.data.cameras.new('c');cam.lens=70;co=bpy.data.objects.new('c',cam);co.location=(0,-2.7,1.52);co.rotation_euler=(Vector((0,0,1.36))-co.location).to_track_quat('-Z','Y').to_euler();S.collection.objects.link(co);S.camera=co
S.render.engine='CYCLES';S.cycles.samples=int(sys.argv[-2]);S.cycles.use_denoising=True;S.render.film_transparent=True;S.view_settings.view_transform='AgX'
n=int(sys.argv[-3]);S.render.resolution_x=n;S.render.resolution_y=n;S.render.filepath=out;bpy.ops.wm.save_as_mainfile(filepath=out.replace('.png','.blend'));bpy.ops.render.render(write_still=True)
