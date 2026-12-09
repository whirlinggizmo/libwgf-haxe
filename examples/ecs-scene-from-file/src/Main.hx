import wgf.*;

/**
	Scenes from their files, in Haxe: a title and a pause menu, each made by one call.

	This is the C example `ecs-scene-from-file`, written the Haxe way. A scene file describes
	a whole scene: its layers in the order they draw, each layer's camera, lights, and actors,
	and the scene's own settings. `Scene.createFromFile` returns the scene at once, and it is
	built when its file is loaded. Code that builds a scene isn't written.

	- `assets/scenes/title.scene`: a 3D layer with its camera, a light, and a cube turned by
	  its motion, under a 2D layer of text.
	- `assets/scenes/pause.scene`: not opaque, so the title shows through it, and pausing, so
	  the cube stops.

	P pauses and resumes. Without a key, it is done every second and a half. Escape quits,
	where quitting means anything (not in a browser).

	Build it with `haxe build.web.hxml` (bin/web/) or
	`haxe build.native.hxml` (bin/native/).
**/
class Main {
	static var title:Scene;
	static var pauseMenu:Scene;
	static var since = 0.0;

	static function main() {
		Window.setTitle("libwgf ecs-scene-from-file (Haxe)");
		// The design size, fitted to any window or page. A desktop window opens at this size.
		Presentation.set(PresentationMode.FIT, 640, 360);
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		Asset.setHost("assets");
		Render.setClearColor(Color.make(20, 24, 36, 255));
		title = Scene.createFromFile("scenes/title.scene");
		pauseMenu = Scene.createFromFile("scenes/pause.scene");
		Stage.pushScene(title); // the change waits for the scene's file
	}

	static function frame() {
		if (App.canQuit() && Keyboard.isPressed(KeyboardKey.ESCAPE))
			App.quit();
		since += Loop.getFrameDeltaTime();
		if ((Keyboard.isPressed(KeyboardKey.P) || since > 1.5) && !Stage.isChanging()) {
			if (Stage.getTopScene() == title)
				Stage.pushScene(pauseMenu);
			else if (Stage.getTopScene() == pauseMenu)
				Stage.popScene();
			since = 0;
		}
		// probes: what an autopilot expects on
		final top = Stage.getTopScene();
		Probe.setValue("scene.top", top == title ? 1 : top == pauseMenu ? 2 : 0);
		Probe.setValue("scene.title_layers", title.getLayerCount());
		Probe.setValue("scene.title_paused", title.getLayerCount() > 0 && title.getLayer(0).isPausedInTree() ? 1 : 0);
		Stage.draw();
	}
}
