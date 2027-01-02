import wgf.*;
using StringTools;

/**
	The feature test: one test reaching every call of libwgf's public API through the
	binding, on every target (hxcpp natively, headless; JS under node on the headless host;
	JS in a browser on the full host), every component in a scene with them. Each section
	is a group of calls with what it can check where the answer is the same everywhere; a
	call whose answer is the platform's (a window's position headless, a pad that isn't
	there) is made and its answer left alone. Built with -D wgf_reach, the binding counts
	every call, and the run fails naming any it never made (the binding's check, tools/Check.hx).
**/
class Rock extends Behavior {
	public static var made = 0;
	public static var hits = 0;

	override function onCreate()
		made++;

	override function onTriggerEnter(other:Actor, layer:Int)
		hits++;
}

class Sleeper extends Behavior {
	public static var ticks = 0;
	public static var drawn = 0;
	public static var subject:Actor;

	override function onTick(dt:Float)
		ticks++;

	override function onFrame(dt:Float)
		drawn++;
}

class Title extends Behavior {
	public static var entered = 0;
	public static var exited = 0;

	override function onSceneEnter(from:Actor)
		entered++;

	override function onSceneExit(to:Actor)
		exited++;
}

class Hinge extends Behavior {
	public static var broken = 0;
	public static var heldToWorld = false;

	override function onJointBreak(target:Actor) {
		broken++;
		heldToWorld = target.isNone();
	}
}

class Main {
	// made before the run, as a game's constants are
	static final early = Quat.fromEuler(new Vec3(0.1, 0.2, -0.3));
	static var failures = 0;
	static var frames = 0;
	static var world:Layer2d;
	static var hud:Layer2d;
	static var camera:Camera2d;
	static var tiles:Texture;
	static var car:Model = 0; // a section type starts as none, as a handle does
	static var robot:Model = 0; // a skinned, animated glTF file's root
	static var gems:Sheet = 0; // an atlas, TexturePacker's hash
	static var uiIcon:Texture = 0; // a view of tiles: one of its cells, the UI's picture
	static var uiTarget:Texture = 0; // a render target with a UI of its own
	static var island:Tilemap = 0; // a Tiled map, gfx-tilemap's
	static var font:Font;
	static var pixelFont:Font = 0; // a bitmap font, a BMFont's .fnt and its page
	static var picture:Image = 0; // an image on the CPU, loaded from a file
	static var checks:Image = 0; // an image made in code
	static var checksTexture:Texture = 0; // a texture made from it
	static var tilesRead:TextureRead = 0; // a texture loaded from a file, read back
	static var menu:Document;
	static var menuDone = false;
	static var click:Sound;
	static var music:Sound;
	static var voice:Voice;
	static var scene:SceneFile;
	static var instantiated = false;
	static var whole:Scene;
	static var wholeBuilt = false;
	static var nav:Navmesh = 0;
	static var navFound = false;
	static final followers:Array<NavAgent> = [];
	static var walked = false;
	static var agentsArrived = false;
	static var tasks:Array<FsTask> = [];
	static var ensure:AssetTask;
	static var group:AssetTask;
	static var ping:AssetTask;
	static var fieldText:TextBuffer = 0; // the UI's text fields' buffers, made at the first frame
	static var secretText:TextBuffer = 0;
	static var reported = false;
	static var http:HttpTask = 0; // a request to a port that refuses it, polled until it isn't PENDING
	static var socket:Websocket = 0; // a WebSocket to the same port
	static var networkFinished = false;
	// with libwgf's test server (wgf-echo), which the check starts: a WebSocket and a WebTransport session to it
	static var echoSocket:Websocket = 0;
	static var echoSession:Webtransport = 0;
	static var echoed = {text: false, data: false, datagram: false, message: false, socketClosed: false, sessionClosed: false};
	static var echoFinished = true;
	// the server's side: listeners in this process, with clients of the binding's own
	static var wsListener:NetListener = 0;
	static var wsClient:Websocket = 0;
	static var wsRefused:Websocket = 0;
	static var wtListener:NetListener = 0;
	static var wtClient:Webtransport = 0;
	static var served = {wsClosed: 0, wsWelcomed: false, wsDone: true, wtClosed: 0, wtWelcomed: false, wtDone: true};
	static var listenFinished = true;

	static function expect(ok:Bool, what:String, ?pos:haxe.PosInfos):Void {
		if (!ok) {
			failures++;
			Log.message(LogLevel.ERROR, 'FAIL (line ${pos.lineNumber}): $what');
		}
	}

	static function near(a:Float, b:Float):Bool
		return Math.abs(a - b) < 1e-3;

	static function main():Void {
		Window.setTitle("feature-test");
		Window.setSize(640, 360);
		Window.setMaxDpiScale(2);
		#if wgf_headless
		// headless, the run is stepped by the test's own loop: wgf_app_start, then wgf_app_step
		if (!Runtime.start(init, tick, frame, shutdown))
			Log.message(LogLevel.ERROR, "feature test: the run was refused");
		#if js
		// under node a frame a turn of its event loop, so a request and a WebSocket settle between frames
		function next():Void
			if (App.step())
				haxe.Timer.delay(next, 0);
		next();
		#else
		while (App.step()) {}
		#end
		#else
		if (!Runtime.run(init, tick, frame, shutdown))
			Log.message(LogLevel.ERROR, "feature test: the run was refused");
		#end
		#if sys
		// natively the run returns once libwgf has shut down: exiting in shutdown, before it,
		// left RmlUi's documents alive at the process's exit, and its pools asserted
		Sys.exit(reported && failures == 0 ? 0 : 1);
		#end
	}

	// ---- init: everything that doesn't require a frame ------------------------------------------

	static function init():Void {
		expect(!Runtime.run(init, tick, frame, shutdown) && !Runtime.start(init, tick, frame, shutdown),
			"a second run refused, while one goes");
		expect(!App.step() && !App.stop(), "a step and a stop refused inside the run's callbacks");
		enables();
		core();
		rotations();
		collide2d();
		tweens();
		platform();
		assets();
		audio();
		gfx();
		images();
		ecs();
		navmesh();
		physics();
		physics2d();
	}

	/** The optional parts: each refused before its enable (wgf_app.h), and each enabled. **/
	static function enables():Void {
		expect(!App.isEmittersEnabled() && Emitter2d.create().isNone(), "an emitter refused before its enable");
		expect(!App.isPhysics3dEnabled() && !Physics3d.setGravity(0, -9.81, 0), "physics refused before its enable");
		expect(!App.isClipsEnabled() && Clip2d.create().isNone(), "a clip refused before its enable");
		expect(!App.isTrailsEnabled() && Trail3d.create().isNone(), "a trail refused before its enable");
		expect(!App.isDecalsEnabled() && Decal3d.create(cast 0).isNone(), "a decal refused before its enable");
		expect(!App.isArcade2dEnabled() && !App.isArcade3dEnabled() && !App.isBitmapFontsEnabled() && !App.isCharactersEnabled()
			&& !App.isEnvironmentsEnabled() && !App.isGltfEnabled() && !App.isPhysics2dEnabled() && !App.isShadowsEnabled()
			&& !App.isVehiclesEnabled(), "every optional part off at the start");
		expect(App.enableArcade2d() && App.enableArcade3d() && App.enableBitmapFonts() && App.enableCharacters() && App.enableEmitters()
			&& App.enableEnvironments() && App.enableGltf() && App.enablePhysics2d() && App.enablePhysics3d() && App.enableShadows()
			&& App.enableVehicles() && App.enableClips() && App.enableTrails() && App.enableDecals(), "the optional parts enabled");
		expect(App.isArcade2dEnabled() && App.isArcade3dEnabled() && App.isBitmapFontsEnabled() && App.isCharactersEnabled()
			&& App.isEmittersEnabled() && App.isEnvironmentsEnabled() && App.isGltfEnabled() && App.isPhysics2dEnabled()
			&& App.isPhysics3dEnabled() && App.isShadowsEnabled() && App.isVehiclesEnabled() && App.isClipsEnabled()
			&& App.isTrailsEnabled() && App.isDecalsEnabled(), "each reported as enabled");
	}

	static function collide2d():Void {
		final hit:Array<Float> = [0, 0, 0, 0, 0, 0];
		final out:Array<Float> = [0, 0, 0, 0, 0, 0];
		final square:Array<Float> = [0, 0, 10, 0, 10, 10, 0, 10];
		final shifted:Array<Float> = [8, 2, 18, 2, 18, 12, 8, 12];
		expect(Collide2d.rectRect(0, 0, 10, 10, 8, 2, 10, 10, hit) && near(hit[2], 2), "rectangles overlapping");
		expect(Collide2d.circleCircle(0, 0, 5, 8, 0, 5, hit) && Collide2d.circleRect(5, -2, 3, 0, 0, 10, 10, hit)
			&& Collide2d.circleSegment(5, 1, 2, 0, 0, 10, 0, hit) && Collide2d.circlePolygon(5, 12, 3, square, hit)
			&& Collide2d.polygonPolygon(square, shifted, hit), "circles and polygons overlapping");
		expect(Collide2d.pointInRect(1, 1, 0, 0, 10, 10) && Collide2d.pointInCircle(1, 1, 0, 0, 2)
			&& Collide2d.pointInTriangle(2, 1, 0, 0, 10, 0, 0, 10) && Collide2d.pointInPolygon(5, 5, square), "points in shapes");
		expect(Collide2d.segmentSegment(0, 5, 10, 5, 4, 0, 4, 10, hit) && near(hit[5], 0.4), "segments crossing");
		{ // 3D shapes and rays, and splines
			final hit3:Array<Float> = [0, 0, 0, 0, 0, 0, 0, 0];
			expect(Collide3d.pointInBox(1, 1, 1, 0, 0, 0, 2, 2, 2) && Collide3d.pointInSphere(0, 0.5, 0, 0, 0, 0, 1)
				&& Collide3d.boxBox(0, 0, 0, 2, 2, 2, 1, 0, 0, 3, 2, 2, hit3) && Collide3d.sphereSphere(0, 0, 0, 1, 1.5, 0, 0, 1, hit3)
				&& Collide3d.sphereBox(0, 2.5, 0, 1, -1, -1, -1, 1, 2, 1, hit3), "3D points and overlaps");
			expect(Collide3d.raySphere(-5, 0, 0, 1, 0, 0, 0, 0, 0, 1, hit3) && near(hit3[7], 4)
				&& Collide3d.rayBox(0, 5, 0, 0, -1, 0, -1, -1, -1, 1, 1, 1, hit3)
				&& Collide3d.rayTriangle(1, 1, 0, 0, 0, 1, [0, 0, 5, 4, 0, 5, 0, 4, 5], hit3) && near(hit3[7], 5), "rays");
			expect(Collide3d.sweepBoxBox(0, 0, 0, 1, 1, 1, 5, 0, 0, 3, 0, 0, 4, 1, 1, hit3)
				&& Collide3d.sweepSphereSphere(0, 0, 0, 1, 5, 0, 0, 4, 0, 0, 1, hit3), "3D sweeps meeting");
			final moved:Array<Float> = [for (_ in 0...9) 0];
			expect(Collide3d.moveBoxes(0, 1, 0, 1, 2, 1, 0, -2, 0, [-5, 0, -5, 5, 1, 5], moved) && near(moved[1], 1),
				"a box moved onto a box, stopped on it");
			expect(Collide3d.moveCells(0, 2, 0, 1, 3, 1, 0, -2, 0, 1, [1, 1, 1, 1], 2, 2, moved) && near(moved[1], 1),
				"a box moved onto cells, stopped on them");
			final path:Array<Float> = [0, 0, 5, 10, 10, 0];
			expect(Spline.getSegmentCount(SplineKind.BEZIER_QUADRATIC, path) == 1
				&& near(Spline.getPoint(SplineKind.BEZIER_QUADRATIC, path, 0.5).y, 5), "a spline's point");
		}
		expect(Collide2d.rayRect(-10, 5, 20, 0, 0, 0, 10, 10, hit) && Collide2d.rayCircle(-10, 0, 20, 0, 0, 0, 2, hit)
			&& Collide2d.sweepRectRect(-20, 0, 10, 10, 20, 0, 0, 0, 10, 10, hit)
			&& Collide2d.sweepCircleCircle(-10, 0, 1, 20, 0, 0, 0, 1, hit), "rays and sweeps");
		expect(Collide2d.moveRects(10, 80, 16, 16, 0, 10, [0, 100, 200, 10], out) && near(out[1], 84) && out[5] == 1,
			"moved onto a floor");
		final cells = [for (i in 0...20) i >= 10 ? 1 : 0];
		expect(Collide2d.moveCells(20, -10, 16, 16, 0, 40, 16, cells, 10, out) && near(out[1], 0) && out[5] == 1,
			"moved onto a row of cells");
	}

	static function tweens():Void {
		expect(near(Easing.apply(Easing.QUAD_IN, 0.5), 0.25) && near(Easing.apply(Easing.BOUNCE_OUT, 1), 1), "easing");
		final number = Tween.create(0, 10, 1, Easing.LINEAR);
		expect(number.setDelay(0.1) && near(number.getDelay(), 0.1) && number.setRepeat(1) && number.getRepeat() == 1
			&& number.setYoyo(true) && number.isYoyo() && number.setPaused(true) && number.isPaused() && number.setPaused(false),
			"a number's tween, its delay, repeat, yoyo, and pause");
		expect(number.setSuspendable(false) && !number.isSuspendable() && number.setSuspendable(true),
			"a number's tween not suspendable, through the game's suspension");
		number.getValue();
		number.destroy();
		final mover = Actor.create();
		final moving = Tween.move(mover, 1, 2, 3, 0.5, Easing.SINE_OUT);
		final turning = Tween.rotate(mover, 0, 1, 0, 0.5, Easing.BACK_OUT);
		final growing = Tween.scale(mover, 2, 2, 2, 0.5, Easing.ELASTIC_OUT);
		expect(moving.isAlive() && turning.isAlive() && growing.isAlive(), "an actor moved, turned, and scaled");
		final drawn = Texture.createBlank(2, 2);
		final pixels = haxe.io.Bytes.alloc(16);
		pixels.fill(0, 16, 255);
		expect(drawn.getWidth() == 2 && drawn.write(pixels) && !drawn.write(pixels), "a texture made in code, written once a frame");
		final box = Mesh.createCube(2, 4, 6), boxed:Model = Model.create(box);
		expect(near(box.getBoundsMax().z, 3) && near(box.getBoundsMin().y, -2) && near(boxed.getBoundsMax().y, 2)
			&& near(boxed.getBoundsMin().x, -1), "a mesh's and a model's bounds");
		boxed.destroy(ActorDestroy.DESTROY_CHILDREN);
		mover.destroy(ActorDestroy.DESTROY_CHILDREN);
	}

	static function core():Void {
		expect(Version.get() != "" && Version.getMajor() >= 0 && Version.getMinor() >= 0 && Version.getPatch() >= 0,
			"the version");
		Log.setLevel(LogLevel.INFO);
		expect(Log.getLevel() == LogLevel.INFO, "the log level");
		expect(Log.setHistory(4) && Log.getHistory() == 4, "log lines kept");
		Log.message(LogLevel.WARN, "kept for the game");
		expect(Log.getHistoryCount() == 1 && Log.getHistoryLine(0) == "kept for the game" && Log.getHistoryLevel(0) == LogLevel.WARN,
			"a line kept, read back");
		Log.clearHistory();
		Log.setHistory(0);
		Log.message(LogLevel.INFO, "feature-test begins");
		Log.messageSource(LogLevel.DEBUG, "Main.hx", 1, "a line at its source, below the level shown");
		expect(Identity.setCompany("Whirling Gizmo") && Identity.getCompany() == "Whirling Gizmo", "the company");
		expect(Identity.setProduct("feature-test") && Identity.getProduct() == "feature-test", "the product");
		Rng.GLOBAL.setSeed(7);
		expect(Rng.GLOBAL.getSeed() == 7, "the seed");
		final f = Rng.GLOBAL.nextFloat(), r = Rng.GLOBAL.nextRange(2, 3), i = Rng.GLOBAL.nextInt(1, 6);
		expect(f >= 0 && f < 1 && r >= 2 && r <= 3 && i >= 1 && i <= 6, "random numbers in range");
		final deck = [1, 2, 3, 4];
		expect(Rng.GLOBAL.shuffle(deck) == 4, "a shuffle");
		final own = Rng.create(5);
		expect(own.getSeed() == 5 && own.setSeed(6) && own.nextFloat() < 1
			&& own.nextRange(2, 3) >= 2 && own.nextInt(1, 6) >= 1 && own.shuffle(deck) == 4,
			"a game's own generator");
		own.destroy();
		final hued = Color.makeHsv(120, 1, 1, 255);
		expect(near(Color.getHue(hued), 120) && near(Color.getSaturation(hued), 1) && near(Color.getValue(hued), 1)
			&& Color.brighten(hued, 0.5) != hued && Color.multiply(hued, Color.get(ColorStock.WHITE)) == hued, "color math");
		expect(!App.hasOption("wgf-feature-missing") && App.getOption("wgf-feature-missing") == ""
			&& App.getOptionInt("wgf-feature-missing", 3) == 3 && App.getOptionFloat("wgf-feature-missing", 1.5) == 1.5,
			"an option not given");
		expect(Time.getSeconds() >= 0, "the time");
		expect(Probe.setValue("feature.answer", 42) && Probe.hasValue("feature.answer") && Probe.getValue("feature.answer") == 42,
			"a probe");
		expect(Probe.getCount() >= 1 && Probe.getName(0) != "", "the probes listed");
		expect(Probe.setText("feature.screen", "title") && Probe.getText("feature.screen") == "title"
			&& Probe.getText("feature.answer") == "", "a text probe");
		// the root is the application's directory, or "" (the working directory) where that can't be told
		expect(Fs.setRoot(Fs.getRoot()), "the storage's root, set to itself");
		tasks.push(Fs.mkdir("feature"));
		tasks.push(Fs.list("feature"));
		tasks.push(Fs.write("feature/a.txt", haxe.io.Bytes.ofString("feature")));
		expect(Resource.setLoadBudget(4) && near(Resource.getLoadBudget(), 4), "the load budget");
		expect(Resource.getPendingCount() >= 0 && Resource.getFailedCount() >= 0, "how many are loading, and how many failed");
	}

	/** The binding's own rotations (Quat), against what wgf_quat.h's calls return for the same arguments. **/
	static function rotations():Void {
		function is(q:Quat, x:Float, y:Float, z:Float, w:Float, what:String, ?pos:haxe.PosInfos)
			expect(Math.abs(q.x - x) < 1e-5 && Math.abs(q.y - y) < 1e-5 && Math.abs(q.z - z) < 1e-5 && Math.abs(q.w - w) < 1e-5,
				'$what: $q', pos);
		function at(v:Vec3, x:Float, y:Float, z:Float, what:String, ?pos:haxe.PosInfos)
			expect(Math.abs(v.x - x) < 1e-5 && Math.abs(v.y - y) < 1e-5 && Math.abs(v.z - z) < 1e-5, '$what: $v', pos);
		final up = new Vec3(0, 1, 0);
		final a = Quat.fromAxisAngle(new Vec3(1, 2, -2), 1.1), b = Quat.fromEuler(new Vec3(0.4, -0.9, 2.5));
		final n = new Quat(-b.x, -b.y, -b.z, -b.w); // b's turn, the long way round
		is(new Quat(), 0, 0, 0, 1, "a new rotation is the identity");
		is(Quat.identity(), 0, 0, 0, 1, "the identity");
		is(a, 0.1742291, 0.3484582, -0.3484582, 0.8525245, "a turn about an axis");
		is(Quat.fromAxisAngle(new Vec3(), 1), 0, 0, 0, 1, "a turn about no axis");
		is(b, 0.460956, 0.03534462, 0.8647255, 0.1962655, "a rotation from angles");
		at(b.toEuler(), 0.4, -0.9, 2.5, "its angles");
		at(Quat.fromEuler(new Vec3(0.3, Math.PI / 2, 0.5)).toEuler(), 0, 1.570796, -0.2, "gimbal lock's angles, y up");
		at(Quat.fromEuler(new Vec3(0.3, -Math.PI / 2, 0.5)).toEuler(), 0, -1.570796, -0.8, "gimbal lock's angles, y down");
		is(a.mul(b), 0.7408082, -0.2127617, 0.5143436, 0.3760138, "b, then a");
		expect(Math.abs(a.dot(b) + 0.04137142) < 1e-5, "the dot product");
		is(a.conjugate(), -0.1742291, -0.3484582, 0.3484582, 0.8525245, "the inverse");
		is(new Quat(1, -2, 3, 4).normalize(), 0.1825742, -0.3651484, 0.5477225, 0.7302967, "length 1");
		is(new Quat(0, 0, 0, 0).normalize(), 0, 0, 0, 1, "a zero quaternion normalized");
		at(a.rotate(new Vec3(3, -1, 2)), 1.772792, -3.194418, -0.8080223, "a vector rotated");
		is(a.slerp(b, 0.3), -0.05131549, 0.2903609, -0.6893381, 0.6617177, "slerp");
		is(a.slerp(n, 0.8), -0.3813, 0.07175957, -0.9188268, 0.07223691, "slerp, the shorter arc");
		is(a.slerp(Quat.fromAxisAngle(new Vec3(1, 2, -2), 1.12), 0.5), 0.1756478, 0.3512956, -0.3512956, 0.8499004, "slerp, nearly the same");
		is(a.nlerp(b, 0.3), -0.02112359, 0.3018722, -0.6512327, 0.6959332, "nlerp");
		is(a.nlerp(n, 0.3), -0.02112359, 0.3018722, -0.6512327, 0.6959332, "nlerp, the shorter arc");
		is(Quat.lookRotation(new Vec3(1, -1, -2), up), -0.2031377, -0.2246927, -0.04795431, 0.9518134, "looking ahead");
		is(Quat.lookRotation(new Vec3(0.1, 0.2, 3), up), -0.0005540947, 0.999308, -0.03325491, -0.01665051, "looking behind");
		is(Quat.lookRotation(new Vec3(0.1, 0.2, 3), new Vec3(0, -1, 0)), 0.999308, 0.0005540947, -0.01665051, 0.03325491,
			"looking behind, upside down");
		is(Quat.lookRotation(new Vec3(0.1, 0.2, -3), new Vec3(0, -1, 0)), -0.01665051, -0.03325491, 0.999308, -0.0005540947,
			"looking ahead, upside down");
		is(Quat.lookRotation(new Vec3(0, 2, 0), up), 0, 0, 0, 1, "looking along up");
		is(Quat.lookRotation(new Vec3(), up), 0, 0, 0, 1, "looking nowhere");
		is(Quat.fromTo(new Vec3(1, 2, 3), new Vec3(-2, 1, 4)), 0.1581523, -0.3163046, 0.1581523, 0.9219149, "one direction to another");
		is(Quat.fromTo(new Vec3(0, 2, 1), new Vec3(0, -4, -2)), 0, -0.4472136, 0.8944272, 0, "to the opposite direction");
		is(Quat.fromTo(new Vec3(2, 0, 0), new Vec3(-1, 0, 0)), 0, 0, -1, 0, "to the opposite direction, along x");
		is(Quat.fromTo(new Vec3(), up), 0, 0, 0, 1, "from no direction");
		// the one filled may be one of the call's own
		final into = new Quat(a.x, a.y, a.z, a.w), v = new Vec3(3, -1, 2);
		expect(into.mul(b, into) == into && a.rotate(v, v) == v, "the ones passed are filled");
		is(into, 0.7408082, -0.2127617, 0.5143436, 0.3760138, "a product filled in place");
		at(v, 1.772792, -3.194418, -0.8080223, "a vector rotated in place");
		// the same bits on every target: a turn, eased and multiplied over and over, ends on these very numbers
		final q = new Quat(), step = Quat.fromEuler(early.toEuler());
		for (i in 0...1000)
			q.mul(step, q).slerp(Quat.fromAxisAngle(new Vec3(1, i % 7, -2), i * 0.37), 0.3, q);
		expect(q.x == 0.06075455104527742 && q.y == 0.4232063605460936 && q.z == -0.2723429087593296 && q.w == -0.8619945481087014,
			'the same bits as every other target: $q');
		// an actor's angles are the ones fromEuler accepts: its -z turned the same way
		final actor = Actor.create();
		actor.setRotation(0.4, -0.9, 2.5);
		final ahead = b.rotate(new Vec3(0, 0, -1));
		at(actor.getWorldDirection(0, 0, -1), ahead.x, ahead.y, ahead.z, "an actor turned by the same angles");
		actor.destroy(ActorDestroy.DESTROY_CHILDREN);
	}

	/** Audio effects on a bus: a filter, a delay, and a reverb, each set and read back. **/
	static function effects():Void {
		final bus = Bus.create(Bus.getEffects());
		final filter = Effect.createFilter(bus, FilterKind.LOW_PASS), echo = Effect.createDelay(bus), room = Effect.createReverb(bus);
		expect(filter.getKind() == EffectKind.FILTER && echo.getKind() == EffectKind.DELAY && room.getKind() == EffectKind.REVERB
			&& filter.getBus() == bus, "three effects on a bus");
		expect(filter.isEnabled() && filter.setEnabled(false) && !filter.isEnabled() && filter.setEnabled(true), "an effect switched off and on");
		expect(filter.setFilterKind(FilterKind.HIGH_PASS) && filter.getFilterKind() == FilterKind.HIGH_PASS
			&& filter.setCutoff(800) && near(filter.getCutoff(), 800) && filter.setResonance(2) && near(filter.getResonance(), 2),
			"a filter's kind, cutoff, and resonance");
		expect(echo.setDelayTime(0.25) && near(echo.getDelayTime(), 0.25) && echo.setFeedback(0.5) && near(echo.getFeedback(), 0.5),
			"a delay's time and feedback");
		expect(room.setRoomSize(0.7) && near(room.getRoomSize(), 0.7) && room.setDamping(0.3) && near(room.getDamping(), 0.3)
			&& room.setMix(0.4) && near(room.getMix(), 0.4), "a reverb's size, damping, and mix");
		filter.destroy();
		expect(!filter.isAlive() && echo.isAlive(), "an effect destroyed");
		bus.destroy();
	}

	/** HTTP and a WebSocket, to a local port that refuses them: each fails, at a frame's start. **/
	static function network():Void {
		expect(Http.setTimeout(5) && near(Http.getTimeout(), 5), "a request's timeout");
		http = Http.request("POST", "http://127.0.0.1:9/", "Content-Type: text/plain", haxe.io.Bytes.ofString("feature"));
		expect(!http.isNone() && http.getStatus() == HttpTaskStatus.PENDING, "a request made, pending");
		socket = Websocket.create("ws://127.0.0.1:9/");
		expect(!socket.isNone() && socket.getStatus() == WebsocketStatus.CONNECTING && !socket.sendText("hello")
			&& !socket.sendData(haxe.io.Bytes.ofString("hi")) && socket.getMessageCount() == 0 && !socket.popMessage(),
			"a WebSocket connecting: nothing sent or received yet");
		webTransport();
	}

	/**
		A WebTransport session to the same port, read before it opens and destroyed then. Its
		result isn't awaited: a session without MsQuic, or under node, is CLOSED at once, and one
		that isn't answered is given up only after 10 seconds.
	**/
	static function webTransport():Void {
		expect(Webtransport.create("http://127.0.0.1:9/", null).isNone(), "a WebTransport session refused an http URL");
		final session = Webtransport.create("https://127.0.0.1:9/", null);
		final status = session.getStatus();
		expect(!session.isNone() && (status == WebtransportStatus.CONNECTING || status == WebtransportStatus.CLOSED),
			"a WebTransport session made, connecting or closed");
		expect(!session.sendDatagram(haxe.io.Bytes.ofString("hi")) && !session.sendMessage(haxe.io.Bytes.ofString("hello"))
			&& session.getMaxDatagramSize() == 0 && session.getStat(NetStat.RTT) == Net.STAT_NONE,
			"a WebTransport session that isn't open: nothing sent, without statistics");
		expect(session.getDatagramCount() == 0 && session.getMessageCount() == 0 && !session.popDatagram() && !session.popMessage()
			&& session.getDataSize() == 0 && session.getData().length == 0, "a WebTransport session without traffic");
		expect(status == WebtransportStatus.CLOSED || session.getCloseCode() == 0, "a close code only once CLOSED");
		session.getCloseReason();
		expect(session.destroy() && !session.isAlive(), "a WebTransport session destroyed");
	}

	/**
		Every call of a listener without an event or a session: a listener just made (`live`) or
		none. Each reads none, and nothing is answered or sent.
	**/
	static function idle(listener:NetListener, live:Bool):Void {
		expect(listener.update() == live && !listener.popEvent() && listener.getEventType() == NetEventType.NONE
			&& listener.getEventSession().isNone(), (live ? "a listener" : "none") + ": updated, without an event");
		expect(listener.getData().length == 0 && listener.getDataSize() == 0 && !listener.isEventText()
			&& listener.getEventCloseCode() == 0 && listener.getEventCloseReason() == "", "an event's getters, without one");
		final none:NetSession = 0;
		expect(!listener.acceptSession(none) && !listener.rejectSession(none, 403) && listener.getSessionKind(none) == NetSessionKind.NONE
			&& listener.getSessionPath(none) == "" && listener.getSessionOrigin(none) == "" && listener.getSessionAddress(none) == ""
			&& listener.getSessionStat(none, NetStat.RTT) == Net.STAT_NONE, "a session's calls, on none");
		expect(!listener.sendMessage(none, haxe.io.Bytes.ofString("hi"), true) && !listener.sendDatagram(none, haxe.io.Bytes.ofString("hi"))
			&& listener.getMaxDatagramSize(none) == 0 && !listener.closeSession(none, 4000, null), "nothing sent to none");
	}

	/**
		The server's side: a listener of each kind on a free port, each with a client of the
		binding's own as its other end, in this process. A WebTransport listener is made where the
		check names a certificate (WGF_FEATURE_CERT, WGF_FEATURE_KEY, and WGF_FEATURE_CERT_HASH,
		its SHA-256). Under node a listener isn't made: the listener is native systems' alone.
	**/
	static function listen():Void {
		expect(!Net.update(), "net's update refused while libwgf's frame runs: the frame advances the clients");
		#if js
		final none = NetListener.createWebsocket(Net.PORT_ANY, null, null);
		expect(none.isNone() && NetListener.createWebtransport(Net.PORT_ANY, "cert.pem", "key.pem").isNone(),
			"a listener refused under node");
		expect(!none.destroy() && none.getPort() == 0 && none.getKind() == NetSessionKind.NONE, "none: not a listener");
		idle(none, false);
		#else
		expect(NetListener.createWebsocket(Net.PORT_ANY, "cert.pem", "key.pem").isNone(),
			"a WebSocket listener refused a certificate that can't be read");
		expect(NetListener.createWebtransport(Net.PORT_ANY, null, null).isNone(), "a WebTransport listener refused without a certificate");
		wsListener = NetListener.createWebsocket(Net.PORT_ANY, null, null);
		expect(!wsListener.isNone() && wsListener.getPort() > 0 && wsListener.getKind() == NetSessionKind.WEBSOCKET,
			"a WebSocket listener on a free port");
		idle(wsListener, true);
		final at = 'ws://127.0.0.1:${wsListener.getPort()}';
		wsClient = Websocket.create('$at/play?token=abc');
		wsRefused = Websocket.create('$at/play?token=bad');
		final cert = env("WGF_FEATURE_CERT"), key = env("WGF_FEATURE_KEY");
		if (cert != "") {
			// wss://: its client of the binding's isn't made, as a wss server's certificate is always
			// verified, and the test certificate is its own signer's
			expect(NetListener.createWebsocket(Net.PORT_ANY, cert, null).isNone(), "a certificate without its key refused");
			final secure = NetListener.createWebsocket(Net.PORT_ANY, cert, key);
			expect(!secure.isNone() && secure.getPort() > 0 && secure.getKind() == NetSessionKind.WEBSOCKET && secure.destroy(),
				"a WebSocket listener serving wss://, with a certificate");
			wtListener = NetListener.createWebtransport(Net.PORT_ANY, cert, key);
			expect(!wtListener.isNone() && wtListener.getKind() == NetSessionKind.WEBTRANSPORT, "a WebTransport listener with a certificate");
			wtClient = Webtransport.create('https://127.0.0.1:${wtListener.getPort()}/play?token=abc',
				env("WGF_FEATURE_CERT_HASH").split(":").join(""));
		}
		served.wsDone = wsListener.isNone();
		served.wtDone = wtListener.isNone();
		listenFinished = served.wsDone && served.wtDone;
		#end
	}

	/**
		A listener's events: a request with the token accepted, one without it rejected with 403;
		"welcome" sent to the session opened, and once the client answers "hello", the session is
		closed with `code` "done". Returns the count of sessions CLOSED so far.
	**/
	static function serve(listener:NetListener, kind:NetSessionKind, code:Int, closed:Int):Int {
		final web = kind == NetSessionKind.WEBSOCKET;
		listener.update();
		while (listener.popEvent()) {
			final session = listener.getEventSession();
			switch listener.getEventType() {
				case NetEventType.REQUEST:
					final path = listener.getSessionPath(session);
					// a WebSocket of libwgf's doesn't send an origin; its WebTransport sends its own
					expect(listener.getSessionKind(session) == kind && (listener.getSessionOrigin(session) == "") == web
						&& listener.getSessionAddress(session).startsWith("127.0.0.1:"), 'a request: its kind, origin, and address ($path: ${listener.getSessionKind(session)}, "${listener.getSessionOrigin(session)}", ${listener.getSessionAddress(session)})');
					expect(!listener.sendMessage(session, haxe.io.Bytes.ofString("early"), true), "nothing sent to a request");
					if (path == "/play?token=abc")
						expect(listener.acceptSession(session), "a request with the token accepted");
					else
						expect(path == "/play?token=bad" && !listener.rejectSession(session, 200) && listener.rejectSession(session, 403),
							"a request without the token rejected: 403, not 200");
				case NetEventType.OPEN:
					expect(listener.sendMessage(session, haxe.io.Bytes.ofString("welcome"), true), "a message sent to an open session");
					expect(listener.sendDatagram(session, haxe.io.Bytes.ofString("ping")) == !web
						&& (listener.getMaxDatagramSize(session) > 0) == !web, "a datagram sent to WebTransport's alone");
					expect((listener.getSessionStat(session, NetStat.PACKETS_SENT) == Net.STAT_NONE) == web
						&& listener.getSessionStat(session, NetStat.BYTES_SENT) >= 0, "an open session's statistics");
				case NetEventType.MESSAGE:
					expect(popped(listener.getData(), listener.getDataSize()) == "hello" && listener.isEventText() == web,
						"the client's message, text on a WebSocket");
					expect(listener.closeSession(session, code, "done"), "a session closed by the server");
				case NetEventType.DATAGRAM:
					listener.getData();
				case NetEventType.CLOSED:
					final how = listener.getEventCloseCode();
					expect(how == code && listener.getEventCloseReason() == "done" || how != Net.CLOSE_LOST,
						'a session CLOSED ($how "${listener.getEventCloseReason()}")');
					closed++;
				case _:
			}
		}
		return closed;
	}

	/** The listeners and their clients, a frame at a time, until each session is CLOSED at both ends. **/
	static function listenDone():Bool {
		if (!served.wsDone) {
			served.wsClosed = serve(wsListener, NetSessionKind.WEBSOCKET, 4001, served.wsClosed);
			if (!served.wsWelcomed && wsClient.popMessage()) {
				expect(wsClient.getText() == "welcome" && wsClient.sendText("hello"), "the listener's message, answered");
				served.wsWelcomed = true;
			}
			if (served.wsClosed == 2 && wsClient.getStatus() == WebsocketStatus.CLOSED && wsRefused.getStatus() == WebsocketStatus.CLOSED) {
				expect(served.wsWelcomed && wsClient.getCloseCode() == 4001 && wsClient.getCloseReason() == "done",
					'the client closed by the listener: 4001 "done" (${wsClient.getCloseCode()})');
				expect(wsClient.destroy() && wsRefused.destroy() && wsListener.destroy() && !wsListener.isAlive(), "a WebSocket listener destroyed");
				served.wsDone = true;
			}
		}
		if (!served.wtDone) {
			served.wtClosed = serve(wtListener, NetSessionKind.WEBTRANSPORT, 9, served.wtClosed);
			while (wtClient.popDatagram()) {}
			if (!served.wtWelcomed && wtClient.popMessage()) {
				expect(popped(wtClient.getData(), wtClient.getDataSize()) == "welcome" && wtClient.sendMessage(haxe.io.Bytes.ofString("hello")),
					"the listener's message, answered");
				served.wtWelcomed = true;
			}
			if (served.wtClosed == 1 && wtClient.getStatus() == WebtransportStatus.CLOSED) {
				expect(served.wtWelcomed && wtClient.getCloseCode() == 9 && wtClient.getCloseReason() == "done",
					'the client closed by the listener: 9 "done" (${wtClient.getCloseCode()})');
				expect(wtClient.destroy() && wtListener.destroy(), "a WebTransport listener destroyed");
				served.wtDone = true;
			}
		}
		return served.wsDone && served.wtDone;
	}

	/** Returns the environment's value of `name`, or "": under node, its process's. **/
	static function env(name:String):String {
		#if js
		return js.Syntax.code("(typeof process !== 'undefined' && process.env[{0}]) || ''", name);
		#else
		final value = Sys.getEnv(name);
		return value == null ? "" : value;
		#end
	}

	/**
		A WebSocket and a WebTransport session to libwgf's test server, where the check started
		one (WGF_FEATURE_ECHO_WS, WGF_FEATURE_ECHO_WT, and WGF_FEATURE_ECHO_HASH, its certificate's
		SHA-256). Under node a session isn't made: node doesn't have WebTransport.
	**/
	static function echo():Void {
		final ws = env("WGF_FEATURE_ECHO_WS"), wt = env("WGF_FEATURE_ECHO_WT");
		if (ws != "")
			echoSocket = Websocket.create(ws);
		#if !js
		if (wt != "")
			echoSession = Webtransport.create(wt, env("WGF_FEATURE_ECHO_HASH").split(":").join(""));
		#end
		echoed.socketClosed = echoSocket.isNone();
		echoed.sessionClosed = echoSession.isNone();
		echoFinished = echoed.socketClosed && echoed.sessionClosed;
		if (!echoFinished)
			Log.message(LogLevel.INFO, 'feature test: the echo server, ${ws != "" ? ws : "-"} ${#if js "-" #else wt != "" ? wt : "-" #end}');
	}

	/** The bytes popped last: the datagram's or the message's, without the NUL after them. **/
	static function popped(data:haxe.io.Bytes, size:Int):String
		return data.sub(0, size).toString();

	/**
		The echo server's traffic, a frame at a time: text and bytes on the WebSocket, a datagram
		and a message on the session, each echoed; then "close" on each, which the server answers
		by closing it (WebSocket 4000, WebTransport 7, "bye"). Returns true once both are closed.
	**/
	static function echoDone():Bool {
		if (!echoed.socketClosed) {
			final status = echoSocket.getStatus();
			if (status == WebsocketStatus.OPEN && !echoed.text && echoSocket.getMessageCount() == 0 && frames % 30 == 2) {
				expect(echoSocket.sendText("hello") && echoSocket.sendData(haxe.io.Bytes.ofHex("010203")), "text and bytes sent on an open WebSocket");
			}
			while (echoSocket.popMessage()) {
				if (echoSocket.isText()) {
					expect(echoSocket.getText() == "hello", 'the text echoed (${echoSocket.getText()})');
					echoed.text = true;
				} else {
					expect(echoSocket.getData().toHex() == "010203" && echoSocket.getDataSize() == 3, "the bytes echoed");
					echoed.data = true;
				}
			}
			if (echoed.text && echoed.data && status == WebsocketStatus.OPEN && (echoed.sessionClosed || echoed.datagram && echoed.message))
				if (frames % 30 == 0)
					echoSocket.sendText("close");
			if (status == WebsocketStatus.CLOSED) {
				expect(echoed.text && echoed.data, "a WebSocket to the echo server: its text and bytes echoed before it closed");
				expect(echoSocket.getCloseCode() == 4000 && echoSocket.getCloseReason() == "bye",
					'closed by the server: 4000 "bye" (${echoSocket.getCloseCode()} "${echoSocket.getCloseReason()}")');
				expect(echoSocket.destroy(), "the WebSocket destroyed");
				echoed.socketClosed = true;
			}
		}
		if (!echoed.sessionClosed) {
			final status = echoSession.getStatus();
			// a datagram may be lost: sent again until one comes back
			if (status == WebtransportStatus.OPEN && frames % 30 == 1) {
				if (!echoed.datagram) {
					expect(echoSession.getMaxDatagramSize() > 0, "an open session's largest datagram");
					expect(echoSession.getStat(NetStat.BYTES_SENT) >= 0 && echoSession.getStat(NetStat.RTT) >= 0, "an open session's statistics");
					expect(echoSession.sendDatagram(haxe.io.Bytes.ofString("ping")), "a datagram sent");
				}
				if (!echoed.message && echoSession.getMessageCount() == 0 && frames < 32 + 30)
					expect(echoSession.sendMessage(haxe.io.Bytes.ofString("hello")), "a message sent");
				if (echoed.datagram && echoed.message && echoed.socketClosed)
					echoSession.sendDatagram(haxe.io.Bytes.ofString("close"));
			}
			while (echoSession.popDatagram()) {
				expect(popped(echoSession.getData(), echoSession.getDataSize()) == "ping", "the datagram echoed");
				echoed.datagram = true;
			}
			while (echoSession.popMessage()) {
				expect(popped(echoSession.getData(), echoSession.getDataSize()) == "hello", "the message echoed");
				echoed.message = true;
			}
			if (status == WebtransportStatus.CLOSED) {
				expect(echoed.datagram && echoed.message, 'a session with the echo server: its datagram and message echoed before it closed (${echoSession.getCloseCode()} "${echoSession.getCloseReason()}")');
				expect(echoSession.getCloseCode() == 7 && echoSession.getCloseReason() == "bye",
					'closed by the server: 7 "bye" (${echoSession.getCloseCode()} "${echoSession.getCloseReason()}")');
				expect(echoSession.destroy(), "the session destroyed");
				echoed.sessionClosed = true;
			}
		}
		return echoed.socketClosed && echoed.sessionClosed;
	}

	/** The request and the WebSocket, once each isn't waiting: their results read, then destroyed. **/
	static function networkDone():Bool {
		if (http.getStatus() == HttpTaskStatus.PENDING || socket.getStatus() == WebsocketStatus.CONNECTING)
			return false;
		expect(http.getStatus() == HttpTaskStatus.FAILED && http.getError() != "" && http.getResponseCode() == 0
			&& http.getHeaders() == "" && http.getText() == "" && http.getDataSize() == 0 && http.getData().length == 0,
			"a refused request: FAILED, with its error");
		expect(http.destroy() && !http.isAlive(), "a request destroyed");
		expect(socket.getStatus() == WebsocketStatus.CLOSED && socket.getCloseCode() != 0, "a refused WebSocket: CLOSED, with its code");
		socket.getCloseReason();
		expect(!socket.isText() && socket.getText() == "" && socket.getDataSize() == 0 && socket.getData().length == 0,
			"a closed WebSocket without a message");
		expect(socket.destroy() && !socket.isAlive(), "a WebSocket destroyed");
		return true;
	}

	static function platform():Void {
		expect(Window.getTitle() == "feature-test", "the title");
		expect(Window.getSize().x > 0, "the window's size");
		Window.requestFullscreen(false);
		Window.isFullscreen();
		Window.canFullscreen();
		Window.setPosition(10, 10);
		Window.getPosition();
		final monitors = Window.getMonitorCount();
		Window.setMonitor(0);
		Window.getMonitor();
		Window.getMonitorWidth(0);
		Window.getMonitorHeight(0);
		Window.getMonitorX(0);
		Window.getMonitorY(0);
		Window.getMonitorName(0);
		expect(monitors >= 0, "the monitors");
		Window.setVisible(true);
		Window.isVisible();
		Window.setResizable(true);
		Window.isResizable();
		Window.setDecorated(true);
		Window.isDecorated();
		Window.isFocused();
		Window.isResized();
		expect(Window.setIcon(haxe.io.Bytes.alloc(16 * 16 * 4), 16, 16), "a window icon");
		Window.setFlags(WindowFlag.NONE);
		Window.getFlags();
		Window.isTransparent();
		expect(Window.getMaxDpiScale() == 2 && !Window.setMaxDpiScale(1) && Window.getMaxDpiScale() == 2,
			"the most pixels to a logical one, set in main, and refused once the window is open");
		Window.isVsync();
		Window.isMsaa();
		Window.getMsaaSamples();
		Loop.setTickRate(60);
		expect(Loop.getTickRate() == 60 && near(Loop.getTickDeltaTime(), 1 / 60), "the tick rate");
		Loop.setTimeScale(1);
		expect(Loop.getTimeScale() == 1, "the time scale");
		Loop.setTargetFps(0);
		expect(Loop.getTargetFps() == 0, "no target fps");
		Loop.setSuspendUnfocused(true);
		expect(Loop.isSuspendUnfocused(), "suspended while unfocused");
		Loop.setSuspendUnfocused(false);
		Loop.setSuspended(true);
		expect(Loop.isSuspended(), "the game suspended");
		Loop.setSuspended(false);
		expect(!Loop.isSuspended() && Loop.getTime() >= 0 && Loop.getDeltaTime() >= 0, "resumed; the game's time");
		expect(!Loop.isSuspendedNow() || !Presentation.isOrientationCorrect(), "not suspended now, but by a turn");
		expect(Loop.isTickWhileSuspended() == Behavior.running, "ticked while suspended once a behavior is registered");
		Gamepad.setDeadzone(0.2);
		expect(near(Gamepad.getDeadzone(), 0.2), "the dead zone");
		expect(Gamepad.getAxis(0, GamepadAxis.LEFT_X) == 0, "no pad, no axis");
		expect(Action.bindKeys("steer", KeyboardKey.LEFT, KeyboardKey.RIGHT) && Action.bindKey("fire", KeyboardKey.SPACE)
			&& Action.bindPadButton("fire", GamepadButton.SOUTH) && Action.bindPadAxis("steer", GamepadAxis.LEFT_X, 0, 0)
			&& Action.bindTouch("fire", 0, 0, 100, 100)
			&& Action.bindPadButtons("steer", GamepadButton.DPAD_LEFT, GamepadButton.DPAD_RIGHT), "input actions bound");
		expect(Action.getCount() >= 2 && Action.getName(0) == "steer" && Action.getBindingCount("steer") == 3
			&& Action.getBindingText("steer", 0) == "Left / Right", "listed");
		expect(Action.getAxis("steer") == 0 && Action.getValue("fire") == 0 && Action.getState("fire") == InputState.UP
			&& !Action.isDown("fire") && !Action.isPressed("fire") && !Action.isReleased("fire"), "read, at rest");
		expect(Action.clear("fire") && Action.getBindingCount("fire") == 0, "cleared");
		expect(Action.bindTouchStick("move_x", "move_y", 0, 0, 400, 600, 60) && !Action.isStickHeld("move_x")
			&& Action.getStickOrigin("move_x").x == 0 && Action.getStickKnob("move_x").y == 0, "an on-screen stick, not held");
		Touch.setMouseEmulated(true);
		expect(Touch.isMouseEmulated(), "touch drives the mouse");
		Touch.setFromMouse(true);
		expect(Touch.isFromMouse(), "the mouse's left button a finger");
		Touch.setFromMouse(false);
		final tilted = Tilt.request(true);
		expect(tilted ? Tilt.getStatus() != TiltStatus.OFF : Tilt.getStatus() == TiltStatus.UNAVAILABLE
			|| Tilt.getStatus() == TiltStatus.NEEDS_HTTPS, "the tilt asked for");
		Tilt.setRange(45);
		expect(Tilt.getRange() == 45 && Tilt.getX() == 0 && Tilt.getY() == 0 && !Tilt.isReady() && !Tilt.isCalibrating(),
			"no reading yet, a range");
		Tilt.calibrate();
		Tilt.request(false);
		expect(Tilt.getStatus() == TiltStatus.OFF, "the tilt released");
		Mouse.requestLock(false);
		expect(!Mouse.isLocked(), "the mouse free");
		Mouse.setCursorVisible(true);
		Mouse.isCursorVisible();
		Input.setPointerCaptured(false);
		expect(!Input.isPointerCaptured(), "the pointer the game's");
		Input.setKeyboardCaptured(false);
		expect(!Input.isKeyboardCaptured(), "the keyboard the game's");
	}

	static function assets():Void {
		expect(Asset.setHost("../assets") && Asset.getHost() != "", "the asset host (beside the application)");
		Log.message(LogLevel.INFO, "feature-test assets from " + Asset.getHost());
		expect(Asset.enableReload() && Asset.isReloadEnabled(), "reload enabled");
		expect(SceneFile.enableReload() && SceneFile.isReloadEnabled(), "scene reload enabled");
		expect(Asset.reload("nothing/made/from.png") == 0, "a reload of a path nothing was made from: none");
		expect(!Asset.canReload("nothing/made/from.png"), "a path nothing was made from can't load again");
		Asset.setCacheDir("feature-cache");
		Asset.getCacheDir();
		Asset.setFetching(false);
		expect(!Asset.isFetching(), "fetching off");
		// natively a downloader of the application's own is chosen; on the web the browser downloads
		final byApplication = Asset.setFetchByApplication(true);
		expect(!byApplication || Asset.isFetchByApplication(), "downloads by the application");
		final request = Asset.fetchNext(); // nothing is requested with fetching off
		Asset.setFetchByApplication(false);
		expect(!Asset.isFetchByApplication(), "downloads by libwgf");
		// the web's fetch doesn't have a timeout of its own: there the call doesn't store anything, and says so
		final timed = Asset.setFetchTimeout(10);
		expect(timed ? near(Asset.getFetchTimeout(), 10) : Asset.getFetchTimeout() >= 0, "the fetch timeout");
		Asset.setCacheMode(AssetCacheMode.REVALIDATE);
		Asset.getCacheMode();
		Asset.setManifest("");
		Asset.getManifest();
		expect(Asset.addRedirect("old/", "textures/"), "a redirect");
		Asset.clearRedirects();
		ensure = Asset.ensure("textures/tiles.png", null, AssetEnsureFlag.NONE);
		group = Asset.createGroup();
		expect(Asset.addToGroup(group, Asset.ensure("sounds/click_004.ogg", null, AssetEnsureFlag.NONE)), "a group");
		ping = Asset.ping("../assets", 1000);
		request.getUrl();
		request.getDest();
		request.isPing();
		Asset.fetchDone(request, false);
		Asset.evict("nothing/here.png");
		Asset.clearCache();
		// a text buffer: made in code, and loaded from a file (read as text, whatever it holds)
		final chat = TextBuffer.createText("hello");
		final version = chat.getVersion();
		expect(chat.append(", world") && chat.getText() == "hello, world" && chat.getLength() == 12
			&& chat.getVersion() != version, "a text buffer, added to");
		expect(chat.setText("") && chat.getText() == "" && (0 : TextBuffer).getText() == "", "a text buffer, emptied; none reads \"\"");
		Resource.release(chat);
		final file = TextBuffer.create("scenes/field.scene");
		file.getText();
		Resource.release(file);
	}

	static function audio():Void {
		effects();
		expect(Audio.setVolume(0.5) && near(Audio.getVolume(), 0.5), "the master volume");
		Audio.setPaused(false);
		expect(!Audio.isPaused(), "audio playing");
		Audio.isBlocked(); // a browser's, until its page's first input
		click = Sound.create("sounds/click_004.ogg");
		music = Sound.createStreamed("music/a_hero_is_born.mp3");
		expect(click.addSegment("start", 0, 0.05), "a segment");
		voice = Voice.create(click);
		expect(voice.setSound(click) && voice.getSound() == click, "a voice's sound");
		expect(voice.setLoop(false) && !voice.isLoop(), "not looping");
		expect(voice.setVolume(0.8) && near(voice.getVolume(), 0.8), "a voice's volume");
		expect(voice.setPitch(1.25) && near(voice.getPitch(), 1.25), "its pitch");
		expect(voice.setPan(-0.5) && near(voice.getPan(), -0.5), "its pan");
		expect(voice.setSegment("start") && voice.getSegment() == "start", "its segment");
		voice.setPlaybackPosition(0);
		voice.getPlaybackPosition();
		expect(voice.play(), "played");
		voice.getState();
		voice.pause();
		voice.resume();
		expect(click.setPolyphony(3) && click.getPolyphony() == 3, "a sound's polyphony");
		expect(click.play(0.5, 1, 0) && !music.play(1, 1, 0), "a sound played once; a streamed one refused");
		final tone = Sound.createFromSamples([for (i in 0...4410) 0.25 * Math.sin(i * 0.0627)], 1, 44100);
		expect(Resource.getStatus(tone) == ResourceStatus.READY && near(tone.getDuration(), 0.1) && tone.play(0.2, 1, 0),
			"a sound made from samples, READY at once and played");
		Resource.release(tone);
		final master = Bus.getMaster(), effects = Bus.getEffects();
		expect(Bus.getMusic().getParent() == master && effects.getParent() == master, "the buses that always exist");
		final ui = Bus.create(effects);
		expect(ui.setVolume(0.5) && near(ui.getVolume(), 0.5) && near(ui.getHeardVolume(), 0.5), "a bus's volume, heard");
		expect(ui.setMuted(true) && ui.isMuted() && ui.getHeardVolume() == 0 && ui.setMuted(false), "muted");
		expect(ui.fade(0, 0.5) && ui.isFading(), "a fade");
		expect(voice.setBus(ui) && voice.getBus() == ui && click.setBus(ui) && click.getBus() == ui, "a voice's and a sound's bus");
		expect(voice.setSuspendable(false) && !voice.isSuspendable() && voice.setSuspendable(true)
			&& click.setSuspendable(false) && !click.isSuspendable() && click.setSuspendable(true),
			"a voice and a sound not suspendable, through the game's suspension");
		ui.destroy();
		expect(voice.getBus() == effects && click.getBus() == effects, "its bus gone: back to its parent");
		expect(voice.setSpatial(true) && voice.isSpatial() && voice.setPlace(1, 2, 3) && near(voice.getPlace().z, 3)
			&& voice.setRange(2, 30) && near(voice.getRange().y, 30) && voice.setSpatial(false), "a spatial voice");
		expect(Audio.setListenerPosition(0, 1, 0) && near(Audio.getListenerPosition().y, 1) && Audio.setListenerFacing(0, 0, -1)
			&& near(Audio.getListenerFacing().z, -1), "the listener");
		// a pushed voice: STOPPED, its queue isn't drained, so its fill is the same everywhere
		final pushed = Voice.createPushed(22050, 2, 100);
		expect(!pushed.isNone() && pushed.push([0.5, -0.5, 0.25, -0.25]) == 2 && pushed.pushInt16([16384, -16384]) == 1
			&& pushed.getQueued() == 3 && pushed.getRoom() == 97 && pushed.getUnderruns() == 0, "a pushed voice's queue");
		expect(pushed.push([0.5]) == 0 && Voice.createPushed(22050, 3, 100).isNone(), "part of a frame, and three channels, refused");
		expect(pushed.play() && pushed.stop() && pushed.getQueued() == 0, "played, and stopped: its queue emptied");
		pushed.destroy();
	}

	static var camera3d:Camera3d;
	static var camera3dMade = false;

	static var layer3d:Layer3d;

	/** A layer, its lights, and its models. **/
	static function makeLayer():Void {
		layer3d = Layer3d.create();
		expect(layer3d.setCamera(camera3d) && layer3d.getCamera() == camera3d, "a layer's camera");
		expect(layer3d.setAmbient(Color.get(ColorStock.WHITE), 0.2) && layer3d.getAmbientColor() == Color.get(ColorStock.WHITE)
			&& Math.abs(layer3d.getAmbientIntensity() - 0.2) < 1e-6, "its ambient light");
		expect(layer3d.setTonemap(Layer3dTonemap.ACES, 0.5) && layer3d.getTonemap() == Layer3dTonemap.ACES
			&& layer3d.getExposure() == 0.5 && layer3d.setTonemap(Layer3dTonemap.NEUTRAL, 0), "its tone mapping");
		expect(layer3d.getLighting() == Layer3dLighting.MODEL && layer3d.setLighting(Layer3dLighting.PIXEL)
			&& layer3d.getLighting() == Layer3dLighting.PIXEL && !layer3d.setLighting(7)
			&& layer3d.getLighting() == Layer3dLighting.PIXEL && layer3d.setLighting(Layer3dLighting.MODEL),
			"its lighting: per model at first, per pixel, a wrong one refused, and set back");
		expect(layer3d.getBloom() == 0 && layer3d.getBloomThreshold() == 1 && layer3d.getBloomRadius() == 0.5 && layer3d.getContrast() == 1
			&& layer3d.getSaturation() == 1 && layer3d.getColorFilter() == Color.get(ColorStock.WHITE), "without bloom or grading at first");
		expect(layer3d.setBloom(0.25) && layer3d.getBloom() == 0.25 && layer3d.setBloom(-1) && layer3d.getBloom() == 0 && !layer3d.setBloom(Math.NaN)
			&& layer3d.getBloom() == 0 && layer3d.setBloomThreshold(2) && layer3d.getBloomThreshold() == 2 && layer3d.setBloomThreshold(1)
			&& layer3d.setBloomRadius(3) && layer3d.getBloomRadius() == 1 && layer3d.setBloomRadius(0.5), "its bloom, clamped, a NaN refused");
		expect(layer3d.setContrast(1.25) && layer3d.getContrast() == 1.25 && layer3d.setSaturation(-1) && layer3d.getSaturation() == 0
			&& layer3d.setColorFilter(Color.make(200, 220, 255, 255)) && layer3d.getColorFilter() == Color.make(200, 220, 255, 255)
			&& !(camera3d : Layer3d).setContrast(2) && (camera3d : Layer3d).getContrast() == 0, "its grading, a camera refused");
		expect(layer3d.setContrast(1) && layer3d.setSaturation(1) && layer3d.setColorFilter(Color.get(ColorStock.WHITE)), "its grading as it was");
		expect(!layer3d.isLinearFogEnabled() && !layer3d.isExponentialFogEnabled() && !layer3d.isFloorFogEnabled()
			&& Math.abs(layer3d.getExponentialFogDensity() - 0.02) < 1e-6, "without fog at first");
		final mist = Color.make(40, 60, 80, 255);
		expect(layer3d.setLinearFog(mist, 2, 10) && layer3d.getLinearFogColor() == mist && layer3d.getLinearFogStart() == 2 && layer3d.getLinearFogEnd() == 10
			&& !layer3d.isLinearFogEnabled() && layer3d.setLinearFogEnabled(true) && layer3d.isLinearFogEnabled() && layer3d.setLinearFogEnabled(false),
			"its linear fog, set and then enabled");
		expect(layer3d.setExponentialFog(mist, 0.25) && layer3d.getExponentialFogColor() == mist && layer3d.getExponentialFogDensity() == 0.25
			&& layer3d.setExponentialFog(mist, -1) && layer3d.getExponentialFogDensity() == 0 && layer3d.setExponentialFogEnabled(true)
			&& layer3d.isExponentialFogEnabled() && layer3d.setExponentialFogEnabled(false), "its exponential fog, clamped");
		expect(layer3d.setFloorFog(mist, 0.5, 1.5, 2) && layer3d.getFloorFogColor() == mist && layer3d.getFloorFogDensity() == 0.5
			&& layer3d.getFloorFogHeight() == 1.5 && layer3d.getFloorFogFalloff() == 2 && layer3d.setFloorFogEnabled(true) && layer3d.isFloorFogEnabled()
			&& layer3d.setFloorFogEnabled(false) && !(camera3d : Layer3d).setFloorFog(mist, 0.5, 1.5, 2) && !(camera3d : Layer3d).isFloorFogEnabled()
			&& layer3d.prepareShaders(Layer3dChangeFlag.FOG) >= 0, "its floor fog, a camera refused, its shaders built ahead");
		expect(layer3d.setCulling(false) && !layer3d.isCulling() && layer3d.setCulling(true), "its culling");
		expect(!layer3d.isDepthCleared() && layer3d.setDepthCleared(true) && layer3d.isDepthCleared() && layer3d.setDepthCleared(false),
			"its depth cleared before it draws: off as made, then on");
		final sky:Environment = Environment.create("textures/tiles.png"); // any image is a panorama
		expect(!sky.isNone() && layer3d.setEnvironment(sky, 0.5, 1) && layer3d.getEnvironment() == sky
			&& layer3d.getEnvironmentIntensity() == 0.5 && layer3d.getEnvironmentRotation() == 1, "its environment");
		expect(layer3d.setBackground(sky, 0.25) && layer3d.getBackground() == sky && layer3d.getBackgroundBlur() == 0.25,
			"its background");
		Resource.release(sky); // the layer holds its own
		final ribbon = Trail3d.create();
		ribbon.setParent(layer3d);
		expect(ribbon.getKind() == ActorKind.TRAIL3D && !ribbon.isEmitting() && near(ribbon.getLife(), 0.2) && near(ribbon.getEdgeEnd().y, 1)
			&& ribbon.getStartColor() == Color.get(ColorStock.WHITE) && ribbon.getAlphaMode() == AlphaMode.ADD, "a trail's defaults");
		expect(ribbon.setEdge(1, 2, 3, 4, 5, 6) && near(ribbon.getEdgeStart().z, 3) && near(ribbon.getEdgeEnd().x, 4)
			&& !ribbon.setEdge(Math.NaN, 0, 0, 0, 1, 0), "its edge, one that isn't a number refused");
		expect(ribbon.setLife(0.5) && near(ribbon.getLife(), 0.5) && !ribbon.setLife(0), "its life, none refused");
		expect(ribbon.setColor(Color.make(255, 0, 0, 255), Color.make(0, 0, 255, 0)) && ribbon.getStartColor() == Color.make(255, 0, 0, 255)
			&& ribbon.getEndColor() == Color.make(0, 0, 255, 0), "its colors");
		expect(ribbon.setAlphaMode(AlphaMode.BLEND) && ribbon.getAlphaMode() == AlphaMode.BLEND && !ribbon.setAlphaMode(AlphaMode.OPAQUE),
			"how it is drawn, opaque refused");
		expect(ribbon.setEmitting(true) && ribbon.isEmitting() && ribbon.clear() && ribbon.isEmitting(), "emitting, and cleared");
		expect(layer3d.getDecalMode() == DecalMode.FULL && layer3d.setDecalMode(DecalMode.SIMPLE) && layer3d.getDecalMode() == DecalMode.SIMPLE
			&& !layer3d.setDecalMode(cast 9) && layer3d.setDecalMode(DecalMode.FULL), "how a layer's decals are drawn");
		final blood = Decal3d.create(tiles);
		blood.setParent(layer3d);
		expect(blood.getKind() == ActorKind.DECAL3D && blood.getTexture() == tiles && blood.getSize().x == 1 && blood.getDecalMask() == -1
			&& blood.getRoughness() == -1 && blood.getEmissiveIntensity() == 0 && blood.getNormalTexture().isNone()
			&& blood.getTint() == Color.get(ColorStock.WHITE), "a decal's defaults");
		expect(blood.setSize(2, 0.5, 3) && blood.getSize().y == 0.5 && blood.getSize().z == 3 && !blood.setSize(1, 0, 1) && blood.getSize().x == 2,
			"its size, none refused");
		expect(blood.setTint(Color.make(90, 8, 6, 128)) && blood.getTint() == Color.make(90, 8, 6, 128) && blood.setRoughness(0.25)
			&& blood.getRoughness() == 0.25 && blood.setRoughness(2) && blood.getRoughness() == 1 && !blood.setRoughness(Math.NaN), "its tint and roughness");
		expect(blood.setEmissive(Color.make(255, 0, 0, 255), 2) && blood.getEmissiveColor() == Color.make(255, 0, 0, 255) && blood.getEmissiveIntensity() == 2
			&& blood.setNormalTexture(tiles) && blood.getNormalTexture() == tiles && blood.setNormalTexture(cast 0), "its light and bumps");
		expect(blood.setDecalMask(~2) && blood.getDecalMask() == ~2 && blood.setTexture(cast 0) && blood.getTexture().isNone()
			&& !(ribbon : Decal3d).setDecalMask(1), "what it is laid on, and a trail refused");
		final smoke = Emitter3d.create();
		smoke.setParent(layer3d);
		expect(smoke.setTexture(tiles) && smoke.getTexture() == tiles && smoke.setTexture(cast 0), "an emitter3d's texture, and none");
		expect(smoke.getLit() == 0 && smoke.setLit(0.5) && near(smoke.getLit(), 0.5) && smoke.setLit(3) && smoke.getLit() == 1 && smoke.setLit(-1)
			&& smoke.getLit() == 0 && !smoke.setLit(Math.NaN), "how lit its particles are, held to 0 to 1");
		expect(smoke.getLightLayer() == 1 && smoke.setLightLayer(~2) && smoke.getLightLayer() == ~2 && smoke.setLightLayer(0)
			&& smoke.getLightLayer() == 0 && smoke.setLightLayer(1), "its light layers");
		expect(!(ribbon : Emitter3d).setLit(1) && !(ribbon : Emitter3d).setLightLayer(1), "both refused by a trail");
		expect(smoke.setSourceRect(0, 0, 16, 16) && near(smoke.getSourceRect().z, 16), "its source");
		expect(smoke.setFrames(2, 2, 3, 12) && smoke.getFrameColumns() == 2 && smoke.getFrameRows() == 2 && smoke.getFrameCount() == 3
			&& near(smoke.getFrameRate(), 12), "its flipbook");
		expect(smoke.skipTrail(), "its trail skipped");
		expect(smoke.setRate(30) && near(smoke.getRate(), 30), "its rate");
		expect(smoke.setEmitting(true) && smoke.isEmitting(), "emitting");
		expect(smoke.setMax(64) && smoke.getMax() == 64, "its max");
		expect(smoke.setLife(0.2, 0.5) && near(smoke.getLife().x, 0.2) && near(smoke.getLife().y, 0.5), "its life");
		expect(smoke.setSpawnBox(1, 2, 3) && near(smoke.getSpawnBox().z, 3), "its spawn box");
		expect(smoke.setSpawnEllipsoid(4, 5, 6) && near(smoke.getSpawnEllipsoid().x, 4) && near(smoke.getSpawnEllipsoid().z, 6), "its spawn ellipsoid");
		expect(smoke.setNormalVelocity(3, 0.5) && near(smoke.getNormalVelocity().x, 3) && near(smoke.getNormalVelocity().y, 0.5), "its normal velocity");
		expect(smoke.setVelocity(0, 5, 0, 0.5, 0.25) && near(smoke.getVelocity().y, 5) && near(smoke.getSpread(), 0.5)
			&& near(smoke.getSpeedVariance(), 0.25), "its velocity");
		expect(smoke.setGravity(0, -9.8, 0) && near(smoke.getGravity().y, -9.8), "its gravity");
		expect(smoke.setDrag(0.5) && near(smoke.getDrag(), 0.5), "its drag");
		expect(smoke.setInheritVelocity(0.5) && near(smoke.getInheritVelocity(), 0.5), "its inherited velocity");
		expect(smoke.setStretch(0.1) && near(smoke.getStretch(), 0.1), "its stretch");
		expect(smoke.setSpawnShell(true) && smoke.isSpawnShell() && smoke.setSpawnShell(false), "its spawn shell");
		expect(smoke.setAlignedToMotion(true) && smoke.isAlignedToMotion(), "aligned to its motion");
		expect(smoke.setWander(0.5, 2) && near(smoke.getWander().x, 0.5) && near(smoke.getWander().y, 2)
			&& !smoke.setWander(-1, 1), "its wander");
		expect(smoke.setOrbit(1, 3) && near(smoke.getOrbit().x, 1) && near(smoke.getOrbit().y, 3), "its orbit");
		expect(smoke.setPulse(2, 1.5) && near(smoke.getPulse().x, 2) && near(smoke.getPulse().y, 1), "its pulse, its depth held to 1");
		expect(smoke.setLocalSpace(true) && smoke.isLocalSpace() && smoke.setLocalSpace(false), "local space");
		expect(smoke.setSize(4, 1, 0.5) && near(smoke.getSizeKeyValue(0), 4) && near(smoke.getSizeVariance(), 0.5), "its sizes");
		expect(smoke.clearSizeKeys() && smoke.addSizeKey(0.5, 2) && smoke.getSizeKeyCount() == 1
			&& near(smoke.getSizeKeyTime(0), 0.5), "a size key");
		expect(smoke.setColor(Color.get(ColorStock.WHITE), 0) && smoke.getColorKeyValue(0) == Color.get(ColorStock.WHITE), "its colors");
		expect(smoke.clearColorKeys() && smoke.addColorKey(0.5, Color.get(ColorStock.WHITE)) && smoke.getColorKeyCount() == 1
			&& near(smoke.getColorKeyTime(0), 0.5), "a color key");
		expect(smoke.addPaletteColor(Color.get(ColorStock.WHITE)) && smoke.getPaletteCount() == 1 && smoke.getPaletteColor(0) == Color.get(ColorStock.WHITE)
			&& smoke.clearPalette(), "its palette");
		expect(smoke.setPaletteBlend(true) && smoke.isPaletteBlend() && smoke.setPaletteBlend(false), "its palette blended");
		expect(smoke.setBirthColor(Color.make(255, 0, 0, 255)) && smoke.getBirthColor() == Color.make(255, 0, 0, 255)
			&& smoke.setBirthColor(Color.get(ColorStock.WHITE)), "its birth color");
		expect(smoke.setSpin(1, 2) && near(smoke.getSpin().x, 1) && near(smoke.getSpin().y, 2), "its spin");
		expect(smoke.setAlphaMode(AlphaMode.BLEND, 0.25) && smoke.getAlphaMode() == AlphaMode.BLEND
			&& near(smoke.getAlphaCutoff(), 0.25), "its alpha");
		expect(smoke.setSeed(42) && smoke.getSeed() == 42, "its seed");
		expect(smoke.setEnding(false) && !smoke.isEnding() && smoke.setLingering(true) && smoke.isLingering(), "ending, lingering");
		expect(smoke.prewarm(0.5) && smoke.burst(8) && smoke.getCount() >= 8, "prewarmed, and a burst");
		expect(smoke.clear() && smoke.getCount() == 0, "its particles cleared");
		expect(smoke.burstAt(4, 3, 0, -2) && smoke.getCount() == 4 && !smoke.burstAt(-1, 0, 0, 0), "a burst at a place");
		smoke.clear();
		smoke.burst(8);
		final sign = Sprite.create(tiles); // a 3D layer's sprite: the instanced batch
		sign.setParent(layer3d);
		sign.setPosition(0, 2, 0);
		expect(sign.setFacing(SpriteFacing.CAMERA_FIXED_Y) && sign.setSize(1, 1), "a sprite on the 3D layer");
		final banner = Text.create(0); // a 3D layer's text: a block facing as it is told
		banner.setParent(layer3d);
		banner.setPosition(0, 3, 0);
		expect(banner.setString("START") && banner.getFontSize() == 1, "text on the 3D layer, a unit a line");
		expect(banner.setFacing(SpriteFacing.CAMERA_FIXED_Y) && banner.getFacing() == SpriteFacing.CAMERA_FIXED_Y,
			"its facing");
		expect(sign.setDepthOffset(0.01) && near(sign.getDepthOffset(), 0.01) && banner.setDepthOffset(0.02)
			&& near(banner.getDepthOffset(), 0.02), "drawn nearer the camera: depth offsets");
		final sun:Light = Light.create(LightType.SPOT);
		expect(sun.getType() == LightType.SPOT && sun.setColor(Color.get(ColorStock.GOLD))
			&& sun.getColor() == Color.get(ColorStock.GOLD), "a light's color");
		expect(sun.setIntensity(3) && sun.getIntensity() == 3 && sun.setRange(20) && sun.getRange() == 20, "its strength");
		expect(sun.setSpotCone(0.25, 0.5) && sun.getSpotCone().x == 0.25 && sun.getSpotCone().y == 0.5, "its cone");
		expect(sun.getSpecular() == 1 && sun.setSpecular(0) && sun.getSpecular() == 0 && sun.setSpecular(2) && sun.getSpecular() == 1
			&& !sun.setSpecular(Math.NaN) && sun.getSpecular() == 1, "its highlight, all of it at first, clamped to 0..1, a NaN refused");
		final layered:Light = (layer3d : Actor);
		expect(sun.getPriority() == 0 && sun.setPriority(-5) && sun.getPriority() == -5 && sun.setPriority(2147483647) && sun.getPriority() == 2147483647
			&& sun.setPriority(0) && !layered.setPriority(1) && layered.getPriority() == 0, "its priority, 0 at first, any whole number, a layer refused");
		expect(sun.getLightMask() == -1 && sun.setLightMask(~2) && sun.getLightMask() == ~2 && sun.setLightMask(0) && sun.getLightMask() == 0
			&& sun.setLightMask(-1) && !layered.setLightMask(1) && layered.getLightMask() == 0, "the light layers it lights, every one at first, a layer refused");
		sun.setParent(layer3d);
		expect(!sun.isBaked() && sun.setBaked(true) && sun.isBaked() && sun.setBaked(false) && !sun.isBaked() && !layered.setBaked(true)
			&& !layered.isBaked(), "not baked at first, set and read back, a layer refused");
		final volume = LightVolume.create(4, 2, 4, 0.5);
		expect(!volume.isNone() && (volume : Actor).getKind() == ActorKind.LIGHT_VOLUME && volume.setParent(layer3d), "a light volume, an actor of its kind");
		expect(LightVolume.create(0, 2, 4, 0.5).isNone() && LightVolume.create(4, 2, 4, 0).isNone() && LightVolume.create(4, Math.NaN, 4, 0.5).isNone()
			&& LightVolume.create(200, 2, 4, 0.5).isNone(), "a size or a cell of 0, a NaN and more than 256 cells along a side refused");
		expect(!((sun : Actor) : LightVolume).bake(), "a bake refused for a light");
		volume.bake();
		volume.destroy(ActorDestroy.DESTROY_CHILDREN);
		expect(sun.setName("sun") && layer3d.findActor("sun") == (sun : Actor), "found on its layer");
		sun.setPosition(0, 5, 0);
		final cube = Mesh.createCube(1, 1, 1);
		final model:Model = Model.create(cube);
		expect(model.setInstanceValue(0.5) && model.getInstanceValue() == 0.5 && model.setInstanceValue(0), "a model's instance value");
		final other:Model = (sun : Actor);
		expect(model.getMaxShadows() == 4 && model.setMaxShadows(8) && model.getMaxShadows() == 8 && model.setMaxShadows(9) && model.getMaxShadows() == 8
			&& model.setMaxShadows(-1) && model.getMaxShadows() == 0 && model.setMaxShadows(4) && !other.setMaxShadows(2) && other.getMaxShadows() == 0,
			"how many lights can shadow a model, 4 at first, clamped to 0..8, a light refused");
		expect(model.getOutline() == Outline.NONE && model.setOutline(Outline.HIDDEN) && model.getOutline() == Outline.HIDDEN
			&& !model.setOutline((9 : Outline)) && model.getOutline() == Outline.HIDDEN && !other.setOutline(Outline.BOTH) && other.getOutline() == Outline.NONE,
			"a model's outline, none at first, a wrong value and a light refused");
		expect(model.getOutlineColor() == Color.get(ColorStock.WHITE) && model.setOutlineColor(Color.get(ColorStock.GOLD))
			&& model.getOutlineColor() == Color.get(ColorStock.GOLD) && near(model.getOutlineWidth(), 2) && model.setOutlineWidth(3)
			&& !model.setOutlineWidth(-1) && !model.setOutlineWidth(Math.NaN) && near(model.getOutlineWidth(), 3), "its color and its width");
		expect(model.setOutlineFillColor(Color.make(255, 0, 0, 80)) && model.getOutlineFillColor() == Color.make(255, 0, 0, 80)
			&& model.setOutline(Outline.NONE), "its fill");
		expect(model.getOutlinePriority() == 0 && model.setOutlinePriority(-3) && model.getOutlinePriority() == -3 && model.setOutlinePriority(0)
			&& !other.setOutlinePriority(1) && other.getOutlinePriority() == 0, "which outlined models it shows through, a light refused");
		expect(model.getDecalLayer() == 1 && model.setDecalLayer(2) && model.getDecalLayer() == 2 && model.setDecalLayer(1) && model.getMaxDecals() == 8
			&& model.setMaxDecals(9) && model.getMaxDecals() == 8 && model.setMaxDecals(-1) && model.getMaxDecals() == 0 && model.setMaxDecals(8)
			&& !other.setDecalLayer(1) && other.getMaxDecals() == 0, "its decal layers, and how many it shows, a light refused");
		expect(model.getMaxLights() == 8 && model.setMaxLights(2) && model.getMaxLights() == 2 && model.setMaxLights(17) && model.getMaxLights() == 16
			&& model.setMaxLights(-1) && model.getMaxLights() == 0 && model.setMaxLights(8) && !other.setMaxLights(2) && other.getMaxLights() == 0,
			"how many lights light it, clamped, a light refused");
		expect(layer3d.prepareShaders(Layer3dChangeFlag.HIGHLIGHTS | Layer3dChangeFlag.SHADOWS | Layer3dChangeFlag.DECALS) >= 0 && (other : Layer3d).prepareShaders(Layer3dChangeFlag.NONE) == 0
			&& Render.getWaitingCount() >= 0, "the layer's shaders built ahead, how many wait, a light refused");
		expect(model.getLightLayer() == 1 && model.setLightLayer(2 | 4) && model.getLightLayer() == 6 && model.setLightLayer(0) && model.getLightLayer() == 0
			&& model.setLightLayer(1) && !other.setLightLayer(1) && other.getLightLayer() == 0, "its light layers, the first at first, a light refused");
		expect(model.getMesh() == cube && model.setMesh(cube) && model.setTint(Color.get(ColorStock.WHITE))
			&& model.getTint() == Color.get(ColorStock.WHITE), "a model");
		final own = Material.create(MaterialShading.UNLIT);
		expect(model.setMaterial(0, own) && model.getMaterial(0) == own && Resource.release(own), "its own material");
		model.setParent(layer3d);
		expect(sun.setShadowCasting(true) && sun.isShadowCasting() && sun.setShadowDistance(30)
			&& sun.getShadowDistance() == 30 && sun.setShadowMapSize(1000) && sun.getShadowMapSize() == 512,
			"a light's shadows: on, their reach, their map (a power of two)");
		expect(sun.setShadowStrength(0.5) && sun.getShadowStrength() == 0.5 && sun.setShadowColor(Color.get(ColorStock.DARKBLUE))
			&& sun.getShadowColor() == Color.get(ColorStock.DARKBLUE), "how dark, and a tint");
		expect(sun.getShadowFilter() == LightShadowFilter.SOFT && sun.setShadowFilter(LightShadowFilter.SOFTER)
			&& sun.getShadowFilter() == LightShadowFilter.SOFTER, "its shadows' filter, soft by default");
		expect(sun.setShadowBias(2, 3) && sun.getShadowBias().x == 2 && sun.getShadowBias().y == 3
			&& !sun.setShadowBias(-1, 0), "its bias, a negative refused");
		expect(model.isShadowCasting() && model.setShadowCasting(false) && !model.isShadowCasting()
			&& model.isShadowReceiving() && model.setShadowReceiving(false) && !model.isShadowReceiving()
			&& model.setShadowCasting(true) && model.setShadowReceiving(true), "a model's shadows, cast and received");
		expect(model.getShadowShape() == ShadowShape.MESH && model.setShadowShape(ShadowShape.BLOB)
			&& model.getShadowShape() == ShadowShape.BLOB && !model.setShadowShape(cast 7)
			&& model.setShadowShape(ShadowShape.MESH), "what a model casts, its meshes by default, a shape that isn't one refused");
		expect(model.getShadowBlobRadius() == 0 && model.setShadowBlobRadius(1.5) && near(model.getShadowBlobRadius(), 1.5)
			&& !model.setShadowBlobRadius(-1) && model.setShadowBlobRadius(0), "its blob's radius, from its size by default, a negative refused");
		expect(near(model.getShadowBlobStrength(), 0.6) && model.setShadowBlobStrength(2) && near(model.getShadowBlobStrength(), 1)
			&& model.setShadowBlobStrength(0.6), "its blob's strength, held to 1");
		final lighter = Mesh.createSphere(1, 8, 16);
		expect(model.getShadowMesh().isNone() && model.setShadowMesh(lighter) && model.getShadowMesh() == lighter
			&& !model.setShadowMesh(cast sun) && model.getShadowMesh() == lighter && !(cast sun : Model).setShadowMesh(lighter)
			&& model.setShadowMesh(cast 0) && model.getShadowMesh().isNone() && Resource.release(lighter),
			"the mesh a model casts in place of its own, its own at first, a light refused as either");
		Resource.release(cube);
		final car:Actor = Model.create(0);
		car.setParent(layer3d);
		expect(car.addComponent(Component.MOTION) && (car : Motion).setVelocity(0, 0, 1), "a model with motion");
		final shape:Shape3d = Shape3d.create();
		expect(shape.getShape() == Shape3dKind.NONE && shape.setCube(1, 2, 3) && shape.getShape() == Shape3dKind.CUBE
			&& shape.getSize().z == 3, "a 3D shape: a cube");
		expect(shape.setSphere(2) && shape.getRadius() == 2 && shape.setRectangle(1, 2) && shape.getSize().y == 2
			&& shape.setCircle(1), "a sphere, a rectangle, a circle");
		expect(shape.setLine(0, 0, 0, 1, 2, 3) && shape.getLineStart().x == 0 && shape.getLineEnd().z == 3, "a line");
		final points = [0.0, 0, 0, 1, 0, 0, 1, 1, 0];
		final back = [for (i in 0...9) 0.0];
		expect(shape.setLineStrip(points) && shape.getPointCount() == 3 && shape.getPoints(back) == 9 && back[7] == 1,
			"a line strip, from an array and back into one");
		expect(shape.setColor(Color.get(ColorStock.LIME)) && shape.getColor() == Color.get(ColorStock.LIME), "its color");
		shape.setParent(layer3d);
	}

	/** Generated meshes and materials. **/
	static function meshes():Void {
		// the same bits on every target: a simulation's trigonometry (wgf_trig.h)
		expect(Trig.sin(0) == 0 && Trig.cos(0) == 1 && Math.abs(Trig.tan(0.5) - 0.5463025) < 1e-6
			&& Math.abs(Trig.atan2(1, 1) - Math.PI / 4) < 1e-6 && Math.abs(Trig.asin(1) - Math.PI / 2) < 1e-6
			&& Math.abs(Trig.acos(0) - Math.PI / 2) < 1e-6, "trigonometry alike on every target");
		var turn = Trig.cosSin(0.5);
		expect(turn.x == Trig.cos(0.5) && turn.y == Trig.sin(0.5), "a cosine and sine together: the two calls' bits");
		final cube = Mesh.createCube(1, 2, 3);
		expect(!cube.isNone() && Mesh.createCube(1, 2, 3) == cube && Resource.release(cube), "a cube, shared");
		for (mesh in [Mesh.createPlane(2, 2, 1), Mesh.createSphere(1, 8, 16), Mesh.createCylinder(1, 2, 12),
			Mesh.createCone(1, 2, 12), Mesh.createCapsule(0.5, 2, 8, 12), Mesh.createTorus(1, 0.25, 12, 8)])
			expect(!mesh.isNone() && mesh.getMaterialCount() == 1 && Resource.release(mesh), "a generated shape");
		final strip = Mesh.createTriangles([0.0, 0, 0, 0, 0, 1, 1, 0, 0], [], [], [0, 1, 2]);
		expect(!strip.isNone() && strip.getMaterialCount() == 1 && Resource.release(strip), "the application's own triangles");
		final land = Mesh.createHeightmap([0.0, 1, 0, 0, 1, 0], 3, 2, 2, 4);
		final corners = [for (_ in 0...24) 0.0];
		expect(land.getVertexCount() == 6 && land.getPositions(corners) == 18 && near(corners[4], 2)
			&& land.getNormals(corners) == 18 && land.getUvs(corners) == 12 && near(corners[10], 1),
			"a heightmap: its corners, normals, and texture coordinates");
		final flat = [for (_ in 0...18) 0.0];
		land.getPositions(flat);
		for (i in 0...6)
			flat[i * 3 + 1] = 0.5;
		expect(land.setPositions(flat) && near(land.getBoundsMax().y, 0.5) && land.setNormals([]) && land.setUvs([])
			&& land.getNormals(corners) == 18 && near(corners[1], 1), "changed in place: flattened, its normals made again");
		expect(land.setColors([for (i in 0...24) i % 4 == 1 ? 0.5 : 1.0]) && land.getColors(corners) == 24
			&& Math.abs(corners[1] - 0.5) < 1e-3 && !land.setColors([1.0, 0, 0, 1]),
			"its corners colored; a count that isn't its corners': refused");
		expect(Resource.release(land), "a heightmap let go of");
		final pieces = [Mesh.createCube(1, 1, 1), Mesh.createSphere(1, 8, 16)];
		final merged = Mesh.createMerged(pieces, cast 0);
		expect(!merged.isNone() && Resource.getStatus(merged) == ResourceStatus.PENDING,
			"meshes merged: PENDING until made in the parts' update");
		for (piece in pieces)
			Resource.release(piece);
		Resource.release(merged);
		final file = Mesh.create("models/toy_car.glb");
		car = Model.create(file);
		expect(!file.isNone() && !car.isNone() && Resource.release(file), "a glTF file's mesh, a model of it");
		final robotFile = Mesh.create("models/robot.glb");
		robot = Model.create(robotFile);
		Resource.release(robotFile);
		expect(robot.getAnimationCount() == 0 && robot.findAnimation("Robot_Dance") == -1 && robot.getAnimation() == -1
			&& robot.getAnimationState() == PlayState.STOPPED, "no animations while a skinned file loads");
		expect(robot.playAnimation(0, 0, true) && robot.getAnimationState() == PlayState.PLAYING,
			"an animation played while it loads");
		final material = cube.getMaterial(0);
		expect(material.getShading() == MaterialShading.PBR && material.getFloat("metallic") == 0, "the mesh's material");
		final own = Material.create(MaterialShading.UNLIT);
		expect(own.setShading(MaterialShading.PBR) && own.getShading() == MaterialShading.PBR, "a material's shading");
		expect(own.setAlphaMode(AlphaMode.MASK, 0.25) && own.getAlphaMode() == AlphaMode.MASK
			&& own.getAlphaCutoff() == 0.25, "its alpha mode");
		expect(own.setDoubleSided(true) && own.isDoubleSided(), "double sided");
		expect(own.setInt("base_color_texture_texcoord", 1) && own.getInt("base_color_texture_texcoord") == 1, "an int");
		expect(own.setFloat("roughness", 0.5) && own.getFloat("roughness") == 0.5, "a float");
		expect(own.setVec2("normal_texture_scale", 2, 3) && own.getVec2("normal_texture_scale").y == 3, "a vec2");
		expect(own.setVec3("emissive", 1, 2, 3) && own.getVec3("emissive").z == 3, "a vec3");
		expect(own.setVec4("base_color", 1, 0, 0, 1) && own.getVec4("base_color").x == 1, "a vec4");
		expect(own.setColor("base_color", Color.get(ColorStock.WHITE)) && own.getVec4("base_color").w == 1
			&& own.getColor("base_color") == Color.WHITE, "a color");
		expect(own.setTexture("base_color_texture", tiles) && own.getTexture("base_color_texture") == tiles, "a texture");
		expect(own.setTextureSampling("base_color_texture", TextureWrap.CLAMP, TextureWrap.MIRROR, TextureFilter.NEAREST)
			&& own.getTextureWrapU("base_color_texture") == TextureWrap.CLAMP
			&& own.getTextureWrapV("base_color_texture") == TextureWrap.MIRROR
			&& own.getTextureFilter("base_color_texture") == TextureFilter.NEAREST, "its sampling");
		expect(Resource.release(own), "a material let go of");
		// a custom shader's material (wgf_shader.h): its values kept by the shader's names while it loads
		final shader = Shader.create("shaders/toon.wgfshader");
		final toon = Material.createCustom(shader);
		expect(!shader.isNone() && toon.getShader() == shader && toon.getShading() == MaterialShading.CUSTOM
			&& Resource.release(shader), "a custom material, holding its shader");
		expect(toon.setFloat("bands", 3) && toon.getFloat("bands") == 3, "a custom material's value");
		expect(Resource.release(toon), "a custom material let go of");
		// a cubemap (wgf_cubemap.h): six faces from one image in a layout or six files, sampled by a custom shader
		final skybox = Cubemap.create("textures/skybox.png", CubemapLayout.AUTO);
		final faces = Cubemap.createFaces("textures/particle.png", "textures/particle.png", "textures/particle.png",
			"textures/particle.png", "textures/particle.png", "textures/particle.png");
		expect(!skybox.isNone() && skybox.getSize() == 0 && faces.getLayout() == CubemapLayout.FACES,
			"cubemaps, loading");
		final skyShader = Shader.create("shaders/skybox.wgfshader");
		final skyMaterial = Material.createCustom(skyShader);
		Resource.release(skyShader);
		expect(skyMaterial.setCubemap("sky", skybox) && skyMaterial.getCubemap("sky") == skybox
			&& !skyMaterial.setCubemap("sky", cast tiles), "a custom material's cubemap, and a texture refused");
		expect(Resource.release(skyMaterial) && Resource.release(skybox) && Resource.release(faces), "cubemaps let go of");
		// a screen effect (wgf_render_add_effect): a custom material over the finished frame
		final vignette = Shader.create("shaders/vignette.wgfshader");
		final effect = Material.createCustom(vignette);
		final unlit = Material.create(MaterialShading.UNLIT);
		Resource.release(vignette);
		expect(!Render.addEffect(unlit) && Render.addEffect(effect) && Render.getEffectCount() == 1
			&& Resource.release(unlit), "an effect, and a built-in material refused");
		Render.clearEffects();
		expect(Render.getEffectCount() == 0 && Resource.release(effect), "the effects cleared");
	}

	/** The 3D camera, look_at, and immediate mode in 3D. **/
	static function threeD():Void {
		if (!camera3dMade) {
			camera3dMade = true;
			camera3d = Camera3d.create();
			expect(camera3d.setFov(0.8) && Math.abs(camera3d.getFov() - 0.8) < 1e-4, "a 3D camera's field of view");
			expect(!camera3d.setClip(2, 1) && camera3d.setClip(0.5, 200) && camera3d.getClip().x == 0.5
				&& camera3d.getClip().y == 200, "its clip planes");
			expect(camera3d.setOrthoHeight(6) && camera3d.getOrthoHeight() == 6 && camera3d.setOrthographic(true)
				&& camera3d.isOrthographic() && camera3d.setOrthographic(false), "orthographic");
			camera3d.setPosition(6, 4, 6);
			final onScreen = camera3d.worldToScreen(0, 0, 0);
			camera3d.screenToOrigin(onScreen.x, onScreen.y);
			camera3d.screenToDirection(onScreen.x, onScreen.y);
			expect(camera3d.lookAt(0, 0, 0, 0, 1, 0) && !camera3d.lookAt(6, 4, 6, 0, 1, 0), "aimed with lookAt");
		}
		if (frames == 2) meshes();
		if (frames == 2) makeLayer();
		sleeping();
		if (frames >= 2) layer3d.draw();
		if (frames == 3) Render.clearDepth(); // in a frame: the 3D drawn after it is over the layer's
		if (frames == 2) renderTarget();
		expect(Draw.begin3d(camera3d), "3D immediate mode");
		Draw.grid(4, 1, Color.get(ColorStock.GRAY));
		Draw.line3d(0, 0, 0, 1, 1, 1, Color.get(ColorStock.RED));
		Draw.cube(0, 0.5, 0, 1, 1, 1, Color.get(ColorStock.SKYBLUE));
		Draw.cubeWires(0, 0.5, 0, 1, 1, 1, Color.get(ColorStock.DARKBLUE));
		{ // a skinned model as it stands, once its file is READY; refused before
			final ready = Resource.getStatus(robot.getMesh()) == ResourceStatus.READY;
			final drawn = Draw.modelWires(robot, Color.get(ColorStock.LIME))
				&& Draw.modelPoints(robot, Color.get(ColorStock.YELLOW))
				&& Draw.modelSkeleton(robot, Color.get(ColorStock.MAGENTA));
			expect(drawn == ready, "a model's wires, points, and skeleton, drawn once it is READY");
			expect(!Draw.modelWires(camera3d, Color.get(ColorStock.LIME)), "a camera's wires refused: not a model");
		}
		Draw.sphere(2, 0.5, 0, 0.5, Color.get(ColorStock.GOLD));
		Draw.triangle3d(0, 0, 0, 1, 0, 0, 0, 1, 0, Color.get(ColorStock.GOLD));
		Draw.cylinder(-2, 0.5, 0, 0.3, 1, Color.get(ColorStock.GOLD));
		Draw.cylinderWires(-2, 0.5, 1, 0.3, 1, Color.get(ColorStock.GOLD));
		Draw.sphereWires(2, 0.5, 1, 0.5, Color.get(ColorStock.GOLD));
		Draw.capsuleWires(0, 0.5, 2, 0.3, 1, Color.get(ColorStock.GOLD));
		Draw.rectangle3d(-2, 0.5, 0, 1, 1, 0, 0.5, 0, Color.get(ColorStock.GREEN));
		Draw.circle3d(0, 0.01, 0, 2, Math.PI / 2, 0, 0, Color.get(ColorStock.WHITE));
		Draw.text3d(font, "3D", 0, 2, 0, 0.5, Color.get(ColorStock.WHITE));
		Draw.end3d();
	}

	static function gfx():Void {
		Render.setClearColor(Color.make(10, 12, 20, 255));
		expect(Render.getClearColor() == Color.make(10, 12, 20, 255), "the clear color");
		Render.getWidth();
		Render.getHeight();
		expect(Render.set3dScale(0.75) && Render.get3dScale() == 0.75 && !Render.set3dScale(3)
			&& Render.set3dScale(1), "the 3D scale set, one above 2 refused, and set back");
		expect(Render.set3dMsaaSamples(1) && Render.get3dMsaaSamples() == 1 && !Render.set3dMsaaSamples(2)
			&& Render.get3dMsaaSamples() == 1 && Render.set3dMsaaSamples(0) && Render.get3dMsaaSamples() == Window.getMsaaSamples(),
			"the 3D layer's samples set, 2 refused, and the window's again");
		expect(Presentation.set(PresentationMode.EXPAND, 320, 180) && Presentation.getMode() == PresentationMode.EXPAND
			&& Presentation.getWidth() == 320 && Presentation.getHeight() == 180, "a presentation");
		expect(Presentation.getVisible().z >= 320 && Presentation.getScale() > 0, "what it shows, and its scale");
		final shown = Presentation.getVisible(), safe = Presentation.getSafeVisible();
		expect(safe.x >= shown.x && safe.y >= shown.y && safe.z <= shown.z && safe.w <= shown.w, "its safe area, inside it");
		expect(Presentation.setPortrait(240, 320) && Presentation.getPortrait().x == 240 && Presentation.getPortrait().y == 320
			&& Presentation.setPortrait(0, 0) && Presentation.getPortrait().x == 0, "a portrait design, and none");
		expect(Presentation.setOrientation(WindowOrientation.LANDSCAPE) && Presentation.getOrientation() == WindowOrientation.LANDSCAPE
			&& Presentation.isOrientationCorrect() && Presentation.setOrientation(WindowOrientation.ANY), "made for landscape, a desktop's never held wrong, let go");
		expect(!Window.isOrientationChanged() || Window.isResized(), "a turn is a resize");
		expect(!Presentation.set(PresentationMode.FIT, 0, 180) && Presentation.set(PresentationMode.NONE, 0, 0),
			"a design under 1 refused; none again");
		Presentation.setBarColor(Color.make(1, 2, 3, 255));
		expect(Presentation.getBarColor() == Color.make(1, 2, 3, 255), "the bars' color");
		expect(Render.getDpiScale() >= 1, "the dpi scale");
		final white = Color.get(ColorStock.WHITE);
		expect(Color.getRed(white) == 255 && Color.getGreen(white) == 255 && Color.getBlue(white) == 255
			&& Color.getAlpha(Color.withAlpha(white, 9)) == 9, "colors");
		expect(Color.getRed(Color.makeFloat(1, 0, 0, 1)) == 255 && Color.getRed(Color.lerp(0xFF0000FF, 0x000000FF, 0.5)) > 100,
			"colors from floats, and between two");
		tiles = Texture.create("textures/tiles.png");
		expect(Render.getPlaceholder().isNone() && Render.setPlaceholder(tiles) && Render.getPlaceholder() == tiles,
			"a failed texture's placeholder: the built-in checker as made, then the game's own");
		expect(Render.setPlaceholder(cast 0) && Render.getPlaceholder().isNone(), "and the checker again");
		font = Font.create("fonts/JetBrainsMono/JetBrainsMono-Regular.ttf");
		expect(Font.getDefault().isNone() && font.setDefault() && Font.getDefault() == font, "the default font");
		expect(font.measure("feature", 16).x > 0, "text measured");
		pixelFont = Font.create("fonts/gizmo5/gizmo5.fnt");
		expect(pixelFont.getFilter() == TextureFilter.NEAREST && pixelFont.setFilter(TextureFilter.LINEAR)
			&& pixelFont.getFilter() == TextureFilter.LINEAR && pixelFont.setFilter(TextureFilter.NEAREST)
			&& !font.setFilter(TextureFilter.LINEAR), "a bitmap font's filter; a TrueType font doesn't have one");
		expect(font.getSize() == 0, "a TrueType font doesn't have a size of its own");
		expect(Ui.setDocumentFont("Mono", font) && Ui.getDocumentFont("mono") == font, "a document's font family");
		expect(Ui.setDocumentFontFace("Mono", 700, false, font) && Ui.getDocumentFontFace("mono", 700, false) == font
			&& Ui.setDocumentFontFace("Mono", 700, false, 0) && Ui.getDocumentFontFace("mono", 700, false).isNone(),
			"a family's bold face, set and unset");
		menu = Document.create("ui/options.rml");
		expect(menu.setVisible(true) && menu.isVisible(), "a document, shown once loaded");

		world = Layer2d.create();
		hud = Layer2d.create();
		camera = Camera2d.create();
		expect(camera.setZoom(1.5) && near(camera.getZoom(), 1.5), "a camera's zoom");
		expect(world.setCamera(camera) && (world.getCamera() : Actor) == camera, "a 2D layer's camera");
		final shown = world.worldToScreen(10, 20), under = world.screenToWorld(shown.x, shown.y);
		expect(near(under.x, 10) && near(under.y, 20), "a 2D layer's point on the screen and back");
		final follower:Follow = (Camera2d.create() : Actor), followed = Actor.create();
		expect(follower.setTarget(followed) && follower.getTarget() == followed, "a camera following");
		expect(follower.setSmoothing(4) && near(follower.getSmoothing(), 4) && follower.setDeadZone(10, 8)
			&& near(follower.getDeadZone().x, 10) && follower.setBounds(0, 0, 100, 100) && near(follower.getBounds().z, 100),
			"its smoothing, dead zone, and bounds");
		expect(follower.setOffset(0, 2, 5) && near(follower.getOffset().z, 5) && follower.setMode(FollowMode.ORBIT)
			&& follower.getMode() == FollowMode.ORBIT && follower.setOrbit(0.5, 0.2, 7) && near(follower.getOrbit().z, 7),
			"its offset, mode, and orbit");
		expect(World.setListener(followed) && World.getListener() == followed && World.setListener(cast 0), "a listener actor");
		expect(follower.shake(0.5) && near(follower.getTrauma(), 0.5) && follower.snap() && follower.setTarget(cast 0),
			"shaken, snapped, and let go");
		final flier:Fly = (Camera3d.create() : Actor);
		expect(flier.getMode() == FlyMode.NONE && flier.setSpeed(3) && near(flier.getSpeed(), 3) && flier.setSensitivity(0.002)
			&& near(flier.getSensitivity(), 0.002) && flier.setRotationSpeed(1.5) && near(flier.getRotationSpeed(), 1.5),
			"a flown camera's speed, sensitivity, and turn speed");
		expect(flier.setLook(0.5, 2) && near(flier.getLook().x, 0.5) && near(flier.getLook().y, 1.5533430)
			&& flier.setLookHeld(true) && flier.isLookHeld() && !flier.setSpeed(-1),
			"its look, the pitch clamped; looking while held; a negative speed refused");
		expect(flier.setMode(FlyMode.FREE) && flier.getMode() == FlyMode.FREE && flier.setMode(FlyMode.FIRST_PERSON)
			&& flier.setMode(FlyMode.NONE) && flier.getMode() == FlyMode.NONE && !((follower : Actor) : Fly).setMode(FlyMode.FREE),
			"flown free, first person, and stopped; a 2D camera refused");
		(flier : Actor).destroy(ActorDestroy.DESTROY_CHILDREN);

		final group = Actor.create();
		expect(group.setParent(world) && group.getParent() == world && world.getChildCount() == 1
			&& world.getChild(0) == group, "an actor on a 2D layer");
		expect(group.setName("group") && group.getName() == "group" && world.findActor("group") == group
			&& (world : Actor).find("group") == group, "named: found on its layer, and by its path");
		expect(group.setTransform(5, 6, 0, 0, 0, 0.5, 2, 2, 1), "a transform at once");
		expect(group.setPosition(10, 20, 0) && near(group.getPosition().x, 10), "a position");
		expect(group.setRotation(0, 0, 1) && near(group.getRotation().z, 1), "a rotation");
		expect(group.setScale(2, 2, 1) && near(group.getScale().x, 2), "a scale");
		final at = group.getWorldPosition(), heading = group.getWorldDirection(1, 0, 0);
		expect(near(group.getDrawnPosition().x, at.x) && near(group.getDrawnDirection(1, 0, 0).y, heading.y)
			&& near(heading.x * heading.x + heading.y * heading.y, 1), "where it is, drawn there, and its heading");
		expect(group.setEnabled(true) && group.isEnabled() && group.setVisible(true) && group.isVisible(), "on and shown");
		expect(group.setSuspendable(false) && !group.isSuspendable() && group.setSuspendable(true), "not suspendable");
		expect(group.isEnabledInTree(), "enabled in the tree");
		expect(group.setPaused(true) && group.isPaused() && group.isPausedInTree() && group.setPaused(false) && !group.isPausedInTree(),
			"paused and resumed");
		expect(group.getKind() == ActorKind.PLAIN && group.setIndex(0) && group.getIndex() == 0, "its type and index");
		expect(group.moveToFront() && group.moveToBack() && group.getIndex() == 0, "to the front and the back");

		final shape = Shape2d.create();
		shape.setParent(group);
		expect(shape.setRectangle(20, 10) && shape.getShape() == Shape2dKind.RECTANGLE && near(shape.getSize().x, 20), "a rectangle");
		expect(shape.setCircle(4) && near(shape.getRadius(), 4), "a circle");
		expect(shape.setLine(0, 0, 3, 4) && near(shape.getLineStart().x, 0) && near(shape.getLineEnd().y, 4), "a line");
		expect(shape.setPolygon([0.0, 0, 10, 0, 5, 8]) && shape.getPointCount() == 3, "a polygon");
		final points = [for (_ in 0...6) 0.0];
		expect(shape.getPoints(points) == 6 && near(points[2], 10), "its points");
		expect(near(shape.getPivot().x, 0.5) && shape.setPivot(0, 1) && near(shape.getPivot().y, 1) && shape.setPivot(0.5, 0.5),
			"centered as made, and a pivot");
		expect(shape.setOutline(2) && near(shape.getOutline(), 2), "an outline");
		expect(shape.setCornerRadius(3) && near(shape.getCornerRadius(), 3) && shape.setCornerRadius(0), "a corner radius");
		expect(shape.setColor(white) && shape.getColor() == white, "its color");

		final sprite = Sprite.create(tiles);
		sprite.setParent(group);
		expect(sprite.setTexture(tiles) && sprite.getTexture() == tiles, "a sprite's texture");
		expect(sprite.setSourceRect(0, 0, 16, 16) && near(sprite.getSourceRect().z, 16), "its source");
		expect(sprite.setSize(32, 32) && near(sprite.getSize().y, 32), "its size");
		expect(sprite.setPivot(0.5, 0.5) && near(sprite.getPivot().x, 0.5), "its pivot");
		expect(sprite.setTint(white) && sprite.getTint() == white, "its tint");
		expect(sprite.setAlphaMode(AlphaMode.MASK, 0.25) && sprite.getAlphaMode() == AlphaMode.MASK
			&& near(sprite.getAlphaCutoff(), 0.25) && sprite.setAlphaMode(AlphaMode.BLEND, 0.5), "its alpha mode");
		expect(sprite.setPickAlpha(0.5) && near(sprite.getPickAlpha(), 0.5) && !sprite.setPickAlpha(2) && sprite.setPickAlpha(0),
			"its pick alpha");
		expect(sprite.setPickable(false) && !sprite.isPickable() && sprite.setPickable(true) && sprite.isPickable(), "pickable");
		final spriteMaterial = Material.create(MaterialShading.PBR);
		expect(sprite.getMaterial() == 0 && sprite.setMaterial(spriteMaterial) && sprite.getMaterial() == spriteMaterial
			&& sprite.setMaterial(0) && Resource.release(spriteMaterial), "a material of its own, and none again");
		expect(sprite.setNineSlice(4, 4, 4, 4) && sprite.getNineSlice().x == 4 && sprite.setNineSlice(0, 0, 0, 0), "a nine-slice");
		expect(sprite.setFacing(SpriteFacing.CAMERA_FIXED_Y) && sprite.getFacing() == SpriteFacing.CAMERA_FIXED_Y
			&& sprite.setFacing(SpriteFacing.CAMERA), "its facing on a 3D layer");
		final sheet = Sheet.createGrid(tiles, 16, 16, 0, 0, 0);
		expect(sheet.getTexture() == tiles && sheet.addClip("spin", [0, 1, 2], 0.1, SheetDirection.PING_PONG)
			&& sheet.getClipCount() == 1, "a sprite sheet and a clip");
		sheet.getFrameCount();
		sheet.getFrame(0);
		final flipbook = Sprite.create(tiles);
		expect(flipbook.setSheet(sheet) && flipbook.getSheet() == sheet && flipbook.playClip("spin", true)
			&& flipbook.getClip() == "spin" && flipbook.getClipFrame() == 0 && flipbook.getClipState() == PlayState.PLAYING,
			"a sprite playing it");
		expect(flipbook.setClipTimeScale(2) && near(flipbook.getClipTimeScale(), 2) && flipbook.pauseClip() && flipbook.resumeClip()
			&& flipbook.stopClip(), "its speed, paused, resumed, stopped");
		flipbook.destroy(ActorDestroy.DESTROY_CHILDREN);
		Resource.release(sheet);
		gems = Sheet.create("sheets/gem.json");
		expect(Resource.getStatus(gems) == ResourceStatus.PENDING, "an atlas loading");
		island = Tilemap.create("maps/island.tmj");
		expect(Resource.getStatus(island) == ResourceStatus.PENDING && island.getColumns() == 0, "a Tiled map loading");
		final quads = SpriteBatch.create(tiles);
		quads.setParent(group);
		final floats:Array<Float> = [0, 0, 0, 0, 0, 0, 0, 0];
		final ints:Array<Int> = [0, 0];
		expect(quads.getKind() == ActorKind.SPRITE_BATCH && quads.setTexture(tiles) && quads.getTexture() == tiles,
			"a sprite batch's texture");
		expect(quads.setCount(2) && quads.getCount() == 2, "its count");
		expect(quads.setPositions(0, [40, 200, 60, 200]) == 2 && quads.getPositions(0, floats) == 4 && near(floats[2], 60),
			"its positions");
		expect(quads.setSizes(0, [16, 16, 8, 8]) == 2 && quads.getSizes(1, floats) == 2 && near(floats[0], 8), "its sizes");
		expect(quads.setRotations(0, [0, 0.5]) == 2 && quads.getRotations(1, floats) == 1 && near(floats[0], 0.5),
			"its rotations");
		expect(quads.setRegions(0, [0, 0, 16, 16]) == 1 && quads.getRegions(0, floats) == 8 && near(floats[2], 16),
			"its regions");
		expect(quads.setTints(0, [cast white, cast white]) == 2 && quads.getTints(0, ints) == 2 && ints[1] == cast white,
			"its tints");
		expect(quads.setPivot(0, 0) && near(quads.getPivot().y, 0), "its pivot");
		expect(quads.setAlphaMode(AlphaMode.ADD, 0.5) && quads.getAlphaMode() == AlphaMode.ADD
			&& near(quads.getAlphaCutoff(), 0.5), "its alpha mode");

		final label = Text.create(font);
		expect(label.setSpacing(1, 4) && label.getSpacing().x == 1 && label.getSpacing().y == 4 && label.setSpacing(0, 0),
			"a text's letter and line spacing");
		expect(label.setOutlineWidth(2) && label.getOutlineWidth() == 2 && label.setOutlineColor(Color.BLACK) && label.getOutlineColor() == Color.BLACK,
			"its outline");
		expect(label.setShadowOffset(1, 2) && label.getShadowOffset().y == 2 && label.setShadowColor(Color.BLACK) && label.getShadowColor() == Color.BLACK
			&& label.setOutlineWidth(0) && label.setShadowOffset(0, 0), "its shadow");
		Draw.setTextSpacing(0, 0);
		expect(Draw.getTextSpacing().x == 0, "immediate mode's");
		label.setParent(hud);
		expect(label.setFont(font) && label.getFont() == font, "a text's font");
		expect(label.setString("feature-test") && label.getString() == "feature-test", "its string");
		expect(label.setFontSize(18) && near(label.getFontSize(), 18), "its size");
		expect(label.setColor(white) && label.getColor() == white, "its color");
		expect(label.setWrapWidth(200) && near(label.getWrapWidth(), 200), "its wrap");
		expect(label.setAlign(TextHalign.CENTER, TextValign.MIDDLE) && label.getHalign() == TextHalign.CENTER
			&& label.getValign() == TextValign.MIDDLE, "its alignment");

		final emitter = Emitter2d.create();
		emitter.setParent(world);
		expect(emitter.setTexture(tiles) && emitter.getTexture() == tiles && emitter.setTexture(cast 0), "an emitter2d's texture, and none");
		expect(emitter.setSourceRect(0, 0, 16, 16) && near(emitter.getSourceRect().z, 16), "its source");
		expect(emitter.setFrames(2, 2, 3, 12) && emitter.getFrameColumns() == 2 && emitter.getFrameRows() == 2 && emitter.getFrameCount() == 3
			&& near(emitter.getFrameRate(), 12), "its flipbook");
		expect(emitter.skipTrail(), "its trail skipped");
		expect(emitter.setRate(30) && near(emitter.getRate(), 30), "its rate");
		expect(emitter.setEmitting(true) && emitter.isEmitting(), "emitting");
		expect(emitter.setMax(64) && emitter.getMax() == 64, "its max");
		expect(emitter.setLife(0.2, 0.5) && near(emitter.getLife().x, 0.2) && near(emitter.getLife().y, 0.5), "its life");
		expect(emitter.setSpawnBox(2, 3) && near(emitter.getSpawnBox().y, 3), "its spawn box");
		expect(emitter.setSpawnEllipse(4, 5) && near(emitter.getSpawnEllipse().x, 4) && near(emitter.getSpawnEllipse().y, 5), "its spawn ellipse");
		expect(emitter.setNormalVelocity(3, 0.5) && near(emitter.getNormalVelocity().x, 3) && near(emitter.getNormalVelocity().y, 0.5), "its normal velocity");
		expect(emitter.setVelocity(10, 0, 0.5, 0.25) && near(emitter.getVelocity().x, 10) && near(emitter.getSpread(), 0.5)
			&& near(emitter.getSpeedVariance(), 0.25), "its velocity");
		expect(emitter.setGravity(0, 10) && near(emitter.getGravity().y, 10), "its gravity");
		expect(emitter.setDrag(0.5) && near(emitter.getDrag(), 0.5), "its drag");
		expect(emitter.setInheritVelocity(0.5) && near(emitter.getInheritVelocity(), 0.5), "its inherited velocity");
		expect(emitter.setStretch(0.1) && near(emitter.getStretch(), 0.1), "its stretch");
		expect(emitter.setSpawnShell(true) && emitter.isSpawnShell() && emitter.setSpawnShell(false), "its spawn shell");
		expect(emitter.setAlignedToMotion(true) && emitter.isAlignedToMotion(), "aligned to its motion");
		expect(emitter.setWander(0.5, 2) && near(emitter.getWander().x, 0.5) && near(emitter.getWander().y, 2)
			&& !emitter.setWander(-1, 1), "its wander");
		expect(emitter.setOrbit(1, 3) && near(emitter.getOrbit().x, 1) && near(emitter.getOrbit().y, 3), "its orbit");
		expect(emitter.setPulse(2, 1.5) && near(emitter.getPulse().x, 2) && near(emitter.getPulse().y, 1), "its pulse, its depth held to 1");
		expect(emitter.setLocalSpace(true) && emitter.isLocalSpace() && emitter.setLocalSpace(false), "local space");
		expect(emitter.setSize(4, 1, 0.5) && near(emitter.getSizeKeyValue(0), 4) && near(emitter.getSizeVariance(), 0.5), "its sizes");
		expect(emitter.clearSizeKeys() && emitter.addSizeKey(0.5, 2) && emitter.getSizeKeyCount() == 1
			&& near(emitter.getSizeKeyTime(0), 0.5), "a size key");
		expect(emitter.setColor(white, 0) && emitter.getColorKeyValue(0) == white, "its colors");
		expect(emitter.clearColorKeys() && emitter.addColorKey(0.5, white) && emitter.getColorKeyCount() == 1
			&& near(emitter.getColorKeyTime(0), 0.5), "a color key");
		expect(emitter.addPaletteColor(white) && emitter.getPaletteCount() == 1 && emitter.getPaletteColor(0) == white
			&& emitter.clearPalette(), "its palette");
		expect(emitter.setPaletteBlend(true) && emitter.isPaletteBlend() && emitter.setPaletteBlend(false), "its palette blended");
		expect(emitter.setBirthColor(Color.make(255, 0, 0, 255)) && emitter.getBirthColor() == Color.make(255, 0, 0, 255)
			&& emitter.setBirthColor(white), "its birth color");
		expect(emitter.setSpin(1, 2) && near(emitter.getSpin().x, 1) && near(emitter.getSpin().y, 2), "its spin");
		expect(emitter.setAlphaMode(AlphaMode.BLEND, 0.25) && emitter.getAlphaMode() == AlphaMode.BLEND
			&& near(emitter.getAlphaCutoff(), 0.25), "its alpha");
		expect(emitter.setSeed(42) && emitter.getSeed() == 42, "its seed");
		expect(emitter.setEnding(false) && !emitter.isEnding() && emitter.setLingering(true) && emitter.isLingering(), "ending, lingering");
		expect(emitter.prewarm(0.5) && emitter.burst(8) && emitter.getCount() >= 8, "prewarmed, and a burst");
		expect(emitter.clear() && emitter.getCount() == 0, "its particles cleared");
		expect(emitter.burstAt(4, 30, 40) && emitter.getCount() == 4 && !emitter.burstAt(-1, 0, 0), "a burst at a place");
		emitter.clear();
		emitter.burst(8);

		final gone = Actor.create();
		gone.destroy(ActorDestroy.DESTROY_CHILDREN);
		expect(gone.getKind() == ActorKind.NONE, "an actor destroyed");
		expect(tiles.setSampling(TextureWrap.REPEAT, TextureWrap.CLAMP, TextureFilter.NEAREST)
			&& tiles.getWrapU() == TextureWrap.REPEAT && tiles.getWrapV() == TextureWrap.CLAMP
			&& tiles.getFilter() == TextureFilter.NEAREST, "a texture's sampling");
	}

	static function scenes():Void {
		Behavior.register("Title", Title.new);
		final title = Scene.create(), play = Scene.create(), menu = Scene.create(), loading = Scene.create();
		final playLayer = Layer2d.create();
		expect(!title.isNone() && play.addLayer(playLayer) && play.getLayerCount() == 1
			&& play.getLayer(0) == playLayer, "scenes, one with a layer");
		title.addBehavior("Title");
		expect(Stage.setTransition(Transition.NONE, 0) && Stage.getTransition() == Transition.NONE
			&& Stage.getTransitionSeconds() == 0, "changes at once");
		Stage.setTransitionColor(Color.make(0, 0, 0, 255));
		expect(Stage.getTransitionColor() == Color.make(0, 0, 0, 255) && Stage.setTransitionEase(Easing.QUAD_OUT)
			&& Stage.getTransitionEase() == Easing.QUAD_OUT, "the transition's color and ease");
		expect(Stage.pushScene(title) && Stage.getTopScene() == title && Stage.getSceneCount() == 1 && Stage.getScene(0) == title, "a title pushed");
		expect(Stage.replaceScene(play) && Stage.getTopScene() == play, "replaced by play");
		expect(menu.setOpaque(false) && !menu.isOpaque() && menu.setPausing(true) && menu.isPausing(),
			"a pause menu over it");
		expect(Stage.pushScene(menu) && playLayer.isPausedInTree() && Stage.popScene() && !playLayer.isPausedInTree(), "pushed, play paused; popped");
		expect(Stage.setLoadingScene(loading) && Stage.getLoadingScene() == loading && Stage.getLoadProgress() == 1
			&& !Stage.isChanging() && Stage.getChangeProgress() == 0, "a loading scene; nothing changing");
		expect(!play.isWaitLoads() && play.setWaitLoads(true) && play.isWaitLoads()
			&& play.setWaitLoads(false), "waiting for every load, or not");
		expect(play.setAssets(cast 0) && play.getAssets().isNone() && play.removeLayer(playLayer),
			"no assets; a layer removed");
		Stage.draw();
		Stage.setLoadingScene(cast 0);
		{ // resources owned by an actor: released when it is destroyed
			final before = Resource.getOwner(), level = Actor.create();
			expect(before == (play : Handle) && Resource.setOwner(play), "the scene on top made the owner by the stage");
			expect(Resource.setOwner(level) && Resource.getOwner() == (level : Handle), "an actor set as the owner");
			final owned = Mesh.createCube(7, 8, 9);
			expect((owned : Handle).isAlive() && Resource.setOwner(before), "a mesh created under it; the owner set back");
			level.destroy(ActorDestroy.DESTROY_CHILDREN);
			expect(!(owned : Handle).isAlive() && !Resource.setOwner(level), "freed with its owner, which is refused as an owner once destroyed");
		}
		whole = Scene.createFromFile("scenes/whole.scene");
		expect(!whole.isNone() && !whole.getFile().isNone() && play.getFile().isNone() && Scene.createFromFile("").isNone(),
			"a scene made from a file, with its file; one built in code without; an empty path refused");
	}

	static function ecs():Void {
		scenes();
		Behavior.register("Rock", Rock.new);
		scene = SceneFile.create("scenes/field.scene");
		final ship:Actor = Shape2d.create();
		ship.setParent(world);
		expect(ship.setName("probe ship") && world.findActor("probe ship") == ship, "named");
		expect(ship.setTransform(100, 100, 0, 0, 0, 0, 1, 1, 1) && ship.snap(), "a transform, snapped");
		for (c in [Component.MOTION, Component.BOUNDS, Component.LIFETIME, Component.COLLIDER, Component.VOICE])
			expect(ship.addComponent(c) && ship.hasComponent(c), 'a component: $c');
		expect(Actor.getCount() >= 1 && !ship.getVoice().isNone(), "counted, and its voice");
		final motion:Motion = ship;
		expect(motion.setVelocity(1, 0, 0) && near(motion.getVelocity().x, 1), "a velocity");
		expect(motion.setSpin(0, 0, 1) && near(motion.getSpin().z, 1), "a spin");
		expect(motion.setDamping(0.1) && near(motion.getDamping(), 0.1), "damping");
		expect(motion.setMaxSpeed(50) && near(motion.getMaxSpeed(), 50), "a top speed");
		final bounds:Bounds = ship;
		expect(bounds.setRect(0, 0, 640, 360) && near(bounds.getRect().z, 640), "bounds");
		expect(bounds.setMode(BoundsMode.BOUNCE) && bounds.getMode() == BoundsMode.BOUNCE, "bouncing");
		expect(bounds.setMode(BoundsMode.WRAP) && bounds.getMode() == BoundsMode.WRAP, "wrapping");
		expect(bounds.setMargin(10) && near(bounds.getMargin(), 10), "a margin");
		expect(bounds.setVisibleArea(true) && bounds.isVisibleArea(), "bounds the visible area");
		expect(bounds.setRect(0, 0, 640, 360) && !bounds.isVisibleArea(), "until a rectangle is set");
		final life:Lifetime = ship;
		expect(life.setSeconds(100) && near(life.getSeconds(), 100), "a lifetime");
		final collider:Collider = ship;
		expect(collider.setRadius(8) && near(collider.getRadius(), 8), "a collider");
		expect(collider.setCollisionLayer(2) && collider.getCollisionLayer() == 2 && collider.setCollisionMask(1) && collider.getCollisionMask() == 1, "its layers");
		collider.getOverlaps([ship]);
		expect(collider.setRectangle(16, 8) && collider.getShape() == ColliderShape.RECTANGLE && near(collider.getSize().x, 16),
			"a rectangle collider");
		expect(collider.setPolygon([0, 0, 8, 0, 8, 8]) && collider.getShape() == ColliderShape.POLYGON
			&& collider.getPoints([0, 0, 0, 0, 0, 0]) == 6, "a polygon collider");
		expect(collider.setSegment(0, 0, 0, 8) && collider.getShape() == ColliderShape.SEGMENT, "a segment collider");
		expect(collider.setOffset(1, 2) && near(collider.getOffset().y, 2) && collider.setOffset(0, 0), "an offset");
		expect(collider.getPush(ship).x == 0 && collider.setRadius(8), "no push from itself; a circle again");
		{
			final hero = Actor.create();
			expect(hero.addComponent(Component.ARCADE2D), "a 2D body");
			final body:Arcade2d = hero;
			expect(body.setSize(12, 20) && near(body.getSize().y, 20) && body.setVelocity(3, 0) && near(body.getVelocity().x, 3),
				"its size and velocity");
			expect(body.setGravity(900) && near(body.getGravity(), 900) && body.setMaxFallSpeed(600)
				&& near(body.getMaxFallSpeed(), 600) && body.setSolidMask(1) && body.getSolidMask() == 1, "its gravity, fall, mask");
			expect(!body.isGrounded() && !body.isBlockedLeft() && !body.isBlockedRight() && !body.isBlockedAbove()
				&& body.getAirTime() == 0, "touching nothing yet");
			final ground:Arcade2d = Actor.create();
			expect(ground.setGrid([0, 1, 1, 1], 2, 16, 0, 0) && ground.getGridCell(1, 0) == 1 && ground.setGridCell(0, 0, 1)
				&& ground.clearGrid(), "a grid of solid cells");
			(ground : Actor).destroy(ActorDestroy.DESTROY_CHILDREN);
			hero.destroy(ActorDestroy.DESTROY_CHILDREN);
		}
		{ // box colliders in 3D, queries under a parent, and the 3D arcade body
			final room = Actor.create();
			final crate = Actor.create();
			crate.setParent(room);
			crate.setPosition(0, 0, 0);
			expect(crate.addComponent(Component.COLLIDER), "a collider for a box");
			final box:Collider = crate;
			expect(box.setBox(2, 2, 2) && box.getShape() == ColliderShape.BOX && near(box.getBox().z, 2), "a box collider");
			box.getPush3d(ship);
			final met:Array<Actor> = [for (_ in 0...4) cast 0];
			final hits:Array<Float> = [for (_ in 0...28) 0];
			(room : Collider).overlapSphere(0, 0, 0, 3, 0x7FFF, met);
			(room : Collider).castRay(-10, 0, 0, 1, 0, 0, 20, 0x7FFF, met, hits);
			final hero = Actor.create();
			hero.setParent(room);
			expect(hero.addComponent(Component.ARCADE3D), "a 3D arcade body");
			final body:Arcade3d = hero;
			expect(body.setSize(1, 2, 1) && near(body.getSize().y, 2) && body.setVelocity(0, 0, 3) && near(body.getVelocity().z, 3),
				"its size and velocity");
			expect(body.setGravity(20) && near(body.getGravity(), 20) && body.setMaxFallSpeed(30) && near(body.getMaxFallSpeed(), 30)
				&& body.setSolidMask(1) && body.getSolidMask() == 1, "its gravity, fall, mask");
			expect(!body.isGrounded() && body.getBlocked().y == 0 && body.getAirTime() == 0, "touching nothing yet");
			final level:Arcade3d = room;
			expect(level.setGrid([0, 1, 1, 1], 2, 2, 1, 0, 0, 0) && level.getGridCell(1, 0, 0) == 1 && level.setGridCell(0, 0, 0, 1)
				&& level.setGridFromHeights([1, 2, 0, 1], 2, 1, 0, 0, 0) && level.getGridCell(1, 0, 1) == 1 && level.clearGrid(),
				"a 3D grid, and one from heights");
			// a character's capsule, its step and slope, over a mesh collider of the models under an actor
			expect(body.setCapsule(0.35, 1.8) && body.getShape() == Arcade3dShape.CAPSULE && near(body.getCapsule().x, 0.35)
				&& near(body.getCapsule().y, 1.8), "a capsule body");
			expect(body.setStepHeight(0.4) && near(body.getStepHeight(), 0.4) && body.setMaxSlope(0.8) && near(body.getMaxSlope(), 0.8)
				&& !body.setStepHeight(-1), "its step height and steepest slope");
			expect(body.getGroundNormal().y == 0, "no ground under it yet");
			final floor = Actor.create();
			floor.setParent(room);
			final slab = Model.create(Mesh.createCube(4, 0.2, 4));
			slab.setParent(floor);
			expect(floor.addComponent(Component.COLLIDER) && (floor : Collider).setMesh() && (floor : Collider).getShape() == ColliderShape.MESH,
				"a mesh collider, of the models under it");
			room.destroy(ActorDestroy.DESTROY_CHILDREN);
		}
		expect(ship.isCollidable() && ship.setCollidable(false) && !ship.isCollidable() && ship.setCollidable(true),
			"a collider switched off and on");
		final id = ship.addBehavior("Probe");
		final second = ship.addBehavior("Probe");
		expect(id == 1 && second == 2 && ship.getBehaviorCount() == 2 && ship.getBehavior(1) == second
			&& ship.findBehavior("Probe") == id, "two behaviors of a name");
		final behavior:BehaviorComponent = ship;
		expect(ship.getBehaviorName(id) == "Probe", "a behavior's name");
		expect(behavior.setParam(id, "speed", "3.5") && behavior.hasParam(id, "speed") && behavior.getParam(id, "speed") == "3.5"
			&& near(behavior.getParamNumber(id, "speed"), 3.5) && !behavior.hasParam(second, "speed"), "a parameter, its own");
		expect(behavior.getParamCount(id) == 1 && behavior.getParamKey(id, 0) == "speed", "the parameters listed");
		expect(behavior.setParam(second, "self", "@.") && behavior.getParamActor(second, "self") == ship
			&& behavior.getParamActor(id, "speed").isNone(), "a parameter referring to an actor");
		expect(ship.removeBehavior(second) && ship.getBehaviorCount() == 1, "a behavior removed");
		expect(ship.removeComponent(Component.LIFETIME) && !ship.hasComponent(Component.LIFETIME), "a component removed");
		expect(Actor.countWithBehavior("Probe") == 1 && Actor.findWithBehavior("Probe", [0]) == 1, "behaviors found");
		final found = [ship];
		expect(Actor.countWithComponent(Component.COLLIDER) >= 1 && Actor.findWithComponent(Component.COLLIDER, found) == 1,
			"components found");
		World.getEventCount();
		final doomed = Actor.create();
		doomed.addComponent(Component.LIFETIME);
		doomed.destroy(ActorDestroy.DESTROY_CHILDREN);
		expect(doomed.getKind() == ActorKind.NONE && !doomed.hasComponent(Component.LIFETIME), "an actor destroyed");
	}

	// a navmesh for an agent, built from a floor's model; its path is found once it is built (frame)
	static function navmesh():Void {
		nav = Navmesh.create();
		expect(!nav.isNone() && (nav : Handle).getKindName() == "nav.navmesh" && Resource.getStatus(nav) == ResourceStatus.READY,
			"a navmesh, READY without an actor");
		expect(nav.setAgent(0.4, 1.8, 0.4, 45) && near(nav.getAgent().x, 0.4) && near(nav.getAgent().w, 45)
			&& !nav.setAgent(0, 1.8, 0.4, 45) && !nav.setAgent(0.4, 1.8, 0.4, 91), "its agent, a zero radius and a slope past 90 refused");
		expect(near(nav.getCrowding(), 1) && nav.setCrowding(2) && near(nav.getCrowding(), 2) && !nav.setCrowding(-1) && near(nav.getCrowding(), 2),
			"its crowding, 1 at first, one below 0 refused");
		expect(nav.findPath(-3, 0.1, -3, 3, 0.1, 3, [for (_ in 0...9) 0.0]) == 0, "a path not found before it is built");
		final ground = Actor.create();
		Model.create(Mesh.createCube(8, 0.2, 8)).setParent(ground);
		expect(nav.addActor(ground) && nav.addActor(ground) && !nav.addActor(0), "a floor added, a second time as once, none refused");
	}

	static function navmeshDone():Bool {
		if (Resource.getStatus(nav) == ResourceStatus.PENDING)
			return false;
		final points = [for (_ in 0...3 * 8) 0.0];
		final count = nav.findPath(-3, 0.1, -3, 3, 0.1, 3, points);
		final last = 3 * (count - 1);
		expect(Resource.getStatus(nav) == ResourceStatus.READY && count >= 2 && near(points[0], -3) && near(points[last], 3)
			&& near(points[last + 2], 3), 'a path across the floor, corner to corner ($count corners)');
		expect(nav.findPath(-3, 0.1, -3, 3, 0.1, 3, [0.0, 0.0]) == 0, "a path not written into fewer than three floats");
		agents();
		expect(Resource.release(nav), "the navmesh released, its agents retaining it");
		return true;
	}

	// three agents on the navmesh: two follow the first, which isn't steered (their arrival: frame)
	static function agents():Void {
		final plain:NavAgent = Actor.create();
		expect(!plain.add(0) && !plain.setSpeed(3) && plain.getSpeed() == 0 && !plain.remove(), "an actor without an agent");
		plain.destroy(ActorDestroy.DESTROY_CHILDREN);
		for (x in [0.0, -3, -3.5]) {
			final actor = Actor.create();
			actor.setPosition(x, 0.9, x);
			actor.addComponent(Component.ARCADE3D);
			(actor : Arcade3d).setCapsule(0.4, 1.8);
			followers.push(actor);
		}
		final first = followers[0], second = followers[1];
		expect(first.add(nav) && first.isSteered() && first.setSteered(false) && !first.isSteered(), "an agent, not steered");
		expect(second.add(nav) && near(second.getSpeed(), 3.5) && near(second.getReach(), 0.5) && second.getTargetActor().isNone(),
			"an agent's defaults");
		expect(second.setTarget(1, 0, 2) && near(second.getTarget().x, 1) && near(second.getTarget().z, 2) && second.clearTarget()
			&& second.getTarget().z == 0, "an agent's place to walk to, set and cleared");
		expect(!second.setSpeed(-1) && !second.setReach(-1) && !second.setTargetActor(second), "a speed and a reach below 0 and itself refused");
		followers[2].add(nav);
		for (agent in [second, followers[2]])
			expect(agent.setSpeed(4) && agent.setReach(1.5) && agent.setTargetActor(first) && agent.getTargetActor() == first
				&& !agent.hasArrived(), "an agent following another");
	}

	static function agentsDone():Bool {
		final a = followers[1], b = followers[2];
		if (a.getVelocity().x > 0.5)
			walked = true;
		if (!a.hasArrived() || !b.hasArrived())
			return false;
		final at = a.getPosition(), to = b.getPosition(), still = followers[0].getPosition();
		final apart = Math.sqrt((at.x - to.x) * (at.x - to.x) + (at.z - to.z) * (at.z - to.z));
		expect(walked && apart > 0.75 && Math.sqrt(at.x * at.x + at.z * at.z) < 1.7 && still.x == 0 && still.z == 0,
			'two agents arrived around the one they follow, $apart apart, and it not moved');
		expect(a.remove() && !a.hasArrived() && !a.remove(), "an agent removed");
		for (agent in followers)
			agent.destroy(ActorDestroy.DESTROY_CHILDREN);
		return true;
	}

	static function physics():Void {
		expect(Physics3d.setGravity(0, -9.81, 0) && near(Physics3d.getGravity().y, -9.81), "physics started, its gravity");
		final floor = Actor.create();
		floor.setParent(layer3d);
		expect(floor.addComponent(Component.BODY3D) && floor.hasComponent(Component.BODY3D), "a body");
		final body:Body3d = floor;
		expect(body.setType(Body3dType.STATIC) && body.getType() == Body3dType.STATIC, "static");
		expect(body.setShape(Body3dShape.BOX, 50, 1, 50) && body.getShape() == Body3dShape.BOX && near(body.getSize().x, 50),
			"a box");
		expect(body.setMass(0) && body.getMass() == 0 && body.setFriction(0.8) && near(body.getFriction(), 0.8), "mass, friction");
		expect(body.setBounce(0.1) && near(body.getBounce(), 0.1) && body.setDamping(0.1, 0.2) && near(body.getDamping().y, 0.2),
			"bounce, damping");
		expect(body.setCollisionLayer(4) && body.getCollisionLayer() == 4 && body.setCollisionMask(3) && body.getCollisionMask() == 3, "its layer and mask");
		expect(body.setOffset(0, 0.5, 0) && near(body.getOffset().y, 0.5) && body.setMassOffset(0, -0.2, 0)
			&& near(body.getMassOffset().y, -0.2), "its offsets");
		final car = Actor.create();
		car.setParent(layer3d);
		car.setPosition(0, 1, 0);
		car.addComponent(Component.BODY3D);
		final carBody:Body3d = car;
		expect(carBody.setVelocity(0, 0, 1) && near(carBody.getVelocity().z, 1) && carBody.setSpin(0, 1, 0)
			&& near(carBody.getSpin().y, 1) && carBody.addImpulse(0, 0, 10) && !carBody.isSleeping(), "moving");
		final wheels = [for (i in 0...4) Actor.create()];
		for (i in 0...4) {
			wheels[i].setParent(car);
			wheels[i].setPosition(i % 2 == 0 ? -0.8 : 0.8, -0.2, i < 2 ? 1.4 : -1.4);
		}
		expect(carBody.getModel().isNone() && carBody.setModel(wheels[0]) && carBody.getModel() == wheels[0] && !(wheels[1] : Body3d).setModel(wheels[0])
			&& carBody.setModel(cast 0) && carBody.getModel().isNone(), "what its shape is read from (of an actor without a body refused)");
		expect(car.addComponent(Component.VEHICLE), "a vehicle");
		final vehicle:Vehicle = car;
		expect(vehicle.setWheels(wheels) && vehicle.getWheelCount() == 4 && vehicle.getWheel(0) == wheels[0], "its wheels");
		expect(vehicle.setWheelSize(0.34, 0.22) && vehicle.setSuspension(0.3, 1.6, 0.5) && vehicle.setSteering(0.5)
			&& vehicle.setGrip(1.2), "its wheels' settings");
		expect(vehicle.setAntiRoll(4000) && near(vehicle.getAntiRoll(), 4000), "its anti-roll bars");
		expect(near(vehicle.getWheelSize().x, 0.34) && near(vehicle.getSuspension().y, 1.6) && near(vehicle.getSteering(), 0.5)
			&& near(vehicle.getGrip(), 1.2), "read back");
		expect(vehicle.setEngine(420, 7000) && vehicle.setGears([3.2, 2.1, 1.5]) && vehicle.setDrive(VehicleDrive.REAR),
			"its drive train");
		expect(near(vehicle.getEngine().x, 420) && vehicle.getGearCount() == 3 && near(vehicle.getGearRatio(1), 2.1)
			&& vehicle.getDrive() == VehicleDrive.REAR, "its drive train read back");
		expect(vehicle.setInput(1, 0, 0, false), "its intent");
		vehicle.getSpeed();
		vehicle.getRpm();
		vehicle.getGear();
		vehicle.getWheelSlip(0);
		expect(vehicle.reset(), "reset");
		final found:Array<Actor> = [for (i in 0...4) cast 0];
		final hits:Array<Float> = [for (i in 0...28) 0];
		Physics3d.castRay(0, 10, 0, 0, -1, 0, 20, 0x7FFF, found, hits);
		Physics3d.castSphere(0, 10, 0, 0.5, 0, -1, 0, 20, 0x7FFF, found, hits);
		Physics3d.overlapSphere(0, 0, 0, 1, 0x7FFF, found);
		Physics3d.overlapBox(0, 0, 0, 1, 1, 1, 0x7FFF, found);
		final walker = Actor.create();
		walker.setParent(layer3d);
		walker.setPosition(10, 3, 0);
		walker.addComponent(Component.BODY3D);
		final character:Body3d = walker;
		expect(character.setType(Body3dType.CHARACTER) && character.setShape(Body3dShape.CAPSULE, 0.4, 1.8, 0), "a character");
		expect(character.setStepHeight(0.25) && near(character.getStepHeight(), 0.25) && character.setMaxSlope(0.7)
			&& near(character.getMaxSlope(), 0.7), "its step and slope");
		expect(!character.isGrounded() && character.getGroundNormal().y == 0, "not yet standing");
	}

	/** 2D physics: bodies, a character, a joint that breaks (told to its behavior), queries. **/
	static function physics2d():Void {
		expect(Physics2d.setUnitsPerMeter(32) && Physics2d.getUnitsPerMeter() == 32, "2D units a meter, before it starts");
		expect(Physics2d.setGravity(0, 9.81 * 32) && near(Physics2d.getGravity().y, 9.81 * 32), "2D physics started, its gravity");
		expect(!Physics2d.setUnitsPerMeter(64), "units a meter refused once started");
		final ground = Actor.create();
		ground.setParent(world);
		ground.setPosition(0, 300, 0);
		expect(ground.addComponent(Component.BODY2D) && ground.hasComponent(Component.BODY2D), "a 2D body");
		final floor:Body2d = ground;
		expect(floor.setType(Body2dType.STATIC) && floor.getType() == Body2dType.STATIC, "static");
		expect(floor.setShape(Body2dShape.BOX, 600, 20) && floor.getShape() == Body2dShape.BOX && near(floor.getSize().x, 600),
			"a box");
		expect(floor.setFriction(0.8) && near(floor.getFriction(), 0.8) && floor.setBounce(0.1) && near(floor.getBounce(), 0.1),
			"friction, bounce");
		expect(floor.setRollingResistance(0.05) && near(floor.getRollingResistance(), 0.05), "rolling resistance");
		expect(floor.setCollisionLayer(4) && floor.getCollisionLayer() == 4 && floor.setCollisionMask(3) && floor.getCollisionMask() == 3, "its layer and mask");
		expect(floor.setOffset(0, 2) && near(floor.getOffset().y, 2), "its offset");
		final rail = Actor.create();
		rail.setParent(world);
		rail.addComponent(Component.BODY2D);
		final railBody:Body2d = rail;
		final out:Array<Float> = [for (_ in 0...6) 0];
		expect(railBody.setType(Body2dType.STATIC) && railBody.setPoints([0, 200, 100, 210, 200, 200])
			&& railBody.setShape(Body2dShape.CHAIN, 0, 0) && railBody.getPoints(out) == 6 && near(out[3], 210), "a chain's points");
		final crate = Actor.create();
		crate.setParent(world);
		crate.setPosition(50, 100, 0);
		crate.addComponent(Component.BODY2D);
		final box:Body2d = crate;
		expect(box.setMass(2) && near(box.getMass(), 2) && box.setDamping(0.1, 0.2) && near(box.getDamping().y, 0.2),
			"mass, damping");
		expect(box.setGravityScale(0.5) && near(box.getGravityScale(), 0.5) && box.setFixedRotation(true) && box.isFixedRotation()
			&& box.setBullet(true) && box.isBullet(), "gravity scale, fixed rotation, a bullet");
		expect(box.setVelocity(1, 0) && near(box.getVelocity().x, 1) && box.setSpin(0.5) && near(box.getSpin(), 0.5)
			&& box.addImpulse(0, -1) && !box.isSleeping(), "moving");
		final walker = Actor.create();
		walker.setParent(world);
		walker.setPosition(-100, 250, 0);
		walker.addComponent(Component.BODY2D);
		final character:Body2d = walker;
		expect(character.setType(Body2dType.CHARACTER) && character.setShape(Body2dShape.CAPSULE, 12, 40), "a 2D character");
		expect(character.setStepHeight(8) && near(character.getStepHeight(), 8) && character.setMaxSlope(0.7)
			&& near(character.getMaxSlope(), 0.7), "its step and slope");
		expect(!character.isGrounded() && character.getGroundNormal().y == 0, "not yet standing");
		// a lamp held to the world by a joint that its own weight breaks, at the first tick
		Behavior.register("Hinge", Hinge.new);
		final lamp = Actor.create();
		lamp.setParent(world);
		lamp.setPosition(200, 50, 0);
		lamp.addComponent(Component.BODY2D);
		lamp.addBehavior("Hinge");
		expect(lamp.addComponent(Component.JOINT2D) && lamp.hasComponent(Component.JOINT2D), "a 2D joint");
		final joint:Joint2d = lamp;
		expect(joint.setType(Joint2dType.REVOLUTE) && joint.getType() == Joint2dType.REVOLUTE, "revolute");
		expect(joint.setTarget(crate) && joint.getTarget() == crate && joint.setTarget(cast 0) && joint.getTarget().isNone(),
			"a target, then the world");
		expect(joint.setAnchor(0, -10) && near(joint.getAnchor().y, -10) && joint.setTargetAnchor(1, 2)
			&& near(joint.getTargetAnchor().y, 2), "its anchors");
		expect(joint.setAxis(0, 1) && near(joint.getAxis().y, 1) && joint.setLength(30) && near(joint.getLength(), 30),
			"axis, length");
		expect(joint.setLimits(-1, 1) && near(joint.getLimits().y, 1) && joint.setLimited(false) && !joint.isLimited(), "limits");
		expect(joint.setMotor(0, 0) && near(joint.getMotor().x, 0) && joint.setSpring(0, 0) && near(joint.getSpring().x, 0),
			"motor, spring");
		expect(joint.setCollideConnected(false) && !joint.isCollideConnected(), "not colliding with its target");
		expect(joint.setBreakForce(0.001) && near(joint.getBreakForce(), 0.001) && !joint.isBroken(), "breakable");
		joint.getAngle();
		joint.getTranslation();
		final found:Array<Actor> = [for (_ in 0...4) cast 0];
		final hits:Array<Float> = [for (_ in 0...20) 0];
		Physics2d.castRay(0, 0, 0, 1, 400, 0x7FFF, found, hits);
		Physics2d.castCircle(0, 0, 5, 0, 1, 400, 0x7FFF, found, hits);
		Physics2d.overlapCircle(0, 300, 10, 0x7FFF, found);
		Physics2d.overlapBox(0, 300, 20, 20, 0x7FFF, found);
	}

	static var target:Texture;
	static var targetRead:TextureRead;
	static var screenRead:TextureRead;

	/** A render target: drawn into with the layer through another camera, then on the screen. **/
	static function renderTarget():Void {
		target = Texture.createTarget(64, 48);
		expect(!target.isNone() && target.getWidth() == 64, "a render target");
		expect(Render.setTargetClearColor(target, Color.get(ColorStock.DARKGRAY))
			&& Render.getTargetClearColor(target) == Color.get(ColorStock.DARKGRAY), "its clear color");
		expect(Render.setTargetMsaaSamples(target, 1) && Render.getTargetMsaaSamples(target) == 1 && !Render.setTargetMsaaSamples(target, 3)
			&& !Render.setTargetMsaaSamples(tiles, 1) && Render.getTargetMsaaSamples(tiles) == 0,
			"its samples set, 3 refused, and a texture's that isn't a target");
		expect(!Render.beginTarget(tiles) && Render.beginTarget(target), "a texture that isn't a target refused, a target begun");
		expect(Render.getWidth() == 64 && Render.getHeight() == 48 && Render.getDpiScale() == 1, "inside it, its size");
		layer3d.drawWith(camera3d);
		Render.endTarget();
		Draw.texture(target, 220, 4, 64, 48, Color.get(ColorStock.WHITE));
		targetRead = target.read();
		screenRead = Render.readScreen();
		tilesRead = tiles.read();
		expect(targetRead.getStatus() == TextureReadStatus.PENDING && tilesRead.getStatus() == TextureReadStatus.PENDING,
			"a target read back, PENDING, and a texture of a file");
	}

	/** Images on the CPU: made in code (each generator), a pixel read and set, their bytes, a
		texture made from one, saved as a PNG, and one loaded from a file (checked once READY). **/
	static function images():Void {
		final red = Color.get(ColorStock.RED), blue = Color.get(ColorStock.BLUE), green = Color.get(ColorStock.GREEN);
		final black = Color.get(ColorStock.BLACK), white = Color.get(ColorStock.WHITE);
		checks = Image.createChecked(8, 4, 2, 2, red, blue);
		expect(!checks.isNone() && Resource.getStatus(checks) == ResourceStatus.READY && (checks : Handle).getKindName() == "gfx.image",
			"an image made in code: READY at once");
		expect(checks.getWidth() == 8 && checks.getHeight() == 4 && checks.getDataSize() == 128 && checks.getData().length == 128,
			"its size, and its bytes");
		expect(checks.getPixel(0, 0) == red && checks.getPixel(2, 0) == blue && checks.getPixel(2, 2) == red, "checks");
		expect(checks.setPixel(1, 1, green) && checks.getPixel(1, 1) == green && !checks.setPixel(8, 0, green)
			&& checks.getPixel(-1, 0) == 0, "a pixel set and read; outside it refused");
		final ramp = Image.createGradientLinear(4, 2, 0, black, white);
		expect(ramp.getPixel(0, 1) == black && ramp.getPixel(3, 0) == white, "a linear gradient's ends");
		final radial = Image.createGradientRadial(5, 5, 0, white, black), square = Image.createGradientSquare(5, 5, 0, white, black);
		expect(radial.getPixel(2, 2) == white && radial.getPixel(0, 0) == black && square.getPixel(2, 2) == white
			&& square.getPixel(4, 2) == black, "radial and square gradients: the middle inner, the edges outer");
		final flat = Image.createColor(2, 2, green);
		expect(flat.getPixel(1, 1) == green, "a color");
		final noise = Image.createWhiteNoise(16, 16, 0.5, 7), perlin = Image.createPerlinNoise(16, 16, 0, 0, 2, 7);
		final cells = Image.createCellular(16, 16, 4, 7);
		expect(noise.getData().compare(Image.createWhiteNoise(16, 16, 0.5, 7).getData()) == 0
			&& perlin.getData().compare(Image.createPerlinNoise(16, 16, 0, 0, 2, 7).getData()) == 0
			&& cells.getData().compare(Image.createCellular(16, 16, 4, 7).getData()) == 0,
			"noise: the same for a seed");
		checksTexture = Texture.createFromImage(checks);
		expect(!checksTexture.isNone() && checksTexture.getWidth() == 8 && !checksTexture.writeImage(checks),
			"a texture from an image; written once in its frame");
		final saved = checks.save("feature-image.png");
		expect(!saved.isNone(), "an image saved as a PNG");
		saved.destroy();
		Fs.remove("feature-image.png").destroy();
		picture = Image.create("textures/tiles.png");
		expect(Resource.getStatus(picture) == ResourceStatus.PENDING && picture.getWidth() == 0, "an image from a file, PENDING");
		for (image in [ramp, radial, square, flat, noise, perlin, cells])
			Resource.release(image);
	}

	/** The read, the frame after: DONE with the target's pixels, or FAILED without a GPU (headless). **/
	static function targetReadBack():Void {
		final status = targetRead.getStatus();
		final done = status == TextureReadStatus.DONE;
		final data = targetRead.getData();
		final width = targetRead.getWidth(), height = targetRead.getHeight(), size = targetRead.getDataSize();
		expect(done || status == TextureReadStatus.FAILED, "read in the next frame");
		expect(done ? width == 64 && height == 48 && size == 64 * 48 * 4 && data.length == size
			: width == 0 && height == 0 && size == 0, "DONE: its pixels, 4 bytes each; FAILED: none");
		expect(targetRead.destroy() && !targetRead.isAlive(), "the read destroyed");
		{ // a file's texture read: DONE where there is a GPU and it was READY in time, and made an image
			final tilesDone = tilesRead.getStatus() == TextureReadStatus.DONE;
			expect(tilesDone || tilesRead.getStatus() == TextureReadStatus.FAILED, "a file's texture read");
			final copy = Image.createFromRead(tilesRead);
			expect(tilesDone ? copy.getWidth() == tilesRead.getWidth() && copy.getDataSize() == tilesRead.getDataSize() : copy.isNone(),
				"an image of the read: its pixels; none of a FAILED read");
			if (tilesDone)
				Resource.release(copy);
			tilesRead.destroy();
		}
		expect(checksTexture.writeImage(checks) && !checksTexture.writeImage(checks),
			"a texture written with an image the frames after it was made; once a frame");
		final screenDone = screenRead.getStatus() == TextureReadStatus.DONE;
		expect(screenDone || screenRead.getStatus() == TextureReadStatus.FAILED, "the screen read as its frame ended");
		final shot = screenRead.save("feature-shot.png");
		expect(screenDone ? !shot.isNone() : shot.isNone(), "a screenshot saved; none from a FAILED read");
		if (screenDone) {
			shot.destroy();
			Fs.remove("feature-shot.png").destroy();
		}
		screenRead.destroy();
	}

	// ---- the frames ----------------------------------------------------------------------

	/** Picking in 3D and 2D, and the pointer over a layer's actors. **/
	static function picking():Void {
		final hit = [for (_ in 0...8) 0.0];
		final cube = Mesh.createCube(1, 1, 1);
		final box:Model = Model.create(cube);
		Resource.release(cube); // the model holds its own
		box.setParent(layer3d);
		box.setPosition(100, 0, 0);
		expect(layer3d.pickRay(100, 0, 10, 0, 0, -1, hit) == (box : Actor) && near(hit[2], 1) && near(hit[6], 0.5)
			&& near(hit[7], 9.5), "a ray picks the nearest model: its normal, point, and distance");
		expect(box.pickRay(100, 0, 10, 0, 0, -1, hit) && near(hit[6], 0.5), "a model tested alone");
		expect(layer3d.pickRay(100, 10, 10, 0, 0, -1, hit) == 0 && hit[7] == 0, "a ray past it: nothing");
		layer3d.pick(320, 180, hit); // the screen's middle: whatever the layer has there
		box.destroy(ActorDestroy.DESTROY_CHILDREN);

		final target = Shape2d.create();
		target.setRectangle(20, 20);
		target.setPosition(600, 300, 0);
		target.setParent(hud);
		expect(hud.pick(605, 307, hit) == (target : Actor) && near(hit[2], 5) && near(hit[3], 7), "a 2D pick, its own point");
		expect(hud.pick(500, 300, hit) == 0, "a 2D miss");
		final pointer:Pointer = (hud : Actor);
		expect(pointer.setInteractive(true) && pointer.isInteractive(), "the HUD under the pointer");
		Pointer.getHovered();
		Pointer.getHeld();
		final over:Pointer = (target : Actor);
		expect(over.getHoverState() != InputState.PRESSED || Pointer.getHovered() == (target : Actor), "its hover state");
		expect(over.getPressState() == InputState.UP && !over.isClicked(), "no press, no click without input");
		expect(pointer.setInteractive(false) && !pointer.isInteractive(), "and taken off");
		// a clip over its top-left corner: the target spans 590 to 610 across and down, the clip 590 to 602
		final clip = Clip2d.create();
		expect(!clip.isNone() && (clip : Actor).getKind() == ActorKind.CLIP2D && near(clip.getSize().x, 0), "a clip, of no size as made");
		expect(clip.setSize(12, -1) && near(clip.getSize().x, 12) && near(clip.getSize().y, 0), "a size below 0 is 0");
		expect(clip.setSize(12, 12) && near(clip.getSize().y, 12), "its size");
		clip.setPosition(590, 290, 0);
		clip.setParent(hud);
		target.setPosition(10, 10, 0);
		target.setParent(clip);
		expect(hud.pick(595, 295, hit) == (target : Actor), "a 2D pick inside a clip");
		expect(hud.pick(605, 307, hit) == 0, "a 2D pick outside the clip, on the actor under it: nothing");
		expect(!(target : Clip2d).setSize(1, 1) && near((target : Clip2d).getSize().x, 0), "a shape isn't a clip");
		clip.destroy(ActorDestroy.DESTROY_CHILDREN);
	}

	static function tick():Void {}

	static function frame():Void {
		frames++;
		Physics3d.drawBodies(Color.get(ColorStock.YELLOW)); // outside a 3D drawing: nothing, but reached
		world.draw();
		Physics2d.drawBodies(world, Color.get(ColorStock.GREEN));
		hud.draw();
		Draw.rectangle(4, 4, 20, 10, Color.get(ColorStock.RED));
		Draw.rectangleLines(4, 20, 20, 10, 1, Color.get(ColorStock.GREEN));
		Draw.rectangleRounded(30, 4, 30, 16, 6, 0, Color.get(ColorStock.RED));
		Draw.rectangleRoundedLines(30, 24, 30, 16, 6, 4, 2, Color.get(ColorStock.GREEN));
		Draw.border(64, 4, 40, 30, 1, 2, 3, 4, 0, 6, 8, 2, Color.get(ColorStock.BLUE));
		Draw.line(0, 0, 30, 30, 2, Color.get(ColorStock.BLUE));
		Draw.circle(50, 50, 5, Color.get(ColorStock.YELLOW));
		Draw.circleLines(70, 50, 5, 1, Color.get(ColorStock.ORANGE));
		Draw.triangle(80, 80, 90, 80, 85, 90, Color.get(ColorStock.PURPLE));
		expect(Draw.polyline([0.0, 100, 20, 110, 40, 100], false, 2, Color.get(ColorStock.WHITE)), "a polyline");
		expect(Draw.spline(SplineKind.CATMULL_ROM, [0.0, 100, 20, 110, 40, 100, 60, 110], 8, 2, Color.get(ColorStock.WHITE)),
			"a spline drawn");
		Draw.textureNineSlice(tiles, 0, 0, 16, 16, 4, 4, 4, 4, 10, 10, 80, 40, Color.get(ColorStock.WHITE));
		Draw.textureTiled(tiles, 0, 0, 16, 16, 10, 60, 50, 20, 1, Color.get(ColorStock.WHITE));
		expect(Draw.texturePolygon(tiles, [0, 0, 10, 0, 0, 10], [0, 0, 1, 0, 0, 1], Color.get(ColorStock.WHITE)), "a textured polygon");
		expect(Draw.setBlendMode(AlphaMode.MULTIPLY) && Draw.getBlendMode() == AlphaMode.MULTIPLY && Draw.setBlendMode(AlphaMode.BLEND),
			"immediate mode's blend mode");
		expect(Render.getDrawCalls() >= 0 && Render.getTriangleCount() >= 0 && Render.getGpuBytes() >= 0, "frame stats");
		expect(!Render.isContextLost() && !Render.isContextRestored(), "the GPU's context neither lost nor given back");
		expect(Draw.polygon([100.0, 100, 120, 100, 110, 115], Color.get(ColorStock.WHITE)), "a polygon drawn");
		Render.pushClip(0, 0, 200, 200);
		Draw.text(font, "feature-test", 4, 120, 14, Color.get(ColorStock.WHITE));
		Draw.text(pixelFont, "pixels", 4, 160, 20, Color.get(ColorStock.WHITE));
		Draw.textAligned(font, "right", 200, 140, 14, Color.get(ColorStock.WHITE), TextHalign.RIGHT, TextValign.MIDDLE);
		Draw.texture(tiles, 140, 4, 32, 32, Color.get(ColorStock.WHITE));
		Draw.textureRegion(tiles, 0, 0, 8, 8, 180, 4, 16, 16, Color.get(ColorStock.WHITE));
		final white = Color.get(ColorStock.WHITE);
		Draw.ring(40, 300, 10, 20, 0, 3, white);
		Draw.arc(90, 300, 15, 0, 3, 2, white);
		Draw.ellipse(140, 300, 20, 10, white);
		Draw.ellipseLines(190, 300, 20, 10, 2, white);
		Draw.rectangleGradient(220, 290, 30, 20, white, white, Color.get(ColorStock.RED), Color.get(ColorStock.RED));
		Draw.circleGradient(280, 300, 12, white, Color.get(ColorStock.BLANK));
		Draw.textureRotated(tiles, 0, 0, 8, 8, 320, 300, 16, 16, 0.5, 0.5, 0.3, white);
		Draw.textureFill(tiles, 350, 290, 32, 8, 0.5, DrawFill.LEFT_TO_RIGHT, white);
		Draw.textureFill(tiles, 390, 290, 16, 16, 0.75, DrawFill.CLOCKWISE, white);
		Render.popClip();
		threeD();
		ui();
		document();
		input();
		replay();
		if (frames == 2) {
			Loop.getFrameDeltaTime();
			Loop.getTickFraction();
			Loop.getFps();
			expect(App.isRunning(), "running");
			expect(!App.enableAutopilot(), "the autopilot enabled only before the run");
			App.isAutopilotEnabled();
			expect(!Debug.isFpsVisible(), "the frame-rate overlay off by default");
			expect(Debug.setFpsStyle(0, 8, 8, 14, Color.LIME) && Debug.getFpsFont().isNone() && Debug.getFpsPosition().x == 8
				&& Debug.getFpsSize() == 14 && Debug.getFpsColor() == Color.LIME, "the overlay's style");
		Debug.setFpsVisible(true);
			expect(Debug.isFpsVisible(), "and shown");
			expect(Debug.getFrameStat(FrameStat.FRAMES) == 0, "frames counted from the first ask");
			Debug.startFrameRecording();
			expect(Debug.isFrameRecording(), "the frames recorded");
			expect(Debug.getFramePartTime(FramePart.APP) == 0, "a frame part's time 0 at the first ask");
		}
		if (frames == 5)
			expect(Debug.getFramePartTime(FramePart.APP) > 0 && Debug.getFramePartTime(FramePart.DRAW) > 0
				&& Debug.getFramePartTime(FramePart.PHYSICS) >= 0 && Debug.getFramePartTime(FramePart.ANIMATION) >= 0
				&& Debug.getFramePartTime(FramePart.SKINNING) >= 0 && Debug.getFramePartTime(cast 99) == 0
				&& Debug.getFrameTicks() >= 0, "the frame parts timed from the frame after the first ask, and its ticks");
		if (frames == 5) {
			var parts = 0.0;
			for (part in [FramePart.PHYSICS, FramePart.ANIMATION, FramePart.SKINNING, FramePart.DRAW, FramePart.APP])
				parts += Debug.getFramePartTime(part);
			expect(parts <= Loop.getFrameCost(), 'the parts within the frame\'s cost, none counted twice ($parts s of ${Loop.getFrameCost()} s)');
		}
		if (frames == 3) {
			picking();
			targetReadBack();
			expect(Loop.getFrameCost() > 0, "a frame's cost, measured");
			Debug.setFpsVisible(false);
			expect(!Debug.isFpsVisible(), "the overlay hidden");
			expect(Debug.getFrameStat(FrameStat.FRAMES) >= 1 && Debug.getFrameStat(FrameStat.TIME_P95) > 0, "the last frames' stats");
			expect(Debug.stopFrameRecording() && Debug.getRecordedFrameStat(FrameStat.FRAMES) == 0
				&& Debug.getRecordedFrameTimes([0.0, 0.0], false) == 0, "a recording stopped before its first frame ended");
		}
		waitOnTasks();
		if (!instantiated && Resource.getStatus(scene) == ResourceStatus.READY) {
			instantiated = true;
			expect(scene.getActorCount() == 4 && scene.getPrefabCount() == 2 && scene.getPrefabName(0) == "rock"
				&& scene.hasPrefab("spark"), "the scene file");
			expect(scene.spawn(world) == 4, "the scene's actors made");
			final spark = scene.findPrefab("spark");
			expect(!spark.isNone() && spark.isAlive() && !spark.spawn(world).isNone(), "a prefab found once, spawned");
			final placed = spark.spawnAt(world, 10, 20, 0, 0.5);
			expect(!placed.isNone() && near(placed.getPosition().x, 10) && near(placed.getRotation().z, 0.5),
				"a prefab spawned at a place, turned");
			expect(!scene.spawnPrefab("spark", world).isNone()
				&& near(scene.spawnPrefab("spark", world, 5, 6, 0, 0).getPosition().y, 6),
				"spawned by name, at its own transform or placed");
			expect(placed.isAlive() && !(0 : Actor).isAlive() && (placed : Handle).isAlive(), "alive");
			Behavior.tag("Spark");
			expect(World.dump().indexOf("wgf-scene 2") == 0, "the world dumped");
		}
		if (!wholeBuilt && Resource.getStatus(whole.getFile()) == ResourceStatus.READY && whole.getLayerCount() > 0) {
			wholeBuilt = true;
			final backdrop:Layer2d = cast whole.getLayer(0);
			expect(whole.getLayerCount() == 2 && !whole.isOpaque() && whole.isPausing() && (whole : Actor).getName() == "pause",
				"the file's scene built: its two layers, its settings, its name");
			expect(!backdrop.getCamera().isNone() && backdrop.getCamera() == backdrop.findActor("view") && !backdrop.findActor("box").isNone(),
				"its first layer's camera and actors");
		}
		if (frames == 1) {
			network();
			echo();
			listen();
		}
		if (frames > 1 && !networkFinished)
			networkFinished = networkDone();
		if (frames > 1 && !echoFinished)
			echoFinished = echoDone();
		if (frames > 1 && !navFound)
			navFound = navmeshDone();
		else if (navFound && !agentsArrived)
			agentsArrived = agentsDone();
		if (frames > 1 && !listenFinished)
			listenFinished = listenDone();
		if (frames >= 30 && instantiated && wholeBuilt && step > 3 && menuDone && networkFinished && echoFinished && listenFinished && agentsArrived && !reported
			&& Resource.getStatus(robot.getMesh()) != ResourceStatus.PENDING
			&& Resource.getStatus(gems) != ResourceStatus.PENDING && Resource.getStatus(island) != ResourceStatus.PENDING
			&& Resource.getStatus(pixelFont) != ResourceStatus.PENDING && Resource.getStatus(picture) != ResourceStatus.PENDING) {
			expect(Resource.getStatus(picture) == ResourceStatus.READY && picture.getWidth() == tiles.getWidth()
				&& picture.getDataSize() == picture.getWidth() * picture.getHeight() * 4, "an image from a file READY, at its size");
			expect(pixelFont.getSize() == 10 && pixelFont.measure("AV", 10).x == 11,
				"a bitmap font READY: its own size, A and V kerned a pixel closer");
			finish();
		}
		if (frames > 600 && !reported) {
			expect(false, 'still waiting at frame 600 (scene ${Resource.getStatus(scene)}, whole scene built $wholeBuilt, storage step $step, network done $networkFinished, http ${http.getStatus()} ${http.getError()}, socket ${socket.getStatus()}, echo $echoed, listeners $served, navmesh found $navFound, agents arrived $agentsArrived)');
			finish();
		}
	}

	static function ui():Void {
		Ui.resetStyle();
		expect(Ui.setStyleColor(UiColor.FOCUS, Color.get(ColorStock.GOLD)) && Ui.getStyleColor(UiColor.FOCUS) == Color.get(ColorStock.GOLD),
			"a style color");
		expect(Ui.setStyleValue(UiValue.GAP, 10) && near(Ui.getStyleValue(UiValue.GAP), 10), "a style value");
		expect(Ui.setStyleFont(font) && Ui.getStyleFont() == font, "the style's font");
		expect(Ui.setStyleTexture(UiColor.BAR, tiles, 2, 2, 2, 2) && Ui.getStyleTexture(UiColor.BAR) == tiles
			&& !Ui.setStyleTexture(UiColor.TEXT, tiles, 0, 0, 0, 0), "a part drawn from art");
		expect(Ui.setSkin(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL, tiles, 0, 0, 16, 16)
			&& Ui.getSkin(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL) == tiles
			&& near(Ui.getSkinSourceRect(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL).z, 16), "a skin, from a texture's region");
		expect(Ui.setSkinBorders(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL, 4, 0, 4, 0)
			&& near(Ui.getSkinBorders(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL).z, 4), "its borders: a bar with caps");
		expect(Ui.setSkinTint(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL, Color.get(ColorStock.GOLD))
			&& Ui.getSkinTint(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL) == Color.get(ColorStock.GOLD), "its tint");
		expect(Ui.setSkinPatch(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL, UiPatch.TILED)
			&& Ui.getSkinPatch(UiWidget.SLIDER, UiPart.HANDLE, UiState.NORMAL) == UiPatch.TILED, "its patches tiled");
		expect(Ui.setTextOffset(UiWidget.BUTTON, UiState.PRESSED, 0, 2) && near(Ui.getTextOffset(UiWidget.BUTTON, UiState.PRESSED).y, 2),
			"a pressed face's text offset");
		expect(Ui.setTextAlign(UiWidget.TILE, UiAlign.START, UiAlign.END) && Ui.getTextAlignX(UiWidget.TILE) == UiAlign.START
			&& Ui.getTextAlignY(UiWidget.TILE) == UiAlign.END && Ui.setTextAlign(UiWidget.TILE, UiAlign.CENTER, UiAlign.CENTER),
			"a tile's text at the bottom left, and centered again");
		expect(Ui.setFill(UiWidget.PROGRESS, UiFill.CLIPPED, UiFrom.RIGHT) && Ui.getFill(UiWidget.PROGRESS) == UiFill.CLIPPED
			&& Ui.getFillFrom(UiWidget.PROGRESS) == UiFrom.RIGHT, "a fill clipped, from the right");
		if (Ui.begin()) {
			Ui.beginPanel("menu");
			Ui.setPadding(10, 10);
			Ui.label("feature-test", 0);
			Ui.beginBox("row", UiDirection.ROW);
			Ui.setWidth(UiSizing.FIT, 0);
			Ui.setHeight(UiSizing.FIT, 0);
			Ui.setGap(4);
			Ui.setAlign(UiAlign.CENTER, UiAlign.CENTER);
			expect(Ui.setStretch(true), "a row stretching its children");
			Ui.setColor(0);
			Ui.button("a", "A");
			Ui.spacer(8);
			Ui.button("b", "B");
			Ui.endBox();
			expect(Ui.progress(0.5), "a progress bar");
			expect(Ui.toggle("toggle", "Toggle", true) && !Ui.checkbox("check", "Check", false), "a toggle and a checkbox, untouched");
			expect(near(Ui.slider("slider", 3, 0, 10), 3), "a slider, untouched");
			expect(Ui.setEnabled(false) && !Ui.isEnabled(), "disabled from here");
			expect(!Ui.iconButton("icon", tiles, "Icon"), "a disabled icon button");
			if (uiIcon == 0)
				uiIcon = tiles.createView(16, 0, 16, 16);
			final region = uiIcon.getRegion();
			expect(uiIcon.getSource() == tiles && uiIcon.getWidth() == 16 && region.x == 16 && region.z == 16
				&& !Ui.iconButton("view icon", uiIcon, "Icon"), "a disabled icon button, its icon a view of a texture");
			expect(!Ui.imageButton("picture", tiles, 0, picture), "a disabled image button, its mask an image");
			Ui.setEnabled(true);
			expect(Ui.beginGroup("group", "Group") && Ui.separator() && Ui.image(tiles, 16, 16) && Ui.custom("room", 20, 10)
				&& Ui.endGroup(), "a group of a separator, an image, and a room of the application's");
			expect(Ui.tabs("tabs", "One\nTwo", 1) == 1 && Ui.choice("choice", "A\nB\nC", 2) == 2 && Ui.combo("combo", "X\nY", 0) == 0,
				"tabs, a choice, and a combo, untouched");
			expect(near(Ui.number("number", 0.5, 0, 1, 0.1), 0.5), "a number, untouched");
			expect(Ui.beginGrid("grid", 2) && !Ui.tile("tile", tiles, "Tile") && !Ui.tile("view tile", uiIcon, "Tile")
				&& Ui.endGrid(), "a grid of a tile, and of one of a view");
			expect(Ui.beginScroll("scroll", 120, 40) && Ui.label("A\nB\nC\nD", 0) && Ui.endScroll(), "a scroll area");
			expect(Ui.list("list", "One\nTwo\nThree", 1, 2) == 1 && !Ui.isActivated(), "a list, untouched, its item not activated");
			expect(Ui.dropdown("dropdown", "Low\nHigh", 1) == 1 && Ui.tooltip("Its quality"), "a dropdown, untouched, and a tooltip");
			if (fieldText == 0)
				fieldText = TextBuffer.createText("typed");
			if (secretText == 0)
				secretText = TextBuffer.createText("");
			expect(!Ui.textField("field", fieldText, "Name", 8) && fieldText.getText() == "typed",
				"a text field, untouched, its buffer's text");
			expect(Ui.setInvalid(true) && Ui.isInvalid() && !Ui.passwordField("secret", secretText, null, 0) && Ui.setInvalid(false)
				&& secretText.getText() == "", "an invalid password field, empty");
			expect(Ui.textView("log", fieldText, 200, 60, true), "a text view");
			Ui.endPanel();
			expect(Ui.beginModal("modal") && Ui.label("Sure?", 0) && !Ui.isModalCancelled() && Ui.endModal(), "a modal");
			expect(Ui.end(), "a UI");
		}
		if (uiTarget == 0)
			uiTarget = Texture.createTarget(96, 64);
		expect(!Ui.setPointer(Math.NaN, 0) && Ui.setPointer(10, 10) && Ui.beginTarget(uiTarget), "a target's own UI, given a pointer");
		Ui.beginBox("placed", UiDirection.COLUMN);
		expect(Ui.setPosition(48, 32, UiAlign.CENTER, UiAlign.CENTER), "a box placed at a point");
		Ui.label("in the world", 0);
		Ui.endBox();
		expect(Ui.end(), "the target's UI");
		expect(Ui.setFocus("a") && Ui.getFocus() == "a", "the focus");
		expect(Ui.setAlpha(0.5) && near(Ui.getAlpha(), 0.5) && !Ui.setAlpha(2) && Ui.setAlpha(1), "the whole UI's alpha");
		expect(near(Ui.getBounds("room").z, 20), "where the room was laid out");
		expect(Ui.setScroll("list", 0, 1000) && Ui.getScroll("list").y > 0 && !Ui.setScroll("nothing", 0, 0),
			"a list scrolled, held to its content");
	}

	static function document():Void {
		Ui.drawDocuments();
		if (menuDone || Resource.getStatus(menu) != ResourceStatus.READY)
			return;
		menuDone = true;
		final play = menu.find("play"), name = menu.find("name"), volume = menu.find("volume"), sound = menu.find("sound");
		final status = menu.find("status");
		expect(!play.isNone() && play.getDocument() == menu && play.getId() == "play" && menu.find("nothing").isNone(),
			"a document's elements, found by id");
		expect(status.setText("<feature>") && status.getText() == "<feature>" && status.setRml("<b>bold</b>")
			&& status.getRml().indexOf("<b>") >= 0, "an element's text and RML");
		expect(status.setAttribute("data-x", "1") && status.getAttribute("data-x") == "1" && status.hasAttribute("data-x")
			&& status.removeAttribute("data-x"), "an attribute");
		expect(status.setClass("hot", true) && status.hasClass("hot"), "a class");
		expect(status.setProperty("color", "#ff0000") && status.getProperty("color") != "", "a property");
		expect(name.setValue("Feature") && name.getValue() == "Feature", "a text field's value");
		expect(volume.setNumber(3) && volume.getNumber() == 3, "a slider's number");
		expect(sound.setChecked(false) && !sound.isChecked(), "a check box");
		expect(name.setEnabled(false) && !name.isEnabled() && name.setEnabled(true), "a form control disabled");
		expect(menu.setFocus(play) && menu.getFocus() == play, "the focus");
		final events:Array<Int> = [for (_ in 0...16) 0];
		menu.getEventCount();
		expect(menu.popEvents(events) % 2 == 0, "events, two ints each");
	}

	// Input recorded and played back: two frames recorded, then a replay holding space for three.
	static function replay():Void {
		switch (frames) {
			case 4:
				expect(Replay.startRecording() && Replay.isRecording(), "input recorded");
			case 6:
				expect(Replay.stopRecording() && !Replay.isRecording() && Replay.getRecordingFrameCount() == 2
					&& StringTools.startsWith(Replay.getRecording(), "wgf-autopilot 1"), "two frames recorded, as an autopilot");
				Replay.clearRecording();
				expect(Replay.getRecording() == "" && Replay.getRecordingFrameCount() == 0, "the recording let go of");
				expect(!Replay.play("not an autopilot"), "a replay that isn't an autopilot refused");
				expect(Replay.play("wgf-autopilot 1\nat 0 key down space\nat 2 end\n") && Replay.getState() == PlayState.PLAYING
					&& Replay.getFrameCount() == 3 && Replay.getFramesPlayed() == 0, "a replay played");
			case 7:
				expect(Keyboard.isDown(KeyboardKey.SPACE) && Replay.getFramesPlayed() == 1 && !Replay.hasRealPress(),
					"the replay's key down, the real input held back");
				expect(Replay.pause() && Replay.getState() == PlayState.PAUSED && Replay.resume(), "a replay paused and resumed");
			case 10:
				expect(Replay.getState() == PlayState.COMPLETE && Replay.getFramesPlayed() == 3 && !Keyboard.isDown(KeyboardKey.SPACE),
					"the replay complete, its key let go of");
				expect(Replay.stop() && Replay.getState() == PlayState.STOPPED, "the replay stopped");
			default:
		}
	}

	static function input():Void {
		Input.getChars();
		Keyboard.getState(KeyboardKey.SPACE);
		Keyboard.isDown(KeyboardKey.SPACE);
		Keyboard.isPressed(KeyboardKey.SPACE);
		Keyboard.isReleased(KeyboardKey.SPACE);
		Keyboard.isRepeated(KeyboardKey.SPACE);
		Keyboard.getLastPressed();
		expect(Gamepad.getLastPressed(0) == GamepadButton.NONE, "no pad button pressed");
		Touch.isTapped();
		Touch.isDoubleTapped();
		Touch.getTapPosition();
		Touch.getSwipe();
		Touch.isHolding();
		expect(Mouse.setCursor(MouseCursor.HAND) && Mouse.getCursor() == MouseCursor.HAND && Mouse.setCursor(MouseCursor.DEFAULT),
			"the cursor's shape");
		expect(Input.setClipboard("wgf") && Input.getClipboard() != null, "the clipboard");
		expect(!Window.openUrl(""), "an empty URL refused (a real one would open a browser)");
		Window.hasTouch();
		Window.hasFinePointer();
		Window.getOs();
		Window.isWeb();
		Mouse.getPosition();
		Mouse.isOverWindow();
		Mouse.getDelta();
		Mouse.getWheel();
		Mouse.getButtonState(MouseButton.LEFT);
		Mouse.isDown(MouseButton.LEFT);
		Mouse.isPressed(MouseButton.LEFT);
		Mouse.isReleased(MouseButton.LEFT);
		Touch.getCount();
		Touch.getId(0);
		Touch.getState(0);
		Touch.getPosition(0);
		Touch.getDelta(0);
		Touch.isGesture();
		Touch.getGestureCenter();
		Touch.getGesturePan();
		Touch.getGestureScale();
		Touch.getGestureRotation();
		Gamepad.isConnected(0);
		Gamepad.getName(0);
		Gamepad.getButtonState(0, GamepadButton.SOUTH);
		Gamepad.isDown(0, GamepadButton.SOUTH);
		Gamepad.isPressed(0, GamepadButton.SOUTH);
		Gamepad.isReleased(0, GamepadButton.SOUTH);
		Gamepad.getStick(0, GamepadStick.LEFT);
		Gamepad.getTrigger(0, GamepadTrigger.LEFT);
		expect(!Gamepad.canRumble(0) && !Gamepad.rumble(0, 1, 1, 0.5) && !Gamepad.isRumbling(0) && !Gamepad.stopRumble(0),
			"no pad: no rumble");
		expect(Gamepad.addMappings("# a pad of no one's\n05000000111100002222000000000000,Nobody's Pad,a:b1,b:b0,leftx:a0,") == 1,
			"a pad's mapping, SDL's line");
		Gamepad.getGuid(0);
		Gamepad.isMapped(0);
		expect(Window.getSafeInsetTop() >= 0 && Window.getSafeInsetRight() >= 0 && Window.getSafeInsetBottom() >= 0
			&& Window.getSafeInsetLeft() >= 0, "the safe area's insets");
		expect(Window.getOrientation() == (Window.getSize().y > Window.getSize().x ? WindowOrientation.PORTRAIT : WindowOrientation.LANDSCAPE),
			"the orientation is the window's shape");
		Window.canLockOrientation();
		Window.requestOrientation(WindowOrientation.ANY); // natively refused; a page lets go of what it never held
		expect(Window.getOrientationLock() == WindowOrientation.ANY, "no orientation locked");
	}

	/** The storage's tasks, a step at a time: each step's done before the next is asked. **/
	static var step = 0;

	static function waitOnTasks():Void {
		if (step > 3)
			return;
		for (task in tasks)
			if (task.getStatus() == FsTaskStatus.PENDING)
				return;
		for (task in tasks) {
			final status = task.getStatus();
			switch step {
				case 0: // mkdir, write
					expect(status == FsTaskStatus.DONE, 'made and written: ${task.getPath()}');
				case 1: // read, exists
					expect(status == FsTaskStatus.DONE, 'read and found: ${task.getPath()}');
					if (task.getDataSize() > 0)
						expect(task.getText() == "feature" && task.getData().length == 7, "read back");
				default: // remove, then rmdir
					expect(status == FsTaskStatus.DONE, 'removed: ${task.getPath()}');
			}
			task.destroy();
		}
		tasks = switch step++ {
			case 0: [Fs.read("feature/a.txt"), Fs.exists("feature/a.txt")];
			case 1: [Fs.remove("feature/a.txt")];
			case 2: [Fs.rmdir("feature")];
			default: [];
		}
	}

	/** A behavior isn't ticked while its actor is disabled, and is again once it is enabled. **/
	static function sleeping():Void {
		if (frames == 3) {
			Behavior.register("Sleeper", Sleeper.new);
			Sleeper.subject = Actor.create();
			Sleeper.subject.addBehavior("Sleeper");
			Sleeper.subject.setEnabled(false);
		} else if (frames == 12) {
			expect(Sleeper.ticks == 0 && Sleeper.drawn == 0, 'a disabled actor\'s behavior not ticked (${Sleeper.ticks}, ${Sleeper.drawn})');
			Sleeper.subject.setEnabled(true);
		} else if (frames == 24) {
			expect(Sleeper.ticks > 0 && Sleeper.drawn > 0, "and ticked once enabled");
			Sleeper.subject.destroy(ActorDestroy.DESTROY_CHILDREN);
		}
	}

	/** A skinned glTF file's animations, played on its root, once it has loaded. **/
	static function skinning():Void {
		expect(Resource.getStatus(robot.getMesh()) == ResourceStatus.READY && robot.getAnimationCount() == 14,
			"a skinned file loaded: its 14 animations");
		final dance = robot.findAnimation("Robot_Dance"), wave = robot.findAnimation("Robot_Wave");
		expect(dance >= 0 && robot.getAnimationName(dance) == "Robot_Dance" && robot.findAnimation("nope") == -1,
			"animations found by name");
		expect(near(robot.getAnimationDuration(dance), 3.3333333), "an animation's length");
		expect(robot.playAnimation(dance, 0, false) && robot.getAnimation() == dance && robot.getAnimationWeight() == 1 && !robot.isAnimationLoop(),
			"played once, cut to");
		expect(robot.setAnimationTime(1.5) && near(robot.getAnimationTime(), 1.5), "its time set");
		expect(robot.setAnimationTimeScale(0.5) && robot.getAnimationTimeScale() == 0.5, "its time scale");
		expect(robot.setAnimationLoop(true) && robot.isAnimationLoop() && robot.setAnimationLoop(false) && !robot.isAnimationLoop(), "looping, changed for what plays");
		expect(robot.playAnimation(wave, 0.25, true) && robot.getAnimationWeight() == 0 && robot.isAnimationLoop(), "crossfaded into another, looping");
		expect(robot.setLayerTimeScale(0, 1.5) && near(robot.getLayerTimeScale(0), 1.5) && !robot.setLayerTimeScale(0, -1)
			&& near(robot.getLayerTimeScale(0), 1.5), "a layer's time scale, one below 0 refused");
		expect(robot.playLayerAnimation(0, dance, "Torso", 0, true) && robot.getLayerAnimation(0) == dance
			&& robot.getLayerState(0) == PlayState.PLAYING && robot.getLayerWeight(0) == 1 && near(robot.getLayerTimeScale(0), 1.5)
			&& robot.setLayerTime(0, 1) && near(robot.getLayerTime(0), 1) && robot.setLayerTimeScale(0, 1) && robot.stopLayerAnimation(0, 0),
			"a layer from the torso up, its time scale kept, its time set, and stopped");
		{
			// root motion, from the clips' file alone: these clips stay in place
			final file = robot.getMesh(), clip = file.findAnimation("Robot_Dance");
			expect(clip == dance && file.findAnimation("nope") == -1 && near(file.getAnimationDuration(clip), 3.3333333), "a clip found in its file");
			final root = file.getRootNode();
			expect(root != "" && !file.setRootNode("nope") && file.getRootNode() == root && file.setRootNode(root), 'its root ($root)');
			final gone = file.getRootMotion(clip, 0);
			expect(gone.x == 0 && gone.y == 0 && gone.z == 0 && file.getRootTurn(clip, 0) == 0, "no travel or turn at a clip's start");
			final far = file.getRootMotion(clip, 100), end = file.getRootMotion(clip, 3.3333333);
			expect(near(far.x, end.x) && near(far.z, end.z), "a time past its end is its end");
			expect(!robot.isRootMotionHeld() && robot.setRootMotionHeld(true) && robot.isRootMotionHeld() && robot.setRootMotionHeld(false), "its root held");
			expect(robot.setMaskTint(Color.make(10, 200, 30, 255)) && robot.getMaskTint() == Color.make(10, 200, 30, 255)
				&& robot.setMaskTint(Color.make(255, 255, 255, 255)), "a tint for the masked part");
		}
		{
			final twin:Model = Model.create(robot.getMesh());
			expect(twin.syncAnimation(robot) && twin.getAnimation() == robot.getAnimation(), "a model synced to another");
			expect(!robot.findNode("Hand.R").isNone() && robot.findNode("nope").isNone(), "a socket found by name");
			(twin : Actor).destroy(ActorDestroy.DESTROY_CHILDREN);
		}
		expect(robot.pauseAnimation() && robot.getAnimationState() == PlayState.PAUSED && robot.resumeAnimation()
			&& robot.stopAnimation() && robot.getAnimationState() == PlayState.STOPPED, "paused, resumed, stopped");
		expect(robot.setAnimations(robot.getMesh()) && robot.getAnimations() == robot.getMesh() && robot.getAnimationCount() == 14
			&& robot.setAnimations(cast 0), "clips from a file by its nodes' names, and its own again");
		{
			// a blend space: clips by name at points, played on the base and blended by a position
			final space = BlendSpace.create();
			expect(!space.isNone() && space.getCount() == 0 && (space : Handle).getKindName() == "gfx.blend_space", "a blend space, empty");
			expect(space.add("Robot_Dance", 0, 1) && space.add("Robot_Wave", 0, -1) && space.add("nope", 1, 0)
				&& !space.add("", 0, 0) && !space.add("Robot_Dance", Math.NaN, 0) && space.getCount() == 3,
				"its points, a clip's name each (a name the file doesn't have left out as it plays)");
			final point = space.getPoint(1);
			expect(space.getAnimation(1) == "Robot_Wave" && point.x == 0 && point.y == -1, "a point read back");
			expect(space.getOffset(1) == 0 && space.setOffset(1, 0.5) && near(space.getOffset(1), 0.5) && space.setOffset(1, -0.25)
				&& near(space.getOffset(1), 0.75) && !space.setOffset(7, 0.5) && !space.setOffset(1, Math.NaN) && space.getOffset(7) == 0,
				"a point's phase offset, wrapped into [0, 1) (a point that isn't one, and NaN, refused)");
			expect(robot.playBlendSpace(space, 0) && robot.getBlendSpace() == space && robot.setBlendPosition(0, 0.5)
				&& robot.getBlendPosition().y == 0.5 && !robot.playBlendSpace(cast 0, 0), "played on the model, its position set");
			final twin:Model = Model.create(robot.getMesh());
			expect(twin.syncAnimation(robot) && twin.getBlendSpace() == space && twin.getBlendPosition().y == 0.5,
				"a model synced to it blends as one");
			(twin : Actor).destroy(ActorDestroy.DESTROY_CHILDREN);
			expect(robot.stopAnimation(), "stopped");
			Resource.release(space);
			// an event: a name at a time in a clip, passed to a model playing it
			final mesh = robot.getMesh(), dance = robot.findAnimation("Robot_Dance");
			expect(mesh.addAnimationEvent(dance, 0.5, "step") && mesh.addAnimationEvent(dance, 0.5, "step") && mesh.addAnimationEvent(dance, 0.5, "clap"),
				"events at a clip's time (one added again is the one there)");
			expect(!mesh.addAnimationEvent(dance, 99, "step") && !mesh.addAnimationEvent(dance, 0.5, "") && !mesh.addAnimationEvent(-1, 0.5, "step"),
				"an event outside the clip, without a name, and of no clip refused");
			expect(robot.popAnimationEvent() == "", "no event of a clip that hasn't played");
			expect(mesh.removeAnimationEvents(dance, "step") && mesh.removeAnimationEvents(dance, "") && !mesh.removeAnimationEvents(-1, "step"),
				"the events of a name removed, then the rest (of no clip refused)");
		}
	}

	static function finish():Void {
		reported = true;
		expect(Rock.made == 3, 'the scene\'s rocks given their behaviors (${Rock.made})');
		expect(Hinge.broken == 1 && Hinge.heldToWorld, 'a 2D joint broken, its behavior told (${Hinge.broken})');
		expect(Title.entered == 1 && Title.exited == 1, 'a scene\'s behavior told it came and went (${Title.entered}, ${Title.exited})');
		expect(!tiles.isNone() && tiles.getWidth() > 0 && tiles.getHeight() > 0, "a texture loaded");
		expect(Resource.getPath(tiles) == "textures/tiles.png" && Resource.getStatus(tiles) == ResourceStatus.READY, "a resource");
		expect((tiles : Handle).getKindName() == "gfx.texture", "its kind");
		expect(Resource.getStatus(car.getMesh()) == ResourceStatus.READY && !car.find("toy_car/body/wheel_fl").isNone(),
			"a glTF file loaded, its nodes under its model");
		skinning();
		tilemap();
		{ // the atlas, loaded
			expect(Resource.getStatus(gems) == ResourceStatus.READY && gems.getFrameCount() == 4
				&& gems.getFrameName(0) == "gem_1.png" && gems.findFrame("gem_3.png") == 2, "an atlas read: its frames by name");
			expect(gems.getClipCount() == 1 && gems.getClipName(0) == "gem" && gems.findClip("gem") == 0,
				"its numbered run, a clip");
			expect(gems.addClipEvent("gem", 0, "shine") && gems.addClipEvent("gem", 0, "ring") && gems.addClipEvent("gem", 0, "shine")
				&& gems.addClipEvent("gem", 0, "gone") && gems.removeClipEvent("gem", 0, "gone"), "events on its first frame (one added again is the one there)");
			expect(!gems.addClipEvent("gem", 99, "shine") && !gems.addClipEvent("gem", 0, "") && !gems.addClipEvent("none", 0, "shine"),
				"an event outside the clip, without a name, and of no clip refused");
			final gem = Sprite.create(cast 0);
			expect(gem.setSheet(gems) && gem.popClipEvent() == "" && gem.playClip("gem", true), "a sprite plays it, without an event before");
			expect(gem.popClipEvent() == "shine" && gem.popClipEvent() == "ring" && gem.popClipEvent() == "", "played: its first frame's events, in order");
			expect(gems.removeClipEvents("gem") && !gems.removeClipEvents("none") && gem.playClip("gem", true) && gem.popClipEvent() == "",
				"its events removed (of no clip refused)");
			expect(gem.setClipFacing("left") && gem.getClipFacing() == "left" && gem.getClip() == "gem", "a facing it doesn't have a clip for");
			gem.destroy(ActorDestroy.DESTROY_CHILDREN);
			Resource.release(gems);
		}
		expect(music.getDuration() >= 0 && click.getDuration() > 0, "the sounds' lengths");
		ensure.getStatus();
		ensure.getPath();
		ensure.getProgress();
		ensure.destroy();
		group.destroy();
		ping.getStatus();
		ping.getMilliseconds();
		ping.destroy();
		voice.stop();
		voice.destroy();
		World.clear();
		expect(Actor.getCount() == 0, "the world cleared");
		expect(Resource.release(scene) && Resource.release(music), "resources released");
		// the run ends after this frame, which finishes first: the verdict is still given
		App.canQuit();
		App.quit();
		final verdict = failures == 0 ? "PASS" : 'FAIL ($failures)';
		#if wgf_reach
		final missing = wgf.impl.Reach.missing();
		if (missing.length > 0)
			Log.message(LogLevel.ERROR, 'feature test: ${missing.length} call(s) never reached: ${missing.join(", ")}');
		final reach = missing.length == 0;
		#else
		final reach = true;
		#end
		Log.message(failures == 0 && reach ? LogLevel.INFO : LogLevel.ERROR,
			'feature test: ${failures == 0 && reach ? "PASS" : verdict + (reach ? "" : ", calls unreached")}');
	}

	static function tilemap():Void {
		expect(Resource.getStatus(island) == ResourceStatus.READY && island.getColumns() == 24 && island.getRows() == 16
			&& island.getTileWidth() == 16 && island.getTileHeight() == 16 && island.getBackgroundColor() == 0x18202cff,
			"a Tiled map read: its size, tile size, background");
		expect(island.getLayerCount() == 5 && island.getLayerName(0) == "ground" && island.findLayer("props") == 2
			&& island.getLayerKind(3) == TilemapLayerKind.OBJECTS && island.getLayerKind(4) == TilemapLayerKind.IMAGE
			&& !island.getLayerTexture(4).isNone() && island.getLayerTexture(0).isNone(), "its layers, an image layer's image");
		expect(island.getTilesetCount() == 3 && island.getTilesetName(0) == "tiles" && island.getTilesetFirstGid(1) == 9
			&& island.getTilesetTileCount(0) == 8 && !island.getTilesetTexture(1).isNone(), "its tilesets");
		expect(island.getOrientation() == TilemapOrientation.ORTHOGONAL && !island.isInfinite() && island.getOriginColumn() == 0
			&& island.getOriginRow() == 0 && island.getPixelWidth() == 384 && island.getPixelHeight() == 256
			&& island.getCellMiddle(1, 1).x == 24 && island.getColumnAt(40, 40) == 2 && island.getRowAt(40, 40) == 2,
			"its grid: orthogonal, finite, its size in pixels, cells and points");
		expect(island.getTerrainsetCount() == 1 && island.getTerrainsetName(0) == "trail"
			&& island.getTerrainsetKind(0) == TilemapTerrainKind.CORNER && island.getTerrainsetTileset(0) == 2
			&& island.findTerrainset("trail") == 0 && island.getTerrainCount(0) == 1 && island.getTerrainName(0, 1) == "dirt"
			&& island.findTerrain(0, "dirt") == 1 && island.getTileTerrain(0, 13 + 15, 1) == 1, "its terrain set");
		var hero = 0;
		while (hero < island.getObjectCount(3) && island.getObjectName(3, hero) != "hero")
			hero++;
		expect(island.getObjectClass(3, hero) == "hero" && island.getObjectShape(3, hero) == TilemapShape.POINT
			&& island.getObjectId(3, hero) == hero + 1 && near(island.getObjectPosition(3, hero).x, 72)
			&& island.getObjectSize(3, hero).x == 0 && island.getObjectRotation(3, hero) == 0 && island.isObjectVisible(3, hero)
			&& island.getObjectTile(3, hero) == 0 && island.getObjectPointCount(3, hero) == 0
			&& island.getObjectPoints(3, hero, [0.0, 0]) == 0 && near(island.getObjectMiddle(3, hero).y, 152),
			"an object: its name, class, shape, place");
		expect(island.getObjectTile(3, 20) == 8 && island.getObjectTileFlips(3, 20) == TilemapFlip.X
			&& near(island.getObjectMiddle(3, 20).x, 48) && near(island.getObjectMiddle(3, 20).y, 56),
			"a tile object: its tile, flips, and middle");
		expect(island.getPropertyCount(-1, -1) == 1 && island.getPropertyName(-1, -1, 0) == "title"
			&& island.getProperty(-1, -1, "title") == "Coin island"
			&& island.getPropertyType(3, hero, "speed") == TilemapPropertyType.FLOAT
			&& near(island.getPropertyNumber(3, hero, "speed"), 40), "the map's and an object's properties");
		expect(island.getTileClass(8) == "rock" && island.getTilePropertyCount(8) == 1 && island.getTilePropertyName(8, 0) == "solid"
			&& island.getTilePropertyType(8, "solid") == TilemapPropertyType.BOOL && island.getTileProperty(8, "solid") == "true"
			&& island.getTilePropertyNumber(8, "solid") == 1, "a tile's class and properties");
		final root = island.spawn(world);
		final ground:TilemapLayer = root.find("ground");
		final props:TilemapLayer = root.find("props");
		final things:TilemapLayer = root.find("things");
		final trail:TilemapLayer = root.find("trail");
		expect(!root.isNone() && root.getChildCount() == 5 && ground.getMap() == island && props.getLayerIndex() == 2
			&& (ground : Actor).getKind() == ActorKind.TILEMAP_LAYER, "placed: a layer actor each");
		expect(!things.getObjectActor(20).isNone() && things.getObjectActor(0).isNone(), "a tile object drawn as its tile");
		expect(trail.paintTerrain(5, 5, 0, 1) && trail.getCell(5, 5) == 13 + 15 && trail.getCell(4, 4) == 13 + 4
			&& trail.getCellMiddle(5, 5).x == 88, "terrain painted, the cells around fitted");
		expect(ground.getCell(0, 0) == 1 && props.getCell(21, 9) == 8 && props.getCellFlips(21, 9) == TilemapFlip.X
			&& ground.setCell(0, 0, 2, TilemapFlip.NONE) && ground.getCell(0, 0) == 2, "a cell read and set");
		final cells = [for (_ in 0...24 * 16) 0];
		expect(ground.getCells(cells) == 24 * 16 && cells[0] == 2 && ground.setCells(cells), "every cell, in bulk");
		expect(ground.getColumnAt(40, 0) == 2 && ground.getRowAt(0, 40) == 2, "a cell from a point");
		final walls:Arcade2d = (things : Actor);
		expect(walls.setGridFromLayer(props) && walls.getGridCell(21, 9) == 1 && walls.getGridCell(4, 9) == 0,
			"a layer's cells a 2D body's solid grid");
		expect(scene.spawnObjects(things) == 0, "the field's scene doesn't have a prefab of the map's classes");
		root.destroy(ActorDestroy.DESTROY_CHILDREN);
		Resource.release(island);
	}

	static function shutdown():Void {
		#if js
		js.Syntax.code("if (typeof process !== 'undefined') process.exitCode = {0}", reported && failures == 0 ? 0 : 1);
		#end
	}
}
