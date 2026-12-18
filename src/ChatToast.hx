package mods.chat_manager;

import facade.DBFacade;
import openfl.display.Sprite;
import openfl.filters.GlowFilter;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import uI.portrait.PlayerPortraitView;

/** A message while the chat is closed, in Social Toast Management's look: hero, Steam picture, name, message. */
class ChatToast extends Sprite {
	public static inline final HEIGHT = 64;
	static inline final PAD = 8;
	static inline final PICTURE = 48;
	static inline final MAX_TEXT = 380;
	static inline final FRIEND = 0x6EC8FF;
	static inline final RANDOM = 0xB4B4B4;

	var pictures:Array<PlayerPortraitView> = [];

	public function new(game:DBFacade, who:Speaker, message:String) {
		super();
		mouseEnabled = mouseChildren = false;
		var x:Float = PAD;
		if (who.tag != null) {
			x = picture(game, who.skin, null, x);
			if (who.url != null && who.url != "")
				x = picture(game, who.skin, who.url, x);
		}
		x += 4;
		var name = text(who.name, 17, 0xFFCC00, x, PAD + 2);
		var end = x + name.width;
		if (who.tag != null && who.tag != "YOU") {
			var tag = text(who.tag, 11, who.tag == "FRIEND" ? FRIEND : RANDOM, end + 8, PAD + 7);
			end = tag.x + tag.width;
		}
		var said = text(message, 14, 0xFFFFFF, x, PAD + 27);
		// A long message wraps, and the toast grows down to show all of it.
		if (said.width > MAX_TEXT) {
			said.wordWrap = true;
			said.multiline = true;
			said.width = MAX_TEXT;
			said.text = message;
		}
		var w = Math.max(end, x + said.width) + PAD + 4;
		var h = Math.max(HEIGHT, said.y + said.height + PAD);
		graphics.lineStyle(2, 0xFFCC00, 0.9);
		graphics.beginFill(0x2A1A0C, 0.92);
		graphics.drawRoundRect(0, 0, w, h, 14, 14);
		graphics.endFill();
	}

	function picture(game:DBFacade, skin:Int, url:Null<String>, x:Float):Float {
		var view = new PlayerPortraitView(game, PICTURE, true);
		view.update(skin, url);
		view.x = x;
		view.y = PAD;
		addChild(view);
		pictures.push(view);
		return x + PICTURE + 6;
	}

	function text(words:String, size:Int, color:Int, x:Float, y:Float):TextField {
		var field = new TextField();
		field.selectable = false;
		field.mouseEnabled = false;
		field.autoSize = TextFieldAutoSize.LEFT;
		field.defaultTextFormat = new TextFormat("_sans", size, color, true);
		field.text = words;
		field.filters = [new GlowFilter(0x000000, 1, 3, 3, 4)];
		field.x = x;
		field.y = y;
		addChild(field);
		return field;
	}

	public function destroy():Void {
		for (view in pictures)
			view.destroy();
		pictures = [];
		if (parent != null)
			parent.removeChild(this);
	}
}
