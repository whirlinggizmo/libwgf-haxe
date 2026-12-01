// Run a Haxe application built for the JS target under node, on a staged libwgf web host:
//   node node.mjs <wgf-host.js> <wgf.js> <application.js> [<directory>=<path in the host> ...]
// The host is a web variant's ($WGF_HOME/lib/wasm32/<variant>/), the JS binding $WGF_HOME/js/wgf.js. The host is made
// first and the JS binding attached to it, then left at globalThis.wgfJs, where the Haxe
// binding finds it. Each directory given is copied into the host's own storage at its path
// first (a headless host's files are the wasm's, so an application's ../assets is /assets).
// When LIBWGF_AUTOPILOT names an autopilot file, the host flies it, as a native build does.
// The binding's check (tools/Check.hx) runs it.
import { pathToFileURL } from 'node:url';
import { resolve, join, relative } from 'node:path';
import { readdirSync, readFileSync, statSync } from 'node:fs';

const [hostPath, bindingPath, programPath, ...mounts] = process.argv.slice(2);
const createWgfHost = (await import(pathToFileURL(resolve(hostPath)).href)).default;
// the headless host reads LIBWGF_AUTOPILOT from its own environment, set before it starts
const autopilot = process.env.LIBWGF_AUTOPILOT;
const host = await createWgfHost({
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
