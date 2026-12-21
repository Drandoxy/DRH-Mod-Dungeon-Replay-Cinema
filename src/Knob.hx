package mods.dungeon_replay_cinema;

import openfl.display.GradientType;
import openfl.display.Graphics;
import openfl.display.Sprite;
import openfl.events.MouseEvent;
import openfl.geom.Matrix;
import openfl.text.TextField;
import openfl.text.TextFormat;

/** A button of the player's bar, in the look of the game's buttons: a picture or a word on it. */
class Knob extends Sprite {
	public static inline final PLAY = 1;

	public static inline final PAUSE = 2;

	/** Lucide's "repeat" icon. */
	public static inline final AGAIN = 3;

	public static inline final BACK = 4;

	public static inline final FORWARD = 5;

	/** No picture: a word. */
	public static inline final WORD = 0;

	static inline final WHITE = 0xFFFFFF;

	/** Its width without what the text field adds. */
	public var wide(default, null):Float;

	var w:Float;

	var h:Float;

	var picture:Int;

	/** 0 dark, 1 green, 2 red. */
	var color:Int;

	var over = false;

	var label:TextField;

	var word = "";

	var press:Void->Void;

	public function new(w:Float, h:Float, picture:Int, color:Int, press:Void->Void) {
		super();
		this.w = w;
		wide = w;
		this.h = h;
		this.picture = picture;
		this.color = color;
		this.press = press;
		buttonMode = true;
		mouseChildren = false;
		addEventListener(MouseEvent.MOUSE_OVER, entered);
		addEventListener(MouseEvent.MOUSE_OUT, left);
		addEventListener(MouseEvent.MOUSE_DOWN, swallow);
		addEventListener(MouseEvent.CLICK, clicked);
		paint();
	}

	function entered(_:MouseEvent):Void {
		over = true;
		paint();
	}

	function left(_:MouseEvent):Void {
		over = false;
		paint();
	}

	function swallow(event:MouseEvent):Void {
		event.stopPropagation();
	}

	function clicked(event:MouseEvent):Void {
		event.stopPropagation();
		if (enabled)
			press();
	}

	/** Greyed out and without effect when false. */
	public var enabled(default, set):Bool = true;

	function set_enabled(value:Bool):Bool {
		enabled = value;
		alpha = value ? 1 : 0.55;
		buttonMode = value;
		return value;
	}

	public function show(picture:Int):Void {
		if (this.picture == picture)
			return;
		this.picture = picture;
		paint();
	}

	public function say(text:String):Void {
		if (text == word)
			return;
		word = text;
		if (label == null) {
			label = new TextField();
			label.embedFonts = Look.embedded;
			label.selectable = false;
			label.mouseEnabled = false;
			label.filters = [Look.outline()];
			addChild(label);
		}
		var size = Std.int(h * 0.44);
		label.width = w + 100;
		label.height = h;
		while (true) {
			var format = new TextFormat(Look.font, size, WHITE, true);
			label.defaultTextFormat = format;
			label.text = text.toUpperCase();
			label.setTextFormat(format);
			if (label.textWidth <= w - 14 || size <= 9)
				break;
			size = size - 1;
		}
		label.x = (w - label.textWidth) / 2 - 2;
		label.y = (h - label.textHeight) / 2 - 2;
	}

	function paint():Void {
		var g = graphics;
		g.clear();
		var fill = [0x6B4A2A, 0x47301A, 0x2B1B0D];
		if (color == 1)
			fill = [0x00DF00, 0x00A000, 0x136600];
		else if (color == 2)
			fill = [0xF0383A, 0xC81E22, 0x7A0D10];
		if (over) {
			if (color == 1)
				fill = [0x29F511, 0x08B300, 0x177500];
			else if (color == 2)
				fill = [0xFF5A5C, 0xDC2A2E, 0x8E1216];
			else
				fill = [0x86603A, 0x5E4124, 0x3A2513];
		}
		var matrix = new Matrix();
		matrix.createGradientBox(w, h, Math.PI / 2, 0, 0);
		g.lineStyle(2, 0x130A02);
		g.beginGradientFill(GradientType.LINEAR, fill, [1, 1, 1], [0, 105, 255], matrix);
		g.drawRoundRect(1, 1, w - 2, h - 2, 14, 14);
		g.endFill();
		g.lineStyle();
		var x = w / 2;
		var y = h / 2;
		var r = h * 0.24;
		if (picture == PLAY) {
			arrow(g, x - r * 0.8, y, r * 1.9, r);
		} else if (picture == PAUSE) {
			box(g, x - r * 0.85, y - r, r * 0.6, r * 2);
			box(g, x + r * 0.25, y - r, r * 0.6, r * 2);
		} else if (picture == AGAIN) {
			repeat(g, x, y, h * 0.6);
		} else if (picture == BACK) {
			arrow(g, x + r * 0.05, y, -r * 1.2, r * 0.9);
			arrow(g, x + r * 1.25, y, -r * 1.2, r * 0.9);
		} else if (picture == FORWARD) {
			arrow(g, x - r * 0.05, y, r * 1.2, r * 0.9);
			arrow(g, x - r * 1.25, y, r * 1.2, r * 0.9);
		}
	}

	/** Lucide's "repeat" (ISC license) on its 24 by 24 grid, `size` across, centred on x, y. */
	static function repeat(g:Graphics, x:Float, y:Float, size:Float):Void {
		var k = size / 24;
		var left = x - 12 * k;
		var top = y - 12 * k;
		g.lineStyle(2 * k, WHITE, 1, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		g.moveTo(left + 17 * k, top + 2 * k);
		g.lineTo(left + 21 * k, top + 6 * k);
		g.lineTo(left + 17 * k, top + 10 * k);
		g.moveTo(left + 3 * k, top + 11 * k);
		g.lineTo(left + 3 * k, top + 10 * k);
		g.curveTo(left + 3 * k, top + 6 * k, left + 7 * k, top + 6 * k);
		g.lineTo(left + 21 * k, top + 6 * k);
		g.moveTo(left + 7 * k, top + 22 * k);
		g.lineTo(left + 3 * k, top + 18 * k);
		g.lineTo(left + 7 * k, top + 14 * k);
		g.moveTo(left + 21 * k, top + 13 * k);
		g.lineTo(left + 21 * k, top + 14 * k);
		g.curveTo(left + 21 * k, top + 18 * k, left + 17 * k, top + 18 * k);
		g.lineTo(left + 3 * k, top + 18 * k);
		g.lineStyle();
	}

	/** A triangle from its flat side at x to its tip. */
	static function arrow(g:Graphics, x:Float, y:Float, length:Float, half:Float):Void {
		g.beginFill(WHITE);
		g.moveTo(x, y - half);
		g.lineTo(x + length, y);
		g.lineTo(x, y + half);
		g.lineTo(x, y - half);
		g.endFill();
	}

	static function box(g:Graphics, x:Float, y:Float, w:Float, h:Float):Void {
		g.beginFill(WHITE);
		g.drawRect(x, y, w, h);
		g.endFill();
	}
}
