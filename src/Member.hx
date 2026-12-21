package mods.dungeon_replay_cinema;

/** A player who was in the recorded dungeon at some point, as last seen. */
class Member {
	public var account:Int;

	public var heroType:Int = 0;

	public var skin:Int = 0;

	public var name:String = "";

	public var experience:Int = 0;

	public var ascension:Int = 0;

	public function new(account:Int) {
		this.account = account;
	}
}
