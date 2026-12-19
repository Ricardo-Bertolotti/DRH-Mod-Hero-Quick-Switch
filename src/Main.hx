package mods.hero_quick_switch;

import account.AvatarInfo;
import account.FriendInfo;
import facade.DBFacade;
import gameMasterDictionary.GMHero;
import gameMasterDictionary.GMMapNode;
import haxe.Json;
import haxe.Timer;
import mods.api.Context;
import mods.api.Mod;
import mods.api.settings.KeyAction;
import openfl.events.Event;

/**
 * Two presets of a hero and a friend on a small movable board. A preset's key switches to its hero (the
 * Tavern's own call) and joins its friend's dungeon (the friend list's call, after its maintenance check).
 * Both work everywhere: in a dungeon they first leave it (the exit button's call). Never from floor 2 of an
 * Ultimate Rampage, whose run a leave would lose. Only what the player could click: one request
 * each, nothing repeated. Nothing runs between key presses, clicks and the game's friend events.
 */
class Main extends Mod {
	/** The server answers a hero switch in well under a second: past this, the preset gives up. */
	static inline var SWITCH_TIMEOUT_MS = 15000;

	/** The game's events for a friend coming online or going offline, and entering or leaving a dungeon. */
	static final FRIEND_EVENTS = ["FRIEND_STATUS_EVENT", "FRIEND_DUNGEON_STATUS_EVENT"];

	public var heroes:Array<Int> = [0, 0];

	public var friends:Array<Int> = [0, 0];

	var ctx:Context;

	var game:Null<DBFacade>;

	var board:Null<Board>;

	/** The preset being run (0 or 1), -1 when idle. */
	var pending:Int = -1;

	/**
	 * Left the dungeon and the account is reloaded, but the town is not entered: the switch and the join
	 * run from there, straight to the friend's dungeon. Anything that stops them must enter the town.
	 */
	var between:Bool = false;

	var waitingSwitch:Bool = false;

	var timeout:Null<Timer>;

	var onSwitchedListener:Event->Void;

	var onFriendListener:Event->Void;

	/** On an Ultimate Rampage from its floor 2, until the town: a leave would lose the run. */
	var deepRampage:Bool = false;

	/** The last message logged: a held or repeated key logs it once, not on every press. */
	var lastSaid:String = "";

	/** Carry's and Switch's keys: the board shows what each is bound to. */
	var keys:Array<KeyAction> = [];

	override public function init(ctx:Context):Void {
		this.ctx = ctx;
		// The api keeps these quiet while a text field (the board's search box, the chat) has the keyboard.
		ctx.keys.action("board", "Hero switch board", "Shows or hides the Hero Quick Switch board.", 52).onPress(toggle);
		keys = [
			ctx.keys.action("carry", "Carry", "Switch hero and join the friend (leaves first).", 53),
			ctx.keys.action("switch", "Switch", "Switch hero and join the friend (leaves first).", 54)
		];
		keys[0].onPress(function() run(0));
		keys[1].onPress(function() run(1));
		ctx.onTownEnter(function() {
			deepRampage = false;
			if (board != null)
				board.refresh();
		});
		ctx.onFloorEnter(function(floor) {
			deepRampage = floor.number >= 2 && rampage(floor.map);
		});
	}

	override public function ready(ctx:Context):Void {
		game = ctx.core.facade;
		onSwitchedListener = onSwitched;
		onFriendListener = function(_) if (board != null) board.refresh();
		for (name in FRIEND_EVENTS)
			game.eventManager.addEventListener(name, onFriendListener);
		var saved = load();
		board = new Board(ctx, game, this, keys, saved.x, saved.y, saved.shown);
		board.refresh();
	}

	override public function dispose():Void {
		var stranded = between;
		stopWaiting();
		pending = -1;
		between = false;
		if (stranded && game != null)
			game.mainStateMachine.enterTownState();
		if (game != null && onFriendListener != null)
			for (name in FRIEND_EVENTS)
				game.eventManager.removeEventListener(name, onFriendListener);
		if (board != null)
			board.dispose();
		board = null;
		game = null;
	}

	// --- Presets ---------------------------------------------------------------------------------

	function run(index:Int):Void {
		if (game == null)
			return;
		var preset = Board.PRESETS[index];
		if (pending >= 0) {
			say("Busy with " + Board.PRESETS[pending]);
			return;
		}
		if (owned(heroes[index]) == null) {
			say(preset + ": choose a hero on the board");
			return;
		}
		var state = game.mainStateMachine.currentStateName;
		if (state == "RunState") {
			var results = game.menuNavigationController.getTopUILayer() == "DISTRIBUTED_DUNGEON_SUMMARY";
			// From floor 2 of an Ultimate Rampage a leave cannot be undone: the keys do nothing there.
			if (deepRampage && !results) {
				say("Off in Ultimate Rampage from floor 2, so the run is not lost");
				return;
			}
			pending = index;
			say("Leaving the dungeon...");
			// Once the account is reloaded, the game would enter the town; instead the switch and the join
			// run from there (as Party Auto Join does). No town screen is built just to be left at once,
			// which is faster and spares the game's town entry slide, which breaks when left mid-way.
			var machine = game.mainStateMachine;
			machine.setOneShotReloadTownCallback(function() {
				if (game == null || pending < 0) {
					machine.enterTownState();
					return;
				}
				stopWaiting();
				between = true;
				switchHero();
			});
			// Should the exit never complete, the preset lets go and the game's own way back is restored.
			timeout = Timer.delay(function() {
				timeout = null;
				if (pending >= 0 && !between) {
					machine.setOneShotReloadTownCallback(machine.enterTownState);
					finish("Leaving took too long: stopped");
				}
			}, SWITCH_TIMEOUT_MS);
			// As the results screen's own exit does: its menu layer goes with it.
			if (results)
				game.menuNavigationController.removeLayer("DISTRIBUTED_DUNGEON_SUMMARY");
			game.mDistributedObjectManager.mMatchMaker.RequestExit();
			game.dbAccountInfo.dbAccountParams.flushParams();
			return;
		}
		if (state != "TownState") {
			say("Wait until you are in town or in a dungeon");
			return;
		}
		pending = index;
		switchHero();
	}

	function switchHero():Void {
		var hero = heroes[pending];
		var active = game.dbAccountInfo.activeAvatarInfo;
		if (active != null && (active.avatarType : Int) == hero) {
			join();
			return;
		}
		if (owned(hero) == null) {
			finish("You do not own " + heroName(hero));
			return;
		}
		say("Switching to " + heroName(hero) + "...");
		waitingSwitch = true;
		game.eventManager.addEventListener("ACTIVE_AVATAR_CHANGED_EVENT", onSwitchedListener);
		timeout = Timer.delay(function() {
			timeout = null;
			if (waitingSwitch)
				finish("The hero switch got no answer");
		}, SWITCH_TIMEOUT_MS);
		game.dbAccountInfo.changeActiveAvatarRPC(cast hero);
	}

	/** The server confirmed an active hero: when it is the preset's, go on. */
	function onSwitched(_:Event):Void {
		var active = game == null ? null : game.dbAccountInfo.activeAvatarInfo;
		if (pending < 0 || active == null || (active.avatarType : Int) != heroes[pending])
			return;
		stopWaiting();
		join();
	}

	function join():Void {
		var hero = heroName(heroes[pending]);
		var id = friends[pending];
		if (id == 0) {
			finish("Now playing " + hero);
			return;
		}
		var f = friend(id);
		var name = f == null ? "friend " + id : f.name;
		if (f == null || !f.isInDungeon()) {
			finish(hero + " ready; " + name + " is not in a dungeon");
			return;
		}
		var active = game.dbAccountInfo.activeAvatarInfo;
		if (active == null || game.dbAccountInfo.inventoryInfo.getEquipedItemsOnAvatar(active.id).length == 0) {
			finish(hero + " has no weapon equipped");
			return;
		}
		if (!between && game.mainStateMachine.currentStateName != "TownState") {
			finish("Not in town any more: join stopped");
			return;
		}
		var fromDungeon = between;
		finish("Joining " + name + " as " + hero, true);
		var enter = function() {
			if (game != null)
				game.mainStateMachine.enterLoadingScreenState(0, "", cast id);
		};
		// From a dungeon the game is still reloading, not in the town, and a join held for the maintenance
		// check is only given back in the town: it would be dropped and leave the reload screen stuck.
		if (fromDungeon) {
			enter();
			return;
		}
		// From the town, as the friend list does: held at most 3 s while the game checks for a maintenance.
		game.playerActivityCount.afterMaintenanceCheck(enter);
	}

	/** Ends the preset. Stopped between the dungeon and the town, it goes on to the town as usual. */
	function finish(message:String, joining:Bool = false):Void {
		var stranded = between && !joining;
		stopWaiting();
		pending = -1;
		between = false;
		say(message);
		if (stranded && game != null)
			game.mainStateMachine.enterTownState();
	}

	function stopWaiting():Void {
		if (waitingSwitch && game != null)
			game.eventManager.removeEventListener("ACTIVE_AVATAR_CHANGED_EVENT", onSwitchedListener);
		waitingSwitch = false;
		if (timeout != null)
			timeout.stop();
		timeout = null;
	}

	function say(message:String):Void {
		if (message != lastSaid)
			ctx.log(message);
		lastSaid = message;
		if (board != null)
			board.say(message);
	}

	// --- For the board ---------------------------------------------------------------------------

	public function owned(hero:Int):Null<AvatarInfo> {
		if (game == null || hero == 0 || game.dbAccountInfo == null || game.dbAccountInfo.inventoryInfo == null)
			return null;
		return game.dbAccountInfo.inventoryInfo.getAvatarInfoForHeroType(cast hero);
	}

	/**
	 * Every hero the game has, by id (the Tavern's order), read from the game's own table so a new hero
	 * shows up without a mod update. Read when needed, never kept.
	 */
	public function allHeroes():Array<GMHero> {
		if (game == null || game.gameMaster == null || game.gameMaster.heroById == null)
			return [];
		var list:Array<GMHero> = [for (h in game.gameMaster.heroById.toArray()) cast h];
		list.sort(function(a, b) return (a.Id : Int) - (b.Id : Int));
		return list;
	}

	/** A map node constant of an Ultimate Rampage. */
	function rampage(map:String):Bool {
		if (game == null || game.gameMaster == null || map == null || map == "")
			return false;
		var node:Null<GMMapNode> = cast game.gameMaster.mapNodeByConstant.itemFor(map);
		return node != null && node.IsInfiniteDungeon;
	}

	public function heroName(hero:Int):String {
		var all = allHeroes();
		for (h in all)
			if ((h.Id : Int) == hero)
				return h.Name.toUpperCase();
		return "no hero";
	}

	public function level(info:AvatarInfo):Int {
		return cast info.cloutLevel;
	}

	public function ascension(info:AvatarInfo):Int {
		return cast info.mAscensionLevel;
	}

	public function friend(id:Int):Null<FriendInfo> {
		if (game == null || id == 0 || game.dbAccountInfo == null || game.dbAccountInfo.friendInfos == null)
			return null;
		return cast game.dbAccountInfo.friendInfos.itemFor(id);
	}

	public function allFriends():Array<FriendInfo> {
		if (game == null || game.dbAccountInfo == null || game.dbAccountInfo.friendInfos == null)
			return [];
		var me:Int = cast game.dbAccountInfo.id;
		return [for (item in game.dbAccountInfo.friendInfos.toArray()) if (item != null && ((cast item : FriendInfo).id : Int) != me) cast item];
	}

	public function toggle():Void {
		if (board == null)
			return;
		board.show(!board.root.visible);
		save();
	}

	public function changed():Void {
		if (board != null)
			board.refresh();
		save();
	}

	// --- Saved board -----------------------------------------------------------------------------

	function file():String {
		return ctx.data + "/board.json";
	}

	/** The saved presets (into `heroes` and `friends`) and the board's place and visibility. */
	function load():{x:Float, y:Float, shown:Bool} {
		var out = {x: ctx.viewWidth - 600.0, y: 140.0, shown: true};
		try {
			if (!sys.FileSystem.exists(file()))
				return out;
			var read:Dynamic = Json.parse(sys.io.File.getContent(file()));
			out.x = read.x;
			out.y = read.y;
			out.shown = read.shown;
			heroes = [Std.int(read.heroes[0]), Std.int(read.heroes[1])];
			friends = [Std.int(read.friends[0]), Std.int(read.friends[1])];
		} catch (e:Dynamic) {
			ctx.log("board.json unreadable, starting fresh: " + e);
		}
		return out;
	}

	public function save():Void {
		if (board == null)
			return;
		try {
			sys.io.File.saveContent(file(), Json.stringify({
				x: Math.round(board.root.x),
				y: Math.round(board.root.y),
				shown: board.root.visible,
				heroes: heroes,
				friends: friends
			}));
		} catch (e:Dynamic) {
			ctx.log("could not save the board: " + e);
		}
	}
}
