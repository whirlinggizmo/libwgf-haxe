import wgf.*;

/**
	@NAME@, a libwgf game. `haxe build.web.hxml` builds it for the web (bin/web/), and
	`haxe build.native.hxml` for the desktop (bin/native/).
**/
class Main {
	static var frames = 0;
	static var flips = 0;
	static var world:Layer2d;
	static var ship:Actor;

	static function main() {
		Window.setTitle("@NAME@");
		Presentation.set(PresentationMode.FIT, 800, 600); // the design, fitted to the window or the page
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		#if js
		js.Lib.global.wgfInspect = Main; // the game's state, read by `haxelib run libwgf watch --web` (js:wgfInspect.frames)
		#end
		Asset.setHost("assets"); // the game's files, beside its application everywhere
		Render.setClearColor(Color.make(12, 14, 22, 255));
		world = Layer2d.create();
		// an actor: a shape, which the ecs moves (its motion's spin); the application only sets its intent
		final shape = Shape2d.create();
		shape.setPolygon([18.0, 0, -12, -10, -6, 0, -12, 10]);
		shape.setOutline(2);
		shape.setColor(Color.get(ColorStock.SKYBLUE));
		ship = shape;
		ship.setParent(world);
		ship.setName("ship");
		ship.setPosition(400, 300, 0);
		ship.addComponent(Component.MOTION);
		(ship : Motion).setSpin(0, 0, 1.2);
	}

	static function frame() {
		frames++;
		if (Keyboard.isPressed(KeyboardKey.SPACE)) { // space turns the ship's spin around
			flips++;
			(ship : Motion).setSpin(0, 0, -(ship : Motion).getSpin().z);
		}
		Probe.setValue("frames", frames); // probes: what an autopilot expects on
		Probe.setValue("flips", flips);
		if (frames % 60 == 0)
			Log.message(LogLevel.INFO, 'hello, frame $frames');
		world.draw();
		Draw.text(0, "@NAME@", 12, 12, 20, Color.get(ColorStock.WHITE));
		if (App.canQuit() && Keyboard.isPressed(KeyboardKey.ESCAPE))
			App.quit();
	}
}
