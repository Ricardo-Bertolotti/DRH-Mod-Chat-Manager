package mods.chat_manager;

import distributedObjects.HeroGameObject;
import distributedObjects.PlayerGameObject;
import distributedObjects.PlayerGameObjectOwner;
import events.ChatEvent;
import events.ChatLogEvent;
import events.GameObjectEvent;
import events.PlayerIsTypingEvent;
import facade.DBFacade;
import haxe.Timer;
import mods.api.Context;
import mods.api.Mod;
import mods.api.dungeon.Hero;
import mods.api.settings.Choice;
import mods.api.settings.Flag;
import mods.api.settings.Slider;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.events.FocusEvent;
import openfl.events.MouseEvent;
import openfl.text.TextField;

/**
 * Chat Manager. New: the mod's own chat board; the game's chat log and balloons hidden on your screen, and
 * its chat bar opens the board.
 * Original: the game's chat. Both keep what you typed and did not send, across floors, dungeons and restarts
 * (`draft.json` in the mod's data, written only when it changed and you stop typing or the floor ends).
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
	/** The game's names for its chat bar (the HUD's and the end screen's), and what is in it. */
	static inline final BAR = "UI_chat";
	static inline final BOX = "textField";
	static inline final LOG_BUTTON = "log_btn";
	static inline final CHAT_BUTTON = "chat_btn";
	static inline final LOG = "chatLogContainer";
	/** Far off the screen: the game's chat log is hidden there (its visibility and alpha are the game's). */
	static inline final AWAY = -100000;
	/** Before the game's own mouse listener on the stage (1000). */
	static inline final FIRST = 2000;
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
	var onSentListener:Event->Void;
	/** On the stage: the game's chat boxes and LOG buttons are followed there, whatever screen they are on. */
	var onBoxInListener:FocusEvent->Void;
	var onBoxOutListener:FocusEvent->Void;
	var onTypedListener:Event->Void;
	var onPressListener:MouseEvent->Void;
	var stage:Null<openfl.display.Stage>;
	/** Allies' "typing" news listened to, by hero id: the event's name and its listener. */
	var typingEvents:Map<Int, String> = new Map();
	var typingListeners:Map<Int, Event->Void> = new Map();
	/** You typing in the new chat, and what your allies last heard of it. */
	var selfTyping:Bool = false;
	var toldTyping:Bool = false;
	/** Your player in this dungeon, there until you leave its end screen. */
	var me:UInt = 0;
	/** The game's chat on this floor (found once per floor), its log and where it stood, and its box. */
	var hudChat:Null<DisplayObjectContainer>;
	var hudLog:Null<DisplayObject>;
	var hudLogX:Float = 0;
	var hudBox:Null<TextField>;
	/** Where the game puts its HUD's chat, the same for the whole game. */
	var hudLayer:Null<DisplayObjectContainer>;
	/** New chat: over the bar's CHAT and LOG buttons, which the HUD draws where no mouse event reaches. */
	var covers:Array<Sprite> = [];
	/** What you typed and did not send, in either chat; emptied when anything is sent. */
	var kept:Null<String>;
	/** `kept` as `draft.json` last holds it. */
	var savedDraft:String = "";
	/**
	 * New chat: each player's chat news, stopped before the game turns it into a balloon (over the head, at the
	 * off-screen arrow, on the end screen). By event name; kept for the whole dungeon.
	 */
	var quiet:Map<String, Event->Void> = new Map();

	override public function init(ctx:Context):Void {
		this.ctx = ctx;
		ui = ctx.settings.choice("ui", "Chat interface", "New is this mod's chat. Original keeps unsent text.", [
			{value: "new", label: "New"},
			{value: "original", label: "Original"}
		], "new");
		fade = ctx.settings.slider("fade", "Chat transparency", "New only. 0 is solid, 100 shows the game through.", 0, 100, 1, 15);
		size = ctx.settings.slider("size", "Chat size", "New only. 40 is the normal size.", 0, 100, 1, 40);
		toast = ctx.settings.flag("toast", "Message toasts", "New only. Shows messages while the chat is hidden.", true);
		moveToasts = ctx.settings.flag("moveToasts", "Move toasts", "New only. Drag the sample, then untick to lock it.", false);
		toastFade = ctx.settings.slider("toastFade", "Toast transparency", "New only. 0 is solid, 100 shows the game through.", 0, 100, 1, 15);
		toastSize = ctx.settings.slider("toastSize", "Toast size", "New only. 40 is the normal size.", 0, 100, 1, 40);
		ctx.keys.action("toggle", "Chat Manager", "Opens or hides the chat (New interface).", KEY_M).onPress(function() {
			if (board != null && isNew())
				board.toggle();
		});
		// Enter opens the new chat; kept from the game, whose own box would open and show you typing.
		// (The api does not call this while a text field, such as the chat's box, has the keyboard.)
		ctx.onKeyDown(function(code:UInt) {
			return code == KEY_ENTER && board != null && isNew() && board.takesEnter();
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
			if (hero.local)
				heroIsNew(hero);
			else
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
			find();
		});
		ctx.onTownEnter(function() {
			loud();
			me = 0;
			toldTyping = false;
			find();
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
		onBoxInListener = onBoxIn;
		onBoxOutListener = onBoxOut;
		onTypedListener = onTyped;
		onPressListener = onPress;
		// Anything sent, from either chat: the draft is done.
		onSentListener = function(_) {
			kept = null;
			if (board != null)
				board.setDraft("");
			saveDraft();
		};
		board.onDraft = function(text) kept = text == "" ? null : text;
		game.eventManager.addEventListener(ChatLogEvent.NAME, onLogListener);
		game.eventManager.addEventListener(sent, onSentListener);
		listen();
		hudLayer = game.sceneGraphManager.getLayer(HUD_LAYER);
		if (hudLayer != null)
			hudLayer.addEventListener(Event.ADDED, hudAdded);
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
		if (hudLayer != null)
			hudLayer.removeEventListener(Event.ADDED, hudAdded);
		hudLayer = null;
		if (stage != null) {
			stage.removeEventListener(FocusEvent.FOCUS_IN, onBoxInListener, true);
			stage.removeEventListener(FocusEvent.FOCUS_OUT, onBoxOutListener, true);
			stage.removeEventListener(Event.CHANGE, onTypedListener, true);
			stage.removeEventListener(MouseEvent.MOUSE_DOWN, onPressListener, true);
		}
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
		// From Original to New: what the game's box held is in the new chat now.
		if (isNew() && kept != null && hudBox != null && game != null && game.hud != null && game.hud.chatLog != null) {
			hudBox.text = "";
			game.hud.chatLog.setChatPromptVisible(!game.steamInputManager.wantsControllerPrompts);
		}
	}

	/** Follows the game's chat bars from the stage. The overlay may join it after ready: asked again on each floor. */
	function listen():Void {
		if (stage != null || ctx.overlay.stage == null)
			return;
		stage = ctx.overlay.stage;
		stage.addEventListener(FocusEvent.FOCUS_IN, onBoxInListener, true);
		stage.addEventListener(FocusEvent.FOCUS_OUT, onBoxOutListener, true);
		stage.addEventListener(Event.CHANGE, onTypedListener, true);
		stage.addEventListener(MouseEvent.MOUSE_DOWN, onPressListener, true, FIRST);
	}

	// --- Your unsent text ----------------------------------------------------------------------------

	function loadDraft():Void {
		var read:Dynamic = ctx.load("draft");
		if (Std.isOfType(read, String))
			savedDraft = read;
		kept = savedDraft == "" ? null : savedDraft;
		if (kept != null)
			ctx.log("typed text kept from last time (" + kept.length + " chars)");
	}

	/** Written only when it changed: when you stop typing, the floor ends, something is sent or the game closes. */
	function saveDraft():Void {
		var now = kept == null ? "" : kept;
		if (now == savedDraft)
			return;
		if (ctx.save("draft", now))
			savedDraft = now;
	}

	// --- The game's chat -----------------------------------------------------------------------------

	/**
	 * The game may build a new HUD at any moment of a floor's start: its chat is taken as it joins the layer,
	 * before it is drawn. Every part of the HUD that moves is told here too, so only the chat's name is read.
	 */
	function hudAdded(event:Event):Void {
		var node:DisplayObject = cast event.target;
		if (node.name == HUD_CHAT)
			find();
	}

	function find():Void {
		if (game == null)
			return;
		var chat = hudLayer == null ? null : Std.downcast(hudLayer.getChildByName(HUD_CHAT), DisplayObjectContainer);
		if (chat == null || chat == hudChat)
			return;
		forget();
		listen();
		hudChat = chat;
		hudLog = chat.getChildByName(LOG);
		if (hudLog != null)
			hudLogX = hudLog.x;
		var bar = Std.downcast(chat.getChildByName(BAR), DisplayObjectContainer);
		hudBox = bar == null ? null : Std.downcast(bar.getChildByName(BOX), TextField);
		for (name in [CHAT_BUTTON, LOG_BUTTON]) {
			var button = bar == null ? null : bar.getChildByName(name);
			if (button == null)
				continue;
			var place = button.getBounds(bar);
			var cover = new Sprite();
			cover.name = name;
			cover.graphics.beginFill(0, 0);
			cover.graphics.drawRect(place.x, place.y, place.width, place.height);
			cover.graphics.endFill();
			cover.buttonMode = true;
			// The game takes the keyboard anywhere on its bar for typing.
			cover.tabEnabled = false;
			bar.addChild(cover);
			covers.push(cover);
		}
		hideGameChat(isNew());
		ctx.log("game chat found" + (hudBox == null || hudLog == null || covers.length < 2 ? " (not all of it)" : ""));
	}

	/** The game's chat box this is, on the HUD or on the end screen, or null for any other thing. */
	static function gameBox(target:Dynamic):Null<TextField> {
		var field = Std.downcast(target, TextField);
		return field != null && field.name == BOX && field.parent != null && field.parent.name == BAR ? field : null;
	}

	/**
	 * One of the game's chat boxes got the keyboard, by a click or its SEND button. The box itself hears of it
	 * after this.
	 *
	 * New: the board opens instead, and the box never hears of it, so the game's log and typing bubble stay out.
	 *
	 * Original: your unsent text comes back into it a moment later, once the game has emptied it, and only into
	 * an empty box, so nothing typed since is written over. Told to the box as typing, so the game treats it as
	 * yours.
	 */
	function onBoxIn(event:FocusEvent):Void {
		var field = gameBox(event.target);
		if (field == null) {
			quietBar(event);
			return;
		}
		if (isNew()) {
			event.stopImmediatePropagation();
			Timer.delay(function() if (board != null) board.focus(), 0);
			return;
		}
		if (kept == null)
			return;
		Timer.delay(function() {
			if (kept == null || field.stage == null || field.stage.focus != field || field.text != "")
				return;
			field.text = kept;
			field.setSelection(kept.length, kept.length);
			field.dispatchEvent(new Event(Event.CHANGE, true));
			ctx.log("typed text put back (" + kept.length + " chars)");
		}, 50);
	}

	/** It let the keyboard go. New: that is the board taking it. Original: what is in it is saved. */
	function onBoxOut(event:FocusEvent):Void {
		if (gameBox(event.target) == null)
			quietBar(event);
		else if (isNew())
			event.stopImmediatePropagation();
		else
			saveDraft();
	}

	/** New: a pressed button of the game's bar has the keyboard too, and the game would show you typing. */
	function quietBar(event:FocusEvent):Void {
		var node = Std.downcast(event.target, DisplayObject);
		if (isNew() && node != null && node.parent != null && node.parent.name == BAR)
			event.stopImmediatePropagation();
	}

	/** Original chat: you typed in one of the game's chat boxes; followed letter by letter until sent. */
	function onTyped(event:Event):Void {
		var field = isNew() ? null : gameBox(event.target);
		if (field != null)
			kept = field.text == "" ? null : field.text;
	}

	/** New chat: a press on the game's CHAT or LOG button, on the HUD or on the end screen, shows or hides it. CHAT opens it to write. */
	function onPress(event:MouseEvent):Void {
		if (board == null || !isNew())
			return;
		var node = Std.downcast(event.target, DisplayObject);
		while (node != null && node.name != LOG_BUTTON && node.name != CHAT_BUTTON)
			node = node.parent;
		if (node == null || node.parent == null || node.parent.name != BAR)
			return;
		event.stopImmediatePropagation();
		if (node.name == LOG_BUTTON)
			board.toggle();
		else // Once the press is over, or it would take the keyboard from the box again.
			Timer.delay(function() if (board != null) board.toggleToWrite(), 0);
	}

	/**
	 * New chat: the game's log is moved far off the screen. Its bar stays, as the way into the new chat; text
	 * left in its box goes, since the board has it, and SEND would send it.
	 */
	function hideGameChat(hide:Bool):Void {
		if (hudLog != null)
			hudLog.x = hide ? AWAY : hudLogX;
		for (cover in covers)
			cover.visible = hide;
	}

	/** Leaving a floor or town: let go of the game's chat (it is destroyed) and of this floor's heroes. */
	function leave():Void {
		saveDraft();
		if (kept != null)
			ctx.log("kept typed text (" + kept.length + " chars)");
		hideGameChat(false);
		forget();
		for (id in [for (k in typingEvents.keys()) k])
			stopTyping(id, null);
		heroes = new Map();
		if (board != null) {
			board.setPlayers([]);
			board.clearTyping();
		}
	}

	function forget():Void {
		for (cover in covers)
			if (cover.parent != null)
				cover.parent.removeChild(cover);
		covers = [];
		hudBox = null;
		hudLog = null;
		hudChat = null;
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
		// The HUD made a new chat meanwhile (another HUD style picked).
		if (hudChat == null || hudChat.stage == null)
			find();
		if (log.chatLogType != "CHAT") {
			// News of someone the game does not know: its label's sample text stands where the name should be.
			if (!~/^\s*TEXT\s+TEXT\s/.match(log.chat))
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

	/** The new chat's box got or lost the keyboard. */
	function showSelfTyping(value:Bool):Void {
		if (!value)
			saveDraft();
		selfTyping = value;
		tellTyping();
	}

	/**
	 * You typing in the new chat: your allies see the game's typing bubble over your hero, as with its own
	 * box (the same news, sent only when it changes). Told by your player and not by your hero, who goes
	 * before the end screen does: the bubble there would stay after you stopped.
	 */
	function tellTyping():Void {
		if (selfTyping == toldTyping || game == null || me == 0)
			return;
		var player = Std.downcast(game.gameObjectManager.getReferenceFromId(me), PlayerGameObjectOwner);
		if (player == null)
			return;
		player.sendPlayerIsTyping(selfTyping);
		toldTyping = selfTyping;
	}

	/** Your hero of this floor is new, with no bubble: it gets one when you are typing, and an old one ends. */
	function heroIsNew(hero:Hero):Void {
		var body = bodyOf(hero);
		if (body == null)
			return;
		me = body.playerID;
		if (selfTyping)
			toldTyping = false;
		tellTyping();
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
