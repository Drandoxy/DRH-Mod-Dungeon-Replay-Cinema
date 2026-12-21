package mods.dungeon_replay_cinema;

/** An object of the dungeon at some moment: the message that made it, and the last one for each of its values. */
class Being {
	public var id:Int;

	/** The game's class of it (Wire.CLASS_...). */
	public var type:Int;

	/** The number of the message that made it: tells it from an earlier object with the same id. */
	public var made:Int;

	public var fields:Array<Int> = [];

	/** For each of `fields`, the number of the last message with it. */
	public var set:Array<Int> = [];

	/** Dead or picked up: the game shows it for a moment more, but it is no object of the dungeon any more. */
	public var over:Bool = false;

	/** For a buff, whom it is on, else 0. */
	public var on:Int = 0;

	public function new(id:Int, type:Int, made:Int) {
		this.id = id;
		this.type = type;
		this.made = made;
	}

	public function put(field:Int, message:Int):Void {
		var at = fields.indexOf(field);
		if (at < 0) {
			fields.push(field);
			set.push(message);
		} else {
			set[at] = message;
		}
	}

	/** The last message with a value, or -1. */
	public function last(field:Int):Int {
		var at = fields.indexOf(field);
		return at < 0 ? -1 : set[at];
	}
}
