// Run a Haxe application built for the JS target under node, on a staged libwgf web host:
//   node node.mjs <wgf-host.js> <wgf.js> <application.js> [<directory>=<path in the host> ...]
// The host is a web variant's ($WGF_HOME/lib/wasm32/<variant>/, or the one a build copies beside
// the application), the JS binding $WGF_HOME/js/wgf.js. The host is made first and the JS binding
// attached to it, then left at globalThis.wgfJs, where the Haxe binding finds it. Each directory
// given is copied into the host's own storage at its path first (a headless host's files are the
// wasm's, so an application's ../assets is /assets).
// When LIBWGF_AUTOPILOT names an autopilot file, the host flies it, as a native build does.
// When WGF_WATCH_JS is a JSON list of JavaScript expressions, each is evaluated, on the global
// object, as a line with "wgf_autopilot: DUMP probes BEGIN at frame " is logged, and logged after
// it as "wgf_autopilot: DUMP js| <the expression as a JSON string> <its value as JSON>" (an
// exception as !<why>), for `haxelib run libwgf watch`'s js: keys.
// The binding's check (tools/Check.hx) and `haxelib run libwgf watch` run it.
import { pathToFileURL } from 'node:url';
import { resolve, join, relative } from 'node:path';
import { readdirSync, readFileSync, statSync } from 'node:fs';

const [hostPath, bindingPath, programPath, ...mounts] = process.argv.slice(2);
const createWgfHost = (await import(pathToFileURL(resolve(hostPath)).href)).default;
// the headless host reads LIBWGF_AUTOPILOT from its own environment, set before it starts
const autopilot = process.env.LIBWGF_AUTOPILOT;
const watched = process.env.WGF_WATCH_JS ? JSON.parse(process.env.WGF_WATCH_JS) : [];
const MARK = 'wgf_autopilot: DUMP probes BEGIN at frame ';
// Writes a line to `stream`, then each watched expression's value after a probes dump's start.
const logTo = (stream) => (line) => {
    stream.write(line + '\n');
    if (watched.length === 0 || !String(line).includes(MARK))
        return;
    for (const expression of watched) {
        let text;
        try {
            const value = (0, eval)(expression);
            text = value === undefined ? 'null' : JSON.stringify(value);
            if (text === undefined)
                text = JSON.stringify(String(value));
        } catch (e) {
            text = '!' + String(e && e.message !== undefined ? e.message : e).split('\n')[0];
        }
        stream.write('wgf_autopilot: DUMP js| ' + JSON.stringify(expression) + ' ' + text + '\n');
    }
};
const host = await createWgfHost({
    print: logTo(process.stdout),
    printErr: logTo(process.stderr),
    preRun: [(module) => {
        if (autopilot) {
            module["FS"].writeFile("/wgf.autopilot", readFileSync(autopilot));
            module["ENV"]["LIBWGF_AUTOPILOT"] = "/wgf.autopilot";
        }
    }],
});
for (const mount of mounts) {
    const [from, to] = mount.split('=');
    const walk = (dir) => {
        for (const name of readdirSync(dir)) {
            const path = join(dir, name);
            const inside = to + '/' + relative(from, path).split('\\').join('/');
            if (statSync(path).isDirectory()) {
                host["FS"].mkdirTree(inside);
                walk(path);
            } else {
                host["FS"].writeFile(inside, readFileSync(path));
            }
        }
    };
    host["FS"].mkdirTree(to);
    walk(from);
}
const wgf = await import(pathToFileURL(resolve(bindingPath)).href);
wgf.attach(host);
globalThis.wgfJs = wgf;
await import(pathToFileURL(resolve(programPath)).href);
