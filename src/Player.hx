package mods.dungeon_replay_cinema;

import account.AvatarInfo;
import actor.ActorGameObject;
import actor.stateMachine.ActorReviveState;
import brain.gameObject.GameObject;
import brain.render.tweens.TweeningProxy;
import brain.stateMachine.State;
import brain.stateMachine.StateMachine;
import brain.workLoop.Task;
import distributedObjects.HeroGameObject;
import distributedObjects.HeroGameObjectOwner;
import distributedObjects.MatchMaker;
import facade.DBFacade;
import generatedCode.AttackChoreography;
import generatedCode.GeneratedDcSocket;
import generatedCode.MatchMakerNetworkComponent;
import haxe.io.Bytes;
import networkCode.DcNetworkPacket;
import openfl.Lib;
import openfl.geom.Vector3D;
import stateMachine.mainStateMachine.TownState;
import steamAchievements.SteamAchievementsManager;

/**
 * Plays a recording: the game enters a dungeon as usual, but talks to a connection of its own that leads
 * nowhere. That one gets the recorded messages, and drops whatever the game sends. The live connection stays as
 * it is, in town.
 */
class Player {
	/** The playback goes on without the game after this long at a point, in milliseconds. */
	static inline final POINT_WAIT = 45000;

	/** How often the live connection hears from a game that stands still, in milliseconds. */
	static inline final ALIVE_EVERY = 5000;

	/** After a jump, the sounds of all that appears at once stay out, in milliseconds. */
	static inline final HUSH = 700;

	/** A new floor is filled without the game asking for its hero after this long, in milliseconds. */
	static inline final FLOOR_WAIT = 15000;

	/** The most a replay waits for its first message, in milliseconds. */
	static inline final LEAD_IN = 3000;

	/** A longer way than this between two places is a jump, not a walk. */
	static inline final JUMP = 250.0;

	public var playing(default, null):Bool = false;

	public var paused(default, null):Bool = false;

	/** Played to its end: the last picture stays. */
	public var ended(default, null):Bool = false;

	/** Where the playback is in the recording, in milliseconds. */
	var time:Float = 0;

	var tape:Tape;

	var facade:DBFacade;

	var log:String->Void;

	var speeds:Array<Float> = [0.25, 0.5, 1, 2, 4];

	var speedIndex = 2;

	var socket:GeneratedDcSocket;

	var matchMaker:MatchMaker;

	var liveLink:MatchMakerNetworkComponent;

	var achievements:SteamAchievementsManager;

	var ticker:Task;

	var next = 0;

	var pointAt = 0;

	var placeAt = 0;

	var waited = 0.0;

	/** How often the game reached each point and the recording did not yet. */
	var reached:Array<Int> = [0, 0, 0, 0];

	/** Objects of this replay, by id. */
	var created:Map<Int, Int> = new Map();

	var heroId = 0;

	var lastFrame = 0;

	var aliveAt = 0;

	var clockRest = 0.0;

	var stopping = false;

	/** The moment it jumps to, or -1. */
	var target = -1.0;

	var timeline:Timeline;

	var ledger:Ledger;

	/** The dungeon as given to the game, taken on at each jump. */
	var live:Moment;

	/** A jump that waits for its new floor to be built, or null. */
	var jumping:Jump;

	var jumpSince = 0;

	/** The own hero's values as it was made, for a jump back to before they changed. */
	var firstHp = 0;

	var firstMana = 0;

	var firstBuster = 0;

	var firstExperience = 0;

	/** When the sounds come back, or 0. */
	var loudAt = 0;

	/** The sound effects' volume before a jump, or -1. */
	var volume = -1.0;

	/** The account's own hero choice, while the recorded hero takes its place. */
	var chosenHero:AvatarInfo;

	var errors = 0;

	public var speed(get, never):Float;

	function get_speed():Float {
		return paused ? 0 : speeds[speedIndex];
	}

	public function new(facade:DBFacade, log:String->Void) {
		this.facade = facade;
		this.log = log;
	}

	/** Starts it, or says why not. */
	public function play(tape:Tape):String {
		var manager = facade.mDistributedObjectManager;
		if (tape.header.version > Tape.ROOM_VERSION || tape.header.protocol != Std.string(manager.socket.getDcHash()))
			return "This replay is from another version of the game.";
		var account = facade.dbAccountInfo;
		var heroOf:Int = Std.parseInt(tape.header.avatar);
		var found:Dynamic = account.inventoryInfo.getAvatarInfoForAvatarInstanceId(heroOf);
		if (!Std.isOfType(found, AvatarInfo))
			return "The hero of this replay is not on this account.";
		if (tape.shownAt < 0)
			return "This replay is empty.";
		watched = 0;
		this.tape = tape;
		errors = 0;
		speedIndex = 2;
		paused = false;
		stopping = false;
		target = -1;
		jumping = null;
		timeline = new Timeline(tape);
		ledger = new Ledger(facade, tape);
		live = null;
		matchMaker = manager.mMatchMaker;
		liveLink = @:privateAccess matchMaker.netIface;
		// Steam's achievements count nothing of a replay
		achievements = facade.steamAchievementsManager;
		facade.steamAchievementsManager = null;
		var recorded:AvatarInfo = found;
		chosenHero = account.activeAvatarInfo;
		@:privateAccess account.mActiveAvatar = recorded;
		tell("start");
		var main = facade.mainStateMachine;
		var town:TownState = Std.downcast(main.currentState, TownState);
		var machine = town == null ? null : town.townStateMachine;
		var screen = machine == null ? null : machine.currentState;
		townScreen = screen;
		lastFrame = Lib.getTimer();
		playing = true;
		ticker = facade.preRenderWorkManager.doEveryFrame(tick);
		log("playing " + tape.header.mapName + ", " + tape.kinds.length + " messages, " + Library.clock(length()));
		begin();
		if (townScreen != null)
			leaveTown(machine, screen);
		return null;
	}

	/** The town's screen a replay started from, until the mods heard that it closed; else null. */
	var townScreen:State;

	/** The game tells the mods that a screen closes: from DRH 22 on also when it leaves town from there. */
	public function screenClosed(screen:State):Void {
		if (screen == townScreen)
			townScreen = null;
	}

	/**
	 * Up to DRH 21 the game closes the town's screen without telling the mods when it leaves town from there (a
	 * dungeon is always entered from the map): this tells them, so their buttons on it go and come back.
	 */
	function leaveTown(machine:StateMachine, screen:State):Void {
		townScreen = null;
		try {
			@:privateAccess modding.Host.stateExited(machine, screen);
		} catch (e:Dynamic) {
			failed("leaving town", e);
		}
	}

	/** Enters the recorded dungeon. */
	function begin():Void {
		next = 0;
		pointAt = 0;
		placeAt = 0;
		time = leadIn();
		waited = 0;
		clockRest = 0;
		reached = [0, 0, 0, 0];
		created = new Map();
		heroId = 0;
		ended = false;
		ownTiles();
		// Never connected: it has no line, so what the game sends through it goes nowhere
		socket = new GeneratedDcSocket(facade, "", 0, "", "", 0);
		@:privateAccess matchMaker.netIface = new MatchMakerNetworkComponent(matchMaker, socket, matchMaker.id);
		var map:Int = tape.header.map;
		var type:String = tape.header.nodeType;
		var node = map == 0 ? null : facade.gameMaster.getMapNode(cast map);
		if (node != null && node.StorySwfPath != null && node.StorySwfPath != "") {
			// The tutorial shows a film before its loading screen: the replay's first messages would come and go
			// meanwhile. The loading screen shows it for its map only, and needs that for nothing else here.
			@:privateAccess facade.mainStateMachine.mLoadingScreenState.mapNodeID = cast 0;
			map = 0;
		}
		facade.mainStateMachine.enterLoadingScreenState(map, type, 0, 0, false, false);
	}

	/** Tiles of a room that another mod made: the game has them in no file. They go with the dungeon. */
	function ownTiles():Void {
		for (text in tape.tiles) {
			var set:Dynamic = haxe.Json.parse(text);
			var name:String = set.name;
			if (facade.getTileLibraryJson(name) == null)
				facade.AddTileLibraryJson(name, new brain.assetRepository.JsonAsset(haxe.Json.stringify(set.tiles)));
		}
	}

	/** Where to start: shortly before the server's first word, as a film may have run before it. */
	function leadIn():Float {
		for (i in 0...tape.kinds.length)
			if (tape.kinds[i] == Tape.MESSAGE)
				return Math.max(0, tape.times[i] - LEAD_IN);
		return 0;
	}

	/** Removes everything the replay created, newest first. */
	function clear():Void {
		if (socket == null)
			return;
		var old = socket;
		socket = null;
		try {
			old.destroy();
		} catch (e:Dynamic) {
			failed("clearing the dungeon", e);
		}
	}

	/** The party's damage up to where it is, for a damage meter: "account:total:stretches;...". */
	public function damage():String {
		return ledger == null ? "" : ledger.at(time);
	}

	/** The dungeon's name. */
	public function name():String {
		return tape == null ? "" : tape.header.mapName;
	}

	/** Where it is, from the dungeon's first picture, in milliseconds. */
	public function position():Float {
		if (tape == null)
			return 0;
		return Math.max(0, (target >= 0 ? target : time) - tape.shownAt);
	}

	public function length():Float {
		return tape == null ? 0 : tape.length - tape.shownAt;
	}

	/** Whether the dungeon is on screen, not its loading screen. */
	public function showing():Bool {
		return playing && facade.mainStateMachine.currentStateName == "RunState";
	}

	public function stop():Void {
		stopping = true;
	}

	/** Play or pause; at the end, from the start. */
	public function toggle():Void {
		if (ended) {
			seek(first());
			return;
		}
		paused = !paused;
		scaleTweens();
	}

	public function faster(by:Int):Void {
		var index = speedIndex + by;
		if (index < 0 || index >= speeds.length)
			return;
		speedIndex = index;
		scaleTweens();
	}

	public function normalSpeed():Void {
		speedIndex = 2;
		scaleTweens();
	}

	public function speedText():String {
		return speeds[speedIndex] + "x";
	}

	/** Jumps to a moment, counted from the dungeon's first picture. */
	public function seek(to:Float):Void {
		if (tape == null)
			return;
		target = tape.shownAt + allowed(Math.max(0, Math.min(to, length())));
		paused = false;
		ended = false;
		scaleTweens();
	}

	/** What it is doing, when that takes a moment: only a jump to another floor does. */
	public function busyText():String {
		return jumping == null ? "" : "Going to " + Library.clock(time - tape.shownAt);
	}

	public function hasOthers():Bool {
		var own = hero();
		if (own == null || own.isDestroyed || own.distributedDungeonFloor == null)
			return false;
		var others = own.distributedDungeonFloor.remoteHeroes;
		return others != null && others.size > 0;
	}

	function scaleTweens():Void {
		TweeningProxy.setGlobalTimeScale(speed);
	}

	/** The game reached a point: its floor is wanted, its hero is wanted, or the dungeon is shown. */
	public function reach(point:Int):Void {
		reached[point] = reached[point] + 1;
	}

	/** The own hero of this replay. */
	public function hero():HeroGameObjectOwner {
		if (heroId == 0)
			return null;
		var found:Dynamic = facade.gameObjectManager.getReferenceFromId(heroId);
		return Std.isOfType(found, HeroGameObjectOwner) ? found : null;
	}

	var socialActions:Social;

	/** Add friend, block and report, for the list of players. */
	public function social():Social {
		if (socialActions == null)
			socialActions = new Social(facade);
		return socialActions;
	}

	/** The game, for the list of players. */
	public function game():DBFacade {
		return facade;
	}

	/** The replay's heroes, the own one first. */
	public function heroes():Array<HeroGameObject> {
		var list:Array<HeroGameObject> = [];
		var own = hero();
		if (own == null || own.isDestroyed || own.distributedDungeonFloor == null)
			return list;
		list.push(own);
		var others:Array<Dynamic> = own.distributedDungeonFloor.remoteHeroes.toArray();
		for (other in others) {
			var one:HeroGameObject = Std.isOfType(other, HeroGameObject) ? other : null;
			if (one != null && !one.isDestroyed)
				list.push(one);
		}
		return list;
	}

	/** The player the view follows, by account; 0 for the recorded one. */
	var watched = 0;

	/** Everyone who was in the dungeon, the recorded player first. */
	public function members():Array<Member> {
		var list:Array<Member> = [];
		if (ledger == null)
			return list;
		var own = ownAccount();
		for (member in ledger.everyone())
			if (member.account == own)
				list.unshift(member);
			else
				list.push(member);
		return list;
	}

	public function isOwn(member:Member):Bool {
		return member.account == ownAccount();
	}

	function ownAccount():Int {
		var own = hero();
		return own != null ? own.playerID : facade.dbAccountInfo.id;
	}

	public function watch(member:Member):Void {
		watched = member.account == ownAccount() ? 0 : member.account;
		var at = position();
		if (allowed(at) != at || at > last())
			seek(first());
		keepWatch();
	}

	/** When the watched player is in the dungeon, from its first picture, in milliseconds: starts and ends. */
	public function spans():Array<Float> {
		var all:Array<Float> = [0, length()];
		if (watched == 0 || ledger == null)
			return all;
		var stays = ledger.staysOf(watched);
		if (stays == null || stays.length < 2)
			return all;
		var list:Array<Float> = [];
		var i = 0;
		while (i + 1 < stays.length) {
			list.push(Math.max(0, stays[i] - tape.shownAt));
			list.push(Math.min(length(), stays[i + 1] - tape.shownAt));
			i = i + 2;
		}
		return list;
	}

	function first():Float {
		return spans()[0];
	}

	function last():Float {
		var list = spans();
		return list[list.length - 1];
	}

	/** The nearest moment the watched player is there: before they came, when they came; in a gap, when they came back. */
	function allowed(at:Float):Float {
		var list = spans();
		var i = 0;
		while (i + 1 < list.length) {
			if (at < list[i])
				return list[i];
			if (at <= list[i + 1])
				return at;
			i = i + 2;
		}
		return list[list.length - 1];
	}

	public function isWatched(member:Member):Bool {
		return member.account == ownAccount() ? watched == 0 : member.account == watched;
	}

	/** The hero of the watched player, while that one is on the floor. */
	function followed():HeroGameObject {
		if (watched == 0)
			return null;
		for (one in heroes())
			if (one.playerID == watched && one != hero())
				return one;
		return null;
	}

	/** The view stays on the watched player, also when a jump or a new floor made that hero anew. */
	function keepWatch():Void {
		var own = hero();
		if (own == null || own.isDestroyed)
			return;
		var camera = @:privateAccess own.mFollowCamera;
		if (camera == null)
			return;
		var other = followed();
		var view = other != null && other.actorView != null ? other.actorView.root : own.heroView.root;
		if (view != null && @:privateAccess camera.mTarget != view)
			camera.changeTarget(view);
	}

	/** The own hero is ready to be steered: the recording does that, not the keys and the mouse. */
	public function takeControls(own:HeroGameObjectOwner):Void {
		var input:Task = @:privateAccess own.mInputTask;
		if (input != null)
			input.destroy();
		var broadcast:Task = @:privateAccess own.mBroadcastTask;
		if (broadcast != null)
			broadcast.destroy();
		own.inputController.stop();
	}

	/** One step of the game: the replay's time follows the game's, so pause and speed hold for both. */
	function tick(clock:Dynamic):Void {
		if (!playing || jumping != null)
			return;
		time = Math.min(tape.length, time + facade.gameClock.tickLength * 1000);
		try {
			walk();
		} catch (e:Dynamic) {
			failed("walk", e);
		}
	}

	/** Puts the own hero where it was at this moment. */
	function walk():Void {
		var own = hero();
		if (own == null || own.isDestroyed || own.distributedDungeonFloor == null || own.heroView == null)
			return;
		var times = tape.placeTimes;
		while (placeAt + 1 < times.length && times[placeAt + 1] <= time)
			placeAt = placeAt + 1;
		if (times.length == 0 || times[placeAt] > time)
			return;
		var x = tape.placeX[placeAt];
		var y = tape.placeY[placeAt];
		if (placeAt + 1 < times.length) {
			var from = times[placeAt];
			var to = times[placeAt + 1];
			var dx = tape.placeX[placeAt + 1] - x;
			var dy = tape.placeY[placeAt + 1] - y;
			// Places are only noted when they change: only the end of a long gap is the walk
			if (to - from > 100)
				from = to - 100;
			if (time > from && Math.abs(dx) < JUMP && Math.abs(dy) < JUMP) {
				var part = (time - from) / (to - from);
				x = x + dx * part;
				y = y + dy * part;
			}
		}
		var vx = x - own.positionX;
		var vy = y - own.positionY;
		own.heading = tape.placeHeading[placeAt];
		own.position = new Vector3D(x, y, 0);
		var still = Math.abs(vx) + Math.abs(vy) < 0.5;
		own.heroView.velocity = still ? new Vector3D(0, 0, 0) : new Vector3D(vx, vy, 0);
	}

	/** Once a frame, outside the game's own step. */
	public function frame():Void {
		var now = Lib.getTimer();
		var passed = now - lastFrame;
		lastFrame = now;
		if (passed > 250)
			passed = 250;
		if (facade.mainStateMachine.currentStateName == "SocketErrorState") {
			// The live connection is gone: the game shows that itself
			release();
			tell("end");
			return;
		}
		if (stopping) {
			finish();
			return;
		}
		stayAlive(now);
		// The game's own check for speed hacks reports to the server: a replay may run at any speed
		@:privateAccess facade.mCheatCount = 0;
		if (loudAt > 0 && now >= loudAt)
			loud();
		run(passed);
		try {
			keepWatch();
		} catch (e:Dynamic) {
			failed("watching", e);
		}
		if (jumping != null) {
			// The new floor asks for its hero once it is built
			if (reached[Tape.POINT_HERO] > 0 || now - jumpSince > FLOOR_WAIT)
				fill();
			return;
		}
		if (target >= 0 && showing()) {
			jump();
			return;
		}
		if (paused)
			return;
		advance(passed * speed);
		hideRevivePanel();
		if (target < 0 && jumping == null)
			stayWithWatched();
	}

	/** Plays the watched player's time only: over the times they were away, and to the end where they left. */
	function stayWithWatched():Void {
		var at = position();
		if (at >= last() || time >= tape.length) {
			if (!ended) {
				ended = true;
				paused = true;
				scaleTweens();
			}
			return;
		}
		var next = allowed(at);
		if (next > at + 50)
			seek(next);
	}

	/**
	 * The game signals the server from its own steps, so not while it is paused or slow: without a word for 15
	 * seconds the live connection drops.
	 */
	function stayAlive(now:Int):Void {
		if (speed >= 1 || now < aliveAt)
			return;
		aliveAt = now + ALIVE_EVERY;
		var live = facade.mDistributedObjectManager.socket;
		if (live != null && live.connected)
			@:privateAccess live.SendHeartBeat();
	}

	/** Turns the dungeon into what it was at the wanted moment, without playing what lies between. */
	function jump():Void {
		var started = Lib.getTimer();
		var from = live != null && live.count <= next ? timeline.extend(live, next) : timeline.momentAt(next);
		var plan = timeline.plan(from, timeline.momentAt(timeline.countAt(target)));
		live = plan.to;
		var back = plan.to.count < plan.from.count;
		time = target;
		target = -1;
		hush();
		clearBodies(plan.newFloor || back);
		for (id in plan.remove)
			remove(id);
		next = plan.to.count;
		pointAt = 0;
		placeAt = 0;
		waited = 0;
		reached = [0, 0, 0, 0];
		created = new Map();
		for (being in plan.to.beings)
			created.set(being.id, 1);
		if (plan.newFloor && plan.to.heroPoint >= 0) {
			// The new floor asks for its hero when it is built: what comes after that waits for it
			give(plan, 0, plan.beforeHero);
			jumping = plan;
			jumpSince = started;
			return;
		}
		give(plan, 0, plan.give.length);
		settle(plan);
		log("jump to " + Library.clock(position()) + ": " + plan.give.length + " messages in " + (Lib.getTimer() - started) + " ms");
	}

	/** The rest of a jump to another floor. */
	function fill():Void {
		var plan = jumping;
		jumping = null;
		reached[Tape.POINT_HERO] = 0;
		give(plan, plan.beforeHero, plan.give.length);
		settle(plan);
		log("jump to " + Library.clock(position()) + " on a new floor in " + (Lib.getTimer() - jumpSince) + " ms");
	}

	function give(plan:Jump, from:Int, to:Int):Void {
		for (i in from...to) {
			var data = tape.data[plan.give[i]];
			try {
				if (Wire.createdClass(data) >= 0)
					make(data);
				else
					feed(data);
			} catch (e:Dynamic) {
				failed("jump, message " + plan.give[i], e);
			}
		}
	}

	/** After a jump: everything stands where it was then, and the view is on the own hero. */
	function settle(plan:Jump):Void {
		if (plan.newFloor && plan.to.closure >= 0)
			feed(tape.data[plan.to.closure]);
		loudAt = Lib.getTimer() + HUSH;
		var own = hero();
		if (own == null || own.isDestroyed || own.distributedDungeonFloor == null)
			return;
		for (field in plan.reset)
			reset(own, field);
		var floor = own.distributedDungeonFloor;
		standStill(floor.remoteActors.toArray());
		standStill(floor.remoteHeroes.toArray());
		try {
			keepWatch();
			walk();
		} catch (e:Dynamic) {
			failed("after a jump", e);
		}
	}

	/** Puts them on their places at once: they would glide there from where they were. */
	function standStill(actors:Array<Dynamic>):Void {
		for (one in actors) {
			var actor:ActorGameObject = Std.isOfType(one, ActorGameObject) ? one : null;
			if (actor == null || actor.isDestroyed || actor.actorView == null || !actor.hasPosition)
				continue;
			actor.actorView.position = actor.position;
			actor.actorView.heading = actor.heading;
		}
	}

	/** Bodies of the dead lie around on their own until their fall ends: gone when they are back to life then. */
	function clearBodies(all:Bool):Void {
		var own = hero();
		if (!all || own == null || own.isDestroyed || own.distributedDungeonFloor == null)
			return;
		var actors:Array<Dynamic> = own.distributedDungeonFloor.remoteActors.toArray();
		for (one in actors) {
			var actor:ActorGameObject = Std.isOfType(one, ActorGameObject) ? one : null;
			if (actor == null || actor.isDestroyed || !actor.isDead())
				continue;
			try {
				actor.destroy();
			} catch (e:Dynamic) {
				failed("clearing a body", e);
			}
		}
	}

	/** Removes an object the way the server does. */
	function remove(id:Int):Void {
		var data = Bytes.alloc(6);
		data.setUInt16(0, Wire.GONE);
		data.setInt32(2, id);
		try {
			feed(data);
		} catch (e:Dynamic) {
			failed("removing " + id, e);
		}
	}

	/** Puts a value of the own hero back to what it was when the hero was made. */
	function reset(own:HeroGameObjectOwner, field:Int):Void {
		if (field == 152)
			own.hitPoints = firstHp;
		else if (field == 158)
			own.state = "";
		else if (field == 164)
			own.manaPoints = firstMana;
		else if (field == 165)
			own.experiencePoints = firstExperience;
		else if (field == 167)
			own.dungeonBusterPoints = firstBuster;
	}

	function hush():Void {
		if (volume < 0) {
			volume = facade.soundManager.getVolumeScaleForCategory("sfx");
			facade.soundManager.setVolumeScaleForCategory("sfx", 0);
		}
		loudAt = 0;
	}

	function loud():Void {
		loudAt = 0;
		if (volume >= 0)
			facade.soundManager.setVolumeScaleForCategory("sfx", volume);
		volume = -1;
	}

	/** Makes the game run slower or faster: fewer or more of its steps, each as long as ever. */
	function run(passed:Int):Void {
		var change = speed - 1;
		if (change == 0)
			return;
		var elapsed:Float = @:privateAccess facade.mElapsedTime;
		@:privateAccess facade.mElapsedTime = elapsed + passed * change / 1000;
		// The clock that moves the drawn animations
		clockRest = clockRest + passed * change;
		var whole = Std.int(clockRest);
		clockRest = clockRest - whole;
		var clock = @:privateAccess facade.mRealClock;
		var last:Int = @:privateAccess clock.mRealTimeLastFrame;
		@:privateAccess clock.mRealTimeLastFrame = last - whole;
	}

	/** The next point of the recording, or 0. */
	function nextPoint():Int {
		if (pointAt < next)
			pointAt = next;
		while (pointAt < tape.kinds.length && tape.kinds[pointAt] != Tape.POINT)
			pointAt = pointAt + 1;
		return pointAt < tape.kinds.length ? tape.data[pointAt].get(0) : 0;
	}

	function advance(passed:Float):Void {
		// The game got to the next point before the recording did (it loaded faster): straight there
		var point = nextPoint();
		var ahead = point > 0 && reached[point] > 0;
		while (next < tape.kinds.length) {
			var at = tape.times[next];
			var kind = tape.kinds[next];
			if (kind == Tape.POINT) {
				if (ahead) {
					reached[point] = reached[point] - 1;
					next = next + 1;
					waited = 0;
					if (time < at)
						time = at;
					return;
				}
				if (at > time)
					return;
				// The game still loads: the recording waits for it
				time = at;
				waited = waited + passed;
				if (waited < POINT_WAIT)
					return;
				log("the game did not reach point " + point);
				next = next + 1;
				waited = 0;
				return;
			}
			if (at > time && !ahead)
				return;
			var data = tape.data[next];
			next = next + 1;
			try {
				if (kind == Tape.MESSAGE)
					fromServer(data);
				else if (kind == Tape.ATTACK)
					attack(data);
				else if (kind == Tape.ATTACK_END)
					attackEnd();
			} catch (e:Dynamic) {
				failed("message " + (next - 1), e);
			}
		}
	}

	function failed(what:String, error:Dynamic):Void {
		errors = errors + 1;
		if (errors <= 20)
			log(what + " failed: " + Std.string(error));
	}

	function packet(data:Bytes):DcNetworkPacket {
		var made = new DcNetworkPacket();
		for (i in 0...data.length)
			made.writeByte(data.get(i));
		made.position = 0;
		return made;
	}

	/** Only what belongs to the recorded dungeon. */
	function fromServer(data:Bytes):Void {
		var id = Wire.objectId(data);
		var type = Wire.createdClass(data);
		if (type >= 0) {
			if (type == Wire.CLASS_PRESENCE || type == Wire.CLASS_MATCHMAKER)
				return;
			var there:Dynamic = facade.gameObjectManager.getReferenceFromId(id);
			if (!created.exists(id) && Std.isOfType(there, GameObject)) {
				log("object " + id + " is there already, left out");
				return;
			}
			created.set(id, 1);
			make(data);
			return;
		}
		if (created.exists(id))
			feed(data);
	}

	/**
	 * Gives a message to the game. Mods that read a message whole (the DPS meter) take it from the live
	 * connection's last packet: it is that one while the game reads it.
	 */
	function feed(data:Bytes):Void {
		var made = packet(data);
		var manager = facade.mDistributedObjectManager;
		var connection = manager == null ? null : manager.socket;
		var held:DcNetworkPacket = connection == null ? null : @:privateAccess connection.mPacket;
		if (connection != null)
			@:privateAccess connection.mPacket = made;
		try {
			@:privateAccess socket.ProcessPacketFromWire(made);
		} catch (e:Dynamic) {
			if (connection != null)
				@:privateAccess connection.mPacket = held;
			throw e;
		}
		if (connection != null)
			@:privateAccess connection.mPacket = held;
	}

	function make(data:Bytes):Void {
		feed(Wire.withoutFilm(data));
		if (Wire.code(data) != Wire.CREATE_OWNER || Wire.createdClass(data) != Wire.CLASS_HERO)
			return;
		heroId = Wire.objectId(data);
		var own = hero();
		if (own == null)
			return;
		firstHp = own.hitPoints;
		firstMana = own.manaPoints;
		firstBuster = own.dungeonBusterPoints;
		firstExperience = own.experiencePoints;
	}

	function attack(data:Bytes):Void {
		var own = hero();
		if (own == null || own.isDestroyed || own.distributedDungeonFloor == null)
			return;
		own.ReceiveAttackChoreography(AttackChoreography.readFromPacket(packet(data)));
	}

	function attackEnd():Void {
		var own = hero();
		if (own != null && !own.isDestroyed)
			own.StopChoreography();
	}

	/** Its buttons would buy and use the account's own bombs. */
	function hideRevivePanel():Void {
		var own = hero();
		if (own == null || own.isDestroyed || own.heroStateMachine == null)
			return;
		var machine = own.heroStateMachine;
		var revive:ActorReviveState = @:privateAccess machine.mReviveState;
		if (revive == null)
			return;
		var panel = @:privateAccess revive.mRevivePanel;
		if (panel != null && panel.visible)
			@:privateAccess revive.hideRevivePanel();
	}

	/** The live game as it was. */
	function release():Void {
		loud();
		playing = false;
		paused = false;
		ended = false;
		stopping = false;
		speedIndex = 2;
		if (ticker != null)
			ticker.destroy();
		ticker = null;
		TweeningProxy.setGlobalTimeScale(1);
		if (matchMaker != null && !matchMaker.isDestroyed)
			@:privateAccess matchMaker.netIface = liveLink;
		matchMaker = null;
		liveLink = null;
		if (achievements != null)
			facade.steamAchievementsManager = achievements;
		achievements = null;
		var account = facade.dbAccountInfo;
		if (chosenHero != null && account != null)
			@:privateAccess account.mActiveAvatar = chosenHero;
		chosenHero = null;
		tape = null;
		ledger = null;
		live = null;
		timeline = null;
		jumping = null;
		target = -1;
		heroId = 0;
	}

	function finish():Void {
		log("over at " + Library.clock(position()) + ", " + errors + " errors");
		clear();
		release();
		// Loads the account again, so nothing the replay counted stays
		facade.mainStateMachine.enterReloadTownState(false);
		// Last: the replayed dungeon's screen has closed by now
		tell("end");
	}

	/**
	 * Tells the other mods that a replay starts ("start", before the town closes) or is over ("end", once its
	 * dungeon has closed), so they do not take it for a real dungeon. Nothing has to know the other mod.
	 */
	function tell(what:String):Void {
		facade.eventManager.dispatchEvent(new openfl.events.DataEvent("DUNGEON_REPLAY_CINEMA_STATE", false, false, what));
	}
}
