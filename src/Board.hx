package mods.hero_quick_switch;

import account.FriendInfo;
import brain.assetRepository.AssetLoadingComponent;
import brain.assetRepository.SwfAsset;
import facade.DBFacade;
import gameMasterDictionary.GMSkin;
import mods.api.Context;
import mods.api.settings.KeyAction;
import openfl.display.MovieClip;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.filters.ColorMatrixFilter;
import openfl.events.KeyboardEvent;
import openfl.events.MouseEvent;
import openfl.text.TextField;
import openfl.text.TextFieldType;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;
import uI.portrait.PlayerPortraitView;

/**
 * The board: the two presets, Carry and Switch, each with its key, a hero and a friend. Clicking a hero
 * opens your heroes; clicking a friend opens your online friends (search box, A-Z or Z-A, scroll bar).
 * Dragged by its title. Built once; a picker is built when opened and thrown away when closed.
 */
class Board {
	public static final PRESETS:Array<String> = ["Carry", "Switch"];

	static inline var WIDTH = 650;

	/** Title bar, then the column names, then the two presets, then the status line. */
	static inline var TOP = 52;

	static inline var CELL = 62;

	static inline var GAP = 8;

	static inline var HEIGHT = TOP + 2 * (CELL + GAP) + 24;

	static inline var KEY_WIDTH = 88;

	static inline var HERO_WIDTH = 240;

	static inline var CAP_WIDTH = 72;

	/** Friend rows shown at once; the wheel or the scroll bar moves through the rest. */
	static inline var ROWS = 8;

	static inline var ROW = 36;

	static inline var BAR = 10;

	static inline var GOLD = 0xFFD24A;

	static inline var PURPLE = 0xD08CFF;

	static inline var GREEN = 0x8BE28B;

	static inline var GRAY = 0xBBBBBB;

	public var root(default, null):Sprite;

	var ctx:Context;

	var game:DBFacade;

	var main:Main;

	var keys:Array<KeyAction>;

	var loader:AssetLoadingComponent;

	var status:TextField;

	var keyLabels:Array<TextField> = [];

	var heroCells:Array<Cell> = [];

	var friendCells:Array<Cell> = [];

	var picker:Null<Sprite>;

	/** Which picker is open: "hero" or "friend", for preset `pickerIndex`. */
	var pickerKind:String = "";

	var pickerIndex:Int = -1;

	var search:Null<TextField>;

	var list:Null<Sprite>;

	var bar:Null<Sprite>;

	var thumb:Null<Sprite>;

	var thumbGrab:Float = 0;

	var matches:Array<Int> = [];

	var scroll:Int = 0;

	/** What the list's rows show now: they are drawn again only when it changes. */
	var drawn:String = "";

	/** Friends A to Z, or Z to A. */
	var descending:Bool = false;

	var dragX:Float = 0;

	var dragY:Float = 0;

	/** The game's portrait views on screen (Steam pictures): the board's two, an open list's rows. */
	var portraits:Array<PlayerPortraitView> = [];

	public function new(ctx:Context, game:DBFacade, main:Main, keys:Array<KeyAction>, x:Float, y:Float, shown:Bool) {
		this.ctx = ctx;
		this.game = game;
		this.main = main;
		this.keys = keys;
		loader = new AssetLoadingComponent(game);
		root = new Sprite();
		root.tabChildren = false;
		background(root, HEIGHT);

		var handle = new Sprite();
		handle.graphics.beginFill(0xFFFFFF, 0.001);
		handle.graphics.drawRect(0, 0, WIDTH - 44, 30);
		handle.graphics.endFill();
		handle.addChild(text("Hero Quick Switch", 12, 6, 300, 15, GOLD));
		handle.mouseChildren = false;
		handle.addEventListener(MouseEvent.MOUSE_DOWN, grab);
		root.addChild(handle);
		root.addChild(closeButton());

		var friendX = KEY_WIDTH + HERO_WIDTH + 8;
		root.addChild(text("KEY", 8, TOP - 18, KEY_WIDTH - 8, 10, 0x888888, true));
		root.addChild(text("HERO", KEY_WIDTH + 6, TOP - 18, 100, 10, 0x888888));
		root.addChild(text("FRIEND", friendX + 6, TOP - 18, 100, 10, 0x888888));
		for (i in 0...2) {
			var top = TOP + i * (CELL + GAP);
			keyLabels.push(keyCap(top));
			root.addChild(text(PRESETS[i], 8, top + 37, KEY_WIDTH - 8, 12, 0xFFFFFF, true));
			heroCells.push(cell(KEY_WIDTH, top, HERO_WIDTH, function() open("hero", i)));
			friendCells.push(cell(friendX, top, WIDTH - friendX - 8, function() open("friend", i)));
		}
		status = text("Click a hero or a friend to choose", 12, HEIGHT - 22, WIDTH - 24, 12, GRAY);
		root.addChild(status);
		// Clicks on the board never reach the game behind it.
		root.addEventListener(MouseEvent.MOUSE_DOWN, function(e:MouseEvent) e.stopPropagation());
		root.visible = shown;
		ctx.overlay.addChild(root);
		place(x, y);
	}

	public function dispose():Void {
		close();
		drop(null);
		stopThumb(null);
		if (root.parent != null)
			root.parent.removeChild(root);
		loader.destroy();
		dropPortraits();
	}

	public function show(value:Bool):Void {
		if (!value)
			close();
		root.visible = value;
		if (value) {
			refresh();
		} else {
			// Hidden, the board needs no picture: they are drawn again when it is shown.
			dropPortraits();
			for (c in friendCells)
				c.reset();
		}
	}

	public function say(message:String):Void {
		if (status.text != message)
			status.text = message == null ? "" : message;
	}

	/** Redraws what changed: keys, names, statuses and pictures. */
	public function refresh():Void {
		if (!root.visible)
			return;
		for (i in 0...2) {
			var key = keys[i].label;
			key = key == null || key == "" ? "-" : key;
			if (keyLabels[i].text != key)
				keyLabels[i].text = key;
			var hero = main.heroes[i];
			var info = main.owned(hero);
			var skin = info == null ? 0 : (info.skinId : Int);
			if (info == null) {
				heroCells[i].show("none", "Choose a hero", "", "", "", 0, null);
			} else {
				var heroTitle = main.heroName(hero);
				var heroLevel = "Lv " + main.level(info);
				var heroAsc = ascension(main.ascension(info));
				heroCells[i].show("skin" + skin, heroTitle, heroLevel, heroAsc, "", 0,
					function(into) heroIcon(skin, 50, into));
			}
			var id = main.friends[i];
			var f = main.friend(id);
			if (id == 0) {
				friendCells[i].show("none", "No friend", "", "", "switch hero only", GRAY, null);
			} else {
				var url = f == null ? "" : f.steamAvatarUrl;
				var fskin = f == null ? 0 : (f.skinId : Int);
				var title = f == null ? "Friend " + id : f.name;
				var place = where(f);
				var tint = color(f);
				friendCells[i].show(url + "|" + fskin, title, "", "", place, tint,
					function(into) friendPicture(url, fskin, 50, into));
			}
		}
		prunePortraits();
		if (pickerKind == "friend")
			filter();
	}

	static function ascension(level:Int):String {
		return level > 0 ? "Ascension " + level : "";
	}

	/**
	 * Where a friend is. Right after login the game cannot tell yet (its own lookups throw): the line
	 * stays empty until its next friend event, a moment later.
	 */
	static function where(f:Null<FriendInfo>):String {
		try {
			if (f == null || !f.isOnline())
				return "offline";
			if (!f.isInDungeon())
				return "online, in town";
			var name = f.dungeonName;
			return "in " + (name == null || name == "" ? "a dungeon" : name);
		} catch (e:Dynamic) {
			return "";
		}
	}

	static function color(f:Null<FriendInfo>):Int {
		try {
			return f != null && f.isInDungeon() ? GREEN : GRAY;
		} catch (e:Dynamic) {
			return GRAY;
		}
	}

	// --- Pickers ---------------------------------------------------------------------------------

	function open(kind:String, index:Int):Void {
		var same = pickerKind == kind && pickerIndex == index;
		close();
		if (same)
			return;
		pickerKind = kind;
		pickerIndex = index;
		var p = new Sprite();
		p.y = HEIGHT + 4;
		root.addChild(p);
		picker = p;
		if (kind == "hero")
			heroPicker(p);
		else
			friendPicker(p);
		place(root.x, root.y);
	}

	function close():Void {
		stopThumb(null);
		if (search != null) {
			search.removeEventListener(Event.CHANGE, onSearch);
			if (search.stage != null && search.stage.focus == search)
				search.stage.focus = null;
		}
		if (picker != null) {
			picker.removeEventListener(MouseEvent.MOUSE_WHEEL, onWheel);
			if (picker.parent != null)
				picker.parent.removeChild(picker);
		}
		picker = null;
		search = null;
		list = null;
		bar = null;
		thumb = null;
		matches = [];
		drawn = "";
		pickerKind = "";
		pickerIndex = -1;
		// The list's pictures are done with: only the board's own two stay.
		prunePortraits();
	}

	/** Every hero the game has: yours to pick, the others gray and locked. */
	function heroPicker(p:Sprite):Void {
		var heroes = main.allHeroes();
		var per = 4;
		var w = (WIDTH - 8) / per;
		var tall = 62;
		background(p, Math.ceil(heroes.length / per) * tall + 8);
		for (n in 0...heroes.length) {
			var gm = heroes[n];
			var hero:Int = cast gm.Id;
			var info = main.owned(hero);
			var x = 4 + (n % per) * w;
			var y = 4 + Std.int(n / per) * tall;
			var b = box(x, y, w - 4, tall - 4, info == null ? null : function() pick(hero));
			var icon = holder(b, 28, 29);
			b.addChild(text(gm.Name.toUpperCase(), 54, 6, w - 58, 10, info == null ? 0x777777 : 0xFFFFFF));
			if (info == null) {
				b.buttonMode = false;
				icon.alpha = 0.35;
				icon.filters = [new ColorMatrixFilter(GRAY_MATRIX)];
				b.addChild(text("Locked", 54, 24, w - 58, 12, 0x777777));
				var look = game.gameMaster.getSkinByConstant(gm.DefaultSkin);
				if (look != null)
					heroIcon(cast look.Id, 46, icon);
			} else {
				if (hero == main.heroes[pickerIndex])
					highlight(b, w - 4, tall - 4);
				heroIcon(info.skinId, 46, icon);
				b.addChild(text("Lv " + main.level(info), 54, 21, w - 58, 14, GOLD));
				var asc = ascension(main.ascension(info));
				if (asc != "")
					b.addChild(text(asc, 54, 40, w - 58, 11, PURPLE));
			}
			p.addChild(b);
		}
	}

	/** Turns a picture gray, as the game shows what is not unlocked. */
	static final GRAY_MATRIX:Array<Float> = [
		0.3, 0.59, 0.11, 0, 0,
		0.3, 0.59, 0.11, 0, 0,
		0.3, 0.59, 0.11, 0, 0,
		0, 0, 0, 1, 0
	];

	function friendPicker(p:Sprite):Void {
		background(p, 36 + ROWS * ROW + 8);
		var field = new TextField();
		field.type = TextFieldType.INPUT;
		field.defaultTextFormat = new TextFormat("_sans", 13, 0x000000);
		field.background = true;
		field.backgroundColor = 0xFFFFFF;
		field.border = true;
		field.x = 6;
		field.y = 6;
		field.width = WIDTH - 74;
		field.height = 22;
		field.maxChars = 24;
		field.addEventListener(Event.CHANGE, onSearch);
		// Typing goes to the box only, not to the game's own keys behind it.
		field.addEventListener(KeyboardEvent.KEY_DOWN, function(e:KeyboardEvent) e.stopPropagation());
		field.addEventListener(KeyboardEvent.KEY_UP, function(e:KeyboardEvent) e.stopPropagation());
		p.addChild(field);
		p.addChild(text("search", WIDTH - 126, 8, 50, 11, 0x888888));
		search = field;
		var order = box(WIDTH - 62, 6, 56, 22, null);
		var label = text(descending ? "Z-A" : "A-Z", 14, 2, 40, 13, GOLD);
		order.addChild(label);
		order.addEventListener(MouseEvent.CLICK, function(_) {
			descending = !descending;
			label.text = descending ? "Z-A" : "A-Z";
			scroll = 0;
			filter();
		});
		p.addChild(order);
		var l = new Sprite();
		l.y = 34;
		p.addChild(l);
		list = l;
		var track = new Sprite();
		track.x = WIDTH - BAR - 6;
		track.y = 34;
		track.addEventListener(MouseEvent.MOUSE_DOWN, onTrack);
		p.addChild(track);
		bar = track;
		var t = new Sprite();
		t.buttonMode = true;
		t.addEventListener(MouseEvent.MOUSE_DOWN, grabThumb);
		track.addChild(t);
		thumb = t;
		// The wheel is heard on the whole picker: the rows under the mouse change as it scrolls.
		p.addEventListener(MouseEvent.MOUSE_WHEEL, onWheel);
		scroll = 0;
		filter();
		if (field.stage != null)
			field.stage.focus = field;
	}

	function onSearch(_:Event):Void {
		scroll = 0;
		filter();
	}

	/** Smooth wheels send moves of 0 between the real ones: those must not scroll at all. */
	function onWheel(e:MouseEvent):Void {
		if (e.delta != 0)
			scrollTo(scroll + (e.delta > 0 ? -3 : 3));
	}

	function scrollTo(value:Int):Void {
		var next = Std.int(Math.max(0, Math.min(maxScroll(), value)));
		if (next != scroll) {
			scroll = next;
			rows();
		}
	}

	function maxScroll():Int {
		return Std.int(Math.max(0, matches.length - ROWS));
	}

	/** Online friends matching the search, by name (A to Z or Z to A); "No friend" on top. */
	function filter():Void {
		if (list == null)
			return;
		var words = search == null ? "" : StringTools.trim(search.text).toLowerCase();
		var online = [for (f in main.allFriends()) if (f.isOnline() && (words == "" || (f.name != null && f.name.toLowerCase().indexOf(words) >= 0))) f];
		// Each name's letters worked out once, not at every comparison.
		var sorted = [for (f in online) {id: (f.id : Int), key: letters(f.name)}];
		sorted.sort(function(a, b) {
			var order = compareLetters(a.key, b.key);
			return descending ? -order : order;
		});
		matches = [for (s in sorted) s.id];
		if (words == "")
			matches.unshift(0);
		scroll = Std.int(Math.max(0, Math.min(scroll, maxScroll())));
		rows();
	}

	/**
	 * Names in alphabet order, upper and lower case alike, letter by letter (the game's mod compiler does
	 * not order text with `<`), as they read on screen: see `letters`.
	 */
	static function compareLetters(x:Array<Int>, y:Array<Int>):Int {
		var n = x.length < y.length ? x.length : y.length;
		for (i in 0...n)
			if (x[i] != y[i])
				return x[i] - y[i];
		return x.length - y.length;
	}

	/**
	 * A name's letters and digits as they read, in lower case: full-width letters read as plain ones, and
	 * what is not a letter or digit is skipped (spaces, invisible marks, and the symbols and emoji some
	 * Steam names start with, such as a lightning sign, which the game's font does not even draw).
	 */
	static function letters(name:String):Array<Int> {
		var out:Array<Int> = [];
		if (name == null)
			return out;
		var low = name.toLowerCase();
		for (i in 0...low.length) {
			var c:Int = low.charCodeAt(i);
			if (c >= 0xFF01 && c <= 0xFF5E)
				c -= 0xFEE0;
			if (c >= 65 && c <= 90)
				c += 32;
			if (isLetter(c))
				out.push(c);
		}
		return out;
	}

	static function isLetter(c:Int):Bool {
		if (c < 128)
			return (c >= 48 && c <= 57) || (c >= 97 && c <= 122);
		if (c < 0xC0 || c == 0xD7 || c == 0xF7)
			return false;
		// Punctuation, arrows, symbols and dingbats; CJK punctuation; surrogates, private use and
		// variation selectors; emoji.
		return !((c >= 0x2000 && c <= 0x2BFF) || (c >= 0x3000 && c <= 0x303F) || (c >= 0xD800 && c <= 0xF8FF)
			|| (c >= 0xFE00 && c <= 0xFE0F) || c == 0xFEFF || c >= 0x1F000);
	}

	/** Draws the visible rows only, so pictures are fetched for what is on screen. */
	function rows():Void {
		// Friend events come often (any friend online, offline, in or out of a dungeon): the rows, and
		// their pictures, are rebuilt only when what they show changed.
		var shown = [scroll, matches.length, main.friends[pickerIndex]].join(",");
		for (n in scroll...Std.int(Math.min(matches.length, scroll + ROWS))) {
			var f = main.friend(matches[n]);
			shown += "|" + matches[n] + (f == null ? "" : "," + f.name + "," + f.skinId + "," + f.steamAvatarUrl + "," + where(f));
		}
		if (shown == drawn)
			return;
		drawn = shown;
		while (list.numChildren > 0)
			list.removeChildAt(0);
		prunePortraits();
		drawBar();
		if (matches.length == 0) {
			list.addChild(text("No online friend found", 10, 6, WIDTH - 20, 12, 0xBBBBBB));
			return;
		}
		var width = WIDTH - 12 - (matches.length > ROWS ? BAR + 6 : 0);
		for (n in scroll...Std.int(Math.min(matches.length, scroll + ROWS))) {
			var id = matches[n];
			var f = main.friend(id);
			var b = box(6, (n - scroll) * ROW, width, ROW - 2, function() pick(id));
			if (id == main.friends[pickerIndex])
				highlight(b, width, ROW - 2);
			if (id == 0) {
				b.addChild(text("No friend (switch hero only)", 52, 9, 300, 12, 0xFFFFFF));
			} else {
				friendPicture(f == null ? "" : f.steamAvatarUrl, f == null ? 0 : (f.skinId : Int), 30, holder(b, 22, 17));
				b.addChild(text(f == null ? "Friend " + id : f.name, 52, 9, 270, 13, 0xFFFFFF));
				b.addChild(text(where(f), 330, 10, width - 336, 11, color(f)));
			}
			list.addChild(b);
		}
	}

	/** The scroll bar: hidden when every row fits. */
	function drawBar():Void {
		if (bar == null || thumb == null)
			return;
		var track = ROWS * ROW - 2;
		bar.visible = matches.length > ROWS;
		bar.graphics.clear();
		thumb.graphics.clear();
		if (!bar.visible)
			return;
		bar.graphics.beginFill(0xFFFFFF, 0.12);
		bar.graphics.drawRoundRect(0, 0, BAR, track, BAR, BAR);
		bar.graphics.endFill();
		var size = Math.max(24, track * ROWS / matches.length);
		thumb.graphics.beginFill(GOLD, 0.9);
		thumb.graphics.drawRoundRect(0, 0, BAR, size, BAR, BAR);
		thumb.graphics.endFill();
		thumb.y = maxScroll() == 0 ? 0 : (track - size) * scroll / maxScroll();
	}

	/** A click on the bar, off the thumb: a page up or down. */
	function onTrack(e:MouseEvent):Void {
		if (e.target != bar || thumb == null)
			return;
		scrollTo(scroll + (bar.mouseY < thumb.y ? -ROWS : ROWS));
	}

	function grabThumb(e:MouseEvent):Void {
		if (thumb == null || root.stage == null)
			return;
		e.stopPropagation();
		thumbGrab = thumb.mouseY;
		// Heard first (capture), so a game screen under the mouse cannot keep the release from us.
		root.stage.addEventListener(MouseEvent.MOUSE_MOVE, moveThumb, true);
		root.stage.addEventListener(MouseEvent.MOUSE_UP, stopThumb, true);
	}

	function moveThumb(e:MouseEvent):Void {
		// A release we did not hear (outside the window): the drag is over.
		if (!e.buttonDown) {
			stopThumb(null);
			return;
		}
		if (bar == null || thumb == null)
			return;
		var room = ROWS * ROW - 2 - thumb.height;
		if (room <= 0)
			return;
		var y = Math.max(0, Math.min(room, bar.mouseY - thumbGrab));
		scrollTo(Math.round(y / room * maxScroll()));
	}

	function stopThumb(_:MouseEvent):Void {
		if (root.stage == null)
			return;
		root.stage.removeEventListener(MouseEvent.MOUSE_MOVE, moveThumb, true);
		root.stage.removeEventListener(MouseEvent.MOUSE_UP, stopThumb, true);
	}

	function pick(value:Int):Void {
		if (pickerKind == "hero")
			main.heroes[pickerIndex] = value;
		else
			main.friends[pickerIndex] = value;
		close();
		main.changed();
	}

	// --- Drawing ---------------------------------------------------------------------------------

	static function background(p:Sprite, height:Float):Void {
		p.graphics.beginFill(0x000000, 0.85);
		p.graphics.drawRoundRect(0, 0, WIDTH, height, 12, 12);
		p.graphics.endFill();
	}

	/** The red X that hides the board, brighter under the mouse. */
	function closeButton():Sprite {
		var b = box(WIDTH - 36, 6, 28, 22, function() main.toggle());
		var x = text("X", 0, 2, 28, 13, 0xFF5A5A, true);
		b.addChild(x);
		var paint = function(over:Bool) {
			b.graphics.clear();
			b.graphics.beginFill(0xD42020, over ? 1 : 0.25);
			b.graphics.drawRoundRect(0, 0, 28, 22, 6, 6);
			b.graphics.endFill();
			x.textColor = over ? 0xFFFFFF : 0xFF5A5A;
		};
		paint(false);
		b.addEventListener(MouseEvent.ROLL_OVER, function(_) paint(true));
		b.addEventListener(MouseEvent.ROLL_OUT, function(_) paint(false));
		return b;
	}

	/** A preset's key, written as the MODS page shows it (a letter, "5", "SHIFT+R"), on a key cap. */
	function keyCap(top:Float):TextField {
		var cap = new Sprite();
		cap.x = (KEY_WIDTH - CAP_WIDTH) / 2;
		cap.y = top + 6;
		cap.graphics.lineStyle(1, GOLD, 0.8);
		cap.graphics.beginFill(0xFFFFFF, 0.08);
		cap.graphics.drawRoundRect(0, 0, CAP_WIDTH, 26, 8, 8);
		cap.graphics.endFill();
		cap.mouseEnabled = false;
		cap.mouseChildren = false;
		var label = text("", 0, 4, CAP_WIDTH, 13, GOLD, true);
		cap.addChild(label);
		root.addChild(cap);
		return label;
	}

	function cell(x:Float, y:Float, width:Float, press:Void->Void):Cell {
		var b = box(x, y, width, CELL, press);
		root.addChild(b);
		return new Cell(b, width);
	}

	/**
	 * A clickable box. It never takes the keyboard focus: a clicked box that then goes away (a closed
	 * list) would keep it, and the keys would reach neither the game nor the mod until a click elsewhere.
	 */
	function box(x:Float, y:Float, width:Float, height:Float, press:Null<Void->Void>):Sprite {
		var b = new Sprite();
		b.graphics.beginFill(0xFFFFFF, 0.1);
		b.graphics.drawRoundRect(0, 0, width, height, 8, 8);
		b.graphics.endFill();
		b.x = x;
		b.y = y;
		b.buttonMode = true;
		b.tabEnabled = false;
		b.mouseChildren = false;
		b.addEventListener(MouseEvent.CLICK, function(_) {
			if (b.stage != null && b.stage.focus != null && b.stage.focus != search)
				b.stage.focus = null;
			if (press != null)
				press();
		});
		return b;
	}

	static function highlight(b:Sprite, width:Float, height:Float):Void {
		b.graphics.lineStyle(2, GOLD);
		b.graphics.drawRoundRect(1, 1, width - 2, height - 2, 8, 8);
	}

	public static function text(value:String, x:Float, y:Float, width:Float, size:Int, color:Int, centred:Bool = false):TextField {
		var field = new TextField();
		var format = new TextFormat("_sans", size, color, true);
		if (centred)
			format.align = TextFormatAlign.CENTER;
		field.defaultTextFormat = format;
		field.selectable = false;
		field.mouseEnabled = false;
		field.x = x;
		field.y = y;
		field.width = width;
		field.height = size + 8;
		field.text = value == null ? "" : value;
		return field;
	}

	/** A holder for a picture, centred at (cx, cy) in `into`. */
	public static function holder(into:Sprite, cx:Float, cy:Float):Sprite {
		var h = new Sprite();
		h.x = cx;
		h.y = cy;
		h.mouseEnabled = false;
		h.mouseChildren = false;
		into.addChild(h);
		return h;
	}

	/** A hero's round icon (its skin's), centred in `into`. The game's loader keeps each swf once. */
	function heroIcon(skinId:Int, size:Float, into:Sprite):Void {
		var skin:GMSkin = skinId > 0 ? game.gameMaster.getSkinByType(cast skinId) : null;
		if (skin == null || skin.UISwfFilepath == null || skin.IconName == null)
			return;
		loader.getSwfAsset(DBFacade.buildFullDownloadPath(skin.UISwfFilepath), function(asset:SwfAsset) {
			var type:Dynamic = asset.getClass(skin.IconName);
			if (type == null || into.parent == null)
				return;
			var clip:MovieClip = cast ASCompat.createInstance(type, []);
			var bounds = clip.getBounds(clip);
			var scale = size / Math.max(bounds.width, bounds.height);
			clip.scaleX = clip.scaleY = scale;
			clip.x = -(bounds.x + bounds.width / 2) * scale;
			clip.y = -(bounds.y + bounds.height / 2) * scale;
			into.addChild(clip);
		});
	}

	/**
	 * A friend's Steam picture, with the hero they play as a small icon on its corner. The picture is the
	 * game's own portrait view, the one its friend list and toasts use: it shows the hero until the game
	 * has the Steam picture (from its own cache), and the mod itself loads nothing from the internet.
	 */
	function friendPicture(url:String, skinId:Int, size:Float, into:Sprite):Void {
		var view = new PlayerPortraitView(game, size, false);
		view.update(cast skinId, url);
		into.addChild(view);
		portraits.push(view);
		heroIcon(skinId, size * 0.5, holder(into, size * 0.38, size * 0.38));
	}

	/** Lets go of the portrait views no longer on the board (a redrawn box, scrolled or closed rows). */
	function prunePortraits():Void {
		var kept:Array<PlayerPortraitView> = [];
		for (view in portraits)
			if (onBoard(view))
				kept.push(view);
			else
				view.destroy();
		portraits = kept;
	}

	function onBoard(view:PlayerPortraitView):Bool {
		var p = view.parent;
		while (p != null) {
			if (p == root)
				return true;
			p = p.parent;
		}
		return false;
	}

	/** Lets go of every portrait view: the board is hidden or gone. */
	function dropPortraits():Void {
		for (view in portraits)
			view.destroy();
		portraits = [];
	}

	// --- Moving ----------------------------------------------------------------------------------

	function grab(_:MouseEvent):Void {
		if (root.stage == null)
			return;
		// In the overlay's own space (DRH scales it to 1920x1080), not window pixels.
		dragX = root.x - root.parent.mouseX;
		dragY = root.y - root.parent.mouseY;
		root.stage.addEventListener(MouseEvent.MOUSE_MOVE, drag, true);
		root.stage.addEventListener(MouseEvent.MOUSE_UP, drop, true);
	}

	function drag(e:MouseEvent):Void {
		if (!e.buttonDown) {
			drop(e);
			return;
		}
		if (root.parent != null)
			place(root.parent.mouseX + dragX, root.parent.mouseY + dragY);
	}

	function drop(event:MouseEvent):Void {
		if (root.stage == null)
			return;
		root.stage.removeEventListener(MouseEvent.MOUSE_MOVE, drag, true);
		root.stage.removeEventListener(MouseEvent.MOUSE_UP, drop, true);
		if (event != null)
			main.save();
	}

	/** Keeps the board, and its open picker, on screen. */
	function place(x:Float, y:Float):Void {
		var height = picker == null ? HEIGHT : picker.y + picker.height;
		root.x = Math.max(0, Math.min(ctx.viewWidth - WIDTH, x));
		root.y = Math.max(0, Math.min(ctx.viewHeight - height, y));
	}
}

/**
 * A preset's hero or friend box: picture, name, then a gold level and purple ascension (a hero) or a
 * status line (a friend). Redrawn only when it changed.
 */
class Cell {
	var box:Sprite;

	var name:TextField;

	var level:TextField;

	var asc:TextField;

	var line:TextField;

	var picture:String = "-";

	var lineColor:Int = 0xBBBBBB;

	var holder:Null<Sprite>;

	public function new(box:Sprite, width:Float) {
		this.box = box;
		name = Board.text("", 66, 8, width - 72, 14, 0xFFFFFF);
		level = Board.text("", 66, 31, 74, 15, 0xFFD24A);
		asc = Board.text("", 140, 34, width - 146, 12, 0xD08CFF);
		line = Board.text("", 66, 33, width - 72, 12, 0xBBBBBB);
		for (f in [name, level, asc, line])
			box.addChild(f);
	}

	/** Draws the picture again on the next `show`. */
	public function reset():Void {
		picture = "-";
	}

	/** `key` names the picture: it is drawn again only when it changes. */
	public function show(key:String, title:String, lv:String, ascension:String, sub:String, subColor:Int, draw:Null<Sprite->Void>):Void {
		set(name, title);
		set(level, lv);
		set(asc, ascension);
		set(line, sub);
		if (subColor != 0 && lineColor != subColor) {
			lineColor = subColor;
			line.textColor = subColor;
		}
		if (key == picture)
			return;
		picture = key;
		if (holder != null)
			box.removeChild(holder);
		holder = draw == null ? null : Board.holder(box, 32, 31);
		if (draw != null)
			draw(holder);
	}

	/** Right after login the game may not have a friend's name yet: an empty line until it does. */
	static function set(field:TextField, value:String):Void {
		if (value == null)
			value = "";
		if (field.text != value)
			field.text = value;
	}
}
