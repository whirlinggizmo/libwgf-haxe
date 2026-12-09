import wgf.*;

/**
	The UI pinned over a 3D world, in Haxe: a name tag and a health bar over each of five walkers.

	This is the C example `ui-pinned`, written the Haxe way. It shows two things a game
	usually requires, each a few calls:

	- **A bar over a character.** Each frame, the point over a walker's head is projected to
	  the screen (`camera.worldToScreen`), and a panel of the UI is placed there
	  (`Ui.setPosition`), with a label and a bar in it (`Ui.label`, `Ui.progress`). A head
	  behind the camera hides its tag, and the nearer tags are drawn over the farther.
	- **Widgets drawn from the game's own art.** The panel and the bar are skinned from
	  Kenney's UI Pack (CC0): `Ui.setSkin` names a widget's texture, and `Ui.setSkinBorders`
	  its nine-slice borders, so a tag is sharp at any size.

	A hit's damage number rises from a walker in immediate mode, drawn at its projected point
	(`Draw.text`): the other way to draw 2D over 3D.

	Escape quits, where quitting means anything (not in a browser).

	Build it with `haxe build.web.hxml` (bin/web/) or
	`haxe build.native.hxml` (bin/native/).
**/
class Main {
	static inline var WALKERS = 5;
	static final NAMES = ["Ash", "Bram", "Cleo", "Dov", "Esme"];
	static final COLORS = [[230, 41, 55], [0, 121, 241], [253, 249, 0], [0, 228, 48], [200, 122, 255]]; // each red, green, blue

	static var layer:Layer3d;
	static var camera:Camera3d;
	static final walkers:Array<Shape3d> = [];
	static final health:Array<Float> = [];
	static var t = 0.0;
	static var hitWalker = -1;
	static var hitAge = 2.0; // seconds since the hit; past 1 it is gone
	static var hitAmount = 0;
	static var shown = 0; // the tags drawn in the last frame
	static final head = new Vec3();

	static function main() {
		Window.setTitle("libwgf ui-pinned (Haxe)");
		// The design size, fitted to any window or page. A desktop window opens at this size.
		Presentation.set(PresentationMode.FIT, 900, 700);
		Window.setFlags(WindowFlag.MSAA);
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		Asset.setHost("assets");
		Render.setClearColor(Color.make(24, 28, 36, 255));
		layer = Layer3d.create();
		camera = Camera3d.create();
		camera.setParent(layer);
		layer.setCamera(camera);
		for (i in 0...WALKERS) {
			final walker = Shape3d.create();
			walker.setCube(0.8, 1.8, 0.8);
			walker.setColor(Color.make(COLORS[i][0], COLORS[i][1], COLORS[i][2], 255));
			walker.setParent(layer);
			walkers.push(walker);
			health.push(0.35 + 0.15 * i);
		}

		// the tags' look: a nine-sliced panel, and a bar of a rail and its fill, each with caps
		final panel = Texture.create("ui/kenney/panel.png");
		final rail = Texture.create("ui/kenney/rail.png");
		final railFill = Texture.create("ui/kenney/rail_fill.png");
		Ui.setSkin(UiWidget.PANEL, UiPart.BASE, UiState.NORMAL, panel, 0, 0, 0, 0);
		Ui.setSkinBorders(UiWidget.PANEL, UiPart.BASE, UiState.NORMAL, 12, 12, 12, 12);
		Ui.setSkin(UiWidget.PROGRESS, UiPart.BASE, UiState.NORMAL, rail, 0, 0, 0, 0);
		Ui.setSkinBorders(UiWidget.PROGRESS, UiPart.BASE, UiState.NORMAL, 16, 0, 16, 0);
		Ui.setSkin(UiWidget.PROGRESS, UiPart.FILL, UiState.NORMAL, railFill, 0, 0, 0, 0);
		Ui.setSkinBorders(UiWidget.PROGRESS, UiPart.FILL, UiState.NORMAL, 16, 0, 16, 0);
		Ui.setFill(UiWidget.PROGRESS, UiFill.CLIPPED, UiFrom.LEFT);
		Ui.setStyleValue(UiValue.BAR_WIDTH, 96);
		Ui.setStyleValue(UiValue.BAR_HEIGHT, 16);
		Ui.setStyleValue(UiValue.PADDING, 8);
		Ui.setStyleValue(UiValue.GAP, 4);
		Ui.setStyleColor(UiColor.TEXT, Color.make(60, 64, 76, 255));
		Resource.release(panel); // the style retains its own references
		Resource.release(rail);
		Resource.release(railFill);
	}

	/** Where walker `i`'s head shows: x and y on the screen, and its depth (below 0 behind the camera). **/
	static function headOf(i:Int):Vec3 {
		final at = walkers[i].getPosition();
		return camera.worldToScreen(at.x, at.y + 1.2, at.z, head);
	}

	static function walk(dt:Float) {
		for (i in 0...WALKERS) {
			final radius = 2.0 + 1.2 * i, speed = 0.5 - 0.07 * i;
			final angle = t * speed + 1.3 * i;
			walkers[i].setPosition(Math.cos(angle) * radius, 0.9, Math.sin(angle) * radius);
			health[i] = Math.min(1, health[i] + dt * 0.03); // healing
		}
		hitAge += dt;
		if (hitAge > 1.5) { // another hit, on the next walker
			hitWalker = (hitWalker + 1) % WALKERS;
			hitAmount = 10 + Std.int((t * 37) % 30);
			hitAge = 0;
			health[hitWalker] = Math.max(0, health[hitWalker] - hitAmount / 100);
		}
	}

	/** The tags, farthest first, so the nearer are drawn over them. **/
	static function tags() {
		final depth = [for (i in 0...WALKERS) headOf(i).z];
		final order = [for (i in 0...WALKERS) i];
		order.sort((a, b) -> depth[a] > depth[b] ? -1 : depth[a] < depth[b] ? 1 : a - b);
		shown = 0;
		if (!Ui.begin())
			return;
		for (w in order) {
			final at = headOf(w);
			if (at.z < 0 || at.z > 1)
				continue; // behind the camera, or past its far plane
			Ui.beginPanel('tag$w');
			Ui.setPosition(at.x, at.y, UiAlign.CENTER, UiAlign.END); // its bottom middle there
			Ui.setAlign(UiAlign.CENTER, UiAlign.CENTER);
			Ui.label(NAMES[w], 16);
			Ui.progress(health[w]);
			Ui.endPanel();
			shown++;
		}
		Ui.end();
	}

	/** The last hit's damage, rising from the walker and fading: 2D in immediate mode, drawn at its projected point. **/
	static function damage() {
		if (hitWalker < 0 || hitAge > 1)
			return;
		final from = walkers[hitWalker].getPosition();
		final at = camera.worldToScreen(from.x + 0.5, from.y + 0.4 + hitAge * 0.8, from.z, head);
		if (at.z < 0 || at.z > 1)
			return;
		Draw.text(0, '-$hitAmount', at.x, at.y, 24, Color.make(255, 90, 60, Std.int(255 * (1 - hitAge))));
	}

	static function frame() {
		final dt = Loop.getFrameDeltaTime();
		t += dt;
		if (App.canQuit() && Keyboard.isPressed(KeyboardKey.ESCAPE))
			App.quit();
		walk(dt);
		camera.setPosition(Math.cos(t * 0.15) * 14, 6, Math.sin(t * 0.15) * 14);
		camera.lookAt(0, 1, 0, 0, 1, 0);

		Draw.begin3d(camera);
		Draw.grid(24, 1, Color.get(ColorStock.DARKGRAY));
		Draw.end3d();
		layer.draw();
		damage();
		tags();
		Draw.text(0, "libwgf UI pinned to the world", 12, 12, 24, Color.get(ColorStock.RAYWHITE));
		Draw.text(0, "each tag the screen's UI, placed where its walker's head shows", 12, 42, 16, Color.get(ColorStock.LIGHTGRAY));

		// probes: what an autopilot expects on
		Probe.setValue("ui.tags", shown);
		Probe.setValue("ui.hits", hitWalker + 1);
		Probe.setValue("ui.health0", health[0]);
	}
}
