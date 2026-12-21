package mods.dungeon_replay_cinema;

/** What turns the dungeon as it is into the dungeon at another moment. */
class Jump {
	public var from:Moment;

	public var to:Moment;

	/** The floor has to be built anew: another one, or this one before its end. */
	public var newFloor:Bool = false;

	/** Ids to remove, in order. */
	public var remove:Array<Int> = [];

	/** Messages to give to the game, in order: objects made, and their values. */
	public var give:Array<Int> = [];

	/** On a new floor, how many of `give` come before the game asks for its hero. */
	public var beforeHero:Int = 0;

	/** Values of the own hero to put back to what they were when it was made. */
	public var reset:Array<Int> = [];

	public function new(from:Moment, to:Moment) {
		this.from = from;
		this.to = to;
	}
}
