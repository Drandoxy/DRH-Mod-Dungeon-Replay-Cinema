package mods.dungeon_replay_cinema;

import brain.uI.UIButton;
import facade.DBFacade;
import openfl.display.Sprite;
import openfl.geom.Rectangle;
import openfl.text.TextField;
import openfl.text.TextFormat;

/** The REPLAYS window, in the game's own popup: every replay with PLAY and DELETE. */
class ListWindow {
	static inline final LAYER = "DUNGEON_REPLAY_CINEMA_LIST";

	static inline final WIDTH = 860.0;

	static inline final ROW = 74.0;

	static inline final GAP = 8.0;

	/** Rows seen at once; more of them scroll. */
	static inline final ROWS = 6;

	/** A second press on DELETE within this time deletes, in milliseconds. */
	static inline final SURE_TIME = 3000;

	var facade:DBFacade;

	var library:Library;

	var play:Entry->Void;

	var popup:Popup;

	var art:Sprite;

	var body:Sprite;

	var area:Rectangle;

	var scroller:Scroller;

	var buttons:Array<UIButton> = [];

	var yellow = Look.YELLOW;

	/** Chosen by a press, done on the next frame: a button must not go while it handles its press. */
	var chosen:Entry;

	var dirty = false;

	var sure:Entry;

	var sureUntil = 0;

	public function new(facade:DBFacade, library:Library, play:Entry->Void) {
		this.facade = facade;
		this.library = library;
		this.play = play;
	}

	public function isOpen():Bool {
		return popup != null && popup.open();
	}

	public function open():Void {
		if (isOpen())
			return;
		dispose();
		popup = Popup.one(facade, LAYER, "CLOSE", null, function(p:Popup) build(p));
	}

	public function close():Void {
		if (popup != null)
			popup.close();
		dispose();
	}

	/** Once a frame. */
	public function frame(now:Int):Void {
		if (popup == null)
			return;
		popup.frame();
		if (!popup.open()) {
			dispose();
			return;
		}
		if (chosen != null) {
			var entry = chosen;
			close();
			play(entry);
			return;
		}
		if (sure != null && now >= sureUntil) {
			sure = null;
			dirty = true;
		}
		if (dirty) {
			dirty = false;
			fill();
		}
	}

	function build(p:Popup):Void {
		art = p.art;
		if (p.title != null)
			yellow = p.title.textColor;
		p.setTitle("Replays", "", 0);
		p.widen(WIDTH + 40);
		var height = p.fit(ROWS * (ROW + GAP), true).height;
		var inside = p.inside();
		area = new Rectangle(inside.x + (inside.width - WIDTH) / 2, p.contentArea().y, WIDTH, height);
		fill();
	}

	function clear():Void {
		for (button in buttons)
			button.destroy();
		buttons = [];
		if (scroller != null)
			scroller.dispose();
		scroller = null;
		if (body != null && body.parent != null)
			body.parent.removeChild(body);
		body = null;
	}

	function fill():Void {
		if (art == null)
			return;
		clear();
		body = new Sprite();
		art.addChild(body);
		var entries = library.list();
		if (entries.length == 0) {
			var none = [new Segment("Play a dungeon first. It is recorded by itself and shows up here.", 0xFFFFFF, [Look.outline()])];
			Look.richText(body, none, area, 28);
			return;
		}
		scroller = new Scroller(body, area, ROW + GAP);
		var y = 0.0;
		for (entry in entries) {
			row(entry, y);
			y = y + ROW + GAP;
		}
		scroller.done(body, y);
	}

	function row(entry:Entry, y:Float):Void {
		var width = WIDTH - Scroller.BAR - 6;
		var line = new Sprite();
		line.y = y;
		scroller.content.addChild(line);
		line.graphics.lineStyle(2, 0x130A02);
		line.graphics.beginFill(0x241003, 0.6);
		line.graphics.drawRoundRect(1, 1, width - 2, ROW - 2, 16, 16);
		line.graphics.endFill();
		var buttonHeight = 44.0;
		var top = (ROW - buttonHeight) / 2;
		var deleteWidth = 116.0;
		var playWidth = 116.0;
		var deleteX = width - 14 - deleteWidth;
		var playX = deleteX - 10 - playWidth;
		var textWidth = playX - 120;
		label(line, entry.map, 24, yellow, 18, 8, textWidth);
		var details:Array<String> = [];
		if (entry.hero != "")
			details.push(entry.hero);
		details.push(entry.when);
		label(line, details.join("   "), 17, 0xFFFFFF, 18, 41, textWidth);
		label(line, Library.clock(entry.length), 24, 0xFFFFFF, playX - 92, 22, 80);
		buttons.push(Look.button(facade, line, "Play", new Rectangle(playX, top, playWidth, buttonHeight), function() chosen = entry, 22));
		var asks = sure == entry;
		var rect = new Rectangle(deleteX, top, deleteWidth, buttonHeight);
		var palette = asks ? Look.RED_BUTTON : Look.GREY_BUTTON;
		buttons.push(Look.button(facade, line, asks ? "Sure?" : "Delete", rect, function() pressDelete(entry), 22, null, palette));
	}

	function pressDelete(entry:Entry):Void {
		if (sure == entry) {
			sure = null;
			library.delete(entry);
		} else {
			sure = entry;
			sureUntil = openfl.Lib.getTimer() + SURE_TIME;
		}
		dirty = true;
	}

	/** A line of text from the left, made smaller until it fits. */
	function label(parent:Sprite, text:String, size:Int, color:Int, x:Float, y:Float, width:Float):Void {
		var field = new TextField();
		field.embedFonts = Look.embedded;
		field.selectable = false;
		field.mouseEnabled = false;
		field.filters = [Look.outline()];
		field.width = width + 200;
		field.height = size * 1.6;
		var used = size;
		while (true) {
			var format = new TextFormat(Look.font, used, color, true);
			field.defaultTextFormat = format;
			field.text = text.toUpperCase();
			field.setTextFormat(format);
			if (field.textWidth <= width || used <= 10)
				break;
			used = used - 1;
		}
		field.x = x;
		field.y = y;
		parent.addChild(field);
	}

	function dispose():Void {
		clear();
		popup = null;
		art = null;
		chosen = null;
		sure = null;
		dirty = false;
	}
}
