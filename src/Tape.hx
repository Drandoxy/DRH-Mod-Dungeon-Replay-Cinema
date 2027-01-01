package mods.dungeon_replay_cinema;

import haxe.io.Bytes;

/** One recording as read from its file: what the server said, what the own hero did, and where it was. */
class Tape {
	/** 2: the part after the header is packed (zlib). */
	public static inline final VERSION = 2;

	/** 3: a room without a server, with its own tiles. */
	public static inline final ROOM_VERSION = 3;

	/** A whole message from the server. */
	public static inline final MESSAGE = 0;

	/** Where the own hero was: x, y, heading. */
	public static inline final PLACE = 1;

	/** A point the recorded game reached, which the playback waits for. */
	public static inline final POINT = 2;

	/** The own hero started an attack, in the form the server sends for other players. */
	public static inline final ATTACK = 3;

	/** The own hero's attack ended. */
	public static inline final ATTACK_END = 4;

	/** Tiles that are in no file of the game: their name and the set. */
	public static inline final TILES = 5;

	public static inline final POINT_FLOOR = 1;

	public static inline final POINT_HERO = 2;

	public static inline final POINT_SHOWN = 3;

	/** What led to a point is written down at most this long after it, in milliseconds. */
	static inline final CAUSE_WITHIN = 5000;

	public var header:Dynamic;

	public var kinds:Array<Int> = [];

	public var times:Array<Int> = [];

	public var data:Array<Bytes> = [];

	/** The tiles that came with it, as they were written. */
	public var tiles:Array<String> = [];

	public var placeTimes:Array<Int> = [];

	public var placeX:Array<Float> = [];

	public var placeY:Array<Float> = [];

	public var placeHeading:Array<Float> = [];

	/** Its last moment, in milliseconds. */
	public var length:Int = 0;

	/** When the dungeon was first shown, after its loading; -1 when it never was. */
	public var shownAt:Int = -1;

	public function new() {}

	/** Only what the file says about itself. */
	public static function readHeader(path:String):Dynamic {
		var input = sys.io.File.read(path, true);
		var size = input.readInt32();
		var text = input.read(size).toString();
		input.close();
		return haxe.Json.parse(text);
	}

	/**
	 * Packs a finished recording to about a third: its messages repeat a lot. The header notes where the dungeon
	 * shows and how long it is, so the list needs nothing else.
	 */
	public static function pack(path:String, ?hero:String):Void {
		var tape = read(path);
		var file = sys.io.File.getBytes(path);
		var headerSize = file.getInt32(0);
		var header:Dynamic = tape.header;
		if (header.packed == true)
			return;
		var body = haxe.zip.Compress.run(file.sub(4 + headerSize, file.length - 4 - headerSize), 6);
		header.version = header.room == true ? ROOM_VERSION : VERSION;
		if (hero != null && hero != "")
			header.hero = hero;
		header.packed = true;
		header.shownAt = tape.shownAt;
		header.length = tape.length;
		var text = haxe.io.Bytes.ofString(haxe.Json.stringify(header));
		var out = sys.io.File.write(path + ".part", true);
		out.writeInt32(text.length);
		out.write(text);
		out.write(body);
		out.close();
		sys.FileSystem.deleteFile(path);
		sys.FileSystem.rename(path + ".part", path);
	}

	public static function read(path:String):Tape {
		var tape = new Tape();
		var file = sys.io.File.getBytes(path);
		var headerSize = file.getInt32(0);
		tape.header = haxe.Json.parse(file.getString(4, headerSize));
		var bytes = file;
		var at = 4 + headerSize;
		if (tape.header.packed == true) {
			bytes = haxe.zip.Uncompress.run(file.sub(at, file.length - at));
			at = 0;
		}
		// A recording cut short by a crash ends with half an entry, which is left out
		while (at + 9 <= bytes.length) {
			var kind = bytes.get(at);
			var time = bytes.getInt32(at + 1);
			var size = bytes.getInt32(at + 5);
			at = at + 9;
			if (size < 0 || at + size > bytes.length)
				break;
			tape.length = time;
			if (kind == PLACE) {
				tape.placeTimes.push(time);
				tape.placeX.push(bytes.getFloat(at));
				tape.placeY.push(bytes.getFloat(at + 4));
				tape.placeHeading.push(bytes.getFloat(at + 8));
			} else if (kind == TILES) {
				tape.tiles.push(bytes.getString(at, size));
			} else {
				if (kind == POINT && tape.shownAt < 0 && size > 0 && bytes.get(at) == POINT_SHOWN)
					tape.shownAt = time;
				tape.kinds.push(kind);
				tape.times.push(time);
				tape.data.push(bytes.sub(at, size));
			}
			at = at + size;
		}
		if (tape.header.room == true)
			tape.allKinds();
		tape.orderPoints();
		return tape;
	}

	/** A room's enemies can be chosen anew inside it: all of them are named at its start, so their pictures load with it. */
	function allKinds():Void {
		var area = -1;
		var found:Array<Int> = [];
		for (i in 0...kinds.length) {
			if (kinds[i] != MESSAGE)
				continue;
			var type = Wire.createdClass(data[i]);
			if (type == Wire.CLASS_AREA && area < 0)
				area = i;
			else if (type == Wire.CLASS_MONSTER && data[i].length >= 20) {
				var kind = data[i].getInt32(16);
				if (found.indexOf(kind) < 0)
					found.push(kind);
			}
		}
		if (area >= 0)
			data[area] = Wire.withKinds(data[area], found);
	}

	/**
	 * The game reads what it receives before the recorder writes it down. When a floor comes in one piece with its
	 * tiles, the game asks for its hero right then: that point stands before the messages that led to it, and a
	 * playback would wait there for a floor it does not have yet. Such a point goes behind them.
	 */
	function orderPoints():Void {
		var i = 0;
		while (i < kinds.length) {
			var cause = kinds[i] == POINT ? causeAfter(i) : -1;
			if (cause > i) {
				var point = data[i];
				kinds.splice(i, 1);
				times.splice(i, 1);
				data.splice(i, 1);
				// All behind it moved up by one: this is right after the cause
				kinds.insert(cause, POINT);
				times.insert(cause, times[cause - 1]);
				data.insert(cause, point);
			} else
				i = i + 1;
		}
	}

	/** Whether the floor's last word already came before a point. */
	function closedBefore(point:Int):Bool {
		var i = point;
		while (i > 0) {
			i = i - 1;
			if (kinds[i] != MESSAGE)
				continue;
			if (Wire.code(data[i]) == Wire.INTEREST)
				return true;
			if (Wire.createdClass(data[i]) == Wire.CLASS_FLOOR)
				return false;
		}
		return false;
	}

	/** The last message after a point that the game needed to reach it, or -1. */
	function causeAfter(point:Int):Int {
		var which = data[point].get(0);
		if (which == POINT_SHOWN && closedBefore(point))
			return -1;
		var found = -1;
		for (i in point + 1...kinds.length) {
			if (times[i] - times[point] > CAUSE_WITHIN)
				break;
			if (kinds[i] == POINT && data[i].get(0) == which)
				break;
			if (kinds[i] != MESSAGE)
				continue;
			var message = data[i];
			var type = Wire.createdClass(message);
			if (which == POINT_FLOOR) {
				// The dungeon's area comes before its floor is asked for
				if (type == Wire.CLASS_FLOOR)
					break;
				if (type == Wire.CLASS_AREA)
					found = i;
			} else if (which == POINT_HERO) {
				// The floor and its tiles come before the hero is asked for
				if (type == Wire.CLASS_HERO && Wire.code(message) == Wire.CREATE_OWNER)
					break;
				if (type == Wire.CLASS_FLOOR || Wire.isTiles(message))
					found = i;
			} else if (Wire.code(message) == Wire.INTEREST) {
				// The floor's last word comes before it is shown
				return i;
			}
		}
		return found;
	}
}
