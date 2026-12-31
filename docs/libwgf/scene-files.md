# Scene files: the `wgf-scene` format

From libwgf 0.1.0's `docs/BUILDING.md`, "Scene files", as it is there: a file it names (a tool, another doc) is libwgf's repository's.

A scene file is a text file of actors -- their kinds, components, and behaviors -- and prefabs, the trees a game creates at run time (`wgf_scene_file.h`). `wgf_world_dump` and `wgf dump` write the simulated actors in the same format, so a dump loads again as a scene. Like Godot's `.tscn` it is a line per fact, so a scene file diffs and merges line by line; and like `.tscn` a tree is written flat, each actor a block naming its parent by path, never blocks inside blocks. A line each, `#` starting a comment, words split by spaces:

```
wgf-scene 2                     the first line: the format and its version
collider_layers <name>=bits ... the file's names for collider layers, outside any block
prefab <path>                   a prefab's actor, until its end: created by wgf_prefab_spawn
actor [<path>]                  an actor created by wgf_scene_file_spawn, until its end
  from <prefab>                 (first) starting as that prefab's tree, the lines after it
                                changing its top actor
  from <file> <prefab>          the same, of another scene file
  <kind> key=value ...          what the actor is: one kind line at most, none a plain actor
  <component> key=value ...     a component, with its settings
  behavior name=<name> key=value ...   a behavior added, the other keys its parameters;
                                without name=, the last one's parameters changed
end
```

A path is the actor's name, or its parent's path, `/`, and its name: `prefab ship` and then `prefab ship/flame` is the ship with an actor named `flame` under it. A parent comes before its children in the file, and the two are both prefabs or both actors; an `actor` without a name doesn't have children. An actor's name is the one `wgf_actor_find` and `wgf_layer2d_find_actor` look for. Settings not specified retain their defaults; a kind or component line given twice changes the first.

**A prefab of another file** is named by the file's path, from the assets folder as every path in a scene file is, and its name there: `from "props/torch.scene" torch`. It is that prefab as if it were written in this file: the lines after `from` change this copy, blocks under its path add to it, and the file it is in may place prefabs of others. Its files load with this one, so nothing arrives later. The prefab stays the other file's: `wgf_scene_file_find_prefab` doesn't find it in this one, and two files may each have a prefab of one name. Where the file, or the prefab in it, is missing, the rest loads, the error names both, and the placeholder checker is in its place: a cube of 1 on a 3D layer (plain magenta in an application without glTF), a square of 32 on a 2D one (`wgf_render_set_placeholder` replaces the checker). A file that comes to start as a prefab of its own is refused. Saved while a game that reloads its files runs, a file changes each copy that another placed.

A value is a number, a list of numbers (`1,2,3`), a color (`#RRGGBB` or `#RRGGBBAA`), a word (`true`, `wrap`), or text in double quotes (`"a \"b\" \\ c"`, with `\"` and `\\` escapes). A behavior's parameter starting with `@` refers to another actor: `@start_gate` is the one actor so named on the layer, `@car/wheel_rl` a path from it, `@./flame` a path from the actor itself, `@../gun` from its parent. It is found once, when the scene file's actors are all created (or the prefab is spawned), and retained: the behavior reads it with `wgf_behavior_get_param_actor`; one that doesn't find it is warned. The kinds and their keys:

```
shape2d    rectangle=w,h | circle=r | line=x0,y0,x1,y1 | polygon=x,y,x,y,...
           outline=t  corner=r (a rectangle's corners' radius)  color=#..  pivot=x,y (default 0.5,0.5: centered)
sprite     texture="path"  source_rect=x,y,w,h  size=w,h  pivot=x,y  tint=#..
           alpha=opaque|mask|blend|add  cutoff=c  facing=camera|camera-y|up|free
           pick_alpha=a (picked only where its texels' alpha reaches a, wgf_sprite.h)
           (on a layer3d: wgf_sprite.h)
text       string="..."  font="path"  size=s  color=#..  wrap=w
           align=left|center|right,top|middle|bottom  facing=camera|camera-y|up|free
           outline_width=N  outline_color=#RRGGBBAA  shadow_offset=X,Y  shadow_color=#RRGGBBAA
emitter2d  texture="path"  source_rect=x,y,w,h  frames=columns,rows,count,per_second  rate=r
           emitting=true|false  max=n  life=min,max  spawn_box=hw,hh | spawn_ellipse=rx,ry
           spawn_shell=true|false  velocity=x,y[,spread[,variance]]  gravity=x,y  drag=d
           normal_velocity=speed[,variance] (outward from the spawn shape)
           inherit=f  stretch=s  aligned=true|false  wander=distance,per_second
           orbit=min,max  pulse=per_second,depth  local_space=true|false
           size=start,end[,variance]  color=#..,#..  size_keys=t:s,...  color_keys=t:#..,...
           (a curve's keys, up to 8, each t 0..1 of a life, in place of size= and color='s
           two)  palette=#..,...  spin=min,max
           alpha=opaque|mask|blend|add  cutoff=c  seed=n  ending=true|false
           lingering=true|false (wgf_emitter2d.h), and as it is created, placed: prewarm=s,
           burst=n (that many at once) (in an application with emitters: one that creates one,
           as a game is whose scene files name one; elsewhere a plain actor, warned)
emitter3d  as emitter2d, in 3D: spawn_box=hx,hy,hz | spawn_ellipsoid=rx,ry,rz,
           velocity=x,y,z[,spread[,variance]], gravity=x,y,z, and lit=0..1, light_layer=bits
           (wgf_emitter3d.h; created once a layer3d has been, as a model is)
decal3d    texture="path"  normal_texture="path"  size=w,h,d  tint=#..  roughness=0..1 (-1: the surface's)
           emissive=#..  emissive_intensity=i  decal_mask=bits (wgf_decal3d.h): a picture laid on what
           is under it (in an application that has enabled decals, wgf_app_enable_decals)
trail3d    edge_start=x,y,z  edge_end=x,y,z  emitting=true|false  life=seconds  color=#..,#..
           alpha=add|blend (wgf_trail3d.h): the ribbon its edge leaves as it moves (in an
           application that has enabled trails, wgf_app_enable_trails)
model      a glTF file, path="path" (its nodes created under it once it loads; in an application
           with glTF, one that calls wgf_mesh_create, as a game's exports are), or a
           generated mesh (wgf_mesh.h), its create call's parameters in order:
           plane=w,l,subdivisions | cube=w,h,l | sphere=r,rings,segments |
           cylinder=r,h,segments | cone=r,h,segments | capsule=r,h,rings,segments |
           torus=r,thickness,rings,segments; and tint=#.., cast_shadows=true|false,
           receive_shadows=true|false (wgf_model.h; both true by default) (created once a
           layer3d has been, as it is drawn on one: before, a plain actor, warned);
           roughness=0..1  metallic=0..1: each of its mesh's slots is drawn with a material
           of the model's own (wgf_model_set_material), a copy of the mesh's with that
           number, so a prefab's paint or glass is retained without code; refused, warned, on
           a glTF file's root (which doesn't draw: set them in a node's block), a model
           without a mesh, and a custom material
camera2d   zoom=z (wgf_camera2d.h): a 2D layer's camera, the layer naming it (camera=@<name>)
clip2d     size=w,h (wgf_clip2d.h): what is under it clipped to its rectangle (a panel, a scrolling list)
           (in an application that has enabled clips, wgf_app_enable_clips)
camera3d   fov=radians  clip=near,far  orthographic=true|false  ortho_height=h (wgf_camera3d.h)
light      type=directional|point|spot (directional without it; what it is created as)
           color=#..  intensity=i  range=r  cone=inner,outer (a spot's, radians)
           specular=0..1 (how much of its highlight shows)  priority=n (taken before lights of a lower one)
           shadows=true|false  shadow_distance=d  shadow_map_size=n  shadow_strength=s
           shadow_filter=hard|soft|softer  shadow_color=#..  shadow_bias=constant,slope
           (wgf_light.h; created once a layer3d has been, as a model is: before, a plain actor, warned;
           shadows=true: after wgf_app_enable_shadows, skipped with an error without it)
layer2d    camera=@<name> (an actor on it, or "" for none: wgf_layer2d.h)
layer3d    camera=@<name>  ambient=#..  ambient_intensity=i  tonemap=none|neutral|aces
           exposure=stops  culling=true|false  depth_cleared=true|false (drawn over the layers
           before it)  environment="path" (an HDR image that lights
           it; "" none)  environment_intensity=i  environment_rotation=radians (both after
           environment=)  background="path" (drawn behind it)  background_blur=b
           (wgf_layer3d.h; an environment after wgf_app_enable_environments: without it none,
           an error logged)
           (a layer: a top actor alone, in a file that describes a whole scene, below)
each kind  visible=true|false (wgf_actor.h, true by default): false, the actor's own output
           isn't drawn, its children as they are -- a body's model that collides unseen;
           pickable=true|false (true by default): false, a pick and the pointer pass
           through it (wgf_layer2d_pick, wgf_layer3d_pick, wgf_pointer.h)
```

and the transform and the components:

```
transform  position=x,y,z  rotation=x,y,z (radians)  scale=x,y,z
motion     velocity=x,y,z  spin=x,y,z  damping=d  max_speed=s
bounds     rect=x,y,w,h  mode=wrap|clamp|destroy|bounce  margin=m  visible_area=true|false
lifetime   seconds=s
collider   radius=r | rectangle=w,h | box=w,h,d | polygon=x,y,x,y,... (3 to 16 points) | segment=x0,y0,x1,y1
           offset=x,y  collision_layer=bits  collision_mask=bits  collidable=true|false
arcade2d     size=w,h  velocity=x,y  gravity=g  max_fall=s (0: no limit)  solid_mask=bits
arcade3d     size=w,h,d  velocity=x,y,z  gravity=g  max_fall=s (0: no limit)  solid_mask=bits
           (arcade2d: after wgf_app_enable_arcade2d; arcade3d and a collider's box or mesh: after _arcade3d)
voice      sound="path"  streamed=true|false  volume=v  pitch=p  pan=p  loop=true|false
           play=true|false (played as it is created)
body3d     type=static|dynamic|kinematic|sensor|character  shape=box|sphere|capsule|convex|mesh
           size=x,y,z (a box's, m)  radius=r  height=h (a capsule's, end to end)
           model=@./<path> (what a convex or mesh shape is read from; without it, the models at and under it)
           offset=x,y,z (its shape's center from the actor)  mass=kg (0: its shape's)
           mass_offset=x,y,z (its center of mass from its shape's)  friction=f  bounce=b
           damping=linear,angular  collision_layer=bits  collision_mask=bits (15 each)  velocity=x,y,z  spin=x,y,z
vehicle    wheels=<child>,<child>,... (its children, left and right pairs, front first)
           radius=m  width=m  suspension=m (travel)  stiffness=Hz  damping=d (1 just enough)
           steering=radians  grip=g (1 a road tire's)  anti_roll=N/m  engine_torque=Nm
           max_rpm=rpm  gears=<ratio>,... (forward, lowest first)  drive=front|rear|all
body2d     type=static|dynamic|kinematic|sensor|character  shape=box|circle|capsule|polygon|segment|chain|loop
           size=w,h (a box's)  radius=r  height=h (a capsule's, end to end)
           points=x,y,x,y,... (a polygon's 3 to 8, a segment's 2, a chain's or loop's)
           offset=x,y  mass=kg (0: its shape's)  friction=f  bounce=b  rolling_resistance=r
           damping=linear,angular  step_height=h  max_slope=radians (a character's)
           gravity_scale=s  fixed_rotation=true|false  bullet=true|false  collision_layer=bits  collision_mask=bits
           velocity=x,y  spin=radians/s (all in the layer's units: wgf_physics2d_set_units_per_meter)
joint2d    type=revolute|distance|prismatic|wheel|weld  target=<name> (on the layer; none: the world)
           anchor=x,y (on the actor)  target_anchor=x,y (a distance joint's other end)  axis=x,y
           length=l  limits=lower,upper  limited=true|false  motor=speed,most  spring=hertz,ratio
           collide_connected=true|false  break_force=f
```

**Collider layers by name.** A `collider_layers` line, outside any block and above its uses, names layers for the file: `collider_layers ship=1 rock=2 bullet=4`. A `collision_layer=`, `collision_mask=`, or `solid_mask=` below it, of a collider, an arcade body, or a physics body, is then written with the names, several joined by `|`: `collider radius=24 collision_layer=rock collision_mask=ship|bullet`. A value written as a number is a number as before. A name the file doesn't have, a name written twice, and more than 32 names fail the file. The names are the file's alone: they are replaced by their numbers as the file is read, a dump writes numbers, and the game's code uses the same numbers.

**A whole scene** is a file too (`wgf_scene_create_from_file`, `wgf_scene.h`). A file with a layer (a top actor with a `layer2d` or `layer3d` line) or a `scene` line describes one scene: its layers are its top actors, in the order they draw, and every other actor is a block under one of them (`actor world`, then `actor world/player`). A layer's `camera=` is a reference to an actor on that layer, found once everything under the layer is created. The scene's own settings are a `scene` line in a top actor of its own, which is the scene: its name is the scene's, its behaviors and components are added to the scene, and it doesn't have actors under it.

```
scene      opaque=true|false  pausing=true|false  wait_loads=true|false (wgf_scene.h)
```

```
wgf-scene 2
actor pause                     the scene itself: its settings and its behaviors
  scene opaque=false
  behavior name=PauseMenu
end
actor menu                      a layer, drawn first
  layer2d camera=@view
end
actor menu/view
  camera2d zoom=2
end
actor menu/title
  text string="Paused"
end
```

In such a file a top actor that isn't a layer is refused, as are a layer in a prefab or inside another actor, and a second `scene` block; and the file isn't spawned (`wgf_scene_file_spawn` returns 0, logged), a layer never being placed under a parent. Its prefabs are spawned as any file's. A file without layers is content, spawned under a layer made in code, and can hold cameras and lights too. A scene's file loaded again in place changes the scene as it changes actors: its settings, a layer new to the file created and added in the file's order, one gone destroyed, a light of another type made again, and each layer's camera found again.

**A glTF file's nodes** are blocks too. Under an actor with `model path=`, a block whose path names one of the file's nodes (`actor track/road`, the file's node `road`) is that node: an actor isn't created for it, its lines are applied to the node the file created, and the blocks under it likewise; a block that doesn't name a node of the file is a new actor there. The file's nodes in between don't require blocks of their own: `actor track/gates/gate_0/checkpoint` is written without blocks for `track/gates` and `track/gates/gate_0`, which the file creates; a part in between that isn't a node of the file isn't created, nor what is written under it, warned. Away from a glTF file's model a block's parent is still a block written above it. The node's kind is the file's, so its block's kind line, if any, is the file's kind's and only changes it (`model tint=`, `roughness=0.2`, `cast_shadows=false`). They are created once the file has loaded, the scene file deferred until then, and the references in that tree are found then; a failed file doesn't create any of them, warned. A dump writes a file's actors the same way: its root as its `model path=` block, and a node only where it, or something under it, has more than the file provides it. So a track's surfaces each receive their own body in the scene file:

```
actor track
  model path="track/track.glb"
end
actor track/road
  body3d type=static shape=mesh friction=1
end
actor track/ground
  body3d type=static shape=mesh friction=0.7
end
```

`body3d` and `vehicle` are physics' (`wgf_body3d.h`, `wgf_vehicle.h`), and `body2d` and `joint2d` 2D physics' (`wgf_body2d.h`, `wgf_joint2d.h`): each refused until the application has enabled its physics (`wgf_app_enable_physics3d`, `wgf_app_enable_physics2d`; a vehicle also `wgf_app_enable_vehicles`, a body of `type=character` `wgf_app_enable_characters`), and the first one starts it. An `emitter2d` or `emitter3d` likewise requires `wgf_app_enable_emitters`, a `clip2d` `wgf_app_enable_clips`, and a `model path=` `wgf_app_enable_gltf`: each optional part is off until its enable (`wgf_app.h`), and a line that asks for one before then is skipped, with one error naming the call. A convex or mesh body is read from the models at and under its actor, each one's transform, scale included: a glTF file's nodes each their own triangles, and the body created once the files have loaded.

For example, a ship with its flame, a rock prefab and a smaller one from it, and a ship placed:

```
wgf-scene 2
prefab ship
  shape2d polygon=18,0,-12,-11,-6,0,-12,11 outline=2 color=#7FD4FF
  motion damping=0.35 max_speed=420
  behavior name=Ship lives=3 target=@start_gate
end
prefab ship/flame
  emitter2d rate=70 emitting=false life=0.12,0.3 direction=3.14159
end

prefab rock
  shape2d circle=40 outline=2
  collider radius=40 collision_layer=2 collision_mask=5
  behavior name=Rock size=3
end
prefab rock_small
  from rock
  collider radius=11
  behavior size=1
end

actor start_gate
  transform position=400,300,0
end
```

Paths in values name files as `wgf_texture_create` and the others accept them, through the asset layer. A file of more than 4 MB, a line of more than 4096 bytes, an unknown line, kind, component, or key, a second kind, a value of the wrong shape, a duplicate or unknown prefab, a path whose parent isn't above it, a block inside another, a tree deeper than 32, or a block left without its `end`, is refused: the scene file FAILED, each bad line logged with its number.

Room is reserved for structured values (milestone 3's lists and nested data) without giving up a line per fact: a key with `.`, `[`, or `]` in it (`wheels[0].radius=0.34`) is refused now, so it can mean a field of a list or a record later and a file written today doesn't read differently then.

**Version 1** (`wgf-scene 1`, before actors) is refused with a line stating so; `tools/update_scene.py FILE...` updates a file in place. The rule: `entity` becomes `actor`; a block's first kind line is its actor's own, and each further one becomes an actor under it named after its kind (`actor ship/emitter2d`), as a version 1 entity drew each of its kinds from its own place; an unnamed entity with such a part is named `_<n>`; everything else stays the actor's. A block `from` a prefab that adds a kind its prefab hasn't is left for a hand to write, the line named. A JSON form of a scene file, created and read outside the runtime, is ROADMAP's.
