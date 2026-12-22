package mods.dungeon_replay_cinema;

import brain.assetRepository.AssetLoadingComponent;
import brain.assetRepository.SwfAsset;
import brain.uI.UIButton;
import dBGlobals.DBGlobal;
import facade.DBFacade;
import openfl.display.MovieClip;
import openfl.display.Shape;
import openfl.events.Event;
import openfl.geom.Point;

/** The round REPLAYS button under the town's options button: the same frame, with a play sign in it. */
class TownButton {
	static inline final TOWN_SWF = "Resources/Art2D/UI/db_UI_town.swf";

	/** The town screens' layer. */
	static inline final LAYER = 50;

	static inline final SCALE = 1.19;

	/** From the view's right edge and top, as the options button. */
	static inline final RIGHT = 60.0;

	static inline final GAP = 8.0;

	var facade:DBFacade;

	var press:Void->Void;

	var top:Float;

	/** How many other mods' round buttons are in the column from `top` on: this one goes under them, with small gaps. */
	var above:Int;

	var loader:AssetLoadingComponent;

	var town:SwfAsset;

	var clip:MovieClip;

	var button:UIButton;

	var wanted = false;

	public function new(facade:DBFacade, top:Float, above:Int, press:Void->Void) {
		this.facade = facade;
		this.top = top;
		this.above = above;
		this.press = press;
		loader = new AssetLoadingComponent(facade);
		loader.getSwfAsset(DBFacade.buildFullDownloadPath(TOWN_SWF), function(asset:SwfAsset) {
			town = asset;
			if (wanted)
				show();
		});
	}

	public function show():Void {
		wanted = true;
		// Left over from a town the game closed without saying so: made again
		if (clip != null && clip.stage == null)
			hide();
		wanted = true;
		if (clip != null || town == null)
			return;
		clip = cast town.instantiateRuntimeSymbol("options_panel_button", []);
		if (clip == null)
			return;
		var up:MovieClip = cast clip.getChildByName("up");
		var holder = up == null ? clip : up;
		// The gear is drawn last, over the frame and its gold ring
		if (up != null && up.numChildren > 2)
			up.getChildAt(up.numChildren - 1).visible = false;
		var sign = new Shape();
		sign.graphics.lineStyle(2, 0x2A1406);
		sign.graphics.beginFill(0xFFE330);
		sign.graphics.moveTo(-8, -13);
		sign.graphics.lineTo(14, 0);
		sign.graphics.lineTo(-8, 13);
		sign.graphics.lineTo(-8, -13);
		sign.graphics.endFill();
		holder.addChild(sign);
		clip.scaleX = SCALE;
		clip.scaleY = SCALE;
		facade.sceneGraphManager.addChild(clip, LAYER);
		place(null);
		facade.stageRef.addEventListener(Event.RESIZE, place);
		button = new UIButton(facade, clip);
		button.rolloverFilter = DBGlobal.UI_ROLLOVER_FILTER;
		button.releaseCallback = press;
	}

	function place(_:Event):Void {
		if (clip == null || clip.parent == null)
			return;
		var stage = facade.stageRef;
		var corner = clip.parent.globalToLocal(stage.localToGlobal(new Point(stage.stageWidth, 0)));
		clip.x = corner.x - RIGHT;
		clip.y = corner.y + top + above * (clip.getBounds(clip).height * SCALE + GAP);
	}

	public function hide():Void {
		wanted = false;
		facade.stageRef.removeEventListener(Event.RESIZE, place);
		if (button != null)
			button.destroy();
		button = null;
		if (clip != null)
			facade.sceneGraphManager.removeChild(clip);
		clip = null;
	}

	public function destroy():Void {
		hide();
		loader.destroy();
	}
}
