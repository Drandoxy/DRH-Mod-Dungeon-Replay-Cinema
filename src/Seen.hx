package mods.dungeon_replay_cinema;

import actor.ActorGameObject;
import brain.gameObject.GameObject;
import generatedCode.CombatResult;
import openfl.events.Event;

/** An object of a room without a server, with what was last written about it. */
class Seen {
	public var object:GameObject;

	/** The same one when it is a hero or a monster, else null. */
	public var actor:ActorGameObject;

	/** Its number in the recording, and in the game. */
	public var id:Int;

	public var gameId:Int;

	public var x = 0.0;

	public var y = 0.0;

	public var heading = 0.0;

	public var placeAt = 0;

	public var hitPoints = 0;

	public var mana = 0;

	public var buster = 0;

	public var state = "";

	/** The hit that just threw it, until its damage is known. */
	public var result:CombatResult;

	/** What listens to its health, and to hits on the own hero. */
	public var health:Event->Void;

	public var hit:Event->Void;

	public function new(object:GameObject, actor:ActorGameObject, id:Int) {
		this.object = object;
		this.actor = actor;
		this.id = id;
		gameId = object.id;
	}

	public function take(from:ActorGameObject):Void {
		x = from.positionX;
		y = from.positionY;
		heading = from.heading;
	}
}
