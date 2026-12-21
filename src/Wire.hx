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

	public static inline final CLASS_HERO = 28;

	public static inline final CLASS_PRESENCE = 31;

	public static inline final CLASS_PLAYER = 30;

	public static inline final CLASS_FLOOR = 33;

	public static inline final CLASS_AREA = 37;

	public static inline final CLASS_SUMMARY = 39;

	public static inline final CLASS_BUFF = 42;

	public static inline final CLASS_MATCHMAKER = 43;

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

	public static function isExit(message:Bytes):Bool {
		return code(message) == UPDATE_FIELD && message.length >= 8 && message.getUInt16(6) == FIELD_EXIT_COMPLETE;
	}
}
