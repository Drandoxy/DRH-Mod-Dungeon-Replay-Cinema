package mods.dungeon_replay_cinema;

import facade.DBFacade;
import openfl.display.DisplayObject;
import uI.hud.starlingConverted.StarlingChatPrompt;
import uI.hud.starlingConverted.StarlingHud;
import uI.hud.starlingConverted.StarlingInput;

/**
 * The dungeon's HUD during a replay: only to look at. Its chat box goes, and nothing of it takes the mouse, which
 * would otherwise reach it through the player's bar.
 */
class QuietHud {
	var facade:DBFacade;

	var quiet = false;

	public function new(facade:DBFacade) {
		this.facade = facade;
	}

	function find():StarlingHud {
		var shown:Dynamic = facade.hud;
		return Std.isOfType(shown, StarlingHud) ? shown : null;
	}

	/** Once a frame while a replay is on screen: the HUD wakes up again on every floor. */
	public function keep():Void {
		var hud = find();
		if (hud == null)
			return;
		var input:StarlingInput = @:privateAccess hud.mInput;
		if (input != null)
			input.detach();
		var holder:DisplayObject = @:privateAccess hud.mChatHolder;
		if (holder != null && holder.visible) {
			holder.visible = false;
			// Enter does not open it either
			if (hud.chatLog != null)
				hud.chatLog.disable();
		}
		corner(hud, false);
		var prompt:StarlingChatPrompt = @:privateAccess hud.mChatPrompt;
		if (prompt != null) {
			var bar = @:privateAccess prompt.mBar;
			bar.visible = false;
			var label = @:privateAccess prompt.mLabel;
			label.visible = false;
		}
		quiet = true;
	}

	/** The leave (X) and settings buttons in the top right corner: a replay has its own way out. */
	function corner(hud:StarlingHud, show:Bool):Void {
		var close = @:privateAccess hud.node("close");
		if (close != null && close.visible != show)
			close.visible = show;
		var options = @:privateAccess hud.mOptionsView;
		if (options != null && options.root != null && options.root.visible != show)
			options.root.visible = show;
	}

	/** Back as it was, for the next real dungeon. The HUD takes the mouse again when that one shows it. */
	public function restore():Void {
		if (!quiet)
			return;
		quiet = false;
		var hud = find();
		if (hud == null)
			return;
		corner(hud, true);
		hud.useFlashChatBar(false);
		if (hud.chatLog != null)
			hud.chatLog.setChatPromptVisible(true);
	}
}
