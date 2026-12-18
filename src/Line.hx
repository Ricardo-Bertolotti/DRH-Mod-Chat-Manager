package mods.chat_manager;

import facade.DBFacade;
import openfl.display.Sprite;
import openfl.events.MouseEvent;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import uI.portrait.PlayerPortraitView;

/** One chat line: Steam picture, hero, name and YOU / FRIEND / RANDOM on top, the message under it at full width. */
class Line {
	static inline final PICTURE = 22;
	static inline final TOP = 26;

	public var view(default, null):Sprite;
	public var who(default, null):Null<Speaker>;
	public var height(default, null):Float = 0;
	public var message(default, null):String;

	var width:Float;
	var body:TextField;
	var pictures:Array<PlayerPortraitView> = [];
	var muted:Bool;
	var marked:Bool = false;

	public function new(board:Board, game:DBFacade, who:Null<Speaker>, message:String, width:Float, muted:Bool) {
		this.who = who;
		this.message = message == null ? "" : message;
		this.width = width;
		this.muted = muted;
		view = new Sprite();
		view.buttonMode = true;
		view.mouseChildren = false;
		view.addEventListener(MouseEvent.CLICK, function(_) board.select(this));
		var time = stamp();
		if (who == null) {
			// A game notice (joined, left): one gray line.
			body = wrapped(time + "  " + this.message, 0, 2, width, 11, Board.DIM);
			view.addChild(body);
			height = body.height + 4;
			paint();
			return;
		}
		var x = 0.;
		if (who.tag != null) {
			if (who.url != null && who.url != "")
				x = picture(game, who.skin, who.url, x);
			x = picture(game, who.skin, null, x) + 2;
		}
		var color = who.tag == "YOU" ? Board.GOLD : who.tag == "FRIEND" ? Board.GREEN : 0xFFFFFF;
		var name = Board.text(who.name, x, 3, 240, 12, color);
		name.autoSize = TextFieldAutoSize.LEFT;
		view.addChild(name);
		if (who.tag != null) {
			var tagColor = who.tag == "YOU" ? Board.GOLD : who.tag == "FRIEND" ? Board.GREEN : Board.GRAY;
			var tag = new Sprite();
			tag.graphics.lineStyle(1, tagColor, 0.8);
			tag.graphics.beginFill(0x000000, 0.4);
			tag.graphics.drawRoundRect(0, 0, 56, 15, 6, 6);
			tag.graphics.endFill();
			tag.addChild(Board.text(who.tag, 0, 0, 56, 9, tagColor, "center"));
			tag.x = name.x + name.width + 6;
			tag.y = 5;
			view.addChild(tag);
		}
		view.addChild(Board.text(time, width - 90, 5, 90, 10, Board.DIM, "right"));
		body = wrapped("", 0, TOP, width, 12, 0xE8E8E8);
		view.addChild(body);
		show();
	}

	/** The game's own picture view: the Steam picture with a url, the hero's face without. */
	function picture(game:DBFacade, skin:Int, url:Null<String>, x:Float):Float {
		var view = new PlayerPortraitView(game, PICTURE, true);
		view.update(skin, url);
		view.x = x;
		view.y = 1;
		this.view.addChild(view);
		pictures.push(view);
		return x + PICTURE + 3;
	}

	/** The message, or "(muted)" for a player you muted. */
	function show():Void {
		body.textColor = muted ? Board.DIM : 0xE8E8E8;
		body.text = muted ? "(muted)" : message;
		height = body.y + body.height + 2;
		paint();
	}

	public function setMuted(value:Bool):Void {
		if (muted == value || who == null)
			return;
		muted = value;
		show();
	}

	public function mark(value:Bool):Void {
		marked = value;
		paint();
	}

	function paint():Void {
		var g = view.graphics;
		g.clear();
		g.beginFill(marked ? 0x66551F : 0xFFFFFF, marked ? 0.6 : 0.001);
		g.drawRoundRect(-4, -1, width + 8, height + 2, 8, 8);
		g.endFill();
	}

	public function find(query:String):Bool {
		return message.toLowerCase().indexOf(query) >= 0 || (who != null && who.name.toLowerCase().indexOf(query) >= 0);
	}

	public function destroy():Void {
		for (p in pictures)
			p.destroy();
		pictures = [];
	}

	/** When the line came: day/month hours:minutes. */
	static function stamp():String {
		var now = Date.now();
		return two(now.getDate()) + "/" + two(now.getMonth() + 1) + " " + two(now.getHours()) + ":" + two(now.getMinutes());
	}

	static function two(n:Int):String {
		return n < 10 ? "0" + n : "" + n;
	}

	static function wrapped(value:String, x:Float, y:Float, width:Float, size:Int, color:Int):TextField {
		var f = Board.text(value, x, y, width, size, color);
		f.wordWrap = true;
		f.multiline = true;
		f.autoSize = TextFieldAutoSize.LEFT;
		f.text = value;
		return f;
	}
}
