package mods.dungeon_replay_cinema;

import haxe.io.Bytes;

/** The game's messages: which kind, for which object. */
class Wire {
	public static inline final UPDATE_FIELD = 124;

	/** An object goes. */
	public static inline final GONE = 125;

	public static inline final DELETE = 127;

	public static inline final CREATE = 134;

	public static inline final CREATE_OTHER = 135;

	public static inline final CREATE_OWNER = 136;

	public static inline final INTEREST = 148;

	public static inline final CLASS_MONSTER = 27;

	public static inline final CLASS_HERO = 28;

	public static inline final CLASS_PRESENCE = 31;

	public static inline final CLASS_PLAYER = 30;

	public static inline final CLASS_FLOOR = 33;

	public static inline final CLASS_AREA = 37;

	public static inline final CLASS_SUMMARY = 39;

	public static inline final CLASS_BUFF = 42;

	public static inline final CLASS_MATCHMAKER = 43;

	/** A floor's tiles, when they come after it. */
	public static inline final FIELD_TILES = 203;

	/** The matchmaker's word that the dungeon was left. */
	public static inline final FIELD_EXIT_COMPLETE = 308;

	public static function code(message:Bytes):Int {
		return message.length < 2 ? 0 : message.getUInt16(0);
	}

	/** The class of the object a message creates, or -1. */
	public static function createdClass(message:Bytes):Int {
		var kind = code(message);
		if ((kind == CREATE || kind == CREATE_OTHER) && message.length >= 16)
			return message.getUInt16(10);
		if (kind == CREATE_OWNER && message.length >= 8)
			return message.getUInt16(2);
		return -1;
	}

	/** The object a message is about, or 0. */
	public static function objectId(message:Bytes):Int {
		var kind = code(message);
		if ((kind == CREATE || kind == CREATE_OTHER) && message.length >= 16)
			return message.getInt32(12);
		if ((kind == CREATE_OWNER || kind == INTEREST) && message.length >= 8)
			return message.getInt32(4);
		// A field changed, or the object goes (three ways to say so)
		if (kind >= UPDATE_FIELD && kind <= DELETE && message.length >= 6)
			return message.getInt32(2);
		return 0;
	}

	/**
	 * A new floor without its film (the tutorial's boss has one): the game asks for the hero only when that
	 * film is over, long after the recording goes on.
	 */
	public static function withoutFilm(message:Bytes):Bytes {
		if (createdClass(message) != CLASS_FLOOR)
			return message;
		// The map, then its tier and its tiles' library, the tiles and a flag
		var at = afterText(message, afterText(message, 20));
		if (at + 2 > message.length)
			return message;
		at = at + 2 + message.getUInt16(at) + 1;
		var end = afterText(message, afterText(message, at));
		if (end > message.length || end <= at + 4)
			return message;
		var plain = Bytes.alloc(message.length - (end - at) + 4);
		plain.blit(0, message, 0, at);
		plain.setUInt16(at, 0);
		plain.setUInt16(at + 2, 0);
		plain.blit(at + 4, message, end, message.length - end);
		return plain;
	}

	/** Where a text that starts at `at` ends; past the message when it does not fit in it. */
	static function afterText(message:Bytes, at:Int):Int {
		return at + 2 > message.length ? message.length + 1 : at + 2 + message.getUInt16(at);
	}

	/** An area that names these kinds of monsters, which the game loads before it shows the dungeon. */
	public static function withKinds(message:Bytes, kinds:Array<Int>):Bytes {
		// Its tiles' names come first
		var at = afterText(message, 16);
		if (at + 2 > message.length)
			return message;
		var end = at + 2 + message.getUInt16(at);
		if (end > message.length)
			return message;
		var size = kinds.length * 4;
		var full = Bytes.alloc(at + 2 + size + message.length - end);
		full.blit(0, message, 0, at);
		full.setUInt16(at, size);
		for (i in 0...kinds.length)
			full.setInt32(at + 2 + i * 4, kinds[i]);
		full.blit(at + 2 + size, message, end, message.length - end);
		return full;
	}

	public static function isTiles(message:Bytes):Bool {
		return code(message) == UPDATE_FIELD && message.length >= 8 && message.getUInt16(6) == FIELD_TILES;
	}

	public static function isExit(message:Bytes):Bool {
		return code(message) == UPDATE_FIELD && message.length >= 8 && message.getUInt16(6) == FIELD_EXIT_COMPLETE;
	}
}
