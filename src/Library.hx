package mods.dungeon_replay_cinema;

import sys.FileSystem;

/** The replay files on this computer. */
class Library {
	public static inline final ENDING = ".drhreplay";

	/** Before the ending, for one of a training room. */
	public static inline final TRAINING = "_training";

	/** How many are kept; 0 for all of them. */
	public var kept = 50;

	static inline final MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec";

	public var folder(default, null):String;

	/** What was read already, by file name: reading a file takes a moment. */
	var known:Map<String, Entry> = new Map();

	public function new(folder:String) {
		this.folder = folder;
	}

	function names():Array<String> {
		var found:Array<String> = [];
		for (name in FileSystem.readDirectory(folder))
			if (StringTools.endsWith(name, ENDING))
				found.push(name);
		found.sort(function(a, b) return a < b ? 1 : (a > b ? -1 : 0));
		return found;
	}

	/** Every replay of a dungeon or of a training room that shows something, newest first. */
	public function list(training:Bool):Array<Entry> {
		var entries:Array<Entry> = [];
		for (name in names()) {
			if (isTraining(name) != training)
				continue;
			var entry = known.get(name);
			if (entry == null) {
				entry = read(name);
				if (entry == null)
					continue;
				known.set(name, entry);
			}
			if (entry.length > 0)
				entries.push(entry);
		}
		return entries;
	}

	function read(name:String):Entry {
		try {
			var path = folder + "/" + name;
			var header:Dynamic = Tape.readHeader(path);
			if (header.packed != true) {
				// Recorded before packing came: packed now, once
				try {
					Tape.pack(path);
					header = Tape.readHeader(path);
				} catch (e:Dynamic) {
					ErrorLog.report("Could not pack replay " + name, e);
				}
			}
			var shownAt:Int = -1;
			var end:Int = 0;
			if (header.packed == true) {
				shownAt = header.shownAt;
				end = header.length;
			} else {
				var tape = Tape.read(path);
				shownAt = tape.shownAt;
				end = tape.length;
			}
			var map:String = header.mapName;
			var hero:String = header.hero == null ? "" : header.hero;
			var length = shownAt < 0 ? 0 : end - shownAt;
			return new Entry(name, map, hero, dateOf(name), length);
		} catch (error:Dynamic) {
			ErrorLog.report("Could not read replay " + name, error);
			return null;
		}
	}

	/** From a file name: 2026-12-21_18-40-12. */
	static function dateOf(name:String):String {
		var month = Std.parseInt(name.substr(5, 2));
		var day = Std.parseInt(name.substr(8, 2));
		if (month == null || day == null || month < 1 || month > 12)
			return "";
		return day + " " + MONTHS.split(" ")[month - 1] + "  " + name.substr(11, 2) + ":" + name.substr(14, 2);
	}

	public function open(entry:Entry):Tape {
		return Tape.read(folder + "/" + entry.file);
	}

	public function delete(entry:Entry):Void {
		var path = folder + "/" + entry.file;
		if (FileSystem.exists(path))
			FileSystem.deleteFile(path);
		known.remove(entry.file);
	}

	/** Whether a replay is one of a training room, by its file's name. */
	public static function isTraining(name:String):Bool {
		return StringTools.endsWith(name, TRAINING + ENDING);
	}

	/** Makes room for a new one: the oldest go. Dungeons and training rooms count apart. */
	public function trim(training:Bool):Void {
		if (kept <= 0)
			return;
		var all = [for (name in names()) if (isTraining(name) == training) name];
		while (all.length >= kept) {
			var name = all.pop();
			try {
				FileSystem.deleteFile(folder + "/" + name);
				known.remove(name);
			} catch (e:Dynamic) {
				// In use by another program, for example: tried again at the next dungeon
				ErrorLog.report("Could not delete the old replay " + name, e);
			}
		}
	}

	/** "4:32". */
	public static function clock(ms:Float):String {
		var seconds = Std.int(Math.max(0, ms) / 1000);
		return Std.int(seconds / 60) + ":" + StringTools.lpad(Std.string(seconds % 60), "0", 2);
	}
}
