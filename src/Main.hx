package mods.dungeon_replay_cinema;

import actor.stateMachine.ActorState;
import actor.stateMachine.subStateMachine.ActorChoreographySubState;
import brain.gameObject.GameObject;
import brain.stateMachine.State;
import brain.stateMachine.StateMachine;
import distributedObjects.HeroGameObjectOwner;
import facade.DBFacade;
import mods.api.Context;
import mods.api.MenuButton;
import mods.api.Mod;
import openfl.Lib;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.events.DataEvent;
import openfl.events.Event;
import stateMachine.mainStateMachine.LoadingScreenState;
import town.HomeState;
import uI.popup.DBUIOneButtonPopup;

/**
 * Dungeon Replay Cinema: records every dungeon to a small file (what the server says and what the own hero does), lists
 * them in town, and plays them back in the game with a video player's controls.
 */
class Main extends Mod {
	var ctx:Context;

	var facade:DBFacade;

	var library:Library;

	var recorder:Recorder;

	var player:Player;

	var list:ListWindow;

	/** How many replays stay, as text; "all" for every one. */
	var keep:mods.api.settings.Choice;

	/** Whether a training room of another mod is recorded too. */
	var recordTraining:mods.api.settings.Flag;

	var controls:Controls;

	var quietHud:QuietHud;

	/** When a damage meter hears next where the replay's damage is. */
	var damageAt = 0;

	var ticker:Sprite;

	/** The own hero of the dungeon. */
	var hero:HeroGameObjectOwner;

	override public function init(ctx:Context):Void {
		this.ctx = ctx;
		ErrorLog.reset(ctx.log);
		var amounts:Array<Dynamic> = [
			for (amount in [10, 25, 50, 100, 250, 500])
				{value: Std.string(amount), label: Std.string(amount)}
		];
		amounts.push({value: "all", label: "All"});
		keep = ctx.settings.choice("keepReplays", "Replays to keep",
			"With more than this, the oldest are deleted when a new dungeon starts. All: none are deleted.", amounts, "50");
		recordTraining = ctx.settings.flag("recordTraining", "Record training",
			"Records your visits to the Training Floor mod's room too. They have their own tab.", true);
		ctx.menuButton(playSign, [MenuButton.TOWN]).onPress(openList);
		ctx.core.onObjectReady(objectReady);
		ctx.core.onObjectGone(objectGone);
		ctx.core.onStateEnter(stateEntered);
		ctx.core.onStateExit(stateExited);
		ctx.onKeyDown(keyDown);
	}

	override public function ready(ctx:Context):Void {
		facade = ctx.core.facade;
		var folder = ctx.data + "/replays";
		if (!sys.FileSystem.exists(folder))
			sys.FileSystem.createDirectory(folder);
		library = new Library(folder);
		recorder = new Recorder(facade, folder, ctx.log);
		player = new Player(facade, ctx.log);
		quietHud = new QuietHud(facade);
		list = new ListWindow(facade, library, play);
		facade.eventManager.addEventListener("REQUEST_ENTRY_PLAYER_FLOOR", floorWanted);
		facade.eventManager.addEventListener("REQUEST_ENTRY_PLAYER_HERO", heroWanted);
		ticker = new Sprite();
		ctx.overlay.addChild(ticker);
		ticker.addEventListener(Event.ENTER_FRAME, frame);
	}

	override public function dispose():Void {
		if (ticker != null)
			ticker.removeEventListener(Event.ENTER_FRAME, frame);
		if (controls != null)
			controls.destroy();
		if (list != null)
			list.close();
		if (recorder != null)
			recorder.destroy();
	}

	/** The picture of the mod's button: a play sign. */
	function playSign(into:Sprite):Void {
		var sign = new Shape();
		sign.graphics.lineStyle(2, 0x2A1406);
		sign.graphics.beginFill(0xFFE330);
		sign.graphics.moveTo(-10, -16);
		sign.graphics.lineTo(17, 0);
		sign.graphics.lineTo(-10, 16);
		sign.graphics.lineTo(-10, -16);
		sign.graphics.endFill();
		into.addChild(sign);
	}

	function openList():Void {
		if (list != null)
			list.open();
	}

	function floorWanted(_:Event):Void {
		point(Tape.POINT_FLOOR);
	}

	function heroWanted(_:Event):Void {
		point(Tape.POINT_HERO);
	}

	function point(which:Int):Void {
		if (player.playing)
			player.reach(which);
		else
			recorder.point(which);
	}

	function objectReady(object:GameObject):Void {
		var own = Std.downcast(object, HeroGameObjectOwner);
		if (own != null)
			hero = own;
	}

	function objectGone(object:GameObject):Void {
		if (object == hero)
			hero = null;
	}

	/** The own hero, if the state is one of its own, else null. */
	function owner(state:State):HeroGameObjectOwner {
		var actorState = Std.downcast(state, ActorState);
		if (actorState == null)
			return null;
		var actor:Dynamic = @:privateAccess actorState.mActorGameObject;
		return Std.isOfType(actor, HeroGameObjectOwner) ? actor : null;
	}

	function stateEntered(machine:StateMachine, state:State):Void {
		if (player == null)
			return;
		try {
			entered(state);
		} catch (e:Dynamic) {
			ErrorLog.report("State " + state.name, e);
		}
	}

	function entered(state:State):Void {
		var name = state.name;
		if (name == "LoadingScreenState") {
			var loading = Std.downcast(state, LoadingScreenState);
			if (!player.playing && loading != null) {
				var training = LocalRoom.made(facade);
				if (training && !recordTraining.value) {
					recorder.stop();
					return;
				}
				var amount = Std.parseInt(Std.string(keep.value));
				library.kept = amount == null ? 0 : amount;
				library.trim(training);
				recorder.start(loading);
			}
		} else if (name == "RunState") {
			point(Tape.POINT_SHOWN);
		} else if (name == "TownState") {
			recorder.stop();
		} else if (name == "ActorDefaultState") {
			var own = player.playing ? owner(state) : null;
			if (own != null)
				player.takeControls(own);
		} else if (name == "ActorChoreographySubState") {
			var attack = Std.downcast(state, ActorChoreographySubState);
			if (!player.playing && recorder.recording && attack != null) {
				if (owner(state) != null)
					recorder.attackStarted(attack);
				recorder.acted(attack, @:privateAccess attack.mActorGameObject);
			}
		}
	}

	function stateExited(machine:StateMachine, state:State):Void {
		if (player == null)
			return;
		try {
			player.screenClosed(state);
			if (Std.isOfType(state, HomeState)) {
				list.close();
			} else if (state.name == "ActorChoreographySubState" && !player.playing && recorder.recording && owner(state) != null) {
				recorder.attackEnded();
			}
		} catch (e:Dynamic) {
			ErrorLog.report("End of state " + state.name, e);
		}
	}

	function play(entry:Entry):Void {
		var problem = "This replay cannot be played.";
		try {
			problem = player.play(library.open(entry));
		} catch (e:Dynamic) {
			ErrorLog.report("Could not play " + entry.file, e);
			if (player.playing)
				player.stop();
		}
		if (problem != null)
			new DBUIOneButtonPopup(facade, "DUNGEON_REPLAY_CINEMA_NOTE", "REPLAYS", problem, "OK", null, true, null);
	}

	/** Space plays and pauses a replay, without bringing up its bar; Escape asks whether to leave it. */
	function keyDown(key:UInt):Bool {
		var code:Int = key;
		if (player == null || !player.showing())
			return false;
		if (code == 27) {
			askLeave();
			return true;
		}
		if (code != 32)
			return false;
		player.toggle();
		return true;
	}

	var leaveAsk:uI.popup.DBUITwoButtonPopup;

	function askLeave():Void {
		if (leaveAsk != null && leaveAsk.root != null && leaveAsk.root.parent != null)
			return;
		var facade = ctx.core.facade;
		leaveAsk = new uI.popup.DBUITwoButtonPopup(facade, "DUNGEON_REPLAY_CINEMA_LEAVE", "REPLAY", "Do you want to leave?", "YES", function() {
			leaveAsk = null;
			if (player.showing())
				player.stop();
		}, "NO", function() {
			leaveAsk = null;
		}, true, null);
	}

	function frame(_:Event):Void {
		try {
			if (player.playing)
				player.frame();
			else
				recorder.frame(hero);
			list.frame(Lib.getTimer());
			draw();
		} catch (e:Dynamic) {
			ErrorLog.report("Frame", e);
		}
	}

	/**
	 * A damage meter cannot count a replay (a jump skips hits): the replay tells it the party's numbers at the
	 * moment shown. Any mod may listen to this event; nothing has to know the other.
	 */
	function tellDamage():Void {
		var now = Lib.getTimer();
		if (now < damageAt)
			return;
		damageAt = now + 200;
		facade.eventManager.dispatchEvent(new DataEvent("DUNGEON_REPLAY_CINEMA_DAMAGE", false, false, player.damage()));
	}

	/** The player's bar, while a replay is on screen. */
	function draw():Void {
		var wanted = player.showing();
		if (wanted) {
			quietHud.keep();
			tellDamage();
		}
		else if (!player.playing)
			quietHud.restore();
		if (!wanted) {
			if (controls != null && !player.playing) {
				controls.destroy();
				controls = null;
			} else if (controls != null) {
				controls.visible = false;
			}
			return;
		}
		if (controls == null) {
			controls = new Controls(player);
			ctx.overlay.addChild(controls);
		}
		controls.visible = true;
		controls.frame(ctx.viewWidth, ctx.viewHeight);
	}
}
