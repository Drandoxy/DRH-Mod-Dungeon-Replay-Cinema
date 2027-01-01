package mods.dungeon_replay_cinema;

import actor.ActorGameObject;
import actor.stateMachine.subStateMachine.ActorChoreographySubState;
import combat.attack.AttackTimeline;
import distributedObjects.HeroGameObjectOwner;
import facade.DBFacade;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import networkCode.DcSocket;
import networkCode.transport.GameTransportEvent;
import networkCode.transport.IGameTransport;
import openfl.Lib;
import stateMachine.mainStateMachine.LoadingScreenState;
import sys.io.File;
import sys.io.FileOutput;

/**
 * Writes a dungeon to a file while it is played. It only listens: to what the server sends, and to where the
 * own hero is and which attacks it starts. Nothing of the login or the account is kept.
 */
class Recorder {
	/** The own hero's place, at most this often, in milliseconds. */
	static inline final PLACE_EVERY = 33;

	static inline final FLUSH_EVERY = 5000;

	var facade:DBFacade;

	var folder:String;

	var log:String->Void;

	var output:FileOutput;

	var path:String;

	var startedAt = 0;

	var placeAt = 0;

	var flushAt = 0;

	var lastX = 0.0;

	var lastY = 0.0;

	var lastHeading = 0.0;

	var transport:IGameTransport;

	/** Received bytes that do not make a whole message yet. */
	var partial:Bytes;

	/** The dungeon when another mod made it without the server, else null. */
	var room:LocalRoom;

	var header:Dynamic;

	public var recording(get, never):Bool;

	function get_recording():Bool {
		return output != null;
	}

	public function new(facade:DBFacade, folder:String, log:String->Void) {
		this.facade = facade;
		this.folder = folder;
		this.log = log;
		partial = Bytes.alloc(0);
	}

	public function start(loading:LoadingScreenState):Void {
		stop();
		var map:Int = loading.mapNodeID;
		var node = map == 0 ? null : facade.gameMaster.getMapNode(loading.mapNodeID);
		header = {};
		header.version = Tape.VERSION;
		header.protocol = Std.string(facade.mDistributedObjectManager.socket.getDcHash());
		header.map = map;
		header.mapName = node == null ? "Dungeon" : node.Name;
		header.nodeType = loading.nodeType == null ? "" : loading.nodeType;
		room = LocalRoom.made(facade) ? new LocalRoom(facade, write) : null;
		if (room != null) {
			header.version = Tape.ROOM_VERSION;
			header.room = true;
			header.mapName = "Training Floor";
		}
		var avatar = facade.dbAccountInfo.activeAvatarInfo;
		header.avatar = Std.string(avatar.id);
		header.hero = avatar.gmHero == null ? "" : avatar.gmHero.Name;
		var text = Bytes.ofString(haxe.Json.stringify(header));
		var name = DateTools.format(Date.now(), "%Y-%m-%d_%H-%M-%S") + (room == null ? "" : Library.TRAINING) + Library.ENDING;
		path = folder + "/" + name;
		var file = File.write(path, true);
		file.writeInt32(text.length);
		file.write(text);
		startedAt = Lib.getTimer();
		placeAt = 0;
		flushAt = startedAt + FLUSH_EVERY;
		output = file;
		log("recording " + name);
	}

	public function stop():Void {
		if (output == null)
			return;
		var file = output;
		output = null;
		file.close();
		var made = room;
		room = null;
		if (made != null)
			made.free();
		if (made != null && !made.filled) {
			// Left before there was anything to see
			sys.FileSystem.deleteFile(path);
			return;
		}
		try {
			Tape.pack(path, made == null ? null : made.heroName);
		} catch (e:Dynamic) {
			log("could not pack the recording, it stays as it is: " + Std.string(e));
		}
		log("recorded " + Std.int((Lib.getTimer() - startedAt) / 1000) + " s");
	}

	function write(kind:Int, data:Bytes):Void {
		output.writeByte(kind);
		output.writeInt32(Lib.getTimer() - startedAt);
		output.writeInt32(data.length);
		output.write(data);
	}

	public function point(which:Int):Void {
		if (output == null)
			return;
		var data = Bytes.alloc(1);
		data.set(0, which);
		write(Tape.POINT, data);
	}

	/** Once a frame: stays on the live connection, and notes where the own hero is. */
	public function frame(hero:HeroGameObjectOwner):Void {
		follow();
		if (output == null)
			return;
		var now = Lib.getTimer();
		if (now >= flushAt) {
			flushAt = now + FLUSH_EVERY;
			output.flush();
		}
		if (room != null) {
			room.frame();
			if (room.over) {
				stop();
				return;
			}
			hero = room.hero;
		}
		if (hero == null || hero.isDestroyed || !hero.hasPosition || now < placeAt)
			return;
		placeAt = now + PLACE_EVERY;
		var x = hero.positionX;
		var y = hero.positionY;
		var heading = hero.heading;
		if (x == lastX && y == lastY && heading == lastHeading)
			return;
		lastX = x;
		lastY = y;
		lastHeading = heading;
		var data = Bytes.alloc(12);
		data.setFloat(0, x);
		data.setFloat(4, y);
		data.setFloat(8, heading);
		write(Tape.PLACE, data);
	}

	/** The own hero starts an attack (it also starts scripts that are none, such as being hit: left out). */
	public function attackStarted(state:ActorChoreographySubState):Void {
		if (output == null)
			return;
		var script = @:privateAccess state.mCurrentScript;
		var timeline = Std.downcast(script, AttackTimeline);
		if (timeline == null || timeline.weapon == null)
			return;
		var type:Int = @:privateAccess timeline.mCurrentAttackType;
		var loops:Bool = @:privateAccess timeline.mLoop;
		var target = timeline.targetActor;
		var targetId:Int = target == null ? 0 : target.id;
		var slot = Std.int(timeline.weapon.slot);
		var data = new BytesOutput();
		data.writeByte(slot & 0xFF);
		data.writeByte(timeline.weapon.isConsumable() ? 1 : 0);
		data.writeInt32(type);
		data.writeInt32(targetId);
		data.writeByte(loops ? 1 : 0);
		data.writeFloat(timeline.playSpeed);
		data.writeFloat(timeline.projectileMultiplier);
		if (room != null)
			room.attacked(slot, timeline.weapon.isConsumable(), type);
		// Its hits: the server's messages show them
		data.writeUInt16(0);
		write(Tape.ATTACK, data.getBytes());
	}

	/** Another actor than the own hero does something: only a room without a server has nobody else to tell of it. */
	public function acted(state:ActorChoreographySubState, actor:ActorGameObject):Void {
		if (output != null && room != null)
			room.acted(state, actor);
	}

	public function attackEnded():Void {
		if (output != null)
			write(Tape.ATTACK_END, Bytes.alloc(0));
	}

	/** Listens to the live connection; to the new one after a reconnect. */
	function follow():Void {
		var manager = facade.mDistributedObjectManager;
		var socket:DcSocket = manager == null ? null : manager.socket;
		var live:IGameTransport = socket == null ? null : @:privateAccess socket.mTransport;
		if (live == transport)
			return;
		if (transport != null)
			transport.removeEventListener("gameTransportData", received);
		transport = live;
		partial = Bytes.alloc(0);
		if (live == null)
			return;
		// What the game holds of a message that is not whole yet
		var held:Bytes = @:privateAccess socket.input_double_buffer;
		if (held != null && held.length > 0)
			partial = held.sub(0, held.length);
		live.addEventListener("gameTransportData", received);
	}

	function received(event:GameTransportEvent):Void {
		var chunk:Bytes = event.bytes;
		if (chunk == null || chunk.length == 0)
			return;
		try {
			var all = Bytes.alloc(partial.length + chunk.length);
			all.blit(0, partial, 0, partial.length);
			all.blit(partial.length, chunk, 0, chunk.length);
			var at = 0;
			while (at + 2 <= all.length) {
				var size = all.getUInt16(at);
				if (at + 2 + size > all.length)
					break;
				if (size > 0 && output != null)
					message(all.sub(at + 2, size));
				at = at + 2 + size;
			}
			partial = all.sub(at, all.length - at);
		} catch (e:Dynamic) {
			log("recording failed: " + Std.string(e));
			var file = output;
			output = null;
			try {
				if (file != null)
					file.close();
			} catch (closing:Dynamic) {
				log("could not close the recording: " + Std.string(closing));
			}
		}
	}

	function message(data:Bytes):Void {
		// The town's connection goes on meanwhile: nothing of it is in the room
		if (room != null)
			return;
		// The results screen and the way back to town are not part of a replay
		if (Wire.isExit(data) || Wire.createdClass(data) == Wire.CLASS_SUMMARY) {
			stop();
			return;
		}
		if (Wire.objectId(data) != 0)
			write(Tape.MESSAGE, data);
	}

	public function destroy():Void {
		stop();
		if (transport != null)
			transport.removeEventListener("gameTransportData", received);
		transport = null;
	}
}
