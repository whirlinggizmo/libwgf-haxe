package wgf.macro;

#if macro
import haxe.io.Path;
import haxe.macro.Context;
import sys.FileSystem;
import sys.io.File;

using StringTools;
#end

/**
	Packs an Android build (`-D android -D HXCPP_ARM64`) as an APK, once hxcpp has linked it:
	wgf.macro.Build calls it. The APK is `<folder>.apk` beside the library, named for the
	application's folder.

	The APK's activity is Android's own NativeActivity, which loads the library and calls
	sokol_app's entry in libwgf, so there isn't any Java. The APK holds:
	- a manifest, linked with the SDK's aapt2 against the SDK platform's android.jar. Where
	  libwgf's download client is linked (an application that turns fetching on), the INTERNET
	  permission is asked for, and http beside https unless `wgf_android_http=refuse`. So it is
	  where the library makes a WebTransport session (it names libmsquic.so);
	- the library under lib/arm64-v8a/, and MsQuic beside it where it makes a WebTransport
	  session: the libmsquic.so staged with libwgf's android-arm64 variant, as libwgf's own
	  packing finds it. Without one, the APK is packed without it, and a session is CLOSED;
	- the application's assets/, as the APK's assets/assets/. On Android libwgf's root is the
	  APK's own files, so `assets` is read as on the desktop;
	- libwgf's notices, as assets/libwgf-THIRD_PARTY_NOTICES.md, where libwgf's own packing puts
	  them: an application ships them;
	- with `-D wgf_autopilot`, the application's autopilot/ too, as assets/autopilot/: an
	  autopilot is named by the intent's `autopilot` extra, read from the APK
	  (`--es autopilot autopilot/<file>`).

	Then zipalign, and apksigner. By default the APK is signed with Android's own debug key,
	`~/.android/debug.keystore`, made by the JDK's keytool when it isn't there, and is
	debuggable. A release key is named by `wgf_android_keystore` and `wgf_android_key_alias`,
	as libwgf's own packing names one: its passwords are read from the environment,
	WGF_APK_STORE_PASSWORD, and WGF_APK_KEY_PASSWORD where the key's differs, and are passed to
	apksigner by name (`env:`), so they don't appear in a command or a log. An APK signed with a
	release key isn't debuggable, as a store requires.

	    -D wgf_android_package=<id>      its application id (default org.libwgf.<folder>)
	    -D wgf_android_label=<text>      its name on the launcher (default <folder>)
	    -D wgf_android_orientation=any|landscape|portrait   (default any)
	    -D wgf_android_version_code=<n>  the number a store requires to grow with each upload (default 1)
	    -D wgf_android_version_name=<text>   the version shown (default 1.0)
	    -D wgf_android_keystore=<path>   a release key's keystore (relative to the application's folder)
	    -D wgf_android_key_alias=<alias> the key's alias in it
	    -D wgf_android_http=allow|refuse whether plain http is downloaded beside https (default allow)

	It requires the Android SDK ($ANDROID_HOME) with build-tools 35.0.0 and platform android-35,
	libwgf's own, and a JDK (keytool, and java for apksigner).
**/
@:noCompletion
class Android {
	#if macro
	static inline final BUILD_TOOLS = "35.0.0";
	static inline final PLATFORM = "android-35";
	static inline final MIN_SDK = 26; // Android 8.0, libwgf's: AAudio
	static inline final TARGET_SDK = 35;
	static inline final KEY_PASSWORD = "android"; // a debug key's, as Android's own tools make it: not a secret

	public static function pack(dir:String, assets:String):Void {
		final library = built(dir);
		final folder = Path.normalize(Sys.getCwd()).split("/").filter(p -> p != "").pop();
		final name = ~/[^A-Za-z0-9_]/g.replace(folder, "_");
		final id = defined("wgf_android_package", "org.libwgf." + name);
		if (!~/^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/.match(id))
			fail('wgf_android_package=$id isn\'t an application id (letters, digits, and _, in two or more parts)');
		final orientation = switch defined("wgf_android_orientation", "any") {
			case "any": "unspecified";
			case "landscape": "sensorLandscape";
			case "portrait": "sensorPortrait";
			case other: fail('wgf_android_orientation=$other: any, landscape, or portrait');
		}
		final http = switch defined("wgf_android_http", "allow") {
			case "allow": true;
			case "refuse": false;
			case other: fail('wgf_android_http=$other: allow or refuse');
		}
		final versionCode = defined("wgf_android_version_code", "1");
		if (!~/^[1-9][0-9]{0,9}$/.match(versionCode) || Std.parseFloat(versionCode) > 2100000000)
			fail('wgf_android_version_code=$versionCode isn\'t a version code (a whole number from 1 to 2100000000)');
		final versionName = defined("wgf_android_version_name", "1.0");
		final key = releaseKey();
		final sdk = [Sys.getEnv("ANDROID_HOME"), Sys.getEnv("ANDROID_SDK_ROOT")].filter(s -> s != null && s != "")[0];
		if (sdk == null)
			fail("packing an APK requires the Android SDK: set ANDROID_HOME");
		final windows = Sys.systemName() == "Windows";
		final tools = Path.join([sdk, "build-tools", BUILD_TOOLS]);
		final aapt2 = Path.join([tools, windows ? "aapt2.exe" : "aapt2"]);
		final zipalign = Path.join([tools, windows ? "zipalign.exe" : "zipalign"]);
		final apksigner = Path.join([tools, windows ? "apksigner.bat" : "apksigner"]);
		final jar = Path.join([sdk, "platforms", PLATFORM, "android.jar"]);
		for (path in [aapt2, zipalign, apksigner, jar])
			if (!FileSystem.exists(path))
				fail('the SDK lacks $path: sdkmanager "build-tools;$BUILD_TOOLS" "platforms;$PLATFORM"');
		final work = Path.join([dir, "apk"]);
		removeTree(work);
		FileSystem.createDirectory(work);
		// libwgf's network clients, through JNI, are linked only where an application uses the
		// network: java.net.HttpURLConnection for a download or an HTTP request, java.net.Socket
		// for a WebSocket. The INTERNET permission is asked for only then, as by libwgf's own
		// packing, and http is allowed unless refused (Android refuses it by default)
		final bytes = File.getBytes(library.path);
		final downloads = Lambda.exists(NETWORK_CLIENTS, c -> contains(bytes, haxe.io.Bytes.ofString(c)));
		// WebTransport: libwgf loads MsQuic, which isn't Java, by its name, packed beside the library
		final webtransport = contains(bytes, haxe.io.Bytes.ofString("libmsquic.so"));
		final msquic = webtransport ? stagedMsquic() : null;
		if (webtransport && msquic == null)
			Sys.println('libwgf: packed without MsQuic, so a WebTransport session is CLOSED: '
				+ 'WGF_HOME doesn\'t stage libmsquic.so with an android-arm64 variant');
		final manifest = Path.join([work, "AndroidManifest.xml"]);
		File.saveContent(manifest, MANIFEST.replace("{package}", id)
			.replace("{permissions}", downloads || webtransport ? '\n    <uses-permission android:name="android.permission.INTERNET"/>' : "")
			.replace("{cleartext}", downloads && http ? "true" : "false")
			.replace("{label}", StringTools.htmlEscape(defined("wgf_android_label", folder), true))
			.replace("{library}", library.name)
			.replace("{orientation}", orientation)
			.replace("{version_code}", versionCode)
			.replace("{version_name}", StringTools.htmlEscape(versionName, true))
			.replace("{debuggable}", key == null ? "true" : "false")
			.replace("{min_sdk}", Std.string(MIN_SDK))
			.replace("{target_sdk}", Std.string(TARGET_SDK)));
		// the APK's assets/ is libwgf's root: the application's assets/ goes in it as assets/
		final files = Path.join([work, "files"]);
		var hasAssets = FileSystem.exists(assets) && FileSystem.isDirectory(assets);
		if (hasAssets)
			copyTree(assets, Path.join([files, "assets"]));
		// a build an autopilot may fly: its autopilot files, which the intent names
		if (Context.defined("wgf_autopilot") && FileSystem.exists("autopilot") && FileSystem.isDirectory("autopilot")) {
			copyTree("autopilot", Path.join([files, "autopilot"]));
			hasAssets = true;
		}
		// libwgf's notices, which an application ships: in the APK, as libwgf's own packing puts them
		final notices = Path.join([dir, "libwgf-THIRD_PARTY_NOTICES.md"]);
		if (FileSystem.exists(notices)) {
			FileSystem.createDirectory(files);
			File.copy(notices, Path.join([files, "libwgf-THIRD_PARTY_NOTICES.md"]));
			hasAssets = true;
		}
		// aapt2 writes the APK's files to a folder (its zip's padded extra fields aren't haxe.zip's
		// to read), and they are zipped here with the library
		final linked = Path.join([work, "linked"]);
		FileSystem.createDirectory(linked);
		run(aapt2, ["link", "--manifest", manifest, "-I", jar, "--output-to-dir", "-o", linked].concat(hasAssets ? ["-A", files] : []));
		final entries = new List<haxe.zip.Entry>();
		zipTree(linked, "", entries);
		// the library stored: Android loads it from the APK in place (extractNativeLibs false)
		var so = library.path;
		if (!Context.defined("debug")) {
			// a release library stripped of its symbols (wgf.macro.Defines asks hxcpp not to)
			so = Path.join([work, 'lib${library.name}.so']);
			final ndk = Context.definedValue("ANDROID_NDK_ROOT"), host = Context.definedValue("ANDROID_HOST");
			run(Path.join([ndk, "toolchains", "llvm", "prebuilt", host, "bin", windows ? "llvm-strip.exe" : "llvm-strip"]),
				["--strip-unneeded", "-o", so, library.path]);
		}
		entries.add(entry('lib/arm64-v8a/lib${library.name}.so', File.getBytes(so), false));
		if (msquic != null)
			entries.add(entry('lib/arm64-v8a/libmsquic.so', File.getBytes(msquic), false));
		final added = Path.join([work, "added.apk"]);
		final out = File.write(added, true);
		new haxe.zip.Writer(out).write(entries);
		out.close();
		final aligned = Path.join([work, "aligned.apk"]);
		// the stored library on a 16 KB boundary, for a device with 16 KB pages
		run(zipalign, ["-f", "-P", "16", "4", added, aligned]);
		final apk = Path.join([dir, folder + ".apk"]);
		if (key == null) {
			final store = keystore();
			run(apksigner, ["sign", "--ks", store, "--ks-pass", 'pass:$KEY_PASSWORD', "--ks-key-alias", "androiddebugkey",
				"--key-pass", 'pass:$KEY_PASSWORD', "--out", apk, aligned]);
		} else
			run(apksigner, ["sign", "--ks", key.store, "--ks-pass", "env:WGF_APK_STORE_PASSWORD", "--ks-key-alias", key.alias,
				"--key-pass", 'env:${key.password}', "--out", apk, aligned]);
		removeTree(work);
		Sys.println('libwgf: $apk ($id ${versionName} (${versionCode}), ${key == null ? "the debug key" : "signed with " + key.alias}, '
			+ '${Std.int(FileSystem.stat(apk).size / 1024)} KB): '
			+ 'adb install -r $apk, then adb shell am start -n $id/android.app.NativeActivity'
			+ (Context.defined("wgf_autopilot") ? ' [--es autopilot autopilot/<file>]' : ''));
	}

	/**
		Returns the MsQuic staged with libwgf's android-arm64 variants: the build's variant's, else
		another's, or null where none is staged.
	**/
	static function stagedMsquic():Null<String> {
		final lib = Context.definedValue("wgf_lib");
		final own = Path.join([lib, "libmsquic.so"]);
		if (FileSystem.exists(own))
			return own;
		final platform = Path.directory(lib);
		final variants = FileSystem.exists(platform) ? FileSystem.readDirectory(platform) : [];
		variants.sort(Reflect.compare);
		for (v in variants) {
			final path = Path.join([platform, v, "libmsquic.so"]);
			if (FileSystem.exists(path))
				return path;
		}
		return null;
	}

	/** Returns whether `bytes` contains `what` (a library isn't text to search as a string). **/
	public static function contains(bytes:haxe.io.Bytes, what:haxe.io.Bytes):Bool {
		final first = what.get(0), last = bytes.length - what.length;
		var i = 0;
		while (i <= last) {
			if (bytes.get(i) == first && bytes.sub(i, what.length).compare(what) == 0)
				return true;
			i++;
		}
		return false;
	}

	/** The library hxcpp linked (lib<name>-64.so, the newest), and its name in the APK. **/
	static function built(dir:String):{path:String, name:String} {
		final pattern = ~/^lib(.+)-64\.so$/;
		var best:Null<String> = null, time = 0.0;
		for (file in FileSystem.readDirectory(dir))
			if (pattern.match(file)) {
				final at = FileSystem.stat(Path.join([dir, file])).mtime.getTime();
				if (best == null || at > time) {
					best = file;
					time = at;
				}
			}
		if (best == null)
			fail('no lib<name>-64.so in $dir: an Android build is -D android -D HXCPP_ARM64');
		pattern.match(best);
		return {path: Path.join([dir, best]), name: pattern.matched(1)};
	}

	/**
		The release key the build names, or null for the debug key: its keystore, its alias, and
		the environment variable that holds the key's password.
	**/
	static function releaseKey():Null<{store:String, alias:String, password:String}> {
		final store = Context.definedValue("wgf_android_keystore"), alias = Context.definedValue("wgf_android_key_alias");
		if (store == null && alias == null)
			return null;
		if (store == null || store == "" || store == "1")
			fail("wgf_android_key_alias requires wgf_android_keystore, the keystore it is in");
		if (alias == null || alias == "" || alias == "1")
			fail("wgf_android_keystore requires wgf_android_key_alias, the key's alias in it");
		final path = FileSystem.fullPath(store);
		if (!FileSystem.exists(path))
			fail('the keystore $path isn\'t there');
		final given = Sys.getEnv("WGF_APK_STORE_PASSWORD");
		if (given == null || given == "")
			fail("a release key requires its keystore's password in the environment variable WGF_APK_STORE_PASSWORD "
				+ "(and the key's in WGF_APK_KEY_PASSWORD where it differs)");
		final keyGiven = Sys.getEnv("WGF_APK_KEY_PASSWORD");
		return {store: path, alias: alias, password: keyGiven != null && keyGiven != "" ? "WGF_APK_KEY_PASSWORD" : "WGF_APK_STORE_PASSWORD"};
	}

	/** Android's debug key, ~/.android/debug.keystore, made once. **/
	static function keystore():String {
		final user = Sys.getEnv(Sys.systemName() == "Windows" ? "USERPROFILE" : "HOME");
		if (user == null)
			fail("no home folder for the debug key (~/.android/debug.keystore)");
		final folder = Path.join([user, ".android"]);
		final store = Path.join([folder, "debug.keystore"]);
		if (!FileSystem.exists(store)) {
			FileSystem.createDirectory(folder);
			run("keytool", ["-genkeypair", "-keystore", store, "-storepass", KEY_PASSWORD, "-keypass", KEY_PASSWORD,
				"-alias", "androiddebugkey", "-keyalg", "RSA", "-keysize", "2048", "-validity", "10000",
				"-dname", "CN=Android Debug,O=Android,C=US"]);
			Sys.println('libwgf: the debug key made, $store');
		}
		return store;
	}

	/** The files under `dir` as zip entries named from `prefix`, in a stable order. **/
	static function zipTree(dir:String, prefix:String, entries:List<haxe.zip.Entry>):Void {
		final names = FileSystem.readDirectory(dir);
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		for (name in names) {
			final path = Path.join([dir, name]);
			if (FileSystem.isDirectory(path))
				zipTree(path, prefix + name + "/", entries);
			else {
				// resources.arsc is stored, as Android 11 requires; the rest compressed
				final file = prefix + name;
				entries.add(entry(file, File.getBytes(path), file != "resources.arsc"));
			}
		}
	}

	static function entry(name:String, bytes:haxe.io.Bytes, compress:Bool):haxe.zip.Entry {
		final entry:haxe.zip.Entry = {
			fileName: name,
			fileSize: bytes.length,
			fileTime: new Date(2000, 0, 1, 0, 0, 0),
			compressed: false,
			dataSize: bytes.length,
			data: bytes,
			crc32: haxe.crypto.Crc32.make(bytes)
		};
		if (compress)
			haxe.zip.Tools.compress(entry, 9);
		return entry;
	}

	static function defined(name:String, otherwise:String):String {
		final value = Context.definedValue(name);
		return value == null || value == "" || value == "1" ? otherwise : value;
	}

	static function run(command:String, args:Array<String>):Void {
		var code = -1, output = "";
		try {
			final p = new sys.io.Process(command, args);
			output = p.stdout.readAll().toString() + p.stderr.readAll().toString();
			code = p.exitCode();
			p.close();
		} catch (e:Dynamic) {
			output = Std.string(e);
		}
		if (code != 0)
			fail('${Path.withoutDirectory(command)} failed: ${output.trim()}');
	}

	static function fail(message:String):Dynamic {
		Context.fatalError('libwgf: $message', Context.currentPos());
		return null;
	}

	static function copyTree(from:String, to:String):Void {
		if (FileSystem.isDirectory(from)) {
			FileSystem.createDirectory(to);
			for (name in FileSystem.readDirectory(from))
				copyTree(Path.join([from, name]), Path.join([to, name]));
		} else
			File.copy(from, to);
	}

	static function removeTree(path:String):Void {
		if (!FileSystem.exists(path))
			return;
		if (FileSystem.isDirectory(path)) {
			for (name in FileSystem.readDirectory(path))
				removeTree(Path.join([path, name]));
			FileSystem.deleteDirectory(path);
		} else
			FileSystem.deleteFile(path);
	}

	/** The class libwgf's download client is, named in the library only where it is linked. **/
	static final NETWORK_CLIENTS = ["java/net/HttpURLConnection", "java/net/Socket"];

	static final MANIFEST = '<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{package}"
          android:versionCode="{version_code}" android:versionName="{version_name}">
    <uses-sdk android:minSdkVersion="{min_sdk}" android:targetSdkVersion="{target_sdk}"/>
    <uses-feature android:glEsVersion="0x00030000" android:required="true"/>{permissions}
    <application android:label="{label}" android:hasCode="false" android:extractNativeLibs="false"
                 android:debuggable="{debuggable}" android:usesCleartextTraffic="{cleartext}">
        <activity android:name="android.app.NativeActivity" android:exported="true"
                  android:theme="@android:style/Theme.NoTitleBar.Fullscreen"
                  android:screenOrientation="{orientation}"
                  android:configChanges="orientation|screenSize|screenLayout|keyboardHidden|keyboard|navigation">
            <meta-data android:name="android.app.lib_name" android:value="{library}"/>
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
';
	#end
}
