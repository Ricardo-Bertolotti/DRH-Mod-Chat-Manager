package mods.chat_manager;

import facade.DBFacade;
import haxe.Timer;
import mods.api.Context;
import openfl.display.Sprite;
import openfl.events.MouseEvent;

/**
 * New messages while the chat is hidden: up to 3 toasts, each gone after a few seconds, where the chat is or
 * where the player moved them ("Move toasts"), with their own transparency and size.
 */
class Toasts extends Sprite {
	static inline final MAX = 3;
	static inline final SHOWN_MS = 5000;

	/** Where they were moved to; null: where the chat is. Saved by the board. */
	public var movedX:Null<Float>;
	public var movedY:Null<Float>;

	var ctx:Context;
	var game:DBFacade;
	var moved:Void->Void;
	var timers:Array<Timer> = [];
	var moving:Bool = false;
	var zoom:Float = 1;
	var anchorX:Float = 0;
	var anchorY:Float = 0;
	var dragX:Float = 0;
	var dragY:Float = 0;

	/** `moved`: called when the player drops them somewhere new. */
	public function new(ctx:Context, game:DBFacade, moved:Void->Void) {
		super();
		this.ctx = ctx;
		this.game = game;
		this.moved = moved;
		mouseEnabled = mouseChildren = false;
		addEventListener(MouseEvent.MOUSE_DOWN, grab);
	}

	public function show(who:Speaker, message:String):Void {
		if (moving)
			return;
		var t = new ChatToast(game, who, message);
		addChild(t);
		while (numChildren > MAX)
			dropOldest();
		stack();
		var timer:Timer = null;
		timer = Timer.delay(function() {
			timers.remove(timer);
			t.destroy();
			stack();
		}, SHOWN_MS);
		timers.push(timer);
	}

	/** Where the chat is, for toasts never moved. */
	public function follow(x:Float, y:Float):Void {
		anchorX = x;
		anchorY = y;
		stack();
	}

	public function setFade(alpha:Float):Void {
		this.alpha = alpha;
	}

	public function setZoom(value:Float):Void {
		zoom = value;
		stack();
	}

	/** "Move toasts" on: a sample toast to drag; off: locked where it was left. */
	public function setMoving(value:Bool):Void {
		moving = value;
		clear();
		mouseEnabled = moving;
		buttonMode = moving;
		graphics.clear();
		if (moving) {
			var sample = new ChatToast(game, new Speaker("Toast position"), "Drag me, then untick Move toasts");
			addChild(sample);
			// The toast itself ignores the mouse: this area under it is what is dragged.
			graphics.beginFill(0xFFFFFF, 0.001);
			graphics.drawRect(0, 0, sample.width, sample.height);
			graphics.endFill();
		}
		stack();
	}

	/** The chat opened: its toasts go (the sample stays while moving them). */
	public function clearShown():Void {
		if (!moving)
			clear();
	}

	public function destroy():Void {
		for (t in timers)
			t.stop();
		timers = [];
		clear();
		if (parent != null)
			parent.removeChild(this);
	}

	/** Newest at the bottom. */
	function stack():Void {
		x = movedX == null ? anchorX : movedX;
		y = movedY == null ? anchorY : movedY;
		scaleX = scaleY = zoom;
		var at = 0.;
		for (i in 0...numChildren) {
			var t = getChildAt(i);
			t.y = at;
			at += t.height + 6;
		}
	}

	function clear():Void {
		while (numChildren > 0)
			dropOldest();
	}

	/** (The game's mod compiler refuses the `(cast x : T)` form.) */
	function dropOldest():Void {
		var oldest = Std.downcast(getChildAt(0), ChatToast);
		if (oldest != null)
			oldest.destroy();
		else
			removeChildAt(0);
	}

	function grab(e:MouseEvent):Void {
		e.stopPropagation();
		if (!moving || stage == null)
			return;
		// In the overlay's own space (DRH scales it to 1920x1080), not window pixels.
		dragX = x - parent.mouseX;
		dragY = y - parent.mouseY;
		stage.addEventListener(MouseEvent.MOUSE_MOVE, drag, true);
		stage.addEventListener(MouseEvent.MOUSE_UP, release, true);
	}

	function drag(e:MouseEvent):Void {
		// A drag is the mod's: the game does not see these moves (the hero would follow the mouse).
		e.stopImmediatePropagation();
		if (!e.buttonDown || stage == null) {
			release(e);
			return;
		}
		movedX = Math.max(0, Math.min(ctx.viewWidth - 100, parent.mouseX + dragX));
		movedY = Math.max(0, Math.min(ctx.viewHeight - 40, parent.mouseY + dragY));
		stack();
	}

	function release(e:MouseEvent):Void {
		e.stopImmediatePropagation();
		if (stage != null) {
			stage.removeEventListener(MouseEvent.MOUSE_MOVE, drag, true);
			stage.removeEventListener(MouseEvent.MOUSE_UP, release, true);
		}
		moved();
	}
}
