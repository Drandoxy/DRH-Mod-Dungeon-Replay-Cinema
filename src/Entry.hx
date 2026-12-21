package mods.dungeon_replay_cinema;

/** One replay in the list. */
class Entry {
	public var file:String;

	public var map:String;

	public var hero:String;

	/** "21 Dec 18:40". */
	public var when:String;

	/** From the dungeon's first picture to the end, in milliseconds. */
	public var length:Int;

	public function new(file:String, map:String, hero:String, when:String, length:Int) {
		this.file = file;
		this.map = map;
		this.hero = hero;
		this.when = when;
		this.length = length;
	}
}
