package mods.dungeon_replay_cinema;

/** Everything in the dungeon after the first `count` messages of a recording. */
class Moment {
	public var count:Int;

	/** In the order they were made. */
	public var beings:Array<Being> = [];

	/** Every object made up to here, also those gone since. */
	public var all:Array<Being> = [];

	public var byId:Map<Int, Being> = new Map();

	public var floor:Being;

	/** The message that ended the floor (won, lost, on to the next), or -1. */
	public var ending:Int = -1;

	/** The message that said the floor is complete, or -1. */
	public var closure:Int = -1;

	/** The number of the point where the game asked for the floor's hero, or -1. */
	public var heroPoint:Int = -1;

	public function new(count:Int) {
		this.count = count;
	}

	/** The one with that id that was made by that message, or null. */
	public function same(being:Being):Being {
		var found = byId.get(being.id);
		return found != null && found.made == being.made && !found.over ? found : null;
	}
}
