package mods.dungeon_replay_cinema;

import generatedCode.WeaponDetails;
import haxe.io.Bytes;
import networkCode.DcNetworkPacket;

/** A message as the server writes one, piece by piece. */
class Letter {
	public var packet(default, null):DcNetworkPacket;

	public function new() {
		packet = new DcNetworkPacket();
	}

	public function byte(value:Int):Letter {
		packet.writeByte(value);
		return this;
	}

	public function short(value:Int):Letter {
		packet.writeShort(value);
		return this;
	}

	public function id(value:Int):Letter {
		packet.writeInt(value);
		return this;
	}

	public function float(value:Float):Letter {
		packet.writeFloat(value);
		return this;
	}

	public function text(value:String):Letter {
		packet.writeUTF(value == null ? "" : value);
		return this;
	}

	/** A weapon, or an empty place for one. */
	public function weapon(one:WeaponDetails):Letter {
		var written = one == null ? new WeaponDetails() : one;
		written.writeToPacket(packet);
		return this;
	}

	/** A list: how long it is, then what is in it. */
	public function block(list:Letter):Letter {
		var inside = list.bytes();
		packet.writeShort(inside.length);
		for (i in 0...inside.length)
			packet.writeByte(inside.get(i));
		return this;
	}

	public function bytes():Bytes {
		var size:Int = packet.length;
		var out = Bytes.alloc(size);
		packet.position = 0;
		for (i in 0...size)
			out.set(i, packet.readUnsignedByte());
		packet.position = size;
		return out;
	}
}
