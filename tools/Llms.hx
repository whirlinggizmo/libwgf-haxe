package tools;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import tools.Api.Fn;
import tools.Api.ToolError;
import tools.Mapping;

using StringTools;

/**
	The binding's index for agents, llms.txt at the haxelib's root (llmstxt.org), written by gen
	with the binding's other generated files.

	It is libwgf's own index (its tools/llms.py) in the binding's names: a line a type, grouped
	by what a game does with it, under a handful of worked lines. The groups, each header's
	place and purpose, and the worked lines are libwgf's, read from libwgf-api.json (`index`,
	and each header's `group` and `purpose`). Four things are the binding's own:

	- Every link is a file of the haxelib, relative to its root: a lookup is a local read.
	- "Start here" sends an agent to the signature lists first (docs/sig, tools/Sigs.hx), then
	  shows the template's application (template/src/Main.hx), which the check builds and
	  flies, so the skeleton shown is one that works.
	- "What Haxe changes" states what the C names don't: tools/llms.head.md, written by hand.
	- A worked line names the binding's example of the name libwgf gives the line's (its
	  `example`), or else the one of the binding's examples and games that makes the most of
	  its calls, found by searching them. Where none does, an example isn't linked: never
	  libwgf's own, which would send the binding's user to another repository.

	A type's line states its purpose alone, not its members: the file is loaded whole by an
	agent, a member is one local read away, and a wrong member is a compile error.
**/
class Llms {
	/** What the binding adds to a worked line of libwgf's, by the line's first call: its own command for it. **/
	static final NOTES = [
		'wgf_probe_set_value' => 'In Haxe, a build with `-D wgf_autopilot` flies the file `LIBWGF_AUTOPILOT` names ("Start here")'
	];

	/** libwgf's guides to its file formats, copied from WGF_HOME's docs/ by `gen --pin` (GUIDES_DIR here). **/
	public static final GUIDES = [
		{file: 'scene-files.md', what: 'Scene files: the format, every kind and component with its keys, prefabs, and a whole scene as a file.'},
		{file: 'autopilot-files.md', what: 'Autopilot files: the format, every input and expectation, and how a run is judged.'}
	];

	public static inline final GUIDES_DIR = 'docs/libwgf';

	/** The types written by hand: each one's group, by a header in it, and its purpose. **/
	static final OWN:Array<{name:String, beside:String, purpose:String}> = [
		{
			name: 'Runtime',
			beside: 'wgf_app.h',
			purpose: 'Running an application: `Runtime.run(init, tick, frame, shutdown)`, the one call that accepts callbacks.'
		},
		{
			name: 'Behavior',
			beside: 'wgf_behavior.h',
			purpose: 'A behavior: the game\'s code on an actor, a class extending this, registered by its name.'
		},
		{name: 'Vec2', beside: 'wgf_vec2.h', purpose: '2 floats: what a getter of a 2D vector returns.'},
		{name: 'Vec3', beside: 'wgf_vec3.h', purpose: '3 floats: what a getter of a 3D vector returns.'},
		{name: 'Vec4', beside: 'wgf_vec4.h', purpose: '4 floats: what a getter of a rectangle, a color\'s parts, or a quaternion returns.'},
		{name: 'Quat', beside: 'wgf_quat.h', purpose: 'Rotations: made from angles, an axis, or directions, multiplied, blended, and turned back into an actor\'s angles.'}
	];

	static final VERBS = ['Returns', 'Sets', 'Gets', 'Shows', 'Creates', 'Adds', 'Marks', 'Draws', 'Reads', 'Writes'];

	/** A doc's first sentence, on one line, cut at a colon or a comma past `most` characters. **/
	static function firstSentence(text:String, most = 180):String {
		var flat = ~/\s+/g.split(text.trim()).join(' ');
		var at = flat.indexOf(': a handle of kind');
		if (at > 0)
			flat = flat.substr(0, at) + '.';
		at = flat.indexOf('. ');
		if (at > 0)
			flat = flat.substr(0, at + 1);
		for (mark in [': ', ', ', ' ']) {
			if (flat.length <= most)
				break;
			at = flat.indexOf(mark, 60);
			if (at > 0 && at < most)
				flat = flat.substr(0, at) + '...';
		}
		return flat;
	}

	/** Whether a first sentence doesn't state what a thing is for: empty, what kind of handle it is, or what one call does. **/
	static function thin(line:String):Bool
		return line == '' || line.endsWith(' is an object.') || line.endsWith(' is a resource.') || line.endsWith(', a resource.')
			|| line.indexOf('a handle of kind') >= 0 || VERBS.contains(line.split(' ')[0]);

	static function stemOf(header:String):String {
		final stem = Path.withoutExtension(Path.withoutDirectory(header)).substr(4);
		return stem == '' ? 'wgf' : stem;
	}

	/** A sentence that ends with its period, so another may follow it. **/
	static function ended(line:String):String
		return line.endsWith('.') || line.endsWith('...') ? line : line + '.';

	/** The index's text, for the API `api` in the checkout `root`. **/
	public static function text(api:Api, root:String):String {
		final b = new Mapping(api);
		final overOf = [for (o in b.over()) o.haxe => o.kind];
		final classDocs = b.classDocs();
		// each header's comments that may state what it is for: its overview, its first enum's, its first call's
		final leads = new Map<String, Array<String>>();
		function lead(header:String, text:String)
			if (text != '') {
				if (!leads.exists(header))
					leads[header] = [];
				leads[header].push(firstSentence(text));
			}
		for (h in api.headers)
			lead(h, api.overviews.exists(h) ? api.overviews[h] : '');
		final seen = new Map<String, Bool>();
		for (e in api.enums)
			if (e.doc != '' && !seen.exists(e.header + ' enum')) {
				seen[e.header + ' enum'] = true;
				lead(e.header, e.doc);
			}
		for (f in api.functions)
			if (f.doc != '' && !seen.exists(f.header + ' call')) {
				seen[f.header + ' call'] = true;
				lead(f.header, f.doc);
			}
		// what a type is for, as libwgf's index finds it (its purpose())
		function purpose(typed:String, doc:String, header:String):String {
			final stem = stemOf(header), mine = leads.exists(header) ? leads[header] : [];
			// the type its header is named for: what the header is for, as libwgf states it
			final named = Mapping.TYPE_NAMES.exists(stem) ? Mapping.TYPE_NAMES[stem] : Mapping.pascal(stem);
			if (typed == named && api.purposes.exists(header) && api.purposes[header] != '')
				return api.purposes[header];
			final line = firstSentence(doc);
			if (!thin(line))
				return line;
			final lower = typed.toLowerCase();
			final words = [lower, lower.endsWith('y') ? lower.substr(0, lower.length - 1) : lower, stem.replace('_', '')];
			var longest = 0;
			for (w in words)
				if (w.length > longest)
					longest = w.length;
			for (l in mine) {
				final head = l.substr(0, longest + 30).toLowerCase().replace(' ', '');
				if (!thin(l) && Lambda.exists(words, w -> head.indexOf(w) >= 0))
					return l;
			}
			if (lower == stem.replace('_', '')) {
				for (l in mine)
					if (!thin(l))
						return l;
			}
			return '';
		}
		// each type: its header (its first call's), its members, and where each C call went
		final headerOf = new Map<String, String>();
		final members = new Map<String, Array<String>>();
		final placed = new Map<String, {haxe:String, member:String, instance:Bool}>();
		final types = new Map<String, Array<String>>(); // a group's types
		function into(group:String, typed:String) {
			if (!types.exists(group))
				types[group] = [];
			types[group].push(typed);
		}
		function groupOf(header:String):String {
			if (!api.groups.exists(header))
				throw new ToolError('llms: libwgf-api.json doesn\'t state a group for $header');
			return api.groups[header];
		}
		for (f in b.functions) {
			if (Mapping.SKIPPED.exists(f.name))
				continue;
			final p = b.place(f);
			final kind = overOf[p.haxe];
			final instance = p.instance || (kind != null && f.params.length > 0 && b.kinds[f.params[0].type] == kind);
			if (!members.exists(p.haxe)) {
				members[p.haxe] = [];
				headerOf[p.haxe] = f.header;
				into(groupOf(f.header), p.haxe);
			}
			members[p.haxe].push(p.member);
			placed[f.name] = {haxe: p.haxe, member: p.member, instance: instance};
		}
		final enumOf = new Map<String, String>();
		final enums = new Map<String, Array<String>>(); // a group's enums
		for (e in api.enums) {
			final haxe = b.enums[e.name], group = groupOf(e.header);
			enumOf[haxe] = e.name;
			if (!enums.exists(group))
				enums[group] = [];
			enums[group].push(haxe);
		}
		final ownPurpose = new Map<String, String>();
		for (o in OWN) {
			final header = Lambda.find(api.headers, h -> Path.withoutDirectory(h) == o.beside);
			if (header == null)
				throw new ToolError('llms: OWN places ${o.name} beside ${o.beside}, which isn\'t a public header');
			if (!FileSystem.exists(Path.join([root, 'src', 'wgf', o.name + '.hx'])))
				throw new ToolError('llms: OWN names ${o.name}, and src/wgf/${o.name}.hx is gone');
			into(groupOf(header), o.name);
			ownPurpose[o.name] = o.purpose;
		}
		function link(typed:String):String
			return '[$typed](src/wgf/$typed.hx)';
		function exampleLink(dir:String, name:String):String
			return '[$name]($dir/$name/src/Main.hx)';
		// the binding's own sources that show a call made: its examples', then its games'
		final sources:Array<{path:String, text:String}> = [];
		for (dir in ['examples', 'games']) {
			final names = FileSystem.readDirectory(Path.join([root, dir]));
			names.sort(Reflect.compare);
			for (name in names) {
				final src = Path.join([root, dir, name, 'src']);
				if (!FileSystem.exists(src))
					continue;
				final files = FileSystem.readDirectory(src).filter(f -> f.endsWith('.hx'));
				files.sort((x, y) -> x == 'Main.hx' ? -1 : y == 'Main.hx' ? 1 : Reflect.compare(x, y));
				for (file in files)
					sources.push({path: '$dir/$name/src/$file', text: File.getContent(Path.join([src, file]))});
			}
		}
		// the source that makes the most of a worked line's calls: the first such, examples before games
		function madeIn(calls:Array<String>):Null<String> {
			var best:Null<String> = null, most = 0;
			for (s in sources) {
				var made = 0;
				for (call in calls) {
					final p = placed[call];
					// a method on a value (`ship.find(`, `(ship : Motion).setSpin(`), never a type's static (`Lambda.find(`)
					final found = p.instance ? new EReg('(\\b[a-z_]\\w*|\\))\\.${p.member}\\(', '').match(s.text) : s.text.indexOf('${p.haxe}.${p.member}(') >= 0;
					if (found)
						made += call == calls[0] ? calls.length : 1; // the line's first call counts for most
				}
				if (made > most) {
					most = made;
					best = s.path;
				}
			}
			return best;
		}

		final head = File.getContent(Path.join([root, 'tools', 'llms.head.md']));
		final skeleton = File.getContent(Path.join([root, 'template', 'src', 'Main.hx'])).replace('@NAME@', 'mygame').trim();
		if (head.indexOf('@SKELETON@') < 0)
			throw new ToolError('llms: tools/llms.head.md doesn\'t have its @SKELETON@');
		final lines = [head.replace('\r\n', '\n').trim().replace('@SKELETON@', skeleton.replace('\r\n', '\n')), '', '## How do I...', ''];
		lines.push('A lowercase receiver is a method on a value of that type (`camera3d.worldToScreen`); an uppercase one is a static call (`Ui.progress`).');
		lines.push('');
		for (entry in api.how) {
			var how = entry.how;
			final named:Array<String> = [];
			for (call in entry.calls) {
				final p = placed[call];
				if (p == null)
					throw new ToolError('llms: a worked line names $call, which the binding doesn\'t have');
				final receiver = p.instance ? p.haxe.charAt(0).toLowerCase() + p.haxe.substr(1) : p.haxe;
				how = how.replace('`$call`', '`$receiver.${p.member}`');
				if (!named.contains(p.haxe))
					named.push(p.haxe);
			}
			how = how.replace(' (`wgf autopilot`)', ''); // libwgf's own tool
			final note = entry.calls.length > 0 ? NOTES[entry.calls[0]] : null;
			if (note != null)
				how += '. $note';
			var shown = '';
			// the binding's example of the name libwgf gives the line's; without one, where its calls are made
			final ours = 'examples/${entry.example}/src/Main.hx';
			final made = entry.example != '' && FileSystem.exists(Path.join([root, ours])) ? ours : madeIn(entry.calls);
			// never libwgf's own example: `entry.example` names the one to port where the binding lacks one
			if (made != null)
				shown = ' Made in [$made]($made).';
			lines.push('- **${entry.task}**: $how. ${named.map(link).join(', ')}.$shown');
		}
		for (group in api.indexGroups) {
			if (!types.exists(group))
				continue;
			lines.push('');
			lines.push('## $group');
			lines.push('');
			final sorted = types[group].copy();
			sorted.sort(Reflect.compare);
			final said = new Map<String, Bool>();
			for (typed in sorted) {
				var line = ownPurpose.exists(typed) ? ownPurpose[typed] : purpose(typed, classDocs.exists(typed) ? classDocs[typed] : '', headerOf[typed]);
				if (line == '' || said.exists(line)) {
					final names = members[typed];
					line = 'Calls: ' + [for (n in names.slice(0, 8)) '`$n`'].join(', ') + (names.length > 8 ? ', ...' : '') + '.';
				}
				said[line] = true;
				final on = overOf.exists(typed) && overOf[typed] == 'Actor' ? ' (on an actor)' : '';
				lines.push('- ${link(typed)}$on: $line');
			}
			if (enums.exists(group)) {
				final sorted = enums[group].copy();
				sorted.sort(Reflect.compare);
				lines.push('- Enums: ' + sorted.map(link).join(', ') + '.');
			}
		}
		for (section in [
			{dir: 'examples', title: 'Examples', skip: ['feature-test', 'game-rung']},
			{dir: 'games', title: 'Games: whole ones, each with its scene files, assets, and autopilot files', skip: []}
		]) {
			lines.push('');
			lines.push('## ${section.title}');
			lines.push('');
			final names = FileSystem.readDirectory(Path.join([root, section.dir]));
			names.sort(Reflect.compare);
			if (section.dir == 'examples')
				lines.push('- [feature-test](examples/feature-test/Main.hx): every call of the binding, made at least once and its result expected on. Search it for a call to see it made.');
			for (name in names) {
				final main = Path.join([root, section.dir, name, 'src', 'Main.hx']);
				if (section.skip.contains(name) || !FileSystem.exists(main))
					continue;
				final doc = ~/\/\*\*([\s\S]*?)\*\*\//;
				final line = doc.match(File.getContent(main)) ? firstSentence(doc.matched(1)) : '';
				lines.push('- ${exampleLink(section.dir, name)}' + (line != '' ? ': ${ended(line)}' : ''));
			}
		}
		lines.push('');
		lines.push('## Guides');
		lines.push('');
		lines.push('- [README.md](README.md): the builds and what each ships, the defines, Android (its requirements, signing, a device), and moving to a new libwgf.');
		lines.push('- [template/README.md](template/README.md): a game\'s folder as `init` writes it: its page for the web, an autopilot run, and shipping.');
		for (guide in GUIDES) {
			if (!FileSystem.exists(Path.join([root, GUIDES_DIR, guide.file])))
				throw new ToolError('llms: no $GUIDES_DIR/${guide.file}: `gen --pin` copies it from WGF_HOME');
			lines.push('- [${guide.file}]($GUIDES_DIR/${guide.file}): ${guide.what} The format is the same in every language.');
		}
		return lines.join('\n') + '\n';
	}
}
