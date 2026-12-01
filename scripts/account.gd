extends Node
## Asks the arcade page round the game for the signed-in player's name: only the name, and
## never a session or token. It's for show, not proof of who anyone is. The page sends it
## again if someone signs in or out. With no page, no reply or nobody signed in, it's Guest.
##
##   game to page   {type: "PLAYER_NAME_PLEASE"}   says nothing about the player
##   page to game   {type: "PLAYER_NAME", name: "..." or null}   only from PAGES, the frame's parent

## The site's own addresses. Nobody else's page can set a name.
const PAGES := ["https://scareathon.rip", "https://www.scareathon.rip", "https://waysidestation.com", "https://www.waysidestation.com"]
## It asks this many times, this far apart (seconds), or until there's a reply.
const ASKS := 8
const ASK_EVERY := 2.5

## Only this fixed text is run. The name arrives as a value, and is never run.
const LISTEN := """
window.fishAccount = function (pages, got) {
	if (window.parent === window) return false;
	var list = pages.split(' ');
	window.addEventListener('message', function (e) {
		if (e.source !== window.parent || list.indexOf(e.origin) < 0) return;
		var d = e.data;
		if (!d || typeof d !== 'object' || d.type !== 'PLAYER_NAME') return;
		if (d.name !== null && typeof d.name !== 'string') return;
		got(d.name === null ? '' : d.name.slice(0, 200));
	});
	return true;
};
"""

var main: Node

var _got: JavaScriptObject
var _left := 0
var _wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if not OS.has_feature("web") or main.dev != null:
		return
	JavaScriptBridge.eval(LISTEN, true)
	_got = JavaScriptBridge.create_callback(_on_name)
	if JavaScriptBridge.get_interface("window").fishAccount(" ".join(PAGES), _got):
		_left = ASKS
		set_process(true)


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	if _left <= 0:
		set_process(false)
		return
	_left -= 1
	_wait = ASK_EVERY
	JavaScriptBridge.eval("window.parent.postMessage({type: 'PLAYER_NAME_PLEASE'}, '*')", true)


func _on_name(args: Array) -> void:
	set_process(false)
	if args.size() > 0 and args[0] is String:
		main.set_account_name(args[0])
