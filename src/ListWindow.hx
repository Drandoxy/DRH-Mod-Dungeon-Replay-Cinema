package mods.dungeon_replay_cinema;

import brain.uI.UIButton;
import facade.DBFacade;
import openfl.display.Sprite;
import openfl.geom.Rectangle;
import openfl.text.TextField;
import openfl.text.TextFormat;

/**
 * The REPLAYS window, in the game's own popup: every replay with PLAY and DELETE, and a box to select it, for
 * deleting several at once.
 */
class ListWindow {
	static inline final LAYER = "DUNGEON_REPLAY_CINEMA_LIST";

	static inline final WIDTH = 860.0;

	static inline final ROW = 74.0;

	static inline final GAP = 8.0;

	/** The line above the list, for what is selected. */
	static inline final HEAD = 50.0;

	/** The line with the two tabs, once there is a replay of a training room. */
	static inline final TABS = 52.0;

	static inline final BOX = 30.0;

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

	/** The list as it is shown. */
	var entries:Array<Entry> = [];

	/** Which tab is open: the training rooms', or the dungeons'. */
	var training = false;

	/** Chosen by a press, done on the next frame, as with the rest. */
	var wanted = false;

	/** The list without the tabs. */
	var inner:Rectangle;

	/** The rows made so far, by place: a row is made once it comes into view. */
	var lines:Array<Sprite> = [];

	var boxes:Array<Sprite> = [];

	/** The files selected. */
	var selected:Array<String> = [];

	/** The line above the list; made anew when the selection changes. */
	var head:Sprite;

	var headButtons:Array<UIButton> = [];

	var headDirty = false;

	var sureAll = false;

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
		if (sureAll && now >= sureUntil) {
			sureAll = false;
			headDirty = true;
		}
		if (wanted != training) {
			training = wanted;
			selected = [];
			sure = null;
			sureAll = false;
			if (scroller != null)
				scroller.scroll(0);
			dirty = true;
		}
		if (dirty) {
			dirty = false;
			fill();
		} else if (headDirty) {
			fillHead();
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
		clearHead();
		lines = [];
		boxes = [];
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
		var was = scroller == null ? 0.0 : scroller.offset;
		clear();
		body = new Sprite();
		art.addChild(body);
		var rooms = library.list(true);
		if (rooms.length == 0) {
			training = false;
			wanted = false;
		}
		entries = training ? rooms : library.list(false);
		inner = rooms.length == 0 ? area : new Rectangle(area.x, area.y + TABS, area.width, area.height - TABS);
		if (rooms.length > 0) {
			tab("Dungeons", 0, false);
			tab("Training", 1, true);
		}
		// Only what is still there stays selected
		var there:Array<String> = [];
		for (entry in entries)
			if (selected.indexOf(entry.file) >= 0)
				there.push(entry.file);
		selected = there;
		if (entries.length == 0) {
			var none = [new Segment("Play a dungeon first. It is recorded by itself and shows up here.", 0xFFFFFF, [Look.outline()])];
			Look.richText(body, none, inner, 28);
			return;
		}
		fillHead();
		var below = new Rectangle(inner.x, inner.y + HEAD, inner.width, inner.height - HEAD);
		scroller = new Scroller(body, below, ROW + GAP);
		scroller.done(body, entries.length * (ROW + GAP));
		scroller.moved = makeRows;
		if (was > 0)
			scroller.scroll(was);
		makeRows();
	}

	/** One of the two tabs: the open one is green. */
	function tab(name:String, place:Int, rooms:Bool):Void {
		var wide = 200.0;
		var rect = new Rectangle(area.x + area.width / 2 + (place == 0 ? -wide - 6 : 6), area.y, wide, 42);
		buttons.push(Look.button(facade, body, name, rect, function() wanted = rooms, 22, null, training == rooms ? Look.GREEN_BUTTON : Look.GREY_BUTTON));
	}

	/** Makes the rows in view that are not there yet: with hundreds of replays the window opens as fast. */
	function makeRows():Void {
		var pitch = ROW + GAP;
		var first = Std.int(Math.max(0, Math.floor(scroller.offset / pitch) - 1));
		var last = Std.int(Math.min(entries.length - 1, first + ROWS + 2));
		for (i in first...last + 1)
			if (lines[i] == null)
				row(entries[i], i);
	}

	function clearHead():Void {
		for (button in headButtons)
			button.destroy();
		headButtons = [];
		if (head != null && head.parent != null)
			head.parent.removeChild(head);
		head = null;
		headDirty = false;
	}

	/** "SELECT:  ALL  NONE", how many are, and DELETE SELECTED. */
	function fillHead():Void {
		clearHead();
		if (body == null)
			return;
		head = new Sprite();
		head.x = inner.x;
		head.y = inner.y;
		body.addChild(head);
		var width = WIDTH - Scroller.BAR - 6;
		var height = 38.0;
		label(head, "Select:", 20, 0xFFFFFF, 14, 6, 100);
		headButtons.push(Look.button(facade, head, "All", new Rectangle(118, 0, 84, height), selectAll, 20));
		headButtons.push(Look.button(facade, head, "None", new Rectangle(212, 0, 92, height), selectNone, 20, null, Look.GREY_BUTTON));
		if (selected.length == 0)
			return;
		label(head, selected.length + " of " + entries.length, 20, yellow, 326, 6, 190);
		var wide = 260.0;
		var rect = new Rectangle(width - 14 - wide, 0, wide, height);
		headButtons.push(Look.button(facade, head, sureAll ? "Delete " + selected.length + "?" : "Delete selected", rect, pressDeleteSelected, 20, null,
			Look.RED_BUTTON));
	}

	function selectAll():Void {
		selected = [for (entry in entries) entry.file];
		selectionChanged();
	}

	function selectNone():Void {
		selected = [];
		selectionChanged();
	}

	function toggle(entry:Entry):Void {
		if (!selected.remove(entry.file))
			selected.push(entry.file);
		selectionChanged();
	}

	function selectionChanged():Void {
		sureAll = false;
		headDirty = true;
		for (i in 0...entries.length)
			if (boxes[i] != null)
				drawBox(boxes[i], selected.indexOf(entries[i].file) >= 0);
	}

	/** Asks first, as a single DELETE does. */
	function pressDeleteSelected():Void {
		if (!sureAll) {
			sureAll = true;
			sure = null;
			sureUntil = openfl.Lib.getTimer() + SURE_TIME;
			headDirty = true;
			return;
		}
		sureAll = false;
		for (entry in entries)
			if (selected.indexOf(entry.file) >= 0) {
				try {
					library.delete(entry);
				} catch (e:Dynamic) {
					ErrorLog.report("Could not delete " + entry.file, e);
				}
			}
		selected = [];
		dirty = true;
	}

	function drawBox(box:Sprite, on:Bool):Void {
		var g = box.graphics;
		g.clear();
		// A wide, unseen edge, so it is easy to hit
		g.beginFill(0, 0.01);
		g.drawRect(-10, -(ROW - BOX) / 2, BOX + 20, ROW);
		g.endFill();
		g.lineStyle(2, 0x130A02);
		g.beginFill(on ? 0xFFC600 : 0x4A2A12);
		g.drawRoundRect(0, 0, BOX, BOX, 8, 8);
		g.endFill();
		if (!on)
			return;
		g.lineStyle(5, 0x2A1406);
		g.moveTo(7, 16);
		g.lineTo(13, 22);
		g.lineTo(23, 9);
	}

	function row(entry:Entry, place:Int):Void {
		var width = WIDTH - Scroller.BAR - 6;
		var line = new Sprite();
		line.y = place * (ROW + GAP);
		lines[place] = line;
		scroller.content.addChild(line);
		line.graphics.lineStyle(2, 0x130A02);
		line.graphics.beginFill(0x241003, 0.6);
		line.graphics.drawRoundRect(1, 1, width - 2, ROW - 2, 16, 16);
		line.graphics.endFill();
		var box = new Sprite();
		box.x = 16;
		box.y = (ROW - BOX) / 2;
		box.buttonMode = true;
		box.addEventListener(openfl.events.MouseEvent.CLICK, function(_) toggle(entry));
		boxes[place] = box;
		line.addChild(box);
		drawBox(box, selected.indexOf(entry.file) >= 0);
		var left = 16 + BOX + 16;
		var buttonHeight = 44.0;
		var top = (ROW - buttonHeight) / 2;
		var deleteWidth = 116.0;
		var playWidth = 116.0;
		var deleteX = width - 14 - deleteWidth;
		var playX = deleteX - 10 - playWidth;
		var textWidth = playX - 102 - left;
		label(line, entry.map, 24, yellow, left, 8, textWidth);
		var details:Array<String> = [];
		if (entry.hero != "")
			details.push(entry.hero);
		details.push(entry.when);
		label(line, details.join("   "), 17, 0xFFFFFF, left, 41, textWidth);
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
			sureAll = false;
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
		sureAll = false;
		selected = [];
		training = false;
		wanted = false;
		entries = [];
		dirty = false;
	}
}
