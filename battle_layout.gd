class_name BattleLayout
extends RefCounted

# Board, panel and menu geometry shared by input handling and drawing.
# The 300 m battlefield is drawn at PX_PER_METRE pixels per metre, starting at BOARD_ORIGIN.
const PX_PER_METRE := 3.4
const BOARD_PX := 1020.0
const BOARD_ORIGIN := Vector2(20, 30)
# The control panel is laid out in 564-based coordinates and shifted right of the board.
const PANEL_OFFSET := Vector2(506, 90)
const MENU_WIDTH := 132
const MENU_ITEM_HEIGHT := 30
const MENU_RIGHT_LIMIT := 1060.0
const BATTLE_LOG_VISIBLE_LINES := 5
const BATTLE_LOG_LINE_HEIGHT := 22
const BATTLE_LOG_RECT := Rect2(576, 550, 560, 118)


static func to_screen(point: Vector2) -> Vector2:
	return BOARD_ORIGIN + point * PX_PER_METRE


static func to_world(screen: Vector2) -> Vector2:
	return (screen - BOARD_ORIGIN) / PX_PER_METRE


static func metres_to_px(metres: float) -> float:
	return metres * PX_PER_METRE


static func board_rect() -> Rect2:
	return Rect2(BOARD_ORIGIN, Vector2(BOARD_PX, BOARD_PX))
