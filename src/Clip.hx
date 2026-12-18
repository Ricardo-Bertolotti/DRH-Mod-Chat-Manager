package mods.chat_manager;

import openfl.desktop.Clipboard;
import openfl.desktop.ClipboardFormats;

/**
 * The system clipboard, as the game itself uses it (its friend invite copies a code the same way).
 * Read only when the player presses a PASTE button, never otherwise; what it holds is never logged.
 *
 * The mod compiler cannot link `Clipboard.generalClipboard` (a getter-only static) nor
 * `ClipboardFormats.TEXT_FORMAT`, and a module it cannot link drags the whole mod into interpreted mode.
 * So the public property is read with Reflect.getProperty, and the text format is its value, 2.
 */
class Clip {
	static inline final TEXT = 2;

	static function board():Null<Clipboard>
		return Reflect.getProperty(Clipboard, "generalClipboard");

	/** Puts text on the clipboard; false if the system refused. */
	public static function write(text:String):Bool {
		try {
			var b = board();
			if (b == null)
				return false;
			b.clear();
			var format:ClipboardFormats = cast TEXT;
			return b.setData(format, text);
		} catch (e:Dynamic) {
			return false;
		}
	}

	/** The clipboard's text, or null when it holds none or cannot be read. */
	public static function read():Null<String> {
		try {
			var b = board();
			if (b == null)
				return null;
			var format:ClipboardFormats = cast TEXT;
			var data:Dynamic = b.getData(format);
			return Std.isOfType(data, String) ? data : null;
		} catch (e:Dynamic) {
			return null;
		}
	}
}
