package mods.chat_manager;

import distributedObjects.HeroGameObject;
import distributedObjects.HeroGameObjectOwner;
import distributedObjects.PlayerGameObject;
import events.ChatEvent;
import events.ChatLogEvent;
import events.GameObjectEvent;
import events.PlayerIsTypingEvent;
import facade.DBFacade;
import facade.Locale;
import haxe.Timer;
import mods.api.Context;
import mods.api.Mod;
import mods.api.dungeon.Hero;
import mods.api.settings.Choice;
import mods.api.settings.Flag;
import mods.api.settings.Slider;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.events.Event;
import openfl.events.FocusEvent;
import openfl.text.TextField;

/**
 * Chat Manager. New: the mod's own chat board; the game's chat box, log and balloons hidden on your screen.
 * Original: the game's chat. Both keep what you typed and did not send, across floors, dungeons and restarts
 * (`draft.txt` in the mod's data, written only when it changed and you stop typing or the floor ends).
 *
 * Heroes and players come from the api. What it lacks (Steam picture, skin, the balloon over the head) is
 * read from the game's public objects, and messages go through the game's own chat event, as its chat box
 * sends them: that is why it is `extends`. Event-driven only: no per-frame work.
 */
class Main extends Mod {
	static inline final KEY_M = 77;
	static inline final KEY_ENTER = 13;
	/** The scene layer the game's HUD puts its chat on, and that chat's name. */
	static inline final HUD_LAYER = 50;
	static inline final HUD_CHAT = "StarlingHud.chat";
	/** Far off the screen: the game's chat is hidden there (see hideGameChat). */
	static inline final AWAY = -100000;
	/** What the game's chat box sends, as an event: what you type went out. */
	var sent:String = GameObjectEvent.uniqueEvent(ChatEvent.OUTGOING_CHAT_UPDATE, 0);

	var ctx:Context;
	var game:Null<DBFacade>;
	var ui:Choice;
	var fade:Slider;
	var size:Slider;
	var toast:Flag;
	var moveToasts:Flag;
	var toastFade:Slider;
	var toastSize:Slider;
	var board:Null<Board>;
	/** The heroes on this floor, from the api, by object id. */
	var heroes:Map<Int, Hero> = new Map();
	var onLogListener:Event->Void;
	var onFocusListener:FocusEvent->Void;
	var onTypedListener:Event->Void;
	var onAnyFocusListener:FocusEvent->Void;
	var stage:Null<openfl.display.Stage>;
	/** The game's chat prompt ("Press Enter to chat"), and the game's chat box you last typed in. */
	var prompt:String = "";
	var chatBox:Null<TextField>;
	var onSentListener:Event->Void;
	/** Allies' "typing" news listened to, by hero id: the event's name and its listener. */
	var typingEvents:Map<Int, String> = new Map();
	var typingListeners:Map<Int, Event->Void> = new Map();
	/** You typing in the new chat, as your allies last heard it. */
	var selfTyping:Bool = false;
	/** The game's chat on this floor (found once per floor), its box, and where it stood. */
	var hudChat:Null<DisplayObjectContainer>;
	var hudBox:Null<TextField>;
	var hudX:Float = 0;
	var hidden:Bool = false;
	/** What you typed and did not send, in either chat; emptied when anything is sent. */
	var kept:Null<String>;
	/** `kept` as `draft.txt` last holds it. */
	var savedDraft:String = "";
	/** Original chat: the stage listeners that follow the game's chat boxes are on. */
	var boxesOn:Bool = false;
	var onBoxOutListener:FocusEvent->Void;
	/**
	 * New chat: each player's chat news, stopped before the game turns it into a balloon (over the head, at the
	 * off-screen arrow, on the end screen). By event name; kept for the whole dungeon.
	 */
	var quiet:Map<String, Event->Void> = new Map();
	var tries:Array<Timer> = [];

	override public function init(ctx:Context):Void {
		this.ctx = ctx;
		ui = ctx.settings.choice("ui", "Chat interface", "New is this mod's chat, Original the game's.", [
			{value: "new", label: "New"},
			{value: "original", label: "Original"}
		], "new");
		fade = ctx.settings.slider("fade", "Chat transparency", "0 is solid, 100 lets the game show through.", 0, 100, 1, 15);
		size = ctx.settings.slider("size", "Chat size", "40 is the normal size.", 0, 100, 1, 40);
		toast = ctx.settings.flag("toast", "Message toasts", "Shows new messages while the chat is hidden.", true);
		moveToasts = ctx.settings.flag("moveToasts", "Move toasts", "Drag the sample toast, then untick to lock it.", false);
		toastFade = ctx.settings.slider("toastFade", "Toast transparency", "0 is solid, 100 lets the game show through.", 0, 100, 1, 15);
		toastSize = ctx.settings.slider("toastSize", "Toast size", "40 is the normal size.", 0, 100, 1, 40);
		ctx.keys.action("toggle", "Chat Manager", "Opens or hides the chat (New interface).", KEY_M).onPress(function() {
			if (board != null && isNew())
				board.toggle();
		});
		// Enter opens the new chat; kept from the game, whose own box would open and show you typing.
		// (The api does not call this while a text field, such as the chat's box, has the keyboard.)
		ctx.onKeyDown(function(code:UInt) {
			if (code != KEY_ENTER || board == null || !isNew() || !board.mayOpen())
				return false;
			board.focus();
			return true;
		});
		ui.onChange(function(value) {
			ctx.log("interface: " + value);
			apply();
		});
		fade.onChange(function(value) if (board != null) board.setFade(value));
		size.onChange(function(value) if (board != null) board.setSize(value));
		toast.onChange(function(on) if (board != null) board.toasts = on);
		toastFade.onChange(function(value) if (board != null) board.setToastFade(value));
		toastSize.onChange(function(value) if (board != null) board.setToastSize(value));
		moveToasts.onChange(function(on) {
			ctx.log("move toasts: " + on);
			if (board != null)
				board.setMoveToasts(on);
		});
		ctx.onHeroSpawned(function(hero:Hero) {
			heroes.set(cast hero.id, hero);
			quietBalloons(hero);
			if (!hero.local)
				listenTyping(hero);
			players();
		});
		ctx.onHeroDespawned(function(hero:Hero) {
			heroes.remove(cast hero.id);
			stopTyping(cast hero.id, hero.player == null ? null : hero.player.name);
			players();
		});
		ctx.onFloorEnter(function(floor) {
			// A new dungeon: the last one's players are gone.
			if (floor.number == 1)
				loud();
			findLater();
		});
		ctx.onTownEnter(function() {
			loud();
			findLater();
		});
		ctx.onFloorExit(function(_) leave());
		ctx.onTownExit(function() leave());
	}

	override public function ready(ctx:Context):Void {
		game = ctx.core.facade;
		board = new Board(ctx, game, send);
		board.setFade(fade.value);
		board.setSize(size.value);
		board.toasts = toast.value;
		board.setToastFade(toastFade.value);
		board.setToastSize(toastSize.value);
		board.setMoveToasts(moveToasts.value);
		board.onTyping = showSelfTyping;
		onLogListener = onLog;
		onFocusListener = onHudFocus;
		onTypedListener = onTyped;
		onAnyFocusListener = onAnyFocus;
		onBoxOutListener = onBoxOut;
		// Anything sent, from either chat: the draft is done.
		onSentListener = function(_) {
			kept = null;
			if (board != null)
				board.setDraft("");
			saveDraft();
		};
		board.onDraft = function(text) kept = text == "" ? null : text;
		prompt = Locale.getString("DEFAULT_CHAT_PROMPT");
		game.eventManager.addEventListener(ChatLogEvent.NAME, onLogListener);
		game.eventManager.addEventListener(sent, onSentListener);
		stage = ctx.overlay.stage;
		loadDraft();
		apply();
	}

	override public function dispose():Void {
		leave();
		if (game != null && onLogListener != null) {
			game.eventManager.removeEventListener(ChatLogEvent.NAME, onLogListener);
			game.eventManager.removeEventListener(sent, onSentListener);
		}
		saveDraft();
		listenBoxes(false);
		loud();
		stage = null;
		if (board != null)
			board.destroy();
		board = null;
		game = null;
	}

	function isNew():Bool {
		return ui.value == "new";
	}

	/** Shows the chat the setting asks for. */
	function apply():Void {
		if (board != null) {
			board.enable(isNew());
			board.setDraft(kept == null ? "" : kept);
		}
		hideGameChat(isNew());
		listenBoxes(!isNew());
	}

	/**
	 * Original chat only: every chat box of the game (each floor's, the dungeon's end screen) read as it gets
	 * the keyboard, is typed in and lets it go. Off in New, so nothing runs for the game's text fields then.
	 */
	function listenBoxes(on:Bool):Void {
		// The overlay may join the stage after ready: looked for again on each floor (see find).
		if (stage == null)
			stage = ctx.overlay.stage;
		if (on == boxesOn || stage == null)
			return;
		boxesOn = on;
		if (on) {
			stage.addEventListener(FocusEvent.FOCUS_IN, onAnyFocusListener, true);
			stage.addEventListener(FocusEvent.FOCUS_OUT, onBoxOutListener, true);
			stage.addEventListener(Event.CHANGE, onTypedListener, true);
		} else {
			stage.removeEventListener(FocusEvent.FOCUS_IN, onAnyFocusListener, true);
			stage.removeEventListener(FocusEvent.FOCUS_OUT, onBoxOutListener, true);
			stage.removeEventListener(Event.CHANGE, onTypedListener, true);
		}
	}

	// --- Your unsent text ----------------------------------------------------------------------------

	function draftFile():String {
		return ctx.data + "/draft.txt";
	}

	function loadDraft():Void {
		try {
			if (sys.FileSystem.exists(draftFile()))
				savedDraft = sys.io.File.getContent(draftFile());
		} catch (e:Dynamic) {
			ctx.log("draft.txt unreadable: " + e);
		}
		kept = savedDraft == "" ? null : savedDraft;
		if (kept != null)
			ctx.log("typed text kept from last time (" + kept.length + " chars)");
	}

	/** Written only when it changed: when you stop typing, the floor ends, something is sent or the game closes. */
	function saveDraft():Void {
		var now = kept == null ? "" : kept;
		if (now == savedDraft)
			return;
		try {
			sys.io.File.saveContent(draftFile(), now);
			savedDraft = now;
		} catch (e:Dynamic) {
			ctx.log("could not save the typed text: " + e);
		}
	}

	// --- The game's chat -----------------------------------------------------------------------------

	/** The HUD builds a new chat on each floor and town: looked for a few times while it is built. */
	function findLater():Void {
		stopTries();
		for (ms in [300, 1200, 3000])
			tries.push(Timer.delay(find, ms));
	}

	function find():Void {
		if (game == null)
			return;
		var layer = game.sceneGraphManager.getLayer(HUD_LAYER);
		var chat = layer == null ? null : Std.downcast(layer.getChildByName(HUD_CHAT), DisplayObjectContainer);
		if (chat == null || chat == hudChat)
			return;
		stopTries();
		forget();
		hudChat = chat;
		hudX = chat.x;
		hidden = false;
		var bar = Std.downcast(chat.getChildByName("UI_chat"), DisplayObjectContainer);
		hudBox = bar == null ? null : Std.downcast(bar.getChildByName("textField"), TextField);
		if (hudBox != null)
			hudBox.addEventListener(FocusEvent.FOCUS_IN, onFocusListener);
		hideGameChat(isNew());
		listenBoxes(!isNew());
		ctx.log("game chat found" + (hudBox == null ? " (no box)" : ""));
	}

	/** New chat: the game's box got the keyboard; given straight back (a moment later, so the game also ends its "typing" bubble). */
	function onHudFocus(_:FocusEvent):Void {
		if (!isNew())
			return;
		Timer.delay(function() {
			if (game != null && hudBox != null && hudBox.stage != null && hudBox.stage.focus == hudBox)
				game.regainFocus();
		}, 0);
	}

	/**
	 * Original chat: one of the game's chat boxes got the keyboard (read before the box itself, while it
	 * still shows its prompt, or nothing under the HUD's own prompt). Your unsent text comes back into it a
	 * moment later, once the game has emptied it, and only into an empty box, so nothing typed since is
	 * written over. Told to the box as typing, so the game treats it as yours.
	 */
	function onAnyFocus(event:FocusEvent):Void {
		var field = Std.downcast(event.target, TextField);
		if (isNew() || field == null)
			return;
		if (field != hudBox && field.text != prompt && !inHudChat(field))
			return;
		chatBox = field;
		if (kept == null)
			return;
		Timer.delay(function() {
			if (kept == null || field != chatBox || field.stage == null)
				return;
			if (field.text != "" && field.text != prompt)
				return;
			field.text = kept;
			field.setSelection(kept.length, kept.length);
			field.dispatchEvent(new Event(Event.CHANGE, true));
			ctx.log("typed text put back (" + kept.length + " chars)");
		}, 50);
	}

	/** The HUD's chat holds this field (its box, whatever the HUD named it). */
	static function inHudChat(field:DisplayObject):Bool {
		var up = field.parent;
		for (i in 0...4) {
			if (up == null)
				return false;
			if (up.name == HUD_CHAT)
				return true;
			up = up.parent;
		}
		return false;
	}

	/** Original chat: you typed in one of the game's chat boxes; followed letter by letter until sent. */
	function onTyped(event:Event):Void {
		var field = Std.downcast(event.target, TextField);
		if (isNew() || field == null || (field != chatBox && field != hudBox && !inHudChat(field)))
			return;
		kept = field.text == "" ? null : field.text;
	}

	/** Original chat: a game chat box let the keyboard go; what is in it is saved. */
	function onBoxOut(event:FocusEvent):Void {
		var field = Std.downcast(event.target, TextField);
		if (field != null && (field == chatBox || field == hudBox || inHudChat(field)))
			saveDraft();
	}

	/**
	 * Moved far off the screen, and its mouse off: not scaled to nothing (a zero-size box can still take
	 * the mouse, showing the text cursor and eating clicks), nor visibility (the HUD sets that itself).
	 */
	function hideGameChat(hide:Bool):Void {
		if (hudChat == null || hudChat.stage == null)
			return;
		// Hiding is set again each time (the HUD may move its chat back); showing only once.
		if (!hide && !hidden)
			return;
		hidden = hide;
		hudChat.x = hide ? AWAY : hudX;
		hudChat.alpha = hide ? 0 : 1;
		hudChat.mouseChildren = !hide;
	}

	/** Leaving a floor or town: let go of the game's chat (it is destroyed) and of this floor's heroes. */
	function leave():Void {
		stopTries();
		saveDraft();
		if (kept != null)
			ctx.log("kept typed text (" + kept.length + " chars)");
		hideGameChat(false);
		forget();
		for (id in [for (k in typingEvents.keys()) k])
			stopTyping(id, null);
		// Your hero goes with the floor, and its bubble with it.
		selfTyping = false;
		heroes = new Map();
		if (board != null) {
			board.setPlayers([]);
			board.clearTyping();
		}
	}

	function forget():Void {
		if (hudBox != null)
			hudBox.removeEventListener(FocusEvent.FOCUS_IN, onFocusListener);
		hudBox = null;
		chatBox = null;
		hudChat = null;
		hidden = false;
	}

	function stopTries():Void {
		for (t in tries)
			t.stop();
		tries = [];
	}

	// --- Messages ------------------------------------------------------------------------------------

	/** Sent as the game's chat box sends: the game adds your name and sends it to your party. */
	function send(text:String):Void {
		if (game != null)
			game.eventManager.dispatchEvent(new ChatEvent(ChatEvent.OUTGOING_CHAT_UPDATE, 0, text));
	}

	/** Every line the game's chat log gets: players' messages, and who joined or left. */
	function onLog(event:Event):Void {
		var log = Std.downcast(event, ChatLogEvent);
		if (log == null || board == null)
			return;
		// The game's chat pops up its log with each line: kept hidden, found first if it is new.
		if (isNew()) {
			if (hudChat == null || hudChat.stage == null)
				find();
			hideGameChat(true);
		}
		if (log.chatLogType != "CHAT") {
			board.add(null, log.chat);
			return;
		}
		var name = log.playerName;
		var text = log.chat;
		if (name != null && name != "" && StringTools.startsWith(text, name + ": "))
			text = text.substr(name.length + 2);
		var hero = heroOf(name);
		var body = hero == null ? null : bodyOf(hero);
		var who = speaker(name, hero, body);
		board.add(who, text);
	}

	/** The hero of the name a message came with: the api's player name, or the name over the hero's head. */
	function heroOf(name:String):Null<Hero> {
		if (name == null || name == "")
			return null;
		for (hero in heroes)
			if (hero.player != null && hero.player.name == name)
				return hero;
		for (hero in heroes) {
			var body = bodyOf(hero);
			if (body != null && body.screenName == name)
				return hero;
		}
		return null;
	}

	/** The game's own object of an api hero, for what the api does not give. */
	function bodyOf(hero:Hero):Null<HeroGameObject> {
		var body = game == null ? null : Std.downcast(game.gameObjectManager.getReferenceFromId(hero.id), HeroGameObject);
		return body == null || body.isDestroyed ? null : body;
	}

	/**
	 * New chat: the player's chat news is stopped before the game's own listeners, which draw the balloon over
	 * the head, at the off-screen arrow and on the end screen. The chat log gets the message by its own event.
	 * Only on your screen; Original lets it through.
	 */
	function quietBalloons(hero:Hero):Void {
		var body = bodyOf(hero);
		if (body == null || game == null)
			return;
		var type = GameObjectEvent.uniqueEvent(ChatEvent.INCOMING_CHAT_UPDATE, body.playerID);
		if (quiet.exists(type))
			return;
		var ally = !hero.local;
		var listener = function(event:Event) {
			if (!isNew())
				return;
			// An ally's "h" or "here" is let through as HERE!: the game shows it over their head, and at the
			// edge of the screen, by their arrow, when they are off it. That shows where to go.
			var chat = Std.downcast(event, ChatEvent);
			if (ally && chat != null && chat.message != null) {
				var cut = chat.message.indexOf(": ");
				if (isHere(cut < 0 ? chat.message : chat.message.substr(cut + 2))) {
					chat.message = (cut < 0 ? "" : chat.message.substr(0, cut + 2)) + "HERE!";
					return;
				}
			}
			event.stopImmediatePropagation();
		};
		game.eventManager.addEventListener(type, listener, false, 1000);
		quiet.set(type, listener);
	}

	/** The dungeon is over: its players' listeners go. */
	function loud():Void {
		if (game != null)
			for (type in quiet.keys())
				game.eventManager.removeEventListener(type, quiet.get(type));
		quiet = new Map();
	}

	/** "h" or "here" alone, any case: the player shows where they are. */
	static function isHere(text:String):Bool {
		var word = StringTools.trim(text).toLowerCase();
		return word == "h" || word == "here";
	}

	/** Who wrote: name, hero and Steam picture, read now so the line stays right after they leave. */
	function speaker(name:String, hero:Null<Hero>, body:Null<HeroGameObject>):Speaker {
		var who = new Speaker(name);
		if (hero == null || body == null || game == null)
			return who;
		who.skin = body.skinType;
		var player = hero.local ? null : Std.downcast(game.gameObjectManager.getReferenceFromId(body.playerID), PlayerGameObject);
		who.url = hero.local ? game.mSteamAvatarUrl : player == null ? null : player.steamAvatarUrl;
		who.tag = hero.local ? "YOU" : hero.player != null && hero.player.isFriend ? "FRIEND" : "RANDOM";
		return who;
	}

	// --- Typing ------------------------------------------------------------------------------------

	/** The game's news of an ally's chat box getting or losing the keyboard: shown under the log. */
	function listenTyping(hero:Hero):Void {
		var body = bodyOf(hero);
		if (body == null || game == null || hero.player == null || typingEvents.exists(cast hero.id))
			return;
		var name = hero.player.name;
		var type = GameObjectEvent.uniqueEvent(PlayerIsTypingEvent.PLAYER_IS_TYPING, body.playerID);
		var listener = function(event:Event) {
			var news = Std.downcast(event, PlayerIsTypingEvent);
			if (news != null && board != null)
				board.setTyping(name, news.subtype == PlayerIsTypingEvent.PLAYER_CHAT_FOCUS_IN);
		};
		game.eventManager.addEventListener(type, listener);
		typingEvents.set(cast hero.id, type);
		typingListeners.set(cast hero.id, listener);
	}

	function stopTyping(id:Int, name:Null<String>):Void {
		if (game != null && typingEvents.exists(id))
			game.eventManager.removeEventListener(typingEvents.get(id), typingListeners.get(id));
		typingEvents.remove(id);
		typingListeners.remove(id);
		if (name != null && board != null)
			board.setTyping(name, false);
	}

	/**
	 * You typing in the new chat: your allies see the game's typing bubble over your hero, as with its own
	 * box (the same news the game sends when its box gets or loses the keyboard).
	 */
	function showSelfTyping(value:Bool):Void {
		// Sent only when it changes, as the game does.
		if (!value)
			saveDraft();
		if (value == selfTyping)
			return;
		selfTyping = value;
		for (hero in heroes)
			if (hero.local) {
				var owner = Std.downcast(bodyOf(hero), HeroGameObjectOwner);
				if (owner != null)
					owner.showPlayerIsTyping(value);
			}
	}

	/** You (ME) and your allies on this floor, for the chips above the log. */
	function players():Void {
		if (board == null)
			return;
		var list = [];
		for (hero in heroes)
			if (hero.player != null) {
				var body = bodyOf(hero);
				if (body != null)
					list.push(speaker(hero.player.name, hero, body));
			}
		board.setPlayers(list);
	}
}
