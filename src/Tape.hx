package mods.dungeon_replay_cinema;

import haxe.io.Bytes;

/** One recording as read from its file: what the server said, what the own hero did, and where it was. */
class Tape {
	/** 2: the part after the header is packed (zlib). */
	public static inline final VERSION = 2;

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

	public static inline final POINT_FLOOR = 1;

	public static inline final POINT_HERO = 2;

	public static inline final POINT_SHOWN = 3;

	public var header:Dynamic;

	public var kinds:Array<Int> = [];

	public var times:Array<Int> = [];

	public var data:Array<Bytes> = [];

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
	public static function pack(path:String):Void {
		var tape = read(path);
		var file = sys.io.File.getBytes(path);
		var headerSize = file.getInt32(0);
		var header:Dynamic = tape.header;
		if (header.packed == true)
			return;
		var body = haxe.zip.Compress.run(file.sub(4 + headerSize, file.length - 4 - headerSize), 6);
		header.version = VERSION;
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
			} else {
				if (kind == POINT && tape.shownAt < 0 && size > 0 && bytes.get(at) == POINT_SHOWN)
					tape.shownAt = time;
				tape.kinds.push(kind);
				tape.times.push(time);
				tape.data.push(bytes.sub(at, size));
			}
			at = at + size;
		}
		return tape;
	}
}
