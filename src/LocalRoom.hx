package mods.dungeon_replay_cinema;

import actor.ActorGameObject;
import actor.DamageFloater;
import actor.buffs.DistributedBuffGameObject;
import actor.stateMachine.subStateMachine.ActorChoreographySubState;
import brain.gameObject.GameObject;
import brain.gameObject.LocalUniqueID;
import combat.attack.AttackTimeline;
import distributedObjects.DistributedDungeonFloor;
import distributedObjects.DistributedDungionArea;
import distributedObjects.HeroGameObjectOwner;
import distributedObjects.NPCGameObject;
import distributedObjects.PlayerGameObjectOwner;
import doobers.DooberGameObject;
import events.GameObjectEvent;
import events.HpEvent;
import facade.DBFacade;
import gameMasterDictionary.GMAttack;
import gameMasterDictionary.GMBuffColorType;
import generatedCode.Attack;
import generatedCode.CombatResult;
import generatedCode.ConsumableDetails;
import generatedCode.WeaponDetails;
import haxe.io.Bytes;
import openfl.Lib;
import openfl.events.DataEvent;
import openfl.Vector;
import openfl.events.Event;

/**
 * A dungeon that another mod makes on this PC, without the server (the Training Floor mod's room). Nobody sends
 * messages about it, so this watches the game's own objects and writes the messages the server would have sent.
 * The replay then plays like any other, also without the mod that made the room.
 */
class LocalRoom {
	/** Objects that the game itself numbers would clash with others when it is played: they get numbers from here. */
	static inline final OWN_IDS = 900000000;

	/** The numbers the game gives to objects without a server. */
	static inline final LOCAL_FIRST = 1000000;

	static inline final LOCAL_LAST = 1099999;

	/** How often an actor's place is written at most, in milliseconds. */
	static inline final PLACE_EVERY = 66;

	static inline final CLASS_FOOD = 41;

	/** Events of the room's mod: the parts of a hit or a burn, between commas. */
	static inline final TOLD_HIT = "TRAINING_FLOOR_HIT";

	static inline final TOLD_BURN = "TRAINING_FLOOR_BURN";

	/** Each color of a damage number tells how well the hit did: -2 to 2. */
	static final EFFECTS:Array<Int> = [11613062, 15029422, 16777113, 16737536, 16750592];

	var facade:DBFacade;

	var write:(Int, Bytes) -> Void;

	/** Every object that was there at the last search, by its number in the game: only others have to be looked at. */
	var known:Map<Int, GameObject> = new Map();

	var seen:Array<Seen> = [];

	/** The own hero, which the game does not announce without a server. */
	public var hero(default, null):HeroGameObjectOwner;

	/** The hero's last attack that does damage, which its hits are counted to. */
	var slot = 0;

	var consumable = 0;

	var attackType = 0;

	/** The last helper or pet of the hero that attacked, and with what. */
	var helper = 0;

	var helperAttack = 0;

	/** The last one that attacked the hero, and with what. */
	var enemy = 0;

	var enemyAttack = 0;

	var closed = false;

	/** The room's mod tells each hit itself (Training Floor can): nothing has to be read from the numbers on the screen. */
	var told = false;

	/** The hero's name, once there is one. */
	public var heroName(default, null):String = "";

	/** Its floor was there and is gone again. */
	public var over(default, null):Bool = false;

	/** There was a floor with a hero: something to show. */
	public var filled(default, null):Bool = false;

	var floor:DistributedDungeonFloor;

	/** Whether the dungeon that is entered has no server behind it. */
	public static function made(facade:DBFacade):Bool {
		var manager = facade.mDistributedObjectManager;
		var maker = manager == null ? null : manager.mMatchMaker;
		if (maker == null)
			return false;
		var link = @:privateAccess maker.netIface;
		if (link == null)
			return false;
		return @:privateAccess link.the_gamesocket == null;
	}

	public function new(facade:DBFacade, write:(Int, Bytes) -> Void) {
		this.facade = facade;
		this.write = write;
		// What is there before the room is the town's
		for (one in objects())
			known.set(one.id, one);
		lastNumber = @:privateAccess LocalUniqueID.cache;
		facade.eventManager.addEventListener(TOLD_HIT, hitTold);
		facade.eventManager.addEventListener(TOLD_BURN, burnTold);
		used();
	}

	function objects():Array<GameObject> {
		var list:Array<GameObject> = [];
		var all:Array<Dynamic> = @:privateAccess facade.gameObjectManager.mGameObjects.toArray();
		for (one in all)
			if (Std.isOfType(one, GameObject))
				list.push(one);
		return list;
	}

	/** An object's number in the recording. */
	static function number(id:Int):Int {
		return id >= LOCAL_FIRST && id <= LOCAL_LAST ? OWN_IDS + id : id;
	}

	/** Once a frame: what is new, what changed, and what is gone. */
	public function frame():Void {
		if (over)
			return;
		if (floor != null && floor.isDestroyed) {
			over = true;
			return;
		}
		var now = Lib.getTimer();
		var i = seen.length;
		var gone = false;
		while (i > 0) {
			i = i - 1;
			var one = seen[i];
			if (!one.object.isDestroyed)
				continue;
			gone = true;
			forget(one);
			seen.splice(i, 1);
			send(begin(Wire.GONE).id(one.id));
		}
		// Each new object takes the game's next number, except a hero made anew, whose old one is gone then
		var last:Int = @:privateAccess LocalUniqueID.cache;
		if (gone || last != lastNumber || now >= searchAt) {
			lastNumber = last;
			arrivals();
			searchAt = now + SEARCH_EVERY;
		}
		for (one in seen)
			if (one.actor != null)
				changes(one, now);
			else if (one.object == floor && !closed && floor.pastInitialLoad) {
				closed = true;
				send(begin(Wire.INTEREST).short(0).id(one.id));
			}
		leftover();
	}

	/** How often all objects are looked through when nothing tells of a new one, in milliseconds. */
	static inline final SEARCH_EVERY = 100;

	var searchAt = 0;

	/** The number that the newest object took. */
	var lastNumber = 0;

	/** Writes what is new since the last search. */
	function arrivals():Void {
		var still:Map<Int, GameObject> = new Map();
		var fresh:Array<GameObject> = [];
		for (one in objects())
			if (known.get(one.id) == one)
				still.set(one.id, one);
			else if (!one.isDestroyed)
				fresh.push(one);
		known = still;
		if (fresh.length == 0)
			return;
		// What stands on others comes after them; the first step is for those that no message tells of
		for (step in -1...STEPS)
			for (one in fresh)
				if (stepOf(one) == step && (step < 0 || meet(one)))
					known.set(one.id, one);
	}

	static inline final STEPS = 7;

	/** In which order new objects are written, or -1 for those that no message tells of. */
	static function stepOf(one:GameObject):Int {
		if (Std.isOfType(one, PlayerGameObjectOwner))
			return 0;
		if (Std.isOfType(one, DistributedDungionArea))
			return 1;
		if (Std.isOfType(one, DistributedDungeonFloor))
			return 2;
		if (Std.isOfType(one, HeroGameObjectOwner))
			return 3;
		if (Std.isOfType(one, NPCGameObject))
			return 4;
		if (Std.isOfType(one, DistributedBuffGameObject))
			return 5;
		if (Std.isOfType(one, DooberGameObject))
			return 6;
		return -1;
	}

	function find(object:GameObject):Seen {
		for (one in seen)
			if (one.object == object)
				return one;
		return null;
	}

	/** False for one that is still being put together and has no floor yet: it is tried again at the next search. */
	function meet(object:GameObject):Bool {
		var actor = Std.downcast(object, ActorGameObject);
		if (actor != null && actor.distributedDungeonFloor == null)
			return false;
		var id = number(object.id);
		var one = new Seen(object, actor, id);
		var step = stepOf(object);
		if (step == 0)
			player(cast object, id);
		else if (step == 1)
			area(cast object, id);
		else if (step == 2) {
			floor = cast object;
			ground(floor, id);
		} else if (step == 3) {
			hero = cast object;
			filled = true;
			if (hero.gMHero != null)
				heroName = hero.gMHero.Name;
			own(hero, id);
		} else if (step == 4)
			monster(cast object, id);
		else if (step == 5)
			buff(cast object, id);
		else
			food(cast object, id);
		seen.push(one);
		if (actor == null)
			return true;
		one.hitPoints = actor.hitPoints;
		one.state = @:privateAccess actor.mState;
		one.mana = hero == actor ? hero.manaPoints : 0;
		one.buster = hero == actor ? hero.dungeonBusterPoints : 0;
		one.take(actor);
		one.health = function(event:Event) healthChanged(one, cast event);
		facade.eventManager.addEventListener(GameObjectEvent.uniqueEvent("HpEvent_HP_UPDATE", object.id), one.health);
		if (hero == actor) {
			one.hit = function(_:Event) heroHit(one);
			facade.eventManager.addEventListener("GotHit_" + object.id, one.hit);
		}
		return true;
	}

	function forget(one:Seen):Void {
		if (one.health != null)
			facade.eventManager.removeEventListener(GameObjectEvent.uniqueEvent("HpEvent_HP_UPDATE", one.gameId), one.health);
		if (one.hit != null)
			facade.eventManager.removeEventListener("GotHit_" + one.gameId, one.hit);
		one.health = null;
		one.hit = null;
	}

	public function free():Void {
		facade.eventManager.removeEventListener(TOLD_HIT, hitTold);
		facade.eventManager.removeEventListener(TOLD_BURN, burnTold);
		for (one in seen)
			forget(one);
		seen = [];
		known = new Map();
		hero = null;
		floor = null;
	}

	// ---- what the server would say about a new object

	function begin(code:Int):Letter {
		return new Letter().short(code);
	}

	function send(letter:Letter):Void {
		write(Tape.MESSAGE, letter.bytes());
	}

	/** The start of a message that makes an object: what it belongs to, its class and its number. */
	function create(type:Int, id:Int, parent:Int):Letter {
		return begin(Wire.CREATE_OTHER).id(parent).id(0).short(type).id(id);
	}

	function createOwn(type:Int, id:Int, parent:Int):Letter {
		return begin(Wire.CREATE_OWNER).short(type).id(id).id(parent).id(0);
	}

	function parentOf(type:Int):Int {
		for (one in seen)
			if (stepOf(one.object) == type)
				return one.id;
		return 0;
	}

	static inline final AREA = 1;

	static inline final FLOOR = 2;

	function player(one:PlayerGameObjectOwner, id:Int):Void {
		var letter = createOwn(Wire.CLASS_PLAYER, id, 0).text(one.screenName);
		// The look that is loaded early: the hero's own message has it too
		letter.id(0).id(0);
		for (i in 0...3)
			letter.weapon(null);
		letter.id(0).id(0).short(0).id(0);
		send(letter);
	}

	function area(one:DistributedDungionArea, id:Int):Void {
		var names:Vector<String> = @:privateAccess one.mTileLibrary;
		var list = new Letter();
		for (name in names) {
			tiles(name);
			list.text(name);
		}
		var kinds = new Letter();
		for (kind in one.mCacheNpc)
			kinds.id(kind);
		send(create(Wire.CLASS_AREA, id, 0).block(list).block(kinds).short(0));
	}

	/** The room's own tiles are in no file of the game: they go into the recording. */
	function tiles(name:String):Void {
		var set:Dynamic = facade.getTileLibraryJson(name);
		if (set == null)
			return;
		var text = haxe.Json.stringify({name: name, tiles: set});
		write(Tape.TILES, Bytes.ofString(text));
	}

	function ground(one:DistributedDungeonFloor, id:Int):Void {
		var list = new Letter();
		var used = @:privateAccess one.mTileNetworkComponents;
		if (used != null)
			for (tile in used)
				list.id(tile.x).id(tile.y).text(tile.tileId);
		var letter = create(Wire.CLASS_FLOOR, id, parentOf(AREA));
		letter.id(@:privateAccess one.mCurrentMapNodeId).text(@:privateAccess one.mColiseumTierConstant).text(@:privateAccess one.mTileLibraryPath);
		letter.block(list).byte(0).text("").text("").short(one.currentFloorNum).short(0);
		send(letter);
	}

	function own(one:HeroGameObjectOwner, id:Int):Void {
		var letter = createOwn(Wire.CLASS_HERO, id, parentOf(FLOOR)).id(one.type);
		letter.float(one.positionX).float(one.positionY).float(one.heading).float(1).byte(one.flip).short(one.hitPoints);
		weapons(letter, one);
		var boosters:Vector<ConsumableDetails> = @:privateAccess one.mConsumableDetails;
		for (i in 0...2) {
			var booster = boosters == null || i >= boosters.length ? null : boosters[i];
			letter.id(booster == null ? 0 : booster.type).short(booster == null || booster.type == 0 ? 0 : 1);
		}
		letter.byte(0).byte(0).id(one.playerID).text(stateOf(one)).byte(one.team).id(one.skinType).text(one.screenName);
		letter.short(one.manaPoints).id(one.experiencePoints);
		var points:Vector<UInt> = @:privateAccess one.mSlotPoints;
		for (i in 0...4)
			letter.short(points == null || i >= points.length ? 0 : points[i]);
		letter.id(one.dungeonBusterPoints).byte(0).id(one.ascensionLevel);
		send(letter);
	}

	function monster(one:NPCGameObject, id:Int):Void {
		var letter = create(Wire.CLASS_MONSTER, id, parentOf(FLOOR)).id(one.type).byte(one.level);
		letter.float(one.positionX).float(one.positionY).float(one.heading).float(1).byte(one.flip).id(one.hitPoints);
		weapons(letter, one);
		letter.text(stateOf(one)).byte(one.team).byte(one.layer).byte(one.triggerState ? 1 : 0).id(number(@:privateAccess one.mMasterId));
		send(letter);
	}

	static function stateOf(one:ActorGameObject):String {
		var state:String = @:privateAccess one.mState;
		return state == null ? "" : state;
	}

	static function weapons(letter:Letter, one:ActorGameObject):Void {
		var all:Vector<WeaponDetails> = @:privateAccess one.mWeaponDetails;
		for (i in 0...4)
			letter.weapon(all == null || i >= all.length ? null : all[i]);
	}

	function buff(one:DistributedBuffGameObject, id:Int):Void {
		send(create(Wire.CLASS_BUFF, id, 0).id(one.type).id(number(@:privateAccess one.mEffectedActor)).id(number(one.attackerActor)));
	}

	function food(one:DooberGameObject, id:Int):Void {
		send(create(CLASS_FOOD, id, parentOf(FLOOR)).id(one.type).float(one.positionX).float(one.positionY).byte(one.layer));
	}

	// ---- what the server would say about a change

	function field(id:Int, which:Int):Letter {
		return begin(Wire.UPDATE_FIELD).id(id).short(which);
	}

	function changes(one:Seen, now:Int):Void {
		var actor = one.actor;
		var mine = actor == hero;
		var state = stateOf(actor);
		if (state != one.state) {
			one.state = state;
			send(field(one.id, mine ? 158 : 139).text(state));
		}
		if (mine) {
			// Its places are written by the recorder itself
			if (hero.manaPoints != one.mana) {
				one.mana = hero.manaPoints;
				send(field(one.id, 164).short(one.mana));
			}
			if (hero.dungeonBusterPoints != one.buster) {
				one.buster = hero.dungeonBusterPoints;
				send(field(one.id, 167).id(one.buster));
			}
			return;
		}
		if (now < one.placeAt || actor.isDead())
			return;
		if (actor.positionX != one.x || actor.positionY != one.y)
			send(field(one.id, 133).float(actor.positionX).float(actor.positionY));
		else if (actor.heading == one.heading)
			return;
		if (actor.heading != one.heading)
			send(field(one.id, 134).float(actor.heading));
		one.take(actor);
		one.placeAt = now + PLACE_EVERY;
	}

	/** An actor of the room starts an attack, a jump out of sight, or is thrown by a hit. */
	public function acted(state:ActorChoreographySubState, actor:ActorGameObject):Void {
		var one = find(actor);
		var script = @:privateAccess state.mCurrentScript;
		if (one == null || script == null)
			return;
		var result:CombatResult = @:privateAccess script.mCurrentCombatResult;
		var attack = Std.downcast(script, AttackTimeline);
		if (attack == null) {
			if (result != null)
				one.result = result;
			else if (actor != hero && StringTools.startsWith(script.attackName, "TELEPORT"))
				send(field(one.id, 146).text(script.attackName));
			return;
		}
		if (actor == hero)
			return;
		var type:Int = @:privateAccess attack.mCurrentAttackType;
		var target = attack.targetActor;
		if (harms(type)) {
			if (actor.team != hero.team) {
				enemy = one.id;
				enemyAttack = type;
			} else {
				helper = one.id;
				helperAttack = type;
			}
		}
		if (attack.weapon == null)
			return;
		var sent = new Attack();
		sent.weaponSlot = Std.int(attack.weapon.slot);
		sent.attackType = type;
		sent.targetActorDoid = target == null ? 0 : number(target.id);
		// The attack, whether it goes on, its speed, how many shots, and no hits yet: those come when they land
		var letter = field(one.id, 144);
		sent.writeToPacket(letter.packet);
		letter.byte(0).float(attack.playSpeed).float(1).short(0);
		// A turn that came with the attack goes first
		if (actor.heading != one.heading) {
			one.heading = actor.heading;
			send(field(one.id, 134).float(actor.heading));
		}
		send(letter);
	}

	/** The own hero starts an attack. */
	public function attacked(slot:Int, consumable:Bool, type:Int):Void {
		// A heal or a dish: what still hits comes from before it
		if (!harms(type))
			return;
		this.slot = slot;
		this.consumable = consumable ? 1 : 0;
		attackType = type;
	}

	function harms(type:Int):Bool {
		var attack:GMAttack = type == 0 ? null : facade.gameMaster.attackById.itemFor(type);
		return attack != null && attack.DamageMod < 0;
	}

	// ---- hits that the room's mod tells of

	static function parts(event:Event):Array<Int> {
		var text:String = (cast event : DataEvent).data;
		return [for (part in text.split(",")) Std.parseInt(part)];
	}

	function hitTold(event:Event):Void {
		told = true;
		var all = parts(event);
		if (all.length < 11)
			return;
		var one = numbered(all[1]);
		if (one == null)
			return;
		one.result = null;
		var made = new CombatResult();
		made.attacker = number(all[0]);
		made.attackee = one.id;
		made.damage = all[2];
		made.attack = new Attack();
		made.attack.weaponSlot = all[3];
		made.attack.isConsumableWeapon = all[4];
		made.attack.attackType = all[5];
		made.attack.targetActorDoid = number(all[6]);
		made.suffer = all[7];
		made.knockback = all[8];
		made.criticalHit = all[9];
		made.effectiveness = all[10];
		sendHit(one, made);
	}

	function burnTold(event:Event):Void {
		told = true;
		var all = parts(event);
		var one = all.length < 3 ? null : numbered(all[0]);
		if (one != null)
			burned(one, all[1], all[2]);
	}

	/** The one with this number in the game. */
	function numbered(id:Int):Seen {
		for (one in seen)
			if (one.gameId == id)
				return one;
		return null;
	}

	function sendHit(one:Seen, made:CombatResult):Void {
		made.scalingMaxPowerMultiplier = 1;
		var letter = field(one.id, one.actor == hero ? 161 : 145);
		made.writeToPacket(letter.packet);
		send(letter);
	}

	// ---- hits: the game shows the number first, then the health changes

	/** The number the game wrote last, or null when it was read already. */
	static function shown():String {
		var style = @:privateAccess DamageFloater.sStyle;
		var text = style.text;
		return text == null || text == "" ? null : text;
	}

	static function used():Void {
		@:privateAccess DamageFloater.sStyle.text = "";
	}

	/** The kind of burn that has this color, or 0. */
	function burnOf(color:Int):Int {
		if (EFFECTS.indexOf(color) >= 0)
			return 0;
		var kinds:Array<Dynamic> = facade.gameMaster.buffColorTypeById.toArray();
		for (kind in kinds) {
			var one = Std.downcast(kind, GMBuffColorType);
			if (one != null && one.Id > 10 && (one.ColorHex : Int) == color)
				return one.Id;
		}
		return 0;
	}

	function healthChanged(one:Seen, event:HpEvent):Void {
		var now:Int = event.hp;
		var lost = one.hitPoints - now;
		one.hitPoints = now;
		var text = shown();
		if (!told && lost > 0 && (one.actor != hero || text != null)) {
			if (text == null || !StringTools.startsWith(text, "-"))
				hit(one, -lost, false, 0);
			else
				written(one, text, true);
		}
		if (one.actor == hero)
			send(field(one.id, 152).short(now));
		else
			send(field(one.id, 137).id(now));
	}

	/** The hero was hit: with endless health that does not change. */
	function heroHit(one:Seen):Void {
		if (told)
			return;
		var text = shown();
		if (text != null && StringTools.startsWith(text, "-"))
			written(one, text, false);
	}

	/** Writes what a damage number on the screen stands for: a hit or, when it `mayBurn`, a burn. One of those is as red as a hit. */
	function written(one:Seen, text:String, mayBurn:Bool):Void {
		var style = @:privateAccess DamageFloater.sStyle;
		var color:Int = style.color;
		var critical = style.crit;
		used();
		var amount = Std.parseInt(StringTools.replace(text, "!", ""));
		if (amount == null || amount == 0)
			return;
		var burn = critical || !mayBurn ? 0 : burnOf(color);
		if (burn == 0) {
			var effect = EFFECTS.indexOf(color);
			hit(one, amount, critical, effect < 0 ? 0 : effect - 2);
			return;
		}
		burned(one, amount, burn);
	}

	function burned(one:Seen, amount:Int, burn:Int):Void {
		if (hero == null)
			return;
		var mine = number(hero.id);
		if (one.actor == hero)
			send(field(mine, 171).id(amount).id(burn).byte(0));
		else
			send(field(mine, 170).id(one.id).id(amount).id(burn).byte(0));
	}

	function hit(one:Seen, amount:Int, critical:Bool, effect:Int):Void {
		if (hero == null)
			return;
		var mine = one.actor == hero;
		var known = one.result;
		one.result = null;
		var made = new CombatResult();
		made.attack = new Attack();
		if (known != null && known.attack != null) {
			made.attacker = number(known.attacker);
			made.attack.weaponSlot = known.attack.weaponSlot;
			made.attack.isConsumableWeapon = known.attack.isConsumableWeapon;
			made.attack.attackType = known.attack.attackType;
			made.suffer = known.suffer;
			made.knockback = known.knockback;
		} else if (mine) {
			made.attacker = enemy;
			made.attack.attackType = enemyAttack;
		} else if (attackType == 0) {
			made.attacker = helper;
			made.attack.attackType = helperAttack;
		} else {
			made.attacker = number(hero.id);
			made.attack.weaponSlot = slot;
			made.attack.isConsumableWeapon = consumable;
			made.attack.attackType = attackType;
		}
		if (!harms(made.attack.attackType))
			return;
		made.attackee = one.id;
		made.damage = amount;
		made.criticalHit = critical ? 1 : 0;
		made.effectiveness = effect;
		sendHit(one, made);
	}

	/** A burn on a hero with endless health changes nothing but the number on the screen. */
	function leftover():Void {
		var text = shown();
		if (text == null)
			return;
		var color:Int = @:privateAccess DamageFloater.sStyle.color;
		used();
		if (told || hero == null || hero.isDestroyed || !StringTools.startsWith(text, "-"))
			return;
		var amount = Std.parseInt(StringTools.replace(text, "!", ""));
		var burn = burnOf(color);
		var one = find(hero);
		if (amount != null && burn > 0 && one != null)
			burned(one, amount, burn);
	}
}
