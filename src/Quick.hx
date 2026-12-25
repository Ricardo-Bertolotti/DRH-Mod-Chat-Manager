package mods.chat_manager;

import mods.api.Context;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.DisplayObject;
import openfl.display.MovieClip;
import openfl.display.PixelSnapping;
import openfl.display.Sprite;
import openfl.geom.Matrix;
import openfl.geom.Point;

/**
 * Quick phrases in pages of 4 a row, sent at once on a click; `says` gives what a short label sends.
 * CHEST, GEM, TROPHY and COIN show the game's own icons, loaded the first time the panel opens.
 */
class Quick extends Sprite {
	static inline final PER = 4;
	static inline final GAP = 6;
	static inline final ICON = 20;
	/** Icons are drawn this big, cut to what shows, then shrunk: sharp, and never lost in empty space. */
	static inline final DRAW = 96;
	static inline final ITEMS_SWF = "Resources/Art2D/Icons/Items/db_icons_items.swf";
	static inline final DOOBERS_SWF = "Resources/Art2D/UI/db_UI_doobers.swf";

	static final PAGES = [
		[
			"GG", "EZ", "OK", "BRB",
			"TKS", "MB", "NP", "1 SEC",
			"FULL", "KG", "F", "HELP",
			"READY", "GO", "AFK", "WAIT",
			"xD", ":)", ":P", ":(",
			"CHEST", "GEM", "TROPHY", "COIN",
			"<< LEFT", "vv DOWN", "^^ UP", ">> RIGHT"
		],
		[
			"REV", "AGRO", "TC", "DAMM",
			"PLS", "ON ME", "BLOCK", "GOING",
			"SWITCH", "HEAL", "SPEED", "ATTACK",
			"CARRY", "TRAPS", "BOSS", "STUCKED",
			"GN", "CYA", "LUNCH", "DINNER",
			"O_o", ":D", ";)", "<3",
			"T_T", "^^", ":O", "\\o/",
			"o/", "-_-"
		]
	];

	var ctx:Context;
	var send:String->Void;
	var pages:Array<Sprite> = [];
	var page:Int = 0;
	var pageLabel:openfl.text.TextField;
	var loaded:Bool = false;
	var icons:Array<BitmapData> = [];

	public function new(ctx:Context, width:Float, send:String->Void) {
		super();
		this.ctx = ctx;
		this.send = send;
		visible = false;
		var w = (width - (PER - 1) * GAP) / PER;
		var top = Board.ROW + GAP;
		graphics.beginFill(0x262C26, 0.97);
		graphics.lineStyle(1, Board.GOLD, 0.6);
		graphics.drawRoundRect(-6, -6, width + 12, panelHeight() + 6, 10, 10);
		graphics.endFill();
		// Pages: < 1/2 >
		var back = Board.button("<", 40, function() turn(-1));
		addChild(back);
		var next = Board.button(">", 40, function() turn(1));
		next.x = width - 40;
		addChild(next);
		pageLabel = Board.text("", 40, 4, width - 80, 11, Board.GOLD, "center");
		addChild(pageLabel);
		for (labels in PAGES) {
			var p = new Sprite();
			p.y = top;
			for (i in 0...labels.length) {
				var label = labels[i];
				var b = Board.button(caption(label), w, function() {
					visible = false;
					send(says(label));
				});
				b.x = (i % PER) * (w + GAP);
				b.y = Std.int(i / PER) * (Board.ROW + GAP);
				b.name = label;
				p.addChild(b);
			}
			pages.push(p);
			addChild(p);
		}
		show();
	}

	/** How tall the panel is (its longest page), to sit it above the typing box. */
	public static function panelHeight():Float {
		var rows = 0.;
		for (labels in PAGES)
			rows = Math.max(rows, Math.ceil(labels.length / PER));
		return Board.ROW + GAP + rows * (Board.ROW + GAP);
	}

	public function toggle():Void {
		visible = !visible;
		if (visible && !loaded)
			loadIcons(pages[0]);
	}

	function turn(by:Int):Void {
		page = (page + by + pages.length) % pages.length;
		show();
	}

	function show():Void {
		for (i in 0...pages.length)
			pages[i].visible = i == page;
		pageLabel.text = (page + 1) + " / " + pages.length;
	}

	/** What a label sends: the full words of the short ones. */
	static function says(label:String):String {
		return switch (label) {
			case "FULL": "Sorry, we are already FULL";
			case "KG": "It's KILL GATE";
			case "F": "It's FREE GATE";
			case "TC": "TAKE CARE";
			case "PLS": "PLEASE";
			case "GN": "Good night";
			case "CYA": "See you later";
			case "CHEST": "16 for chest";
			case "GEM": "21 for gems";
			case "TROPHY": "26 for trophy";
			case "COIN": "Gold farm";
			default: label;
		}
	}

	/** The words on a button: icons get their number beside them (the icon goes on the left). */
	static function caption(label:String):String {
		return switch (label) {
			case "CHEST": "      16";
			case "GEM": "      21";
			case "TROPHY": "      26";
			case "COIN": "      Gold";
			default: label;
		}
	}

	// --- The game's icons ----------------------------------------------------------------------------

	function loadIcons(into:Sprite):Void {
		loaded = true;
		art(ITEMS_SWF, "db_items_gems_small", into, "GEM");
		art(ITEMS_SWF, "db_items_chests_legendary", into, "CHEST");
		art(DOOBERS_SWF, "doober_currency_coin", into, "COIN");
		cup(into);
	}

	/** One of the game's icons, through the api: without it, the button keeps its words alone. */
	function art(file:String, symbol:String, into:Sprite, label:String):Void
		ctx.art(file, symbol, function(clip:Null<MovieClip>) {
			var button = into.getChildByName(label);
			if (clip == null || button == null || !loaded)
				return;
			clip.stop();
			place(clip, cast button);
		});

	/** A small gold cup, drawn (the game has no trophy icon of its own outside the world map). */
	function cup(into:Sprite):Void {
		var button:Sprite = cast into.getChildByName("TROPHY");
		if (button == null)
			return;
		var c = new Sprite();
		var g = c.graphics;
		g.beginFill(0xFFC93C);
		g.lineStyle(1, 0x7A5200);
		g.moveTo(3, 1);
		g.lineTo(15, 1);
		g.curveTo(15, 10, 9, 11);
		g.curveTo(3, 10, 3, 1);
		g.endFill();
		g.beginFill(0xFFC93C);
		g.drawRect(8, 11, 2, 3);
		g.drawRect(5, 14, 8, 3);
		g.endFill();
		g.lineStyle(1.5, 0xFFC93C);
		g.drawEllipse(0, 2, 5, 5);
		g.drawEllipse(13, 2, 5, 5);
		place(c, button);
	}

	/**
	 * Drawn once into a picture cut to its visible pixels (art often carries empty space around it), then
	 * fitted to ICON and centred in the button's height, on its left.
	 */
	function place(art:DisplayObject, button:Sprite):Void {
		var b = art.getBounds(art);
		if (b.width <= 0 || b.height <= 0)
			return;
		var scale = DRAW / Math.max(b.width, b.height);
		var big = new BitmapData(DRAW, DRAW, true, 0);
		var m = new Matrix();
		m.translate(-b.x, -b.y);
		m.scale(scale, scale);
		big.draw(art, m, null, null, null, true);
		var seen = big.getColorBoundsRect(0xFF000000, 0, false);
		if (seen.width <= 0 || seen.height <= 0) {
			big.dispose();
			return;
		}
		var cut = new BitmapData(Std.int(seen.width), Std.int(seen.height), true, 0);
		cut.copyPixels(big, seen, new Point(0, 0));
		big.dispose();
		icons.push(cut);
		var icon = new Bitmap(cut, PixelSnapping.AUTO, true);
		var fit = ICON / Math.max(cut.width, cut.height);
		icon.scaleX = icon.scaleY = fit;
		icon.x = 8 + (ICON - cut.width * fit) / 2;
		icon.y = (Board.ROW - cut.height * fit) / 2;
		button.addChild(icon);
	}

	public function destroy():Void {
		loaded = false;
		for (b in icons)
			b.dispose();
		icons = [];
		if (parent != null)
			parent.removeChild(this);
	}
}
