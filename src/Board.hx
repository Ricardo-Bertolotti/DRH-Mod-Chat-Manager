package mods.chat_manager;

import facade.DBFacade;
import haxe.Timer;
import mods.api.Context;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.events.Event;
import openfl.events.FocusEvent;
import openfl.events.KeyboardEvent;
import openfl.events.MouseEvent;
import openfl.text.TextField;
import openfl.text.TextFieldType;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;
import uI.portrait.PlayerPortraitView;

/** The new chat, in Hero Quick Switch's and Friends Tracker Board's look. Built once, kept between floors. */
class Board {
	public static inline final WIDTH = 460;
	static inline final M = 8;
	static inline final HEADER = 32;
	public static inline final ROW = 24;
	static inline final TOOLS_Y = 40;
	static inline final CHIPS_Y = 72;
	/** A player chip: pictures, FRIEND / RANDOM and @ on top, the whole name under them. */
	static inline final CHIP = 46;
	static inline final CHIP_PICTURE = 20;
	static inline final ME_W = 40;
	static inline final LOG_Y = 126;
	static inline final LOG_H = 230;
	static inline final INPUT_Y = 382;
	static inline final HEIGHT = 418;
	static inline final MAX_LINES = 80;
	static inline final DOTS_MS = 400;
	static inline final CLEAR_MS = 3000;
	/** The game's own limit for one message. */
	static inline final MAX_CHARS = 169;
	/** The game's menu layers of Ultimate Rampage's floor rewards and of the end of a dungeon. */
	static final ENDS:Array<String> = ["INFINITE_REWARD_REPORT_POPUP", "DISTRIBUTED_DUNGEON_SUMMARY"];
	static inline final HINT = "Enter to chat, M to hide, drag here to move";

	public static inline final GOLD = 0xFFD24A;
	public static inline final GREEN = 0x8BE28B;
	public static inline final GRAY = 0xBBBBBB;
	public static inline final DIM = 0x888888;
	static inline final PLAIN = 0x3A3F3A;
	static inline final PLAIN_OVER = 0x66551F;

	public var toasts:Bool = true;
	/** Called when you start or stop typing in the chat. */
	public var onTyping:Null<Bool->Void>;
	/** Called with what is in the box each time you type in it. */
	public var onDraft:Null<String->Void>;

	var typers:TextField;
	var typing:Array<String> = [];
	var dotsTimer:Null<Timer>;
	var dots:Int = 0;
	var clearTimer:Null<Timer>;

	var ctx:Context;
	var game:DBFacade;
	var send:String->Void;
	var chipPictures:Array<PlayerPortraitView> = [];
	var root:Sprite;
	var back:Sprite;
	var list:Sprite;
	var chips:Sprite;
	var input:TextField;
	var search:TextField;
	var hint:TextField;
	var quick:Quick;
	var tray:Toasts;
	var lines:Array<Line> = [];
	var selected:Null<Line>;
	var muted:Map<String, Bool> = new Map();
	var players:Array<Speaker> = [];
	var only:Null<String>;
	var scroll:Float = 0;
	var shown:Bool = true;
	var on:Bool = false;
	var dragX:Float = 0;
	var dragY:Float = 0;
	var keys:Null<Stage>;
	var held:Int = -1;
	/** The hint's way back. */
	var hintTimer:Null<Timer>;

	public function new(ctx:Context, game:DBFacade, send:String->Void) {
		this.ctx = ctx;
		this.game = game;
		this.send = send;
		root = new Sprite();
		back = new Sprite();
		root.addChild(back);
		paintBack();
		header();
		tools();
		chips = new Sprite();
		chips.x = M;
		chips.y = CHIPS_Y;
		root.addChild(chips);
		log();
		inputRow();
		typers = text("", M + 6, LOG_Y + LOG_H + 2, WIDTH - 2 * M, 10, GOLD);
		root.addChild(typers);
		quick = new Quick(ctx, WIDTH - 2 * M, send);
		quick.x = M;
		quick.y = INPUT_Y - Quick.panelHeight() - 6;
		root.addChild(quick);
		tray = new Toasts(ctx, game, save);
		// Clicks and the wheel on the chat are not for the dungeon.
		root.addEventListener(MouseEvent.MOUSE_DOWN, function(e:MouseEvent) e.stopPropagation());
		root.addEventListener(MouseEvent.MOUSE_WHEEL, wheel);
		load();
		// The chat joins the stage when shown (see display()); the toasts stay on it.
		ctx.overlay.addChild(tray);
		// Enter and Esc reach the stage first: read there before the game, only to answer them for the chat.
		keys = ctx.overlay.stage;
		if (keys != null) {
			keys.addEventListener(KeyboardEvent.KEY_DOWN, guard, true, 1000);
			keys.addEventListener(KeyboardEvent.KEY_UP, guard, true, 1000);
		}
	}

	// --- Look ----------------------------------------------------------------------------------------

	function paintBack():Void {
		var g = back.graphics;
		g.clear();
		g.beginFill(0x121512);
		g.drawRoundRect(0, 0, WIDTH, HEIGHT, 12, 12);
		g.endFill();
		g.beginFill(0x262C26);
		g.drawRoundRect(0, 0, WIDTH, HEADER, 12, 12);
		g.drawRect(0, HEADER / 2, WIDTH, HEADER / 2);
		g.endFill();
		g.beginFill(GOLD);
		g.drawRect(0, HEADER, WIDTH, 2);
		g.endFill();
		g.beginFill(0x000000, 0.4);
		g.drawRoundRect(M, LOG_Y, WIDTH - 2 * M, LOG_H, 8, 8);
		g.endFill();
	}

	function header():Void {
		var handle = new Sprite();
		handle.graphics.beginFill(0xFFFFFF, 0.001);
		handle.graphics.drawRect(0, 0, WIDTH - 40, HEADER);
		handle.graphics.endFill();
		handle.mouseChildren = false;
		handle.addChild(text("CHAT", 12, 7, 80, 13, GOLD));
		hint = text(HINT, 90, 9, WIDTH - 140, 10, DIM, "right");
		handle.addChild(hint);
		handle.buttonMode = true;
		handle.addEventListener(MouseEvent.MOUSE_DOWN, grab);
		root.addChild(handle);
		var close = new Sprite();
		close.x = WIDTH - 34;
		close.y = 5;
		var x = text("X", 0, 2, 26, 12, 0xFF5A5A, "center");
		close.addChild(x);
		var paint = function(over:Bool) {
			close.graphics.clear();
			close.graphics.beginFill(0xD42020, over ? 1 : 0.25);
			close.graphics.drawRoundRect(0, 0, 26, 22, 8, 8);
			close.graphics.endFill();
			x.textColor = over ? 0xFFFFFF : 0xFF5A5A;
		};
		paint(false);
		close.addEventListener(MouseEvent.ROLL_OVER, function(_) paint(true));
		close.addEventListener(MouseEvent.ROLL_OUT, function(_) paint(false));
		press(close, toggle);
		root.addChild(close);
	}

	/** COPY, PASTE, @ (quote), MUTE, QUICK phrases, CLEAR and search, on one line. */
	function tools():Void {
		var x:Float = M;
		var clear:Sprite = null;
		clear = button("CLEAR", 54, function() clearAsk(clear));
		for (b in [
			button("COPY", 54, copy),
			button("PASTE", 58, paste),
			button("@", 32, quote),
			button("MUTE", 54, mute),
			button("QUICK", 60, function() quick.toggle()),
			clear
		]) {
			b.x = x;
			b.y = TOOLS_Y;
			root.addChild(b);
			x += b.width + 6;
		}
		search = field(x, TOOLS_Y, WIDTH - M - x, ROW);
		search.addEventListener(KeyboardEvent.KEY_DOWN, typed);
		search.addEventListener(KeyboardEvent.KEY_UP, function(e:KeyboardEvent) {
			e.stopPropagation();
			layout();
		});
		root.addChild(search);
		var label = text("search", search.x + 5, TOOLS_Y + 4, 80, 11, DIM);
		root.addChild(label);
		search.addEventListener(FocusEvent.FOCUS_IN, function(_) label.visible = false);
		search.addEventListener(FocusEvent.FOCUS_OUT, function(_) label.visible = search.text == "");
	}

	function log():Void {
		list = new Sprite();
		list.x = M + 6;
		list.y = LOG_Y + 4;
		var mask = new Sprite();
		mask.graphics.beginFill(0xFFFFFF);
		mask.graphics.drawRect(M, LOG_Y + 2, WIDTH - 2 * M, LOG_H - 4);
		mask.graphics.endFill();
		root.addChild(mask);
		root.addChild(list);
		list.mask = mask;
	}

	function inputRow():Void {
		input = field(M, INPUT_Y, WIDTH - 2 * M - 70, 28);
		input.maxChars = MAX_CHARS;
		input.addEventListener(KeyboardEvent.KEY_DOWN, typed);
		input.addEventListener(Event.CHANGE, function(_) if (onDraft != null) onDraft(input.text));
		// Your allies see you typing, as with the game's own box.
		input.addEventListener(FocusEvent.FOCUS_IN, function(_) if (onTyping != null) onTyping(true));
		input.addEventListener(FocusEvent.FOCUS_OUT, function(_) if (onTyping != null) onTyping(false));
		root.addChild(input);
		var go = button("SEND", 64, enter, 28);
		go.x = WIDTH - M - 64;
		go.y = INPUT_Y;
		root.addChild(go);
	}

	// --- Players ------------------------------------------------------------------------------------

	/** The players on this floor: click one to see only their lines, @ to quote them. */
	public function setPlayers(list:Array<Speaker>):Void {
		players = list;
		var still = only == null;
		for (p in players)
			if (p.name == only)
				still = true;
		if (!still) {
			only = null;
			layout();
		}
		drawChips();
	}

	function drawChips():Void {
		chips.removeChildren();
		for (p in chipPictures)
			p.destroy();
		chipPictures = [];
		// You first, as a plain ME chip (no pictures), then up to 3 allies.
		var x = 0.;
		var allies = [];
		for (p in players) {
			if (p.tag != "YOU") {
				allies.push(p);
				continue;
			}
			var me = chip(p, x, ME_W);
			me.addChild(text("ME", 0, (CHIP - 16) / 2, ME_W, 12, GOLD, "center"));
			x += ME_W + 6;
		}
		if (allies.length == 0) {
			chips.addChild(text("Your allies on the floor show here", x + 4, (CHIP - 18) / 2, WIDTH - 2 * M - x, 11, DIM));
			return;
		}
		var w = (WIDTH - 2 * M - x - 2 * 6) / 3;
		for (i in 0...Std.int(Math.min(3, allies.length))) {
			var p = allies[i];
			var body = chip(p, x + i * (w + 6), w - 22);
			var friend = p.tag == "FRIEND";
			// Top: Steam picture and hero's face side by side (the game's picture view, with and without a url).
			var px = 3.;
			if (p.url != null && p.url != "")
				px = chipPicture(body, p.skin, p.url, px);
			px = chipPicture(body, p.skin, null, px);
			var silenced = muted.exists(p.name);
			var tag = silenced ? "MUTED" : friend ? "FRIEND" : "RANDOM";
			body.addChild(text(tag, px, 5, w - px - 22, 9, silenced ? 0xFF5A5A : friend ? GREEN : GRAY));
			// Under them, the whole name on one line, smaller when long: never cut.
			var name = text(p.name, 3, 25, w - 6, 11, friend ? GREEN : 0xFFFFFF);
			fit(name, 11);
			body.addChild(name);
			var at = button("@", 18, function() put("@" + p.name + " "), 20);
			at.x = body.parent.x + w - 20;
			at.y = 3;
			chips.addChild(at);
		}
	}

	/** A chip's back and its clickable body (click: only their lines; again: everyone's). */
	function chip(p:Speaker, x:Float, bodyWidth:Float):Sprite {
		var back = new Sprite();
		back.x = x;
		var on = only == p.name;
		back.graphics.beginFill(on ? PLAIN_OVER : PLAIN, on ? 1 : 0.85);
		if (on)
			back.graphics.lineStyle(1.5, GOLD);
		back.graphics.drawRoundRect(0, 0, p.tag == "YOU" ? ME_W : bodyWidth + 22, CHIP, 8, 8);
		back.graphics.endFill();
		var body = new Sprite();
		body.graphics.beginFill(0xFFFFFF, 0.001);
		body.graphics.drawRect(0, 0, bodyWidth, CHIP);
		body.graphics.endFill();
		press(body, function() {
			only = only == p.name ? null : p.name;
			drawChips();
			layout();
			scrollTo(maxScroll());
		});
		back.addChild(body);
		chips.addChild(back);
		return body;
	}

	function chipPicture(into:Sprite, skin:Int, url:Null<String>, x:Float):Float {
		var view = new PlayerPortraitView(game, CHIP_PICTURE, true);
		view.update(skin, url);
		view.x = x;
		view.y = 3;
		into.addChild(view);
		chipPictures.push(view);
		return x + CHIP_PICTURE + 3;
	}

	// --- Lines ---------------------------------------------------------------------------------------

	/** A new line: a player's message (who) or a game notice (no who). */
	public function add(who:Null<Speaker>, message:String):Void {
		var bottom = scroll >= maxScroll() - 2;
		var silenced = who != null && muted.exists(who.name);
		var line = new Line(this, game, who, message, WIDTH - 2 * M - 12, silenced);
		lines.push(line);
		list.addChild(line.view);
		if (lines.length > MAX_LINES) {
			var old = lines.shift();
			if (old == selected)
				selected = null;
			list.removeChild(old.view);
			old.destroy();
		}
		layout();
		if (bottom)
			scrollTo(maxScroll());
		if (toasts && on && !shown && who != null && who.tag != "YOU" && !silenced)
			tray.show(who, message);
	}

	/** CLEAR: the first click asks (SURE?), a second within a few seconds empties the log. */
	function clearAsk(button:Sprite):Void {
		var label = Std.downcast(button.getChildAt(0), TextField);
		if (clearTimer == null) {
			label.text = "SURE?";
			label.textColor = 0xFF6B5B;
			clearTimer = Timer.delay(function() {
				clearTimer = null;
				label.text = "CLEAR";
				label.textColor = 0xFFFFFF;
			}, CLEAR_MS);
			return;
		}
		clearTimer.stop();
		clearTimer = null;
		label.text = "CLEAR";
		label.textColor = 0xFFFFFF;
		for (line in lines) {
			list.removeChild(line.view);
			line.destroy();
		}
		lines = [];
		selected = null;
		layout();
		ctx.log("chat cleared");
	}

	function layout():Void {
		var query = search.text.toLowerCase();
		var y = 0.;
		for (line in lines) {
			line.view.visible = (only == null || (line.who != null && line.who.name == only)) && (query == "" || line.find(query));
			if (!line.view.visible)
				continue;
			line.view.y = y;
			y += line.height + 4;
		}
		scrollTo(scroll);
	}

	public function select(line:Line):Void {
		if (selected != null)
			selected.mark(false);
		selected = line == selected ? null : line;
		if (selected != null)
			selected.mark(true);
	}

	function contentHeight():Float {
		var h = 0.;
		for (line in lines)
			if (line.view.visible)
				h += line.height + 4;
		return h;
	}

	function maxScroll():Float {
		return Math.max(0, contentHeight() - (LOG_H - 8));
	}

	function scrollTo(value:Float):Void {
		scroll = Math.max(0, Math.min(maxScroll(), value));
		list.y = LOG_Y + 4 - scroll;
	}

	function wheel(e:MouseEvent):Void {
		e.stopPropagation();
		// Touchpads also send zero steps: they are not a move.
		if (e.delta != 0)
			scrollTo(scroll - e.delta * 20);
	}

	// --- Tools ---------------------------------------------------------------------------------------

	/** Copies the message only (no name): the selected line, or every line shown. */
	function copy():Void {
		var text = selected != null ? selected.message : [for (l in lines) if (l.view.visible) l.message].join("\n");
		say(text != "" && Clip.write(text) ? (selected != null ? "Line copied" : "Chat copied") : "Nothing copied");
	}

	function paste():Void {
		var text = Clip.read();
		if (text == null || text == "") {
			say("Clipboard is empty");
			return;
		}
		put(StringTools.replace(StringTools.replace(text, "\r", " "), "\n", " "));
	}

	function quote():Void {
		if (selected == null || selected.who == null) {
			say("Click a player's line first");
			return;
		}
		put("@" + selected.who.name + " ");
	}

	/** Mutes or unmutes the selected line's player, for you only; saved. */
	/** MUTE: the player of the clicked line, or of the clicked chip. */
	function mute():Void {
		var who:Null<Speaker> = selected == null ? null : selected.who;
		if (who == null && only != null)
			for (p in players)
				if (p.name == only)
					who = p;
		if (who == null || who.tag == "YOU") {
			say("Click a player or one of their lines first");
			return;
		}
		if (muted.exists(who.name))
			muted.remove(who.name);
		else
			muted.set(who.name, true);
		var now = muted.exists(who.name);
		for (line in lines)
			if (line.who != null && line.who.name == who.name)
				line.setMuted(now);
		layout();
		drawChips();
		say((now ? "Muted " : "Unmuted ") + who.name);
		ctx.log((now ? "muted" : "unmuted") + " a player");
		save();
	}

	/** Puts text at the caret of the box and gives it the keyboard. */
	function put(value:String):Void {
		var start = input.selectionBeginIndex;
		var end = input.selectionEndIndex;
		var next = input.text.substr(0, start) + value + input.text.substr(end);
		input.text = next.substr(0, MAX_CHARS);
		focus();
		var at = Std.int(Math.min(start + value.length, input.text.length));
		input.setSelection(at, at);
	}

	function say(message:String):Void {
		hint.text = message;
		if (hintTimer != null)
			hintTimer.stop();
		hintTimer = Timer.delay(function() {
			hint.text = HINT;
			hintTimer = null;
		}, 2500);
	}

	// --- Keyboard -----------------------------------------------------------------------------------

	/** Keys typed in a field are for the field, not the hero (copy and paste still work). */
	function typed(e:KeyboardEvent):Void {
		if (!(e.ctrlKey && (e.keyCode == 86 || e.keyCode == 67 || e.keyCode == 88)))
			e.stopPropagation();
	}

	/**
	 * Before the game sees them, only while typing in the chat (the api's key event is silent then): Enter
	 * sends (or closes the chat when nothing is typed), Esc closes it; neither reaches the game, which acts
	 * on them early (Esc would open its exit menu). Every other key goes on untouched. A held key repeats:
	 * once it was the chat's, it does nothing more until it is let go.
	 */
	function guard(e:KeyboardEvent):Void {
		if (e.type == KeyboardEvent.KEY_UP) {
			// Never stopped: the game's mod host must see each release, or it takes the key for held.
			if (e.keyCode == held)
				held = -1;
			return;
		}
		if (e.keyCode == held) {
			e.stopImmediatePropagation();
			return;
		}
		if (e.keyCode != 13 && e.keyCode != 27)
			return;
		var focus = keys == null ? null : keys.focus;
		if (focus != input && focus != search)
			return;
		held = e.keyCode;
		e.stopImmediatePropagation();
		if (focus == search)
			leave();
		else if (e.keyCode == 13)
			enter();
		else
			close();
	}

	/**
	 * Enter while the keyboard is not in the chat (Main asks, from the api's key event): true when it is the
	 * chat's. It opens the chat to write, but for the game's menus. On the screens at the end of a floor and
	 * of a dungeon, when the party talks, an open chat keeps Enter from the Next button, whatever pop-up is
	 * there, and sends what is in its box.
	 */
	public function takesEnter():Bool {
		var menus = game.menuNavigationController;
		var free = menus == null || menus.layerDepth == 0;
		var end = !free && ENDS.indexOf(menus.getTopUILayer()) >= 0;
		if (!free && !end && shown) {
			var layers = menus.getAllCurrentLayers();
			for (name in ENDS)
				end = end || layers.indexOf(name) >= 0;
		}
		if (!on || !free && !end)
			return false;
		held = 13;
		if (end && shown && StringTools.trim(input.text) != "")
			enter();
		else
			focus();
		return true;
	}

	/** Enter in the box: sends what is typed, or closes the chat when nothing is. */
	function enter():Void {
		var text = StringTools.trim(input.text);
		quick.visible = false;
		if (text == "") {
			close();
			return;
		}
		input.text = "";
		send(text);
		leave();
	}

	/** Gives the keyboard back to the game. */
	function leave():Void {
		if (keys != null && (keys.focus == input || keys.focus == search))
			game.regainFocus();
		game.inputManager.clear();
	}

	/** What you typed and did not send (kept by Main across floors and restarts). */
	public function setDraft(value:String):Void {
		if (input.text != value)
			input.text = value;
	}

	// --- Showing ------------------------------------------------------------------------------------

	public function enable(value:Bool):Void {
		on = value;
		if (!on)
			leave();
		display();
		tray.visible = on;
	}

	/** The game's CHAT button: shows the chat to write, or hides it. */
	public function toggleToWrite():Void {
		if (shown)
			close();
		else
			focus();
	}

	public function toggle():Void {
		if (shown)
			close();
		else
			open();
	}

	function open():Void {
		shown = true;
		display();
		tray.clearShown();
		save();
	}

	function close():Void {
		shown = false;
		quick.visible = false;
		leave();
		display();
		save();
	}

	/**
	 * The chat goes off the stage when hidden, not just invisible: the game then also lets go of the text
	 * cursor it shows over the chat's boxes (it would stay on screen instead of the arrow).
	 */
	function display():Void {
		var want = on && shown;
		if (want && root.parent == null) {
			ctx.overlay.addChild(root);
			ctx.overlay.addChild(tray);
		} else if (!want && root.parent != null)
			root.parent.removeChild(root);
	}

	/** Enter: the chat opens with the keyboard in its box. */
	public function focus():Void {
		if (!on)
			return;
		if (!shown)
			open();
		if (root.stage == null)
			return;
		root.stage.focus = input;
		input.setSelection(input.text.length, input.text.length);
	}

	/** The whole chat fades; at 100 it still shows a little (10 %). */
	public function setFade(value:Float):Void {
		root.alpha = opacity(value);
	}

	public function setSize(value:Float):Void {
		root.scaleX = root.scaleY = zoom(value);
		place(root.x, root.y);
	}

	/** The toasts have their own transparency and size. */
	public function setToastFade(value:Float):Void {
		tray.setFade(opacity(value));
	}

	public function setToastSize(value:Float):Void {
		tray.setZoom(zoom(value));
	}

	public function setMoveToasts(value:Bool):Void {
		tray.setMoving(value);
	}

	static function opacity(value:Float):Float {
		return 1 - 0.9 * value / 100;
	}

	/** 40 = as made, 0 = 60 %, 100 = 160 %. */
	static function zoom(value:Float):Float {
		return value <= 40 ? 0.6 + 0.4 * value / 40 : 1 + (value - 40) / 60 * 0.6;
	}

	// --- Moving and saving -------------------------------------------------------------------------

	function grab(_:MouseEvent):Void {
		if (root.stage == null)
			return;
		// In the overlay's own space (DRH scales it to 1920x1080), not window pixels.
		dragX = root.x - root.parent.mouseX;
		dragY = root.y - root.parent.mouseY;
		root.stage.addEventListener(MouseEvent.MOUSE_MOVE, drag, true);
		root.stage.addEventListener(MouseEvent.MOUSE_UP, drop, true);
	}

	function drag(e:MouseEvent):Void {
		// A drag is the mod's: the game does not see these moves (the hero would follow the mouse).
		e.stopImmediatePropagation();
		if (!e.buttonDown) {
			drop(e);
			return;
		}
		if (root.parent != null)
			place(root.parent.mouseX + dragX, root.parent.mouseY + dragY);
	}

	function drop(e:MouseEvent):Void {
		e.stopImmediatePropagation();
		if (root.stage == null)
			return;
		root.stage.removeEventListener(MouseEvent.MOUSE_MOVE, drag, true);
		root.stage.removeEventListener(MouseEvent.MOUSE_UP, drop, true);
		save();
	}

	function place(x:Float, y:Float):Void {
		root.x = Math.max(0, Math.min(ctx.viewWidth - WIDTH * root.scaleX, x));
		root.y = Math.max(0, Math.min(ctx.viewHeight - HEADER * root.scaleY, y));
		tray.follow(root.x, root.y);
	}

	/** Default: on the left, a little above the middle. */
	function load():Void {
		root.x = 10;
		root.y = Math.max(0, ctx.viewHeight * 0.3);
		// The player can edit the file: only what is of the right kind is taken.
		var read:Dynamic = ctx.load("chat");
		if (read == null)
			return;
		if (Std.isOfType(read.x, Float) && Std.isOfType(read.y, Float))
			place(read.x, read.y);
		shown = read.shown != false;
		if (Std.isOfType(read.tx, Float) && Std.isOfType(read.ty, Float)) {
			tray.movedX = read.tx;
			tray.movedY = read.ty;
		}
		if (Std.isOfType(read.muted, Array)) {
			var names:Array<Dynamic> = read.muted;
			for (n in names)
				if (Std.isOfType(n, String))
					muted.set(n, true);
		}
	}

	function save():Void {
		ctx.save("chat", {
			x: Math.round(root.x),
			y: Math.round(root.y),
			shown: shown,
			tx: tray.movedX == null ? null : Math.round(tray.movedX),
			ty: tray.movedY == null ? null : Math.round(tray.movedY),
			muted: [for (n in muted.keys()) n]
		});
	}

	// --- Who is typing -------------------------------------------------------------------------------

	/** An ally's chat box got or lost the keyboard (the game's own typing news). */
	public function setTyping(name:String, value:Bool):Void {
		var had = typing.indexOf(name) >= 0;
		if (value == had)
			return;
		if (value)
			typing.push(name);
		else
			typing.remove(name);
		if (typing.length == 0) {
			clearTyping();
			return;
		}
		// The dots move only while someone types.
		if (dotsTimer == null) {
			dotsTimer = new Timer(DOTS_MS);
			dotsTimer.run = showTyping;
		}
		showTyping();
	}

	function showTyping():Void {
		dots = dots % 3 + 1;
		typers.text = typing.join(", ") + (typing.length == 1 ? " is" : " are") + " typing" + "...".substr(0, dots);
	}

	public function clearTyping():Void {
		if (dotsTimer != null)
			dotsTimer.stop();
		dotsTimer = null;
		typing = [];
		typers.text = "";
	}

	public function destroy():Void {
		leave();
		if (keys != null) {
			keys.removeEventListener(KeyboardEvent.KEY_DOWN, guard, true);
			keys.removeEventListener(KeyboardEvent.KEY_UP, guard, true);
		}
		keys = null;
		if (clearTimer != null)
			clearTimer.stop();
		clearTimer = null;
		if (hintTimer != null)
			hintTimer.stop();
		hintTimer = null;
		clearTyping();
		for (line in lines)
			line.destroy();
		lines = [];
		selected = null;
		players = [];
		for (p in chipPictures)
			p.destroy();
		chipPictures = [];
		tray.destroy();
		quick.destroy();
		if (root.parent != null)
			root.parent.removeChild(root);
	}

	// --- Helpers ------------------------------------------------------------------------------------

	public static function button(caption:String, width:Float, action:Void->Void, height:Float = ROW):Sprite {
		var b = new Sprite();
		var label = text(caption, 0, (height - 18) / 2, width, 11, 0xFFFFFF, "center");
		b.addChild(label);
		var paint = function(over:Bool) {
			b.graphics.clear();
			b.graphics.beginFill(over ? PLAIN_OVER : PLAIN, over ? 1 : 0.85);
			b.graphics.drawRoundRect(0, 0, width, height, 8, 8);
			b.graphics.endFill();
			if (over) {
				b.graphics.lineStyle(1.5, GOLD);
				b.graphics.drawRoundRect(0, 0, width, height, 8, 8);
			}
		};
		paint(false);
		b.addEventListener(MouseEvent.ROLL_OVER, function(_) paint(true));
		b.addEventListener(MouseEvent.ROLL_OUT, function(_) paint(false));
		press(b, action);
		return b;
	}

	static function press(view:Sprite, action:Void->Void):Void {
		view.buttonMode = true;
		view.tabEnabled = false;
		view.mouseChildren = false;
		view.addEventListener(MouseEvent.CLICK, function(_) action());
	}

	static function field(x:Float, y:Float, width:Float, height:Float):TextField {
		var f = new TextField();
		f.type = TextFieldType.INPUT;
		var format = new TextFormat("_sans", 13, 0xFFFFFF);
		format.leftMargin = 4;
		f.defaultTextFormat = format;
		f.background = true;
		f.backgroundColor = 0x000000;
		f.border = true;
		f.borderColor = 0x666666;
		f.x = x;
		f.y = y;
		f.width = width;
		f.height = height;
		return f;
	}

	/** Its font made smaller, down to 7, until the text fits on its one line. */
	static function fit(field:TextField, size:Int):Void {
		var format = field.defaultTextFormat;
		while (size > 7 && field.textWidth > field.width - 4) {
			size--;
			format.size = size;
			field.defaultTextFormat = format;
			field.setTextFormat(format);
		}
	}

	public static function text(value:String, x:Float, y:Float, width:Float, size:Int, color:Int, align = "left"):TextField {
		var f = new TextField();
		var format = new TextFormat("_sans", size, color, true);
		format.align = align == "center" ? TextFormatAlign.CENTER : align == "right" ? TextFormatAlign.RIGHT : TextFormatAlign.LEFT;
		f.defaultTextFormat = format;
		f.selectable = false;
		f.mouseEnabled = false;
		f.x = x;
		f.y = y;
		f.width = width;
		f.height = size + 8;
		f.text = value == null ? "" : value;
		return f;
	}
}
