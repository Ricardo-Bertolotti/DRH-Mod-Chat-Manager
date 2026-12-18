package mods.chat_manager;

/** Who wrote a line, read when it arrived. No tag: a player not on this floor (name only). */
class Speaker {
	public var name:String;
	public var skin:Int = 0;
	public var url:Null<String>;
	public var tag:Null<String>;

	public function new(name:String) {
		this.name = name == null ? "" : name;
	}
}
