package mods.dungeon_replay_cinema;

import openfl.Lib;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.events.Event;
import openfl.events.MouseEvent;
import openfl.geom.Point;
import openfl.text.TextField;
import openfl.text.TextFormat;

/**
 * The player's bar at the bottom, as under a video: where the replay is (press or drag to jump), play and pause,
 * ten seconds back and on, the speed, the next player and EXIT. It hides while the mouse rests.
 */
class Controls extends Sprite {
	static inline final WIDTH = 1040.0;

	static inline final HEIGHT = 128.0;

	static inline final MARGIN = 24.0;

	static inline final TRACK_Y = 50.0;

	static inline final TRACK_WIDTH = 992.0;

	static inline final BUTTONS_Y = 72.0;

	static inline final BUTTON = 44.0;

	/** The bar hides after the mouse rested this long, in milliseconds. */
	static inline final REST = 3000;

	static inline final STEP = 10000;

	var player:Player;

	var title:TextField;

	var times:TextField;

	var notice:TextField;

	var track:Sprite;

	var filled:Sprite;

	/** The watched player's time on the track: in colour, the rest grey. */
	var open:Sprite;

	var openMask:Sprite;

	var drawnSpans = "";

	var knob:Sprite;

	var playing:Knob;

	var speed:Knob;

	var others:Knob;

	var povs:PovList;

	var dragging = false;

	/** Where the drag is, 0 to 1. */
	var dragPart = 0.0;

	var dragStage:Stage;

	var drawnPart = -1.0;

	var mouseAt:Point = new Point(-1, -1);

	var movedAt = 0;

	public function new(player:Player) {
		super();
		this.player = player;
		// Nothing behind the bar gets its presses
		addEventListener(MouseEvent.MOUSE_DOWN, swallow);
		addEventListener(MouseEvent.CLICK, swallow);
		graphics.lineStyle(3, 0x130A02);
		graphics.beginFill(0x1C0F05, 0.88);
		graphics.drawRoundRect(0, 0, WIDTH, HEIGHT, 26, 26);
		graphics.endFill();
		title = text(24, Look.YELLOW);
		title.x = MARGIN;
		title.y = 9;
		times = text(22, 0xFFFFFF);
		times.y = 10;
		track = new Sprite();
		track.x = MARGIN;
		track.y = TRACK_Y;
		track.buttonMode = true;
		track.addEventListener(MouseEvent.MOUSE_DOWN, grab);
		var g = track.graphics;
		// Easier to hit than what is seen of it
		g.beginFill(0x000000, 0.01);
		g.drawRect(0, -8, TRACK_WIDTH, 28);
		g.endFill();
		g.lineStyle(1.5, 0x130A02);
		g.beginFill(0x3A3A3A);
		g.drawRoundRect(0, 0, TRACK_WIDTH, 10, 10, 10);
		g.endFill();
		open = new Sprite();
		open.mouseEnabled = false;
		track.addChild(open);
		openMask = new Sprite();
		openMask.mouseEnabled = false;
		track.addChild(openMask);
		filled = new Sprite();
		filled.mouseEnabled = false;
		filled.graphics.beginFill(0xFFC600);
		filled.graphics.drawRect(0, 0, TRACK_WIDTH, 10);
		filled.graphics.endFill();
		track.addChild(filled);
		filled.mask = openMask;
		knob = new Sprite();
		knob.mouseEnabled = false;
		knob.graphics.lineStyle(2, 0x130A02);
		knob.graphics.beginFill(0xFFE330);
		knob.graphics.drawCircle(0, 5, 10);
		knob.graphics.endFill();
		track.addChild(knob);
		addChild(track);
		var at = MARGIN;
		at = add(new Knob(64, BUTTON, Knob.AGAIN, 0, function() player.seek(0)), at);
		at = add(new Knob(64, BUTTON, Knob.BACK, 0, function() player.seek(player.position() - STEP)), at);
		playing = new Knob(92, BUTTON, Knob.PAUSE, 1, player.toggle);
		at = add(playing, at);
		at = add(new Knob(64, BUTTON, Knob.FORWARD, 0, function() player.seek(player.position() + STEP)), at);
		at = at + 24;
		var slower = new Knob(BUTTON, BUTTON, Knob.WORD, 0, function() player.faster(-1));
		slower.say("-");
		at = add(slower, at);
		speed = new Knob(84, BUTTON, Knob.WORD, 0, player.normalSpeed);
		at = add(speed, at);
		var faster = new Knob(BUTTON, BUTTON, Knob.WORD, 0, function() player.faster(1));
		faster.say("+");
		at = add(faster, at);
		povs = new PovList(player, player.game());
		povs.x = WIDTH - MARGIN - PovList.WIDTH;
		addChild(povs);
		others = new Knob(196, BUTTON, Knob.WORD, 0, povs.toggle);
		others.say("Players");
		others.x = WIDTH - MARGIN - 130 - 10 - 196;
		others.y = BUTTONS_Y;
		addChild(others);
		var exit = new Knob(130, BUTTON, Knob.WORD, 2, player.stop);
		exit.say("Exit");
		exit.x = WIDTH - MARGIN - 130;
		exit.y = BUTTONS_Y;
		addChild(exit);
		notice = text(34, 0xFFFFFF);
		notice.visible = false;
		movedAt = Lib.getTimer();
	}

	function add(knob:Knob, x:Float):Float {
		knob.x = x;
		knob.y = BUTTONS_Y;
		addChild(knob);
		return x + knob.wide + 8;
	}

	function text(size:Int, color:Int):TextField {
		var field = new TextField();
		field.embedFonts = Look.embedded;
		field.selectable = false;
		field.mouseEnabled = false;
		field.filters = [Look.outline()];
		field.defaultTextFormat = new TextFormat(Look.font, size, color, true);
		field.width = 700;
		field.height = size * 1.7;
		addChild(field);
		return field;
	}

	static function write(field:TextField, value:String):Void {
		if (field.text != value)
			field.text = value;
	}

	function swallow(event:MouseEvent):Void {
		event.stopPropagation();
	}

	/** Once a frame. */
	public function frame(viewWidth:Float, viewHeight:Float):Void {
		x = Math.round((viewWidth - WIDTH) / 2);
		y = viewHeight - HEIGHT - 14;
		var length = player.length();
		var part = dragging ? dragPart : (length <= 0 ? 0.0 : player.position() / length);
		part = Math.max(0, Math.min(1, part));
		drawTrack(part);
		write(title, player.name().toUpperCase());
		write(times, Library.clock(part * length) + " / " + Library.clock(length));
		times.x = WIDTH - MARGIN - times.textWidth - 4;
		playing.show(player.ended ? Knob.AGAIN : (player.paused ? Knob.PLAY : Knob.PAUSE));
		speed.say(player.speedText());
		drawSpans();
		povs.frame();
		var busy = player.busyText();
		notice.visible = busy != "";
		if (busy != "") {
			write(notice, busy.toUpperCase());
			notice.x = (WIDTH - notice.textWidth) / 2;
			notice.y = -64;
		}
		hideAtRest(busy != "");
	}

	/** Draws the watched player's time again when it changed. */
	function drawSpans():Void {
		var spans = player.spans();
		var length = player.length();
		var key = spans.join(",") + "/" + length;
		if (key == drawnSpans || length <= 0)
			return;
		drawnSpans = key;
		var g = open.graphics;
		var m = openMask.graphics;
		g.clear();
		m.clear();
		var i = 0;
		while (i + 1 < spans.length) {
			var from = TRACK_WIDTH * spans[i] / length;
			var to = Math.max(from + 3, TRACK_WIDTH * spans[i + 1] / length);
			g.beginFill(0x5A4630);
			g.drawRect(from, 0, to - from, 10);
			g.endFill();
			m.beginFill(0xFFFFFF);
			m.drawRect(from, 0, to - from, 10);
			m.endFill();
			i = i + 2;
		}
	}

	/** Moves the gold part and the knob; nothing is drawn again. */
	function drawTrack(part:Float):Void {
		if (part == drawnPart)
			return;
		drawnPart = part;
		filled.scaleX = Math.max(0.001, part);
		knob.x = TRACK_WIDTH * part;
	}

	function hideAtRest(stay:Bool):Void {
		if (stage == null)
			return;
		var now = Lib.getTimer();
		if (stage.mouseX != mouseAt.x || stage.mouseY != mouseAt.y) {
			mouseAt = new Point(stage.mouseX, stage.mouseY);
			movedAt = now;
		}
		if (stay || dragging || povs.visible)
			movedAt = now;
		var target = now - movedAt < REST ? 1.0 : 0.0;
		var next = alpha + (target > alpha ? 0.2 : -0.08);
		if (target == alpha)
			next = target;
		alpha = Math.max(0, Math.min(1, next));
		// Hidden, it takes no presses either
		mouseChildren = alpha > 0.2;
		mouseEnabled = alpha > 0.2;
	}

	function partAt(event:MouseEvent):Float {
		var at = track.globalToLocal(new Point(event.stageX, event.stageY));
		return Math.max(0, Math.min(1, at.x / TRACK_WIDTH));
	}

	function grab(event:MouseEvent):Void {
		event.stopPropagation();
		dragging = true;
		dragPart = partAt(event);
		dragStage = stage;
		if (dragStage == null)
			return;
		dragStage.addEventListener(MouseEvent.MOUSE_MOVE, drag);
		dragStage.addEventListener(MouseEvent.MOUSE_UP, drop);
		dragStage.addEventListener(Event.DEACTIVATE, letGo);
	}

	function drag(event:MouseEvent):Void {
		dragPart = partAt(event);
	}

	function drop(event:MouseEvent):Void {
		dragPart = partAt(event);
		letGo(null);
		player.seek(dragPart * player.length());
	}

	function letGo(_:Event):Void {
		dragging = false;
		if (dragStage == null)
			return;
		dragStage.removeEventListener(MouseEvent.MOUSE_MOVE, drag);
		dragStage.removeEventListener(MouseEvent.MOUSE_UP, drop);
		dragStage.removeEventListener(Event.DEACTIVATE, letGo);
		dragStage = null;
	}

	public function destroy():Void {
		povs.destroy();
		letGo(null);
		if (parent != null)
			parent.removeChild(this);
	}
}
