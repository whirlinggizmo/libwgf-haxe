import tools.Api.ToolError;
import tools.Tool;

/**
	libwgf-haxe's tools, as `haxelib run libwgf <command>`:

	    init <dir>              a new project: build.web.hxml (the web), build.native.hxml (the desktop), src/Main.hx
	    gen [--pin] [--check]   the binding's generated files, from the pinned libwgf-api.json
	    check                   the binding's check: its tests, examples, and games, on node and hxcpp
	    watch SELECTOR KEY...   the project here run headless, and values over its frames summed up
	    inspect SELECTOR        the project here run headless, and the actors at a frame shown

	gen --pin and check use the libwgf WGF_HOME names: an unpacked release of libwgf, or a
	libwgf checkout's dist/.

	`haxelib run libwgf <command> --help` says more. From a checkout, `haxe --run Run <command> ...`
	is the same. They run on Haxe's interpreter: they don't require anything installed but Haxe.
**/
class Run {
	static function main() {
		final args = Sys.args();
		// haxelib runs this from the library's folder, and passes the user's folder last
		if (Sys.getEnv('HAXELIB_RUN') == '1' && args.length > 0)
			Tool.userDir = args.pop();
		final command = args.shift();
		Sys.exit(Tool.guard(() -> switch command {
			case 'init': tools.Init.run(args);
			case 'gen': tools.Gen.run(args);
			case 'check': tools.Check.run(args);
			case 'watch': tools.Watch.run(args, false);
			case 'inspect': tools.Watch.run(args, true);
			case null | '-h' | '--help' | 'help':
				Sys.println('haxelib run libwgf (init|gen|check|watch|inspect) ...: `haxelib run libwgf <command> --help` for each');
				0;
			case other: throw new ToolError('libwgf: no command $other (init, gen, check, watch, inspect)');
		}));
	}
}
