package mods.dungeon_replay_cinema;

import haxe.io.Bytes;

/**
 * Finds what the dungeon looks like at any moment of a recording. The server's messages say everything about an
 * object: when it is made and goes, and each new value. So the last message of each value before a moment makes
 * that moment, without playing what comes before it.
 */
class Timeline {
	static inline final FIELD_NPC_STATE = 139;

	static inline final FIELD_COLLECTED = 300;

	static inline final FIELD_FLOOR_ENDING = 223;

	static inline final FIELD_DUNGEON_ENDING = 224;

	static inline final FIELD_FLOOR_FAILING = 225;

	var tape:Tape;

	/** Which made messages are the own hero's, by message number (1 each). */
	var own:Map<Int, Int> = new Map();

	public function new(tape:Tape) {
		this.tape = tape;
	}

	/** How many messages come up to a time. */
	public function countAt(time:Float):Int {
		var low = 0;
		var high = tape.times.length;
		while (low < high) {
			var middle = (low + high) >> 1;
			if (tape.times[middle] <= time)
				low = middle + 1;
			else
				high = middle;
		}
		return low;
	}

	/** Whether a message gives an object a value that stays, unlike an attack or a hit. */
	static function stays(field:Int):Bool {
		// Monsters: all but attacks, hits and scripts
		if (field >= 131 && field <= 143)
			return true;
		// Heroes: all but attacks and hits; a revive's attack comes with its state, which follows by itself
		if (field >= 147 && field <= 159 || field >= 162 && field <= 169)
			return true;
		// Players: the name, the look and the gold, not the chat
		if (field >= 187 && field <= 189)
			return true;
		// Floors: what they are built of, not texts, sounds and camera moves; areas alike
		if (field >= 200 && field <= 208 || field >= 219 && field <= 221)
			return true;
		// Loot: not from where it jumped out
		return field >= 296 && field <= 298 || field >= 301 && field <= 303;
	}

	/** Whether a state message says dead. */
	static function saysDead(data:Bytes):Bool {
		return data.length >= 14 && data.getUInt16(8) == 4 && data.getString(10, 4) == "dead";
	}

	public function momentAt(count:Int):Moment {
		return extend(new Moment(0), count);
	}

	/** Takes a moment on to a later one, reading only the messages between them. It changes `moment`. */
	public function extend(moment:Moment, count:Int):Moment {
		var found = moment.all;
		var byId = moment.byId;
		var heroPoint = moment.heroPoint;
		for (i in moment.count...count) {
			var data = tape.data[i];
			var kind = tape.kinds[i];
			if (kind == Tape.POINT) {
				if (data.get(0) == Tape.POINT_HERO)
					heroPoint = i;
				continue;
			}
			if (kind != Tape.MESSAGE)
				continue;
			var id = Wire.objectId(data);
			var type = Wire.createdClass(data);
			if (type >= 0) {
				if (type == Wire.CLASS_PRESENCE || type == Wire.CLASS_MATCHMAKER)
					continue;
				var being = new Being(id, type, i);
				if (type == Wire.CLASS_BUFF && data.length >= 24)
					being.on = data.getInt32(20);
				if (Wire.code(data) == Wire.CREATE_OWNER && type == Wire.CLASS_HERO)
					own.set(i, 1);
				byId.set(id, being);
				found.push(being);
				if (type == Wire.CLASS_FLOOR) {
					moment.floor = being;
					moment.ending = -1;
					moment.closure = -1;
					heroPoint = -1;
				}
				continue;
			}
			var being = byId.get(id);
			if (being == null)
				continue;
			var code = Wire.code(data);
			if (code == Wire.INTEREST) {
				if (being == moment.floor)
					moment.closure = i;
			} else if (code == Wire.UPDATE_FIELD) {
				var field = data.getUInt16(6);
				if (field == FIELD_FLOOR_ENDING || field == FIELD_DUNGEON_ENDING || field == FIELD_FLOOR_FAILING)
					moment.ending = i;
				else if (field == FIELD_COLLECTED || field == FIELD_NPC_STATE && saysDead(data))
					being.over = true;
				else if (stays(field))
					being.put(field, i);
			} else {
				byId.remove(id);
				if (being == moment.floor)
					moment.floor = null;
			}
		}
		moment.heroPoint = heroPoint;
		moment.count = count;
		moment.beings = [];
		for (being in found)
			if (!being.over && byId.get(being.id) == being)
				moment.beings.push(being);
		return moment;
	}

	/** The own hero's object is not made anew for a jump on the same floor: the screen hangs on it. */
	function isOwn(being:Being):Bool {
		return being.type == Wire.CLASS_HERO && own.exists(being.made);
	}

	/** Floors, areas and players stay as they are while they are the same. */
	static function isFrame(being:Being):Bool {
		return being.type == Wire.CLASS_FLOOR || being.type == Wire.CLASS_AREA || being.type == Wire.CLASS_PLAYER;
	}

	public function plan(from:Moment, to:Moment):Jump {
		var jump = new Jump(from, to);
		var ended = from.ending >= to.count;
		jump.newFloor = from.floor == null || to.floor == null || from.floor.made != to.floor.made || ended;
		// Objects that go and come back although they are the same, by id
		var again:Map<Int, Int> = new Map();
		for (being in from.beings) {
			var later = to.same(being);
			if (later == null)
				continue;
			if (jump.newFloor) {
				if (being.type != Wire.CLASS_AREA && being.type != Wire.CLASS_PLAYER)
					again.set(being.id, 1);
			} else if (!isFrame(being) && !isOwn(being) && cannotGoBack(being, later)) {
				again.set(being.id, 1);
			}
		}
		if (!jump.newFloor)
			for (being in from.beings)
				if (being.on != 0 && to.same(being) != null && again.exists(being.on))
					again.set(being.id, 1);
		// What is dead or picked up is still known to the game until the server says it is gone
		for (id in from.byId.keys())
			if (from.byId.get(id).over)
				jump.remove.push(id);
		var i = from.beings.length;
		while (i > 0) {
			i = i - 1;
			var being = from.beings[i];
			if (to.same(being) == null || again.exists(being.id))
				jump.remove.push(being.id);
		}
		var split = false;
		for (being in to.beings) {
			if (being.on != 0 && !there(to, being.on))
				continue;
			if (jump.newFloor && !split && to.heroPoint >= 0 && being.made > to.heroPoint) {
				split = true;
				jump.beforeHero = jump.give.length;
			}
			var before = from.same(being);
			if (before == null || again.exists(being.id)) {
				jump.give.push(being.made);
				for (message in sorted(being.set))
					jump.give.push(message);
			} else {
				values(jump, before, being);
			}
		}
		if (!split)
			jump.beforeHero = jump.give.length;
		return jump;
	}

	static function there(moment:Moment, id:Int):Bool {
		var being = moment.byId.get(id);
		return being != null && !being.over;
	}

	/** Whether a value changed after the earlier moment that had none of its own yet: only making it again has it. */
	static function cannotGoBack(now:Being, then:Being):Bool {
		for (field in now.fields)
			if (then.last(field) < 0)
				return true;
		return false;
	}

	/** The values that differ, for an object that stays. */
	function values(jump:Jump, now:Being, then:Being):Void {
		var differ:Array<Int> = [];
		for (i in 0...then.fields.length)
			if (now.last(then.fields[i]) != then.set[i])
				differ.push(then.set[i]);
		for (message in sorted(differ))
			jump.give.push(message);
		if (!isOwn(then))
			return;
		for (field in now.fields)
			if (then.last(field) < 0)
				jump.reset.push(field);
	}

	static function sorted(numbers:Array<Int>):Array<Int> {
		var copy = numbers.copy();
		copy.sort(function(a, b) return a - b);
		return copy;
	}
}
