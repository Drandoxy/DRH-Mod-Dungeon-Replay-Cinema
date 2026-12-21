package mods.dungeon_replay_cinema;

import facade.DBFacade;
import facade.Locale;
import brain.jsonRPC.JSONRPCService;
import uI.friendManager.UIFriendManager;
import uI.popup.DBUITwoButtonPopup;
import uI.popup.UIReportPopup;

/** Add friend, block and report, through the same server calls and popups as the game's results screen. */
class Social {
	var facade:DBFacade;

	/** What was done this session, by account (1 each): the account itself only says who is a friend. */
	var requested:Map<Int, Int> = new Map();

	var blockedIds:Map<Int, Int> = new Map();

	var reportedIds:Map<Int, Int> = new Map();

	public function new(facade:DBFacade) {
		this.facade = facade;
	}

	public function isFriend(id:Int):Bool {
		return facade.dbAccountInfo.isFriend(id);
	}

	public function asked(id:Int):Bool {
		return requested.exists(id);
	}

	public function blocked(id:Int):Bool {
		return blockedIds.exists(id);
	}

	public function reported(id:Int):Bool {
		return reportedIds.exists(id);
	}

	static function nameOf(member:Member):String {
		var name = member.name == null ? "" : StringTools.trim(member.name);
		return name == "" ? "Player" : name;
	}

	public function addFriend(hero:Member, changed:Void->Void):Void {
		var id:Int = hero.account;
		var account = facade.dbAccountInfo;
		var call = JSONRPCService.getFunction("DRFriendRequest", facade.rpcRoot + "friendrequests");
		requested.set(id, 1);
		changed();
		call(account.name, account.trophies, account.activeAvatarSkinId, "", account.id, hero.account, facade.demographics, facade.validationToken,
			function(_:Dynamic) {
				facade.metrics.log("DRFriendRequest", {"friendId": id});
			}, UIFriendManager.createFriendRPCErrorCallback(facade, "addFriend"));
	}

	public function block(hero:Member, changed:Void->Void):Void {
		var id:Int = hero.account;
		var name = nameOf(hero);
		var popup:DBUITwoButtonPopup = null;
		popup = new DBUITwoButtonPopup(facade, "DUNGEON_REPLAY_CINEMA_BLOCK_PLAYER", Locale.getString("BLOCK") + " " + name + "?",
			name + Locale.getString("VICTORY_SCREEN_BLOCK_POPUP_MESSAGE"), Locale.getString("BLOCK"), function() {
				var call = JSONRPCService.getFunction("IgnoreFriend", facade.rpcRoot + "friendrequests");
				call(facade.dbAccountInfo.id, hero.account, facade.validationToken, function(_:Dynamic) {});
				blockedIds.set(id, 1);
				changed();
				if (popup != null)
					popup.destroy();
			}, Locale.getString("CANCEL"), null, true, null);
	}

	public function report(hero:Member, heroes:Array<Member>, changed:Void->Void):Void {
		var id:Int = hero.account;
		var players:Array<Dynamic> = [];
		for (one in heroes) {
			var entry:Dynamic = {};
			entry.accountId = one.account;
			entry.heroType = one.heroType;
			entry.xp = one.experience;
			players.push(entry);
		}
		new UIReportPopup(facade, nameOf(hero), hero.account, cast players, function() {
			reportedIds.set(id, 1);
			changed();
		}, function(_:Dynamic) {}, null);
	}
}
