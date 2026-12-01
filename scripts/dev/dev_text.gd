extends CanvasLayer
## A box of text to type in, copy from or paste into, for the dev page. In a browser it's a
## real text box in the page, so a phone's own keyboard, selecting and pasting all work. On a
## PC it's one of Godot's. Text only ever goes in and out as text: nothing in it is run.

## Only this fixed text is run as a script. The words shown are passed to it as values.
const SCRIPT := """
window.fishDevText = function (title, text, many, number, ok, done) {
	var old = document.getElementById('fish-dev-text');
	if (old) old.remove();
	var back = document.createElement('div');
	back.id = 'fish-dev-text';
	back.style.cssText = 'position:fixed;inset:0;z-index:1000;background:rgba(4,20,32,.75);display:flex;align-items:flex-start;justify-content:center;padding:12px;box-sizing:border-box;font:16px sans-serif';
	var card = document.createElement('div');
	card.style.cssText = 'background:#12364d;color:#fff;border-radius:10px;padding:12px;width:100%;max-width:560px;max-height:100%;overflow:auto;box-sizing:border-box';
	var head = document.createElement('div');
	head.textContent = title;
	head.style.cssText = 'margin-bottom:8px;white-space:pre-wrap';
	var box = document.createElement(many ? 'textarea' : 'input');
	box.value = text;
	if (many) box.rows = 9;
	if (number) box.inputMode = 'decimal';
	box.autocapitalize = 'off';
	box.spellcheck = false;
	box.style.cssText = 'width:100%;box-sizing:border-box;font:16px monospace;padding:8px;border-radius:6px;border:0;user-select:text;-webkit-user-select:text';
	var row = document.createElement('div');
	row.style.cssText = 'display:flex;gap:8px;margin-top:10px;flex-wrap:wrap';
	var add = function (label, act) {
		var b = document.createElement('button');
		b.textContent = label;
		b.style.cssText = 'font:16px sans-serif;padding:12px 16px;border:0;border-radius:8px;background:#f2a53a;color:#10202c;min-height:44px';
		b.onclick = act;
		row.appendChild(b);
		return b;
	};
	var end = function (value) { back.remove(); var c = document.getElementById('canvas'); if (c) c.focus(); done(value); };
	if (ok) add(ok, function () { end(box.value); });
	if (many) {
		var copy = add('Copy', function () {
			var tell = function (good) { copy.textContent = good ? 'Copied' : 'Couldn\\'t copy: select the text above'; };
			box.focus(); box.select();
			var byHand = function () { try { tell(document.execCommand('copy')); } catch (e) { tell(false); } };
			if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(box.value).then(function () { tell(true); }, byHand);
			else byHand();
		});
	}
	add(ok ? 'Cancel' : 'Close', function () { end(null); });
	if (!many) box.onkeydown = function (e) { if (e.key === 'Enter') end(box.value); };
	card.append(head, box, row);
	back.appendChild(card);
	document.body.appendChild(back);
	box.focus();
	if (!many) box.select();
};
"""

var _done := Callable()
var _callback: JavaScriptObject
var _card: Control


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_feature("web"):
		JavaScriptBridge.eval(SCRIPT, true)
		_callback = JavaScriptBridge.create_callback(_finished)


func is_open() -> bool:
	return _done.is_valid()


## `ok` is the word on the main button ("" for a box only to copy from). `done` gets the
## text, and isn't called if the box is closed or cancelled.
func ask(title: String, text: String, ok: String, done: Callable, many := false, number := false) -> void:
	_done = done
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").fishDevText(title, text, many, number, ok, _callback)
		return
	_build(title, text, ok, many)


func _finished(args: Array) -> void:
	var done := _done
	_done = Callable()
	if _card != null:
		_card.queue_free()
		_card = null
	if args.size() > 0 and args[0] != null and done.is_valid():
		done.call(str(args[0]))


func _build(title: String, text: String, ok: String, many: bool) -> void:
	if _card != null:
		_card.queue_free()
	_card = ColorRect.new()
	_card.color = Color(0.02, 0.08, 0.13, 0.8)
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_card)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 24)
	column.add_theme_constant_override(&"separation", 12)
	_card.add_child(column)
	var head := Label.new()
	head.text = title
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_theme_font_size_override(&"font_size", 24)
	column.add_child(head)
	var box: Control = TextEdit.new() if many else LineEdit.new()
	box.set(&"text", text)
	box.add_theme_font_size_override(&"font_size", 22)
	box.custom_minimum_size = Vector2(0, 380 if many else 60)
	column.add_child(box)
	var row := HBoxContainer.new()
	column.add_child(row)
	if ok != "":
		_button(row, ok, func() -> void: _finished([box.get(&"text")]))
	if many:
		_button(row, "Copy", func() -> void: DisplayServer.clipboard_set(str(box.get(&"text"))))
	_button(row, "Cancel" if ok != "" else "Close", func() -> void: _finished([]))
	if not many:
		(box as LineEdit).text_submitted.connect(func(_t: String) -> void: _finished([box.get(&"text")]))
	box.grab_focus()
	box.call(&"select_all")


func _button(row: Control, label: String, act: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(140, 64)
	button.add_theme_font_size_override(&"font_size", 24)
	button.pressed.connect(act)
	row.add_child(button)
