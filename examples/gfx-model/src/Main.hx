import wgf.*;

/**
	A glTF file on a lit layer, in Haxe: a toy car whose parts are found by name and moved.

	This is the C example `gfx-model`, written the Haxe way. It shows a model made from a
	file, and its parts used as any actor is:

	- The model is created at once, and the file's nodes appear under it once it has loaded:
	  a body, a see-through cabin, four wheels, emissive headlights, and a spot light at each.
	- A part is an actor, found by its name (`car.findNode("wheel_fl")`) or by its path from
	  the model (`car.find("toy_car/body/wheel_fl")`). The wheels are turned each frame, and a
	  headlight's light is switched off as any actor is (`setEnabled`).
	- The camera circles, or is flown (`Fly`): free, then in first person, then circling again.

	Controls:
	- H: the headlights' lights, on and off.
	- O: the camera's circling, stopped and started.
	- C: the camera flown free (the mouse looks, WASD or the arrows move, Space and Left
	  Control rise and fall), then in first person (on the ground, at eye height), then
	  circling again.
	- Escape: a flown camera is landed; otherwise it quits, where quitting means anything
	  (not in a browser).

	glTF's loading is an optional part: `App.enableGltf()` is called first in init, here and
	in a game whose models are named only in its scene files (`model path=`).

	Build it with `haxe build.web.hxml` (bin/web/) or
	`haxe build.native.hxml` (bin/native/).
**/
class Main {
	static inline final PATH = "models/toy_car.glb";
	static final WHEELS = ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"];

	static var layer:Layer3d;
	static var camera:Camera3d;
	static var car:Model;
	static var orbit = true;
	static var lights = true;
	static var angle = 0.0;
	static var roll = 0.0;
	static var fly = FlyMode.NONE; // NONE: circling

	static function main() {
		Window.setTitle("libwgf gfx-model (Haxe)");
		// The design size, fitted to any window or page. A desktop window opens at this size.
		Presentation.set(PresentationMode.FIT, 1000, 600);
		Window.setFlags(WindowFlag.MSAA);
		Window.setResizable(true);
		Debug.setFpsStyle(0, 12, 10, 16, Color.make(0, 255, 0, 255));
		Debug.setFpsVisible(true);
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		// the car is a glTF file: off until enabled, first in init (wgf_app.h)
		App.enableGltf();
		Asset.setHost("assets");
		Render.setClearColor(Color.make(20, 22, 28, 255));

		camera = Camera3d.create();
		layer = Layer3d.create();
		layer.setCamera(camera);
		layer.setAmbient(Color.get(ColorStock.WHITE), 0.2);
		final sun = Light.create(LightType.DIRECTIONAL);
		sun.lookAt(-0.5, -1, -0.4, 0, 1, 0); // from the origin, shining that way
		sun.setIntensity(2);
		sun.setParent(layer);

		final plane = Mesh.createPlane(14, 14, 0);
		final floor = Model.create(plane);
		Resource.release(plane); // the model retains its own reference
		final ground = Material.create(MaterialShading.PBR);
		ground.setVec4("base_color", 0.12, 0.12, 0.13, 1);
		ground.setFloat("roughness", 0.9);
		floor.setMaterial(-1, ground);
		Resource.release(ground);
		floor.setParent(layer);

		final mesh = Mesh.create(PATH); // loading: its model doesn't draw anything until it is READY
		car = Model.create(mesh);
		Resource.release(mesh);
		car.setParent(layer);
	}

	/** The camera circling, flown free, or walked in first person, in that order. **/
	static function nextCamera() {
		fly = fly == FlyMode.NONE ? FlyMode.FREE : fly == FlyMode.FREE ? FlyMode.FIRST_PERSON : FlyMode.NONE;
		final flown:Fly = camera;
		if (fly == FlyMode.FIRST_PERSON) { // down to eye height, looking level
			final at = camera.getPosition();
			camera.setPosition(at.x, 1.2, at.z);
			flown.setLook(flown.getLook().x, 0);
		}
		flown.setMode(fly);
	}

	static function frame() {
		final dt = Loop.getFrameDeltaTime();
		// loaded: its mesh READY, and with that its nodes created
		final loaded = Resource.getStatus(car.getMesh()) == ResourceStatus.READY;
		if (Keyboard.isPressed(KeyboardKey.ESCAPE) && fly != FlyMode.NONE) {
			fly = FlyMode.NONE; // landed: circling again
			(camera : Fly).setMode(fly);
		} else if (App.canQuit() && Keyboard.isPressed(KeyboardKey.ESCAPE))
			App.quit();
		if (Keyboard.isPressed(KeyboardKey.C))
			nextCamera();
		if (Keyboard.isPressed(KeyboardKey.O))
			orbit = !orbit;
		if (loaded && Keyboard.isPressed(KeyboardKey.H)) {
			lights = !lights;
			// by its path from the model: each name on the way, joined by /
			car.find("toy_car/body/headlight_l/headlight_l_beam").setEnabled(lights);
			car.find("toy_car/body/headlight_r/headlight_r_beam").setEnabled(lights);
		}
		if (fly == FlyMode.NONE) { // a flown camera is moved by Fly, before the frame
			if (orbit)
				angle += dt * 0.25;
			camera.setPosition(7 * Math.sin(angle), 3, 7 * Math.cos(angle));
			camera.lookAt(0, 0.5, 0, 0, 1, 0);
		}
		roll += dt * 3;
		var wheels = 0;
		if (loaded)
			for (name in WHEELS) {
				final wheel = car.findNode(name); // by its name alone, at any depth
				if (wheel.isNone())
					continue;
				wheel.setRotation(roll, 0, 0);
				wheels++;
			}

		layer.draw();
		Draw.text(0, loaded ? 'libwgf glTF model: $PATH' : 'libwgf glTF model: loading $PATH', 12, 36, 20, Color.get(ColorStock.RAYWHITE));
		Draw.text(0, "O: the camera   C: fly it   H: the headlights" + (App.canQuit() ? "   ESC: quit" : ""), 12, 64, 16,
			Color.get(ColorStock.LIGHTGRAY));
		if (fly != FlyMode.NONE)
			Draw.text(0,
				fly == FlyMode.FREE ? "free: mouse looks, WASD moves, Space / Ctrl up and down, ESC lands" : "first person: mouse looks, WASD walks, ESC lands",
				12, 86, 16, Color.get(ColorStock.GRAY));

		// probes: what an autopilot expects on
		Probe.setValue("model.loaded", loaded ? 1 : 0);
		Probe.setValue("model.wheels", wheels);
		Probe.setValue("model.lights", lights ? 1 : 0);
		Probe.setValue("model.beam_on", loaded && car.find("toy_car/body/headlight_l/headlight_l_beam").isEnabled() ? 1 : 0);
		Probe.setValue("model.fly", fly);
	}
}
