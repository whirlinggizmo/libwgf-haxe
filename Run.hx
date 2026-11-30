import tools.Api.ToolError;
import tools.Tool;

/**
	libwgf-haxe's tools, as `haxelib run libwgf <command>`:

	    init <dir> --wgf-home <libwgf>/out   a new project: build.web.hxml (the web), build.native.hxml (the desktop), src/Main.hx
	    gen [--wgf <variant>] [--check]      the binding's generated files, from the pinned libwgf-api.json
	    check --wgf-home <libwgf>/out        the binding's check: its test and the feature test, on node and hxcpp

	`haxelib run libwgf <command> --help` says more. From a checkout, `haxe --run Run <command> ...`
	is the same. They run on Haxe's interpreter: nothing to install but Haxe.
**/
class Run {
	static function main() {
		final args = Sys.args();
		// haxelib runs this from the library's folder, and gives the user's folder last
		if (Sys.getEnv('HAXELIB_RUN') == '1' && args.length > 0)
			Tool.userDir = args.pop();
		final command = args.shift();
		Sys.exit(Tool.guard(() -> switch command {
			case 'init': tools.Init.run(args);
			case 'gen': tools.Gen.run(args);
			case 'check': tools.Check.run(args);
			case null | '-h' | '--help' | 'help':
				Sys.println('haxelib run libwgf (init|gen|check) ...: `haxelib run libwgf <command> --help` for each');
				0;
			case other: throw new ToolError('libwgf: no command $other (init, gen, check)');
		}));
	}
}
