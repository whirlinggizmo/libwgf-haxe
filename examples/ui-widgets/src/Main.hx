import wgf.*;

/**
	libwgf's UI widgets, skinned, in Haxe: a settings panel of five pages, drawn from a game's own art.

	This is the C example `ui-widgets`, written the Haxe way. The UI is immediate mode: each
	frame the panel is described again, and a widget's call accepts the current value and
	returns the new one. Its pages, chosen by tabs:

	- **Main**: a star button that answers on its round face alone, a volume slider, a music
	  checkbox, a loading bar, and Load, Save (disabled), and Reset buttons with icons and
	  tooltips. Reset asks first, in a modal (`Ui.beginModal`): the way a pause menu or a
	  confirmation is drawn over the rest, which doesn't answer while it is open.
	- **More**: a segmented choice, a combo, a dropdown whose list opens over the rows below
	  it, and two numbers.
	- **Levels**: a grid of tiles in a scroll area, which the arrows move through, scrolled to
	  the one focused.
	- **List**: thirty tracks, one played when it is activated.
	- **Name**: a name and a password typed in. The name is shown refused while it is taken.

	Each part is skinned from Kenney's UI Pack (CC0) as a nine-slice or a bar with caps
	(`Ui.setSkin`, `Ui.setSkinBorders`), in the pack's font. A button's four states come from
	one sheet. The theme row shows the same panel in libwgf's own style, and in a recolored one.

	The pointer, the arrow keys, Tab, Enter, and a pad work it. Escape quits, where quitting
	means anything (not in a browser). It is laid out for a design of 580 by 640, scaled to
	fit the window or a phone's screen.

	Build it with `haxe build.web.hxml` (bin/web/) or
	`haxe build.native.hxml` (bin/native/).
**/
class Main {
	// the themes
	static inline final PLAIN = 0;
	static inline final RECOLORED = 1;
	static inline final SKINNED = 2;

	static final NAMES = [
		"panel", "button", "rail", "rail_slider", "rail_fill", "handle", "check_box", "check", "icon_load", "icon_save", "icon_reset", "star_button",
		"star_button_pressed"
	];
	// the textures, by their place in NAMES
	static inline final PANEL = 0;
	static inline final BUTTON = 1;
	static inline final RAIL = 2;
	static inline final RAIL_SLIDER = 3;
	static inline final RAIL_FILL = 4;
	static inline final HANDLE = 5;
	static inline final CHECK_BOX = 6;
	static inline final CHECK = 7;
	static inline final ICON_LOAD = 8;
	static inline final ICON_SAVE = 9;
	static inline final ICON_RESET = 10;
	static inline final STAR = 11;
	static inline final STAR_PRESSED = 12;

	static var theme = -1;
	static var chosen = SKINNED;
	static var volume = 0.6;
	static var loaded = 0.4;
	static var speed = 1.5;
	static var music = true;
	static var loading = false;
	static var asking = false;
	static var page = 0;
	static var difficulty = 1;
	static var color = 0;
	static var lives = 3;
	static var level = -1;
	static var track = 0;
	static var quality = 1;
	static var shown = 0.0; // seconds since it started: the fade in
	static var greeting = "";
	static var playing = -1;
	static final trackNames:Array<String> = [];
	static var tracks = ""; // the list's items, one a line
	static final tex:Array<Texture> = [];
	static var starMask:Image;
	static var font:Font;
	static var nameText:TextBuffer;
	static var passwordText:TextBuffer;

	static function main() {
		Window.setTitle("libwgf ui-widgets (Haxe)");
		// The design size, fitted to any window or page: EXPAND shows more past it, never bars.
		Presentation.set(PresentationMode.EXPAND, 580, 640);
		Runtime.run(init, null, frame, null);
	}

	static function init() {
		final places = ["Sunrise", "Harbor", "Neon", "Dunes", "Glacier", "Canyon", "Forest", "Metro", "Comet", "Lagoon"];
		for (i in 0...30)
			trackNames.push('${i + 1}. ${places[i % 10]} ${i < 10 ? "Run" : i < 20 ? "Night" : "Storm"}');
		tracks = trackNames.join("\n");
		Asset.setHost("assets");
		Render.setClearColor(Color.make(52, 152, 219, 255));
		for (name in NAMES)
			tex.push(Texture.create('ui/kenney/$name.png'));
		// the button sheet's cells are drawn smaller than they are: from the full image, so a
		// mipmap doesn't blend a cell's edge with the next's
		tex[BUTTON].setSampling(TextureWrap.CLAMP, TextureWrap.CLAMP, TextureFilter.LINEAR_NO_MIPMAPS);
		starMask = Image.create("ui/kenney/star_button.png");
		font = Font.create("ui/kenney/font.ttf");
		// the fields' texts: text buffers, made once, which the fields write what is typed into
		nameText = TextBuffer.createText("");
		passwordText = TextBuffer.createText("");
		setTheme(SKINNED);
	}

	/** A skin of a whole texture, `border` texels all round (or, with `caps`, at its ends alone: a bar). **/
	static function skin(widget:UiWidget, part:UiPart, which:Int, border:Float, caps:Bool) {
		Ui.setSkin(widget, part, UiState.NORMAL, tex[which], 0, 0, 0, 0);
		Ui.setSkinBorders(widget, part, UiState.NORMAL, border, caps ? 0 : border, border, caps ? 0 : border);
	}

	/** A skin of the check box's white square, tinted: a scroll bar's or a list's. **/
	static function tinted(widget:UiWidget, part:UiPart, state:UiState, tint:Int) {
		Ui.setSkin(widget, part, state, tex[CHECK_BOX], 0, 0, 0, 0);
		Ui.setSkinBorders(widget, part, state, 8, 8, 8, 8);
		Ui.setSkinTint(widget, part, state, tint);
	}

	/**
		A face from the button sheet: four cells of 192 by 64 down it (normal, hovered, pressed,
		disabled), each on a lip 4 texels deep that its text sits above, and is pressed onto.
	**/
	static function faces(widget:UiWidget) {
		final states = [UiState.NORMAL, UiState.HOVERED, UiState.PRESSED, UiState.DISABLED];
		for (i in 0...4) {
			Ui.setSkin(widget, UiPart.BASE, states[i], tex[BUTTON], 0, 64 * i, 192, 64);
			Ui.setSkinBorders(widget, UiPart.BASE, states[i], 16, 16, 16, 20);
			Ui.setTextOffset(widget, states[i], 0, states[i] == UiState.PRESSED ? 2 : -2);
		}
	}

	static function setTheme(which:Int) {
		if (which == theme)
			return;
		theme = which;
		Ui.resetStyle();
		Ui.setStyleValue(UiValue.BAR_WIDTH, 200);
		if (theme == RECOLORED) {
			Ui.setStyleColor(UiColor.PANEL, Color.make(48, 28, 40, 240));
			Ui.setStyleColor(UiColor.BUTTON, Color.make(120, 52, 70, 255));
			Ui.setStyleColor(UiColor.BUTTON_HOVERED, Color.make(150, 70, 90, 255));
			Ui.setStyleColor(UiColor.BUTTON_PRESSED, Color.make(90, 36, 52, 255));
			Ui.setStyleColor(UiColor.BAR, Color.make(80, 44, 58, 255));
			Ui.setStyleColor(UiColor.BAR_FILL, Color.make(255, 170, 60, 255));
			Ui.setStyleColor(UiColor.HANDLE, Color.make(255, 220, 160, 255));
			Ui.setStyleColor(UiColor.FOCUS, Color.make(255, 220, 160, 255));
			Ui.setStyleValue(UiValue.CORNER_RADIUS, 14);
		} else if (theme == SKINNED) {
			Ui.setStyleFont(font);
			Ui.setStyleColor(UiColor.TEXT, Color.make(70, 70, 80, 255));
			Ui.setStyleColor(UiColor.SEPARATOR, Color.make(190, 194, 205, 255));
			Ui.setStyleValue(UiValue.BUTTON_PADDING, 32);
			Ui.setStyleValue(UiValue.BUTTON_WIDTH, 160);
			Ui.setStyleValue(UiValue.BAR_HEIGHT, 16);
			Ui.setStyleValue(UiValue.SLIDER_HEIGHT, 32);
			Ui.setStyleValue(UiValue.HANDLE_SIZE, 24);
			Ui.setStyleValue(UiValue.CHECK_SIZE, 32);
			skin(UiWidget.PANEL, UiPart.BASE, PANEL, 16, false);
			skin(UiWidget.GROUP, UiPart.BASE, PANEL, 16, false);
			faces(UiWidget.BUTTON);
			faces(UiWidget.TOGGLE);
			faces(UiWidget.TAB);
			faces(UiWidget.COMBO);
			faces(UiWidget.TILE);
			skin(UiWidget.NUMBER, UiPart.BASE, CHECK_BOX, 8, false);
			Ui.setStyleValue(UiValue.TILE_SIZE, 120);
			skin(UiWidget.SLIDER, UiPart.BASE, RAIL_SLIDER, 16, true);
			skin(UiWidget.SLIDER, UiPart.HANDLE, HANDLE, 0, false);
			skin(UiWidget.PROGRESS, UiPart.BASE, RAIL, 16, true);
			skin(UiWidget.PROGRESS, UiPart.FILL, RAIL_FILL, 16, true);
			Ui.setFill(UiWidget.PROGRESS, UiFill.CLIPPED, UiFrom.LEFT);
			skin(UiWidget.CHECKBOX, UiPart.BASE, CHECK_BOX, 8, false);
			skin(UiWidget.CHECKBOX, UiPart.FILL, CHECK, 0, false);
			Ui.setStyleValue(UiValue.SCROLL_BAR, 16);
			tinted(UiWidget.SCROLL, UiPart.BASE, UiState.NORMAL, Color.make(214, 218, 226, 255));
			tinted(UiWidget.SCROLL, UiPart.HANDLE, UiState.NORMAL, Color.make(150, 158, 176, 255));
			tinted(UiWidget.SCROLL, UiPart.HANDLE, UiState.HOVERED, Color.make(110, 120, 142, 255));
			tinted(UiWidget.SCROLL, UiPart.HANDLE, UiState.PRESSED, Color.make(52, 152, 219, 255));
			final white = Color.get(ColorStock.WHITE);
			tinted(UiWidget.LIST, UiPart.BASE, UiState.NORMAL, white);
			tinted(UiWidget.LIST, UiPart.ITEM, UiState.HOVERED, Color.make(226, 232, 242, 255));
			tinted(UiWidget.LIST, UiPart.ITEM, UiState.PRESSED, Color.make(160, 208, 240, 255));
			faces(UiWidget.DROPDOWN);
			tinted(UiWidget.DROPDOWN, UiPart.ITEM, UiState.HOVERED, Color.make(226, 232, 242, 255));
			tinted(UiWidget.DROPDOWN, UiPart.ITEM, UiState.PRESSED, Color.make(160, 208, 240, 255));
			skin(UiWidget.POPUP, UiPart.BASE, PANEL, 16, false);
			tinted(UiWidget.TEXT, UiPart.BASE, UiState.NORMAL, white);
			tinted(UiWidget.TEXT, UiPart.BASE, UiState.PRESSED, Color.make(232, 244, 252, 255));
		}
	}

	/** A row: `label` in a column at least `width` wide (wider for a longer label), then what follows. **/
	static function row(id:String, label:String, width:Float) {
		Ui.beginBox(id, UiDirection.ROW);
		Ui.setWidth(UiSizing.GROW, 0);
		Ui.setGap(16);
		Ui.setAlign(UiAlign.START, UiAlign.CENTER);
		Ui.beginBox('$id-label', UiDirection.COLUMN);
		Ui.setWidth(UiSizing.FIT, width);
		Ui.label(label, 0);
		Ui.endBox();
	}

	static function settings() {
		row("heading", "Settings", 100);
		Ui.spacer(0);
		if (Ui.imageButton("star", tex[STAR], tex[STAR_PRESSED], starMask))
			volume = 1; // full
		Ui.endBox();

		row("volume-row", "Volume", 100);
		volume = Ui.slider("volume", volume, 0, 1);
		Ui.endBox();

		music = Ui.checkbox("music", "Music", music);

		if (loading)
			loaded = Math.min(1, loaded + Loop.getFrameDeltaTime() / 4);
		row("loading-row", '${Math.round(loaded * 100)}%', 100);
		Ui.progress(loaded);
		Ui.endBox();

		Ui.beginBox("buttons", UiDirection.ROW);
		Ui.setGap(20);
		if (Ui.iconButton("load", tex[ICON_LOAD], "Load")) {
			loaded = 0;
			loading = true;
		}
		Ui.tooltip("Fills the bar in four seconds");
		Ui.setDisabled(true);
		Ui.iconButton("save", tex[ICON_SAVE], "Save");
		Ui.tooltip("Nothing to save yet");
		Ui.setDisabled(false);
		Ui.endBox();
		Ui.setStyleValue(UiValue.BUTTON_WIDTH, theme == SKINNED ? 340 : 200);
		if (Ui.iconButton("reset", tex[ICON_RESET], "Reset"))
			asking = true;
		Ui.tooltip("Empties the bar, once asked");
		Ui.setStyleValue(UiValue.BUTTON_WIDTH, theme == SKINNED ? 160 : 200);
	}

	/** Reset's question, over the rest: a modal, which alone answers while it is open. **/
	static function ask() {
		Ui.beginModal("ask");
		Ui.setAlign(UiAlign.CENTER, UiAlign.START);
		Ui.label("Empty the loading bar?", 0);
		Ui.beginBox("answers", UiDirection.ROW);
		Ui.setGap(20);
		if (Ui.button("no", "No"))
			asking = false;
		if (Ui.button("yes", "Yes")) {
			loaded = 0;
			loading = asking = false;
		}
		Ui.endBox();
		Ui.endModal();
	}

	/** The choices page: a segmented choice, a combo, a dropdown, and two numbers. **/
	static function choices() {
		row("difficulty-row", "Level", 100);
		difficulty = Ui.choice("difficulty", "Easy\nMid\nHard", difficulty);
		Ui.endBox();
		row("color-row", "Color", 100);
		color = Ui.combo("color", "Red\nGreen\nBlue\nGold", color);
		Ui.endBox();
		row("quality-row", "Quality", 100);
		quality = Ui.dropdown("quality", "Low\nMedium\nHigh\nUltra", quality);
		Ui.endBox();
		row("lives-row", "Lives", 100);
		lives = Std.int(Ui.number("lives", lives, 1, 9, 1));
		Ui.endBox();
		row("speed-row", "Speed", 100);
		speed = Ui.number("speed", speed, 0.5, 3, 0.25);
		Ui.endBox();
	}

	/** The levels page: a grid of tiles in a scroll area, the one chosen named below it. **/
	static function levels() {
		Ui.beginScroll("levels-area", 0, 300);
		Ui.setGap(8);
		Ui.beginGrid("levels", 3);
		for (i in 1...13)
			if (Ui.tile('level$i', tex[STAR], '$i'))
				level = i;
		Ui.endGrid();
		Ui.endScroll();
		Ui.label(level > 0 ? 'Level $level chosen' : "Choose a level", 0);
	}

	/** The list page: thirty tracks, the one chosen named below them, playing once it is activated (Enter, or a press on it again). **/
	static function list() {
		track = Ui.list("tracks", tracks, track, 7);
		if (Ui.isActivated())
			playing = track;
		Ui.label(track >= 0 && track < trackNames.length ? '${playing == track ? "Playing" : "Chosen"} ${trackNames[track]}' : "Nothing playing", 0);
	}

	/** The name page: a name, refused while it is taken, and a password. Enter in the name greets. **/
	static function name() {
		final taken = nameText.getText() == "admin";
		row("name-row", "Name", 130);
		Ui.setInvalid(taken);
		if (Ui.textField("name", nameText, "Your name", 16) && !taken && nameText.getLength() > 0)
			greeting = 'Hello, ${nameText.getText()}';
		Ui.setInvalid(false);
		Ui.endBox();
		row("password-row", "Password", 130);
		Ui.passwordField("password", passwordText, "At least 8", 32);
		Ui.endBox();
		Ui.label(taken ? "That name is taken" : greeting != "" ? greeting : "Enter your name", 0);
	}

	static function panel() {
		Ui.beginPanel("panel");
		Ui.setWidth(UiSizing.FIXED, theme == SKINNED ? 560 : 460); // the skin's tabs are wider
		Ui.setPadding(30, 20);
		Ui.setGap(14);
		page = Ui.tabs("pages", "Main\nMore\nLevels\nList\nName", page);
		switch page {
			case 0: settings();
			case 1: choices();
			case 2: levels();
			case 3: list();
			case _: name();
		}
		Ui.endPanel();
	}

	/** The theme row: three toggles, one on. **/
	static function themes() {
		final labels = ["Plain", "Recolored", "Skinned"];
		Ui.beginBox("themes", UiDirection.ROW);
		Ui.setGap(8);
		for (i in 0...3)
			if (Ui.toggle(labels[i].toLowerCase(), labels[i], theme == i) != (theme == i))
				chosen = i;
		Ui.endBox();
	}

	static function frame() {
		if (App.canQuit() && Keyboard.isPressed(KeyboardKey.ESCAPE))
			App.quit();
		shown += Loop.getFrameDeltaTime();
		Ui.setAlpha(shown < 0.5 ? shown / 0.5 : 1);
		if (Ui.begin()) {
			panel();
			themes();
			if (asking)
				ask();
			Ui.end();
		}
		setTheme(chosen); // after the frame's UI is drawn: the style changes for the next

		// probes: what an autopilot expects on
		Probe.setValue("ui.page", page);
		Probe.setValue("ui.theme", theme);
		Probe.setValue("ui.volume", volume);
		Probe.setValue("ui.loaded", loaded);
		Probe.setValue("ui.asking", asking ? 1 : 0);
		Probe.setValue("ui.music", music ? 1 : 0);
	}
}
