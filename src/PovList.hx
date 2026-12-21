package mods.dungeon_replay_cinema;

import brain.assetRepository.AssetLoadingComponent;
import brain.assetRepository.SwfAsset;
import brain.uI.UIObject;
import facade.DBFacade;
import openfl.Lib;
import openfl.display.DisplayObject;
import openfl.display.MovieClip;
import openfl.display.Sprite;
import openfl.geom.Rectangle;
import openfl.text.TextField;
import openfl.text.TextFormat;

/**
 * Everyone who was in the dungeon at any time, above the bar: hero picture, name, the game's level star and
 * ascension badge, and whom to watch, add as a friend, block or report.
 */
class PovList extends Sprite {
	public static inline final WIDTH = 960.0;

	static inline final ROW = 72.0;

	static inline final PAD = 12.0;

	static inline final ICON = 52.0;

	/** The badges' height. */
	static inline final BADGE = 30.0;

	static inline final BUTTON = 42.0;

	static inline final TOWN_SWF = "Resources/Art2D/UI/db_UI_town.swf";

	static inline final LEADERBOARD_SWF = "Resources/Art2D/UI/db_UI_leaderboard.swf";

	/** How often it looks again (a friend request answered), in milliseconds. */
	static inline final CHECK = 500;

	var player:Player;

	var facade:DBFacade;

	var loader:AssetLoadingComponent;

	var shown = "";

	var checkAt = 0;

	public function new(player:Player, facade:DBFacade) {
		super();
		this.player = player;
		this.facade = facade;
		loader = new AssetLoadingComponent(facade);
		visible = false;
	}

	public function toggle():Void {
		visible = !visible;
		refresh();
	}

	/** Builds the list again, as a button's state changed. */
	function refresh():Void {
		shown = "";
		checkAt = 0;
	}

	/** Once a frame while it is open. */
	public function frame():Void {
		if (!visible)
			return;
		var now = Lib.getTimer();
		if (now < checkAt)
			return;
		checkAt = now + CHECK;
		var members = player.members();
		var social = player.social();
		var keys:Array<String> = [];
		for (member in members) {
			var id = member.account;
			var state = (player.isWatched(member) ? 1 : 0) + (social.isFriend(id) ? 2 : 0) + (social.asked(id) ? 4 : 0)
				+ (social.blocked(id) ? 8 : 0) + (social.reported(id) ? 16 : 0);
			keys.push(id + "/" + state);
		}
		var key = keys.join(";");
		if (key != shown) {
			shown = key;
			build(members);
		}
	}

	function build(members:Array<Member>):Void {
		removeChildren();
		var height = PAD * 2 + members.length * ROW;
		graphics.clear();
		graphics.lineStyle(3, 0x130A02);
		graphics.beginFill(0x1C0F05, 0.94);
		graphics.drawRoundRect(0, 0, WIDTH, height, 22, 22);
		graphics.endFill();
		for (i in 1...members.length) {
			graphics.lineStyle(1, 0x3A2A18);
			graphics.moveTo(PAD, PAD + i * ROW);
			graphics.lineTo(WIDTH - PAD, PAD + i * ROW);
		}
		graphics.lineStyle();
		y = -height - 10;
		for (i in 0...members.length)
			row(members[i], PAD + i * ROW);
	}

	function row(member:Member, top:Float):Void {
		var middle = top + ROW / 2;
		var icon = new Sprite();
		icon.x = PAD + 6 + ICON / 2;
		icon.y = middle;
		icon.mouseEnabled = false;
		icon.mouseChildren = false;
		addChild(icon);
		picture(member, icon);
		var left = PAD + 6 + ICON + 16;
		var name = StringTools.trim(member.name == null ? "" : member.name);
		text(name == "" ? "Player" : name, 22, Look.YELLOW, left, middle - 31);
		badges(member, left, middle + 2);
		var right = WIDTH - PAD - 4;
		var social = player.social();
		var id = member.account;
		var own = player.isOwn(member);
		if (!own) {
			var report = new Knob(110, BUTTON, Knob.WORD, 2, function() social.report(member, player.members(), refresh));
			report.say(social.reported(id) ? "Reported" : "Report");
			report.enabled = !social.reported(id);
			right = place(report, right, middle);
			var block = new Knob(110, BUTTON, Knob.WORD, 0, function() social.block(member, refresh));
			block.say(social.blocked(id) ? "Blocked" : "Block");
			block.enabled = !social.blocked(id);
			right = place(block, right, middle);
			var friend = social.isFriend(id);
			var asked = social.asked(id);
			var add = new Knob(150, BUTTON, Knob.WORD, friend || asked ? 0 : 1, function() social.addFriend(member, refresh));
			add.say(friend ? "Friend" : (asked ? "Sent" : "Add Friend"));
			add.enabled = !friend && !asked;
			right = place(add, right, middle);
		}
		var watched = player.isWatched(member);
		var spectate = new Knob(140, BUTTON, Knob.WORD, watched ? 0 : 1, function() {
			player.watch(member);
			visible = false;
		});
		spectate.say(watched ? "Watching" : "Spectate");
		place(spectate, right, middle);
	}

	/** Puts a button left of `right`, centred on the row; where the next one goes. */
	function place(button:Knob, right:Float, middle:Float):Float {
		button.x = right - button.wide;
		button.y = middle - BUTTON / 2;
		addChild(button);
		return button.x - 8;
	}

	/** The hero's round picture, from the look it had. */
	function picture(member:Member, into:Sprite):Void {
		var skin = member.skin == 0 ? null : facade.gameMaster.getSkinByType(cast member.skin);
		if (skin == null || skin.UISwfFilepath == null || skin.IconName == null)
			return;
		var name = skin.IconName;
		loader.getSwfAsset(DBFacade.buildFullDownloadPath(skin.UISwfFilepath), function(asset:SwfAsset) {
			var type:Dynamic = asset.getClass(name);
			if (type == null)
				return;
			var clip:MovieClip = cast ASCompat.createInstance(type, []);
			if (clip == null)
				return;
			UIObject.scaleToFit(clip, ICON);
			into.addChild(clip);
		});
	}

	function level(member:Member):Int {
		var hero:Dynamic = facade.gameMaster.heroById.itemFor(member.heroType);
		if (hero == null || !Reflect.isFunction(Reflect.field(hero, "getLevelFromExp")))
			return 0;
		var gm:gameMasterDictionary.GMHero = hero;
		return gm.getLevelFromExp(cast member.experience, cast member.ascension);
	}

	/** The level star of the inventory and the purple ascension badge of the friends bar, on one line. */
	function badges(member:Member, x:Float, middle:Float):Void {
		var holder = new Sprite();
		holder.mouseEnabled = false;
		holder.mouseChildren = false;
		addChild(holder);
		var levelValue = level(member);
		var ascension = member.ascension;
		loader.getSwfAsset(DBFacade.buildFullDownloadPath(TOWN_SWF), function(town:SwfAsset) {
			var star = levelStar(town, levelValue);
			if (star != null)
				fit(holder, star, new Rectangle(x, middle, BADGE, BADGE));
			if (ascension <= 0)
				return;
			loader.getSwfAsset(DBFacade.buildFullDownloadPath(LEADERBOARD_SWF), function(board:SwfAsset) {
				var badge = ascensionBadge(board, ascension);
				if (badge != null)
					fit(holder, badge, new Rectangle(x + BADGE + 10, middle, BADGE, BADGE));
			});
		});
	}

	/** The inventory's level star (the weapons' one) with a number on it. */
	function levelStar(town:SwfAsset, value:Int):Sprite {
		var type:Dynamic = town.getClass("avatar_tooltip");
		var tooltip:MovieClip = type == null ? null : cast ASCompat.createInstance(type, []);
		var art = tooltip == null ? null : tooltip.getChildByName("star");
		var source:TextField = tooltip == null ? null : cast tooltip.getChildByName("level_star_label");
		if (art == null)
			return null;
		if (Std.isOfType(art, MovieClip))
			(cast art : MovieClip).stop();
		var group = new Sprite();
		group.addChild(art);
		var box = art.getBounds(group);
		var number = new TextField();
		number.selectable = false;
		number.mouseEnabled = false;
		number.embedFonts = source != null && source.embedFonts;
		var font = source == null ? Look.font : source.defaultTextFormat.font;
		var size = Std.int(box.height * (value >= 100 ? 0.3 : 0.36));
		var format = new TextFormat(font, size, 0xFFFFFF, true);
		number.defaultTextFormat = format;
		number.autoSize = openfl.text.TextFieldAutoSize.LEFT;
		number.filters = [new openfl.filters.GlowFilter(0x000000, 1, 2, 2, 6, 1)];
		number.text = Std.string(value);
		// Centred on the star itself, whatever its text box's alignment
		number.x = box.x + (box.width - number.textWidth) / 2 - 2;
		number.y = box.y + (box.height - number.textHeight) / 2 - 2 + box.height * 0.04;
		group.addChild(number);
		return group;
	}

	/** The friends bar's purple ascension badge with its number. */
	function ascensionBadge(board:SwfAsset, value:Int):DisplayObject {
		var type:Dynamic = board.getClass("DR_leaderboard");
		var bar:MovieClip = type == null ? null : cast ASCompat.createInstance(type, []);
		var slot:MovieClip = bar == null ? null : cast bar.getChildByName("slot_0");
		var badge:MovieClip = slot == null ? null : cast slot.getChildByName("friend_ascension");
		if (badge == null)
			return null;
		slot.removeChild(badge);
		badge.visible = true;
		var field:TextField = cast badge.getChildByName("level");
		if (field != null)
			brain.utils.TextUtil.setText(field, Std.string(value));
		return badge;
	}

	/** Puts art in a box of the given height, its left side at the box's left, centred up and down. */
	static function fit(holder:Sprite, art:DisplayObject, box:Rectangle):Void {
		art.scaleX = 1;
		art.scaleY = 1;
		art.x = 0;
		art.y = 0;
		holder.addChild(art);
		var size = art.getBounds(holder);
		if (size.height <= 0)
			return;
		var scale = box.height / size.height;
		art.scaleX = scale;
		art.scaleY = scale;
		art.x = box.x - size.x * scale;
		art.y = box.y - size.y * scale;
	}

	function text(value:String, size:Int, color:Int, x:Float, y:Float):Void {
		var field = new TextField();
		field.embedFonts = Look.embedded;
		field.selectable = false;
		field.mouseEnabled = false;
		field.filters = [Look.outline()];
		field.width = 300;
		field.height = size * 1.7;
		var used = size;
		while (true) {
			var format = new TextFormat(Look.font, used, color, true);
			field.defaultTextFormat = format;
			field.text = value.toUpperCase();
			field.setTextFormat(format);
			if (field.textWidth <= field.width - 6 || used <= 10)
				break;
			used = used - 1;
		}
		field.x = x;
		field.y = y;
		addChild(field);
	}

	public function destroy():Void {
		loader.destroy();
		if (parent != null)
			parent.removeChild(this);
	}
}
