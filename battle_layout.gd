class_name BattleLayout
extends RefCounted

# Board, panel and menu geometry shared by input handling and drawing.
# Keep BOARD_ORIGIN/CELL_SIZE in sync with the UI.
# On-screen cell size used for input and layout.
const CELL_SIZE := 34
# Board drawing code is written for 56px cells and scaled down by BOARD_SCALE.
const DRAW_CELL := 56
const BOARD_SCALE := float(CELL_SIZE) / DRAW_CELL
const BOARD_ORIGIN := Vector2(20, 30)
# The control panel is laid out in 564-based coordinates and shifted right of the board.
const PANEL_OFFSET := Vector2(506, 90)
const MENU_WIDTH := 132
const MENU_ITEM_HEIGHT := 30
const MENU_RIGHT_LIMIT := 1060.0
const BATTLE_LOG_VISIBLE_LINES := 5
const BATTLE_LOG_LINE_HEIGHT := 22
const BATTLE_LOG_RECT := Rect2(576, 550, 560, 118)
