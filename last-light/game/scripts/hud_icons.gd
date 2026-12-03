## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the HUD's icons.
## Drawn here as small SVGs (original, made for Last Light: no outside art),
## in one muted palette with a dark outline so they read over grass, snow,
## water and night. They are drawn into ONE texture (an atlas) once, the
## first time the HUD asks, so every icon on screen shares it: no files to
## download, and the HUD's icons batch into few draw calls.
extends RefCounted

const CELL := 64   # pixels per icon in the atlas (drawn down to about 22-28 on screen)
const COLS := 8

const INK := "#1b120a"
## name -> SVG body (inside a 64x64 viewBox).
const ICONS := {
	# --- vitals ---
	"health": '<path d="M32 55 C14 42 6 32 8 21 C10 11 22 8 32 19 C42 8 54 11 56 21 C58 32 50 42 32 55Z" fill="#b8322a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M17 20 C19 15 24 14 27 18" stroke="#e8857a" stroke-width="4" fill="none" stroke-linecap="round"/>',
	"stamina": '<path d="M22 8 L38 8 L36 36 L52 40 C56 41 57 46 54 49 L50 54 L14 54 L14 46 L20 42Z" fill="#8f6a3c" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M14 47 L52 47" stroke="#5b3f22" stroke-width="4"/><path d="M22 20 L36 20 M21 30 L36 30" stroke="#c49a5c" stroke-width="3"/>',
	"hunger": '<path d="M24 40 L46 18" stroke="#efe3c4" stroke-width="7" stroke-linecap="round"/><circle cx="48" cy="13" r="5" fill="#efe3c4" stroke="INK" stroke-width="3"/><circle cx="52" cy="19" r="5" fill="#efe3c4" stroke="INK" stroke-width="3"/><ellipse cx="22" cy="42" rx="16" ry="13" transform="rotate(-45 22 42)" fill="#a0522d" stroke="INK" stroke-width="4"/><ellipse cx="18" cy="38" rx="6" ry="4" transform="rotate(-45 18 38)" fill="#c97a4a"/>',
	"warmth": '<path d="M32 6 C40 18 50 24 50 38 C50 50 42 58 32 58 C22 58 14 50 14 38 C14 28 22 24 24 14 C28 20 30 24 32 6Z" fill="#d9682a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M32 30 C36 36 40 40 40 46 C40 52 36 55 32 55 C28 55 24 52 24 46 C24 41 28 38 32 30Z" fill="#f4c04a"/>',
	"sanity": '<path d="M38 8 C24 10 14 20 14 34 C14 48 26 58 40 56 C30 52 24 44 24 33 C24 22 30 13 38 8Z" fill="#e8dca0" stroke="INK" stroke-width="4" stroke-linejoin="round"/><circle cx="46" cy="20" r="2.5" fill="#e8dca0"/><circle cx="50" cy="36" r="2" fill="#e8dca0"/><circle cx="42" cy="46" r="1.8" fill="#e8dca0"/>',
	# --- resources ---
	"wood": '<rect x="6" y="20" width="44" height="24" rx="4" fill="#8a5a2b" stroke="INK" stroke-width="4"/><ellipse cx="50" cy="32" rx="9" ry="12" fill="#d9b27a" stroke="INK" stroke-width="4"/><ellipse cx="50" cy="32" rx="4" ry="6" fill="none" stroke="#a87b45" stroke-width="2.5"/><path d="M12 28 L36 28 M14 37 L40 37" stroke="#6b4320" stroke-width="3"/>',
	"stone": '<path d="M8 46 L14 24 L30 12 L48 18 L58 36 L50 52 L22 54Z" fill="#8d8d88" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M18 28 L30 20 L42 24" stroke="#c4c4bd" stroke-width="3" fill="none"/><path d="M30 34 L40 46" stroke="#5f5f5a" stroke-width="3"/>',
	"berries": '<path d="M30 10 C34 16 38 18 46 16" stroke="#4d6b2e" stroke-width="4" fill="none" stroke-linecap="round"/><path d="M34 12 C38 6 46 6 50 10 C44 12 40 12 34 12Z" fill="#6a8f3a" stroke="INK" stroke-width="3"/><circle cx="24" cy="38" r="11" fill="#7a2a5a" stroke="INK" stroke-width="4"/><circle cx="42" cy="34" r="11" fill="#8e3468" stroke="INK" stroke-width="4"/><circle cx="34" cy="50" r="10" fill="#6c2450" stroke="INK" stroke-width="4"/><circle cx="21" cy="35" r="3" fill="#c879a8"/><circle cx="39" cy="31" r="3" fill="#d28ab4"/>',
	"raw_meat": '<path d="M10 34 C10 18 28 10 42 14 C56 18 58 36 50 46 C42 56 20 56 14 48 C11 44 10 40 10 34Z" fill="#c4423a" stroke="INK" stroke-width="4"/><path d="M20 30 C26 24 36 24 44 30" stroke="#f0b7a8" stroke-width="4" fill="none" stroke-linecap="round"/><circle cx="38" cy="40" r="5" fill="#f3e4d0" stroke="INK" stroke-width="2.5"/>',
	"cooked_meat": '<path d="M24 40 L46 18" stroke="#efe3c4" stroke-width="7" stroke-linecap="round"/><circle cx="48" cy="13" r="5" fill="#efe3c4" stroke="INK" stroke-width="3"/><circle cx="52" cy="19" r="5" fill="#efe3c4" stroke="INK" stroke-width="3"/><ellipse cx="22" cy="42" rx="16" ry="13" transform="rotate(-45 22 42)" fill="#7a4a24" stroke="INK" stroke-width="4"/><path d="M12 44 L22 34 M18 50 L30 38" stroke="#5a3418" stroke-width="3"/>',
	"smoked_meat": '<path d="M10 14 L24 10 L28 54 L14 56Z" fill="#6b3a22" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M30 12 L44 10 L46 52 L32 54Z" fill="#7d4528" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M48 16 L56 16 L56 48 L48 50Z" fill="#6b3a22" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M14 24 L24 22 M34 22 L44 21" stroke="#b07a4e" stroke-width="3"/>',
	"bread": '<path d="M6 40 C6 24 20 16 32 16 C44 16 58 24 58 40 L58 46 L6 46Z" fill="#c98f45" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M20 26 L24 36 M32 22 L32 34 M44 26 L40 36" stroke="#f2d29a" stroke-width="4" stroke-linecap="round"/>',
	"wheat": '<path d="M32 58 L32 16" stroke="#b08a3a" stroke-width="4"/><path d="M32 18 C24 14 22 8 24 4 C30 6 32 12 32 18Z M32 18 C40 14 42 8 40 4 C34 6 32 12 32 18Z M32 30 C24 26 20 20 22 15 C28 18 32 24 32 30Z M32 30 C40 26 44 20 42 15 C36 18 32 24 32 30Z M32 42 C24 38 20 32 22 27 C28 30 32 36 32 42Z M32 42 C40 38 44 32 42 27 C36 30 32 36 32 42Z" fill="#e2b552" stroke="INK" stroke-width="2.5"/>',
	"ore": '<path d="M8 46 L14 22 L32 12 L50 20 L58 40 L46 54 L20 54Z" fill="#6f625a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><circle cx="26" cy="30" r="4" fill="#c27a4a"/><circle cx="40" cy="38" r="5" fill="#b86e3e"/><circle cx="30" cy="44" r="3" fill="#d08a58"/>',
	"iron": '<path d="M6 44 L16 22 L58 22 L48 44Z" fill="#9aa1a8" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M16 22 L58 22 L56 28 L18 28Z" fill="#c9ced3"/><path d="M6 44 L48 44 L48 50 L6 50Z" fill="#6c737a" stroke="INK" stroke-width="4" stroke-linejoin="round"/>',
	"steel": '<path d="M6 44 L16 22 L58 22 L48 44Z" fill="#8fa6bd" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M16 22 L58 22 L56 28 L18 28Z" fill="#d4e2ef"/><path d="M6 44 L48 44 L48 50 L6 50Z" fill="#5f7590" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M26 34 L38 34" stroke="#e9f1f8" stroke-width="3"/>',
	"hide": '<path d="M14 12 L26 18 L38 18 L50 12 L48 26 L56 34 L48 40 L50 54 L36 48 L28 48 L14 54 L16 40 L8 34 L16 26Z" fill="#a0784c" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M24 28 C30 32 34 32 40 28 M26 40 C30 42 34 42 38 40" stroke="#6f4f2e" stroke-width="3" fill="none"/>',
	"salve": '<rect x="14" y="24" width="36" height="32" rx="8" fill="#5f8a6a" stroke="INK" stroke-width="4"/><rect x="18" y="12" width="28" height="12" rx="3" fill="#8a6a42" stroke="INK" stroke-width="4"/><path d="M32 32 L32 48 M24 40 L40 40" stroke="#e8f2e0" stroke-width="5" stroke-linecap="round"/>',
	"gold": '<ellipse cx="26" cy="44" rx="18" ry="8" fill="#b8862a" stroke="INK" stroke-width="4"/><ellipse cx="26" cy="38" rx="18" ry="8" fill="#e2b13c" stroke="INK" stroke-width="4"/><ellipse cx="40" cy="26" rx="16" ry="7" fill="#b8862a" stroke="INK" stroke-width="4"/><ellipse cx="40" cy="20" rx="16" ry="7" fill="#f0c44c" stroke="INK" stroke-width="4"/><path d="M34 19 L46 19" stroke="#fff0b8" stroke-width="3"/>',
	# --- conditions ---
	"torch": '<path d="M28 30 L36 30 L34 58 L30 58Z" fill="#7a5230" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M32 4 C38 12 44 16 44 24 C44 30 38 34 32 34 C26 34 20 30 20 24 C20 18 26 14 32 4Z" fill="#e8742a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M32 16 C35 20 38 22 38 26 C38 29 35 31 32 31 C29 31 26 29 26 26 C26 23 29 21 32 16Z" fill="#f8cf55"/>',
	"lantern": '<path d="M24 8 L40 8" stroke="INK" stroke-width="4" stroke-linecap="round"/><path d="M32 8 L32 14" stroke="INK" stroke-width="4"/><path d="M18 18 L46 18 L42 54 L22 54Z" fill="#3a2c1c" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M23 23 L41 23 L38 49 L26 49Z" fill="#f3c55a"/><path d="M32 28 C35 33 36 36 36 39 C36 42 34 44 32 44 C30 44 28 42 28 39 C28 36 29 33 32 28Z" fill="#fff3c4"/>',
	"armour": '<path d="M32 6 L54 14 L52 34 C50 46 42 54 32 58 C22 54 14 46 12 34 L10 14Z" fill="#8e979e" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M32 12 L32 52" stroke="#c9cfd4" stroke-width="4"/><path d="M16 24 L48 24" stroke="#5d656c" stroke-width="3"/>',
	"fire": '<path d="M10 54 L54 54" stroke="#6b4320" stroke-width="6" stroke-linecap="round"/><path d="M16 50 L48 44 M16 44 L48 50" stroke="#8a5a2b" stroke-width="5" stroke-linecap="round"/><path d="M32 8 C40 18 46 22 46 32 C46 40 40 44 32 44 C24 44 18 40 18 32 C18 24 26 20 28 12 C30 18 32 20 32 8Z" fill="#e8742a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M32 24 C35 28 38 30 38 34 C38 38 35 40 32 40 C29 40 26 38 26 34 C26 31 29 29 32 24Z" fill="#f8cf55"/>',
	"winded": '<path d="M8 22 L38 22 C46 22 48 12 42 10 C38 9 36 12 37 15" stroke="INK" stroke-width="9" fill="none" stroke-linecap="round"/><path d="M8 34 L48 34 C56 34 58 44 52 47 C47 49 44 46 45 42" stroke="INK" stroke-width="9" fill="none" stroke-linecap="round"/><path d="M14 46 L32 46" stroke="INK" stroke-width="9" stroke-linecap="round"/><path d="M8 22 L38 22 C46 22 48 12 42 10 C38 9 36 12 37 15" stroke="#d8e4ea" stroke-width="5" fill="none" stroke-linecap="round"/><path d="M8 34 L48 34 C56 34 58 44 52 47 C47 49 44 46 45 42" stroke="#d8e4ea" stroke-width="5" fill="none" stroke-linecap="round"/><path d="M14 46 L32 46" stroke="#d8e4ea" stroke-width="5" stroke-linecap="round"/>',
	"starving": '<path d="M8 30 C8 46 18 54 32 54 C46 54 56 46 56 30Z" fill="#7a5a3a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M6 30 L58 30" stroke="INK" stroke-width="4" stroke-linecap="round"/><path d="M14 36 C20 46 44 46 50 36" stroke="#5a3f26" stroke-width="3" fill="none"/>',
	"freezing": '<path d="M32 6 L32 58 M10 19 L54 45 M10 45 L54 19" stroke="INK" stroke-width="9" stroke-linecap="round"/><path d="M26 10 L32 16 L38 10 M26 54 L32 48 L38 54" stroke="INK" stroke-width="8" fill="none" stroke-linecap="round"/><path d="M32 6 L32 58 M10 19 L54 45 M10 45 L54 19" stroke="#bfe3f5" stroke-width="5" stroke-linecap="round"/><path d="M26 10 L32 16 L38 10 M26 54 L32 48 L38 54" stroke="#bfe3f5" stroke-width="4" fill="none" stroke-linecap="round"/><circle cx="32" cy="32" r="5" fill="#e8f6fc" stroke="INK" stroke-width="2"/>',
	"madness": '<path d="M4 32 C14 16 50 16 60 32 C50 48 14 48 4 32Z" fill="#e8dcc0" stroke="INK" stroke-width="4" stroke-linejoin="round"/><circle cx="32" cy="32" r="11" fill="#5a2a6a" stroke="INK" stroke-width="3"/><path d="M32 32 C36 30 36 26 32 25 C27 24 24 29 26 34 C28 40 37 41 40 34" stroke="#d9b0f0" stroke-width="2.5" fill="none"/>',
	"recovering": '<path d="M28 54 C12 42 6 33 8 23 C10 14 20 11 28 20 C36 11 46 14 48 23" fill="#b8322a" stroke="INK" stroke-width="4" stroke-linejoin="round"/><circle cx="44" cy="42" r="13" fill="#4e8a4a" stroke="INK" stroke-width="4"/><path d="M44 35 L44 49 M37 42 L51 42" stroke="#eaf6dc" stroke-width="4" stroke-linecap="round"/>',
	"riding": '<path d="M14 54 L14 30 C14 14 50 14 50 30 L50 54" stroke="#9aa1a8" stroke-width="9" fill="none" stroke-linecap="round"/><path d="M14 54 L14 30 C14 14 50 14 50 30 L50 54" stroke="INK" stroke-width="2" fill="none"/><circle cx="14" cy="38" r="2.5" fill="INK"/><circle cx="50" cy="38" r="2.5" fill="INK"/><circle cx="20" cy="22" r="2.5" fill="INK"/><circle cx="44" cy="22" r="2.5" fill="INK"/>',
	"afloat": '<path d="M6 36 L58 36 L50 50 L14 50Z" fill="#8a5a2b" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M30 8 L30 36" stroke="#5b3f22" stroke-width="4"/><path d="M32 10 L50 32 L32 32Z" fill="#efe3c4" stroke="INK" stroke-width="3" stroke-linejoin="round"/><path d="M4 56 C12 52 18 60 26 56 C34 52 40 60 48 56 C54 53 58 56 60 56" stroke="#6fa8c9" stroke-width="3" fill="none"/>',
	# --- Phase 8B: what you hold and wear ---
	"hands": '<path d="M18 30 L18 16 C18 12 24 12 24 16 L24 28 L24 12 C24 8 30 8 30 12 L30 28 L30 10 C30 6 36 6 36 10 L36 28 L36 14 C36 10 42 10 42 14 L42 36 C42 48 36 56 28 56 C20 56 14 50 12 44 L8 34 C6 30 12 26 16 32 L18 36Z" fill="#d9b48a" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/>',
	"spear": '<path d="M10 54 L44 20" stroke="INK" stroke-width="8" stroke-linecap="round"/><path d="M10 54 L44 20" stroke="#a07548" stroke-width="4.5" stroke-linecap="round"/><path d="M40 16 L56 8 L48 24Z" fill="#b8bec6" stroke="INK" stroke-width="3" stroke-linejoin="round"/><path d="M38 22 L44 26" stroke="INK" stroke-width="4"/>',
	"sword": '<path d="M46 8 L56 8 L56 18 L26 48 L16 38Z" fill="#c9cfd6" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/><path d="M50 12 L24 40" stroke="#eef2f6" stroke-width="2.5"/><path d="M12 34 L30 52" stroke="INK" stroke-width="8" stroke-linecap="round"/><path d="M12 34 L30 52" stroke="#b08a3a" stroke-width="4.5" stroke-linecap="round"/><path d="M20 44 L10 54" stroke="INK" stroke-width="7" stroke-linecap="round"/><path d="M20 44 L10 54" stroke="#5a3d22" stroke-width="4" stroke-linecap="round"/><circle cx="9" cy="55" r="4" fill="#b08a3a" stroke="INK" stroke-width="2.5"/>',
	"axe": '<path d="M16 56 L40 14" stroke="INK" stroke-width="8" stroke-linecap="round"/><path d="M16 56 L40 14" stroke="#a07548" stroke-width="4.5" stroke-linecap="round"/><path d="M34 12 C42 4 56 8 58 18 C58 26 50 30 44 28 L36 22Z" fill="#aab0b8" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/><path d="M48 12 C54 14 56 20 54 24" stroke="#e2e6ea" stroke-width="2.5" fill="none"/>',
	"pickaxe": '<path d="M18 56 L38 20" stroke="INK" stroke-width="8" stroke-linecap="round"/><path d="M18 56 L38 20" stroke="#a07548" stroke-width="4.5" stroke-linecap="round"/><path d="M10 20 C20 8 46 6 58 16 C46 14 34 16 26 22Z" fill="#9aa1a8" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/>',
	"cuirass": '<path d="M18 8 L26 12 C30 14 34 14 38 12 L46 8 L56 16 L50 26 L50 52 C44 57 20 57 14 52 L14 26 L8 16Z" fill="#8e979e" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/><path d="M32 16 L32 54" stroke="#5d656c" stroke-width="3"/><path d="M18 30 C26 34 38 34 46 30 M18 42 C26 46 38 46 46 42" stroke="#c9cfd4" stroke-width="2.5" fill="none"/>',
	"saddlebag": '<path d="M8 22 L56 22 L54 54 L10 54Z" fill="#7a5230" stroke="INK" stroke-width="3.5" stroke-linejoin="round"/><path d="M8 22 L56 22 L54 34 L10 34Z" fill="#956a3e" stroke="INK" stroke-width="3" stroke-linejoin="round"/><rect x="28" y="30" width="8" height="10" rx="2" fill="#d9b04c" stroke="INK" stroke-width="2"/><path d="M20 22 C20 10 44 10 44 22" stroke="#5a3d22" stroke-width="4" fill="none"/>',
	# --- the panel's own parts (drawn as icons so they batch with them) ---
	"coin": '<circle cx="32" cy="32" r="29" fill="#0f0c0a" fill-opacity="0.95" stroke="#76582f" stroke-width="3"/>',
	"rivet": '<circle cx="32" cy="32" r="24" fill="#33291e"/><circle cx="28" cy="28" r="15" fill="#9e8050"/>',
	"backpack": '<path d="M16 22 C16 14 48 14 48 22 L50 56 L14 56Z" fill="#8a3a30" stroke="INK" stroke-width="4" stroke-linejoin="round"/><path d="M24 22 C24 10 40 10 40 22" stroke="#5a2420" stroke-width="4" fill="none"/><rect x="20" y="34" width="24" height="14" rx="3" fill="#b04a3e" stroke="INK" stroke-width="3"/><path d="M14 28 L50 28" stroke="#5a2420" stroke-width="3"/>',
}

static var _atlas: ImageTexture
static var _rects := {}


## The shared icon texture (drawn the first time it is asked for).
static func atlas() -> ImageTexture:
	if _atlas == null:
		var names := ICONS.keys()
		var rows := int(ceil(names.size() / float(COLS)))
		var img := Image.create(COLS * CELL, rows * CELL, false, Image.FORMAT_RGBA8)
		for i in names.size():
			var svg := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">%s</svg>' % String(ICONS[names[i]]).replace("INK", INK)
			var icon := Image.new()
			if icon.load_svg_from_string(svg, CELL / 64.0) != OK:
				continue
			icon.convert(Image.FORMAT_RGBA8)
			var at := Vector2i((i % COLS) * CELL, (i / COLS) * CELL)
			img.blit_rect(icon, Rect2i(Vector2i.ZERO, icon.get_size()), at)
			_rects[names[i]] = Rect2(at, Vector2(CELL, CELL))
		img.generate_mipmaps()
		_atlas = ImageTexture.create_from_image(img)
	return _atlas


## Where an icon is in the atlas (an empty rect if there is no such icon).
static func rect(name: String) -> Rect2:
	atlas()
	return _rects.get(name, Rect2())


## Draws an icon into a control (the control's own _draw()).
static func draw(ci: CanvasItem, name: String, at: Rect2, modulate := Color.WHITE) -> void:
	var r := rect(name)
	if r.size.x > 0.0:
		ci.draw_texture_rect_region(atlas(), at, r, modulate)
