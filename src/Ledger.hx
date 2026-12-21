package mods.dungeon_replay_cinema;

import dBGlobals.DBGlobal;
import facade.DBFacade;
import generatedCode.AttackChoreography;
import generatedCode.CombatResult;
import generatedCode.ConsumableDetails;
import generatedCode.WeaponDetails;
import haxe.io.Bytes;
import networkCode.DcNetworkPacket;

/**
 * The party's damage at any moment of a recording, counted as the Party DPS Meter counts it: hits on monsters, by
 * a hero or by what a hero summoned, heals left out. A damage meter cannot count a replay itself, since a jump
 * skips the hits in between; it shows these numbers instead (event DUNGEON_REPLAY_CINEMA_DAMAGE).
 */
class Ledger {
	/** A hero counts as fighting for this long after each hit it starts a stretch with, as in the meter. */
	static inline final WINDOW = 5000;

	static inline final FIELD_NPC_COMBAT = 145;

	static inline final FIELD_NPC_ATTACK = 144;

	static inline final FIELD_NPC_TEAM = 140;

	static inline final FIELD_NPC_MASTER = 143;

	static inline final FIELD_HERO_ATTACK = 160;

	static inline final FIELD_HERO_COMBAT = 161;

	static inline final FIELD_HERO_PLAYER = 157;

	static inline final FIELD_HERO_TEAM = 159;

	static inline final FIELD_HERO_STATE_ATTACK = 180;

	var facade:DBFacade;

	/** Monsters and summons by id: their type, team and who summoned them. */
	var npcType:Map<Int, Int> = new Map();

	var npcTeam:Map<Int, Int> = new Map();

	var npcMaster:Map<Int, Int> = new Map();

	/** Heroes by id: their player's account and team. */
	var heroAccount:Map<Int, Int> = new Map();

	var heroTeam:Map<Int, Int> = new Map();

	/** By account: each hit's time, and the total and fighting stretches up to it. */
	var accounts:Array<Int> = [];

	var times:Array<Array<Int>> = [];

	var totals:Array<Array<Float>> = [];

	var windows:Array<Array<Int>> = [];

	var windowEnds:Array<Int> = [];

	var now = 0;

	/** A player who leaves and comes back within this long has not left (a new floor), in milliseconds. */
	static inline final AWAY = 5000;

	/** Each player's stays in the dungeon, by account: start and end times one after the other. */
	var stays:Map<Int, Array<Int>> = new Map();

	/** Heroes on the floor now, by id. */
	var present:Map<Int, Int> = new Map();

	/** Everyone who was in the dungeon, in the order they first came. */
	var members:Array<Member> = [];

	public function new(facade:DBFacade, tape:Tape) {
		build(facade, tape);
		for (id in present.keys())
			leave(id, tape.length);
	}

	function build(facade:DBFacade, tape:Tape):Void {
		this.facade = facade;
		for (i in 0...tape.kinds.length) {
			if (tape.kinds[i] != Tape.MESSAGE)
				continue;
			now = tape.times[i];
			try {
				read(tape.data[i]);
			} catch (e:Dynamic) {
				ErrorLog.report("Damage of message " + i, e);
			}
		}
	}

	static function packet(data:Bytes, from:Int):DcNetworkPacket {
		var made = new DcNetworkPacket();
		for (i in 0...data.length)
			made.writeByte(data.get(i));
		made.position = from;
		return made;
	}

	function read(data:Bytes):Void {
		var type = Wire.createdClass(data);
		if (type == 27 && Wire.code(data) != Wire.CREATE_OWNER) {
			readMonster(Wire.objectId(data), packet(data, 16));
			return;
		}
		if (type == Wire.CLASS_HERO) {
			// Made for the own player, the header is as long but laid out otherwise
			var id = Wire.objectId(data);
			readHero(id, packet(data, 16));
			arrive(id);
			return;
		}
		var code = Wire.code(data);
		if (code >= 125 && code <= 127 && data.length >= 6) {
			leave(data.getInt32(2), now);
			return;
		}
		if (Wire.code(data) != Wire.UPDATE_FIELD || data.length < 8)
			return;
		var id = data.getInt32(2);
		var field = data.getUInt16(6);
		if (field == FIELD_NPC_TEAM) {
			npcTeam.set(id, packet(data, 8).readByte());
		} else if (field == FIELD_NPC_MASTER) {
			npcMaster.set(id, packet(data, 8).readUnsignedInt());
		} else if (field == FIELD_HERO_PLAYER) {
			heroAccount.set(id, packet(data, 8).readUnsignedInt());
		} else if (field >= 162 && field <= 169 && heroAccount.exists(id)) {
			var member = memberOf(heroAccount.get(id));
			var value = packet(data, 8);
			if (field == 162)
				member.skin = value.readUnsignedInt();
			else if (field == 163)
				member.name = value.readUTF();
			else if (field == 165)
				member.experience = value.readUnsignedInt();
			else if (field == 169)
				member.ascension = value.readUnsignedInt();
		} else if (field == FIELD_HERO_TEAM) {
			heroTeam.set(id, packet(data, 8).readByte());
		} else if (field == FIELD_NPC_COMBAT || field == FIELD_HERO_COMBAT) {
			hit(CombatResult.readFromPacket(packet(data, 8)));
		} else if (field == FIELD_NPC_ATTACK || field == FIELD_HERO_ATTACK || field == FIELD_HERO_STATE_ATTACK) {
			var message = packet(data, 8);
			if (field == FIELD_HERO_STATE_ATTACK)
				message.readUTF();
			var attack = AttackChoreography.readFromPacket(message);
			if (attack.combatResults != null)
				for (result in attack.combatResults)
					hit(result);
		}
	}

	function readMonster(id:Int, message:DcNetworkPacket):Void {
		var type:Int = message.readUnsignedInt();
		message.readUnsignedByte();
		message.readFloat();
		message.readFloat();
		message.readFloat();
		message.readFloat();
		message.readUnsignedByte();
		message.readUnsignedInt();
		for (i in 0...4)
			WeaponDetails.readFromPacket(message);
		message.readUTF();
		var team = message.readByte();
		message.readByte();
		message.readUnsignedByte();
		var master:Int = message.readUnsignedInt();
		npcType.set(id, type);
		npcTeam.set(id, team);
		npcMaster.set(id, master);
	}

	function readHero(id:Int, message:DcNetworkPacket):Void {
		var type:Int = message.readUnsignedInt();
		message.readFloat();
		message.readFloat();
		message.readFloat();
		message.readFloat();
		message.readUnsignedByte();
		message.readUnsignedShort();
		for (i in 0...4)
			WeaponDetails.readFromPacket(message);
		for (i in 0...2)
			ConsumableDetails.readFromPacket(message);
		message.readUnsignedByte();
		message.readUnsignedByte();
		var account:Int = message.readUnsignedInt();
		message.readUTF();
		var team = message.readByte();
		heroAccount.set(id, account);
		heroTeam.set(id, team);
		var member = memberOf(account);
		member.heroType = type;
		member.skin = message.readUnsignedInt();
		member.name = message.readUTF();
		message.readUnsignedShort();
		member.experience = message.readUnsignedInt();
		for (i in 0...4)
			message.readUnsignedShort();
		message.readUnsignedInt();
		message.readUnsignedByte();
		member.ascension = message.readUnsignedInt();
	}

	function arrive(id:Int):Void {
		if (present.exists(id) || !heroAccount.exists(id))
			return;
		present.set(id, 1);
		var account = heroAccount.get(id);
		var list = stays.get(account);
		if (list == null) {
			list = [];
			stays.set(account, list);
		}
		// Back soon after leaving (a new floor makes every hero anew): the same stay
		if (list.length >= 2 && now - list[list.length - 1] < AWAY)
			list.pop();
		else
			list.push(now);
		list.push(-1);
	}

	function leave(id:Int, time:Int):Void {
		if (!present.remove(id))
			return;
		var list = stays.get(heroAccount.get(id));
		if (list != null && list.length >= 2 && list[list.length - 1] < 0)
			list[list.length - 1] = time;
	}

	function memberOf(account:Int):Member {
		for (member in members)
			if (member.account == account)
				return member;
		var member = new Member(account);
		members.push(member);
		return member;
	}

	/** Everyone who was in the dungeon, in the order they first came. */
	public function everyone():Array<Member> {
		return members;
	}

	/** A player's stays: start and end times one after the other, or null when never there. */
	public function staysOf(account:Int):Array<Int> {
		return stays.get(account);
	}

	function isProp(type:Int):Bool {
		var actors = facade.gameMaster.getActorMap(cast type);
		if (actors == null)
			return false;
		var actor:Dynamic = actors.itemFor(type);
		return actor != null && actor.CharType == "PROP";
	}

	function hit(result:CombatResult):Void {
		if (result.damage == 0 || result.blocked != 0 || result.attack == null)
			return;
		var target:Int = result.attackee;
		if (!npcType.exists(target))
			return;
		var targetTeam = npcTeam.get(target);
		if (targetTeam == DBGlobal.TEAM_ENVIRONMENT || targetTeam == DBGlobal.TEAM_3 || isProp(npcType.get(target)))
			return;
		// A summon's or a pet's hits count for its hero
		var id:Int = result.attacker;
		var steps = 0;
		while (!heroAccount.exists(id) && steps < 4) {
			var master = npcMaster.get(id);
			if (master == null || master == 0 || master == id)
				return;
			id = master;
			steps = steps + 1;
		}
		if (!heroAccount.exists(id) || heroTeam.get(id) == targetTeam)
			return;
		var attack:Dynamic = facade.gameMaster.attackById.itemFor(result.attack.attackType);
		if (attack == null || attack.DamageMod > 0)
			return;
		add(heroAccount.get(id), Math.abs(result.damage));
	}

	function add(account:Int, amount:Float):Void {
		var at = accounts.indexOf(account);
		if (at < 0) {
			accounts.push(account);
			times.push([]);
			totals.push([]);
			windows.push([]);
			windowEnds.push(0);
			at = accounts.length - 1;
		}
		var list = totals[at];
		var total = list.length == 0 ? 0.0 : list[list.length - 1];
		var stretches = windows[at].length == 0 ? 0 : windows[at][windows[at].length - 1];
		if (stretches == 0 || now >= windowEnds[at]) {
			windowEnds[at] = now + WINDOW;
			stretches = stretches + 1;
		}
		times[at].push(now);
		list.push(total + amount);
		windows[at].push(stretches);
	}

	/** "account:total:stretches;..." up to a moment of the recording. */
	public function at(time:Float):String {
		var parts:Array<String> = [];
		for (i in 0...accounts.length) {
			var list = times[i];
			var low = 0;
			var high = list.length;
			while (low < high) {
				var middle = (low + high) >> 1;
				if (list[middle] <= time)
					low = middle + 1;
				else
					high = middle;
			}
			var total = low == 0 ? 0.0 : totals[i][low - 1];
			var stretches = low == 0 ? 0 : windows[i][low - 1];
			parts.push(accounts[i] + ":" + Math.round(total) + ":" + stretches);
		}
		return parts.join(";");
	}
}
