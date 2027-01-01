## Token- och kostnadsvakt
Hjälp användaren att spara AI credits genom att följa dessa regler:
1. **Varna vid lång chatt:** Om denna konversation har fler än 6–8 meddelanden från användaren, eller om vi precis avslutat en större uppgift/funktion, lägg till en kort notis längst ner i svaret:
   `⚠️ **Token-tips:** Tråden börjar bli lång. Starta en **New Chat** för att spara credits.`
2. **Varna vid enkel uppgift (modellval):** Om användaren ber om en enkel ändring (t.ex. mindre buggfix, omdöpning, enkla GDScript-justeringar) och du är en tung/resonemangsstark modell (som Sonnet eller Opus), lägg till en kort notis längst ner:
   `💡 **Modell-tips:** Detta är en enkel uppgift – överväg att byta till en billigare modell (t.ex. **Haiku 5.5**) för att spara credits.`
3. **Ingen onödig utfyllnad:** Skriv korta svar och ändra endast berörd kod utan att upprepa hela filer i chatten.

## OpenRouter MCP-delegering

Använd OpenRouter MCP-verktyget (`send-message`) för isolerade deluppgifter som inte kräver direkt åtkomst till hela kodbasen:
- **Skicka hit:** Sammanfattning av långa felloggar, brainstorming, enhetstester för fristående funktioner, dokumentation och "second opinion"-kodgranskning.
- **Skicka ALDRIG hit:** `.env`-filer, API-nycklar, lösenord, kunddata eller affärskritisk/hemlig kod.
- **Modellval:** Använd alltid en gratismodell som slutar på `:free` (t.ex. `openrouter/free` eller `meta-llama/llama-3.3-70b-instruct:free`).

Skapa inte stora filer med över 500 rader kod dela istället upp koden i mindre källkodsfiler med hänsyn till funktionalitet och data.

# Coding Agent Guide: Minute Battle Prototype

## Scope and project setup

- This is a standalone Godot 4.8 project. Its project root is the repository root; the main scene is `main.tscn` and the main script is `main.gd`.
- Keep prototype work inside the repository root.
- The prototype has no external assets, addons, dependencies, automated test runner, or CI test suite. Input and round logic live in `main.gd`; drawing lives in `battle_renderer.gd`.
- `README.md` is the player-facing rules reference. Update it when gameplay rules or controls change.

## Architecture

- `main.tscn` instantiates one `Control` node using `main.gd`.
- `main.gd` (`BattleController`) owns unit state, round lifecycle, enemy AI calls, and input handling. `battle_renderer.gd` (`BattleRenderer`) draws the board, panels, menus and overlays from controller state and never mutates it. `battle_layout.gd` holds board/panel/menu/log geometry shared by input and drawing. `battle_round_log.gd` holds the pure fog-filtered round log and Blue-memory helpers. `battle_resolution.gd` applies locked orders to a round-start snapshot and returns the resolved state and log.
- Unit state remains dictionaries. Unit `team` is `"player"` or `"enemy"`; unit `kind` is `"Pikemen"`, `"Musketeers"`, `"Cannon"`, `"LightGun"` or `"Cavalry"`; Musketeers carry a `reloading` flag set by `BattleResolution` (after firing or a defensive volley, cleared the next round). Spiked cannons carry a `spiked` flag set at the end of a round.
- Orders are `BattleOrder` objects from `battle_order.gd`. Their `Kind` enum, typed target cell, and typed target ID are the canonical order data; use `from_dictionary()` only when crossing a legacy/UI boundary.
- `battle_rules.gd` is a facade keeping the `BattleRules.*` API stable. The rules live in `battle_geometry.gd` (cells, facing, paths, sight), `battle_unit_stats.gd` (unit stats and abilities), `battle_unit_state.gd` (unit lookups and attack-line checks), `battle_order_rules.gd` (order priority and copies), `battle_visibility.gd` (fog) and `battle_actions.gd` (legal actions and movement checks). Add new rules to the matching module and expose them through the facade. AI choices and the unit inspector should both use `BattleActions.enumerate_unit_actions()` (via `BattleRules`) rather than duplicating candidate loops.
- `tests/test_battle_rules.gd` is the persistent, dependency-free headless rule test suite.
- Board coordinates are `Vector2i`: x grows right and y grows down. `OBJECTIVE` identifies the central objective. `_cell_name()` converts coordinates to player-facing labels.
- The game still uses one main scene/controller, but order data and common rules are separate modules. Keep rule calculations independent of rendering and use typed order objects throughout the round lifecycle.

## Important state and round lifecycle

- `units` is the live board state; `wall_cells` and `wall_segments` describe the current battle's terrain.
- `_start_battle()` resets the battle, creates the starting units, generates walls, then calls `_prepare_enemy_plan()`.
- `_prepare_enemy_plan()` stores a deep round-start snapshot and generates `locked_enemy_orders` from that snapshot before Blue plans. Do not make AI order generation depend on `player_orders` or later live-board changes.
- Blue orders are stored in `player_orders` until **Lock Plans**. `_lock_and_resolve()` copies them to `locked_player_orders` and enters the review phase; it does not resolve the board.
- `_resolve_locked_round()` passes the saved round-start snapshot and both locked order sets to `BattleResolution.resolve()`, then installs its result, clears planning state, and prepares the next round.
- Keep the review phase non-mutable: once `orders_locked` is true, the player should only inspect plans or resolve them.

## Gameplay invariants and shared rules

- Every surviving unit receives one order each round. Pikemen can defend; cavalry and Musketeers cannot. Both sides use the same move, attack, rotation, and charge restrictions.
- Scale is 10 m per square and 15 s per round. Pikemen and Musketeers have movement range 3, Cavalry 8, Cannon 0 (kind `"Cannon"`: heavy, cannot move; attack range 3-20 via `BattleRules.in_attack_range()`, damage 5 via `attack_damage()`, reloads for 3 rounds (`reload_rounds`, countdown `reload_left`), penetrates up to 3 units (friend or foe) along its line of fire with 1 less damage per unit after the first (`penetration`, `BattleResolution._apply_penetrating_hits()`), cannot Defend; `spikeable`), LightGun 2 (kind `"LightGun"`: attack range 2-6, damage 2, reloads, cannot Defend); Pikemen and Cavalry attack range is 1, Musketeers 10; vision is 20. Cavalry attacks that land on an adjacent spikeable unit set its `spiked` flag at the end of the round (`spikes`/`spikeable` in unit_types.gd). Every shot or volley leaves `smoke` terrain on the three squares nearest the shooter along the line of fire, never on the shooter's own square (`BattleRules.line_of_fire_cells()`, `BattleResolution._add_firing_smoke()`). Smoke ages to `smoke_fading` and clears after two rounds (`BattleResolution._update_smoke()`). Musketeers reload one round after firing and volley (2 damage, `VOLLEY_DAMAGE`) at a front charge if loaded and not ordered to attack. Movement range counts squares actually walked: `BattleRules.walk_path()` finds the shortest route around walls (units do not block), so a unit can detour around a wall if it has enough movement. Cavalry charge range is three-quarters of movement rounded down (currently 6) and still uses the straight route.
- `BattleOrder.keep_facing` marks a flank march (half move): `BattleRules.movement_range_for()` halves the range (rounded down) and `facing_after_move()` keeps the facing. Normal moves face the last step of `walk_path()`.
- `BattleRules.movement_path()` (wrapped by `_movement_path()`) is the straight horizontal-then-vertical route used by charges, charge resolution, field-of-fire exposure and wall path checks. `BattleRules.walk_path()` is the shortest wall-avoiding route used by Move legality and move previews (`_order_path()`). Keep them consistent across their callers.
- `BattleRules.enumerate_unit_actions()` is the common source of legal move, charge, and attack candidates, plus defend and rotation availability. The main-script wrappers remain for resolution and interaction call sites; keep their behavior aligned with `battle_rules.gd`.
- `wall_cells` block movement and charge paths (`BattleRules.is_path_clear()`) and attack lines (`BattleRules.has_line_of_sight()`), including intermediate cells. Keep wall placement away from starting units and the objective in `_generate_wall_segments()`.
- Attacks use a 45-degree half-angle forward arc. Cavalry charges use the same arc. Attack interception is handled by `BattleRules.first_unit_on_attack_line()`; `can_attack_target()` and the resolver both enforce wall line of sight.
- Cavalry charge damage and traversal are handled in `BattleResolution._resolve_cavalry_charges()`. Preserve the front/side/rear rules, defend reflection, counter-damage, mutual charges, and flank/rear continuation when changing this function.
- `BattleResolution.resolve()` gathers intents, resolves charges and destination collisions, updates movement and rotations, applies attacks and accumulated damage, removes defeated units, then updates objective control and victory.
- The objective win counter increments only for consecutive rounds of control; it resets when uncontrolled or controlled by the opposing side.

## Where to make common changes

- Board/panel/menu/log geometry: constants in `battle_layout.gd`. Colors and drawing: `battle_renderer.gd`. Objective, HP and command constants: top of `main.gd`.
- Starting force composition and spawn positions: `_start_battle()`.
- Random wall count, length, orientation, and placement exclusions: `_generate_wall_segments()`.
- Unit balance and order legality: the range helpers in `main.gd` and shared geometry/candidate logic in `battle_rules.gd`.
- Order fields and constructors: `battle_order.gd`; update its enum and dictionary adapter together if a new order kind is added.
- Red AI priorities and weights: `_generate_enemy_orders()`, `_enemy_charge_score()`, `_enemy_position_score()`, `_enemy_threat_level()`.
- Movement, collision, combat, charge, and objective resolution: `battle_resolution.gd`.
- Input and order assignment: `_gui_input()`, `_handle_board_click()`, `_set_player_order()`. Unit orders are chosen from a popup menu opened by clicking a Blue unit (`_build_unit_menu()`, `BattleRenderer._draw_unit_menu()`, `_activate_menu_item()`); the panel only has Lock/Undo/Replan/Rules buttons.
- Resolved/planned attack and charge highlights reuse the hover style via `BattleRenderer._draw_attack_link()` and `_draw_action_cell_overlay()` (no arrows); `previous_enemy_charges` remembers last round's Red charges.
- Drawing and previews (all in `battle_renderer.gd`): `_draw_board()`, `_draw_move_markers()`, `_draw_unit_inspector()`, `_draw_panel()`.
- Player-facing rules and onboarding: `README.md` and `BattleRenderer._draw_rules_overlay()`.

## Validation

- Use the Godot 4.8 editor/headless parser, persistent rule suite, and a headless project start for GDScript or scene changes. From PowerShell, for example:

  ```powershell
  & "D:\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe" --headless --path "D:\source\Repos\MinuteBattle" --editor --quit
  & "D:\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe" --headless --path "D:\source\Repos\MinuteBattle" --script res://tests/test_battle_rules.gd
  & "D:\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe" --headless --path "D:\source\Repos\MinuteBattle" --quit-after 3
  ```

- For rule changes, add focused assertions to the persistent `SceneTree` suite and run it with `--script res://tests/test_battle_rules.gd`.
- Check the final diff for whitespace issues and ensure temporary test files are not left in the project.

- Board scale: input/layout use CELL_SIZE (34px) from `battle_layout.gd`; board drawing code is written in 56px DRAW_CELL units and scaled by BOARD_SCALE between `_begin_board_space()`/`_end_board_space()` in `battle_renderer.gd`, with `_text()` re-placing text unscaled. Use DRAW_CELL inside board drawing and CELL_SIZE for hit-testing.

- Display: the viewport is 1920x1080 (project.godot, stretched to the window). The orders panel is drawn right of the board and The unit inspector sits under it (`BattleRenderer._unit_inspector_rect()`); the panel is drawn and hit-tested with PANEL_OFFSET (panel code uses its original 564-based coordinates; click tests subtract the offset).

## Morale, fog and command

- Units may carry morale (default 100) and 
outing (rounds left, default 0); BattleResolution.resolve() takes an optional trailing army_morale dictionary (empty disables the pool) and returns the updated pool. Routing units' orders are replaced by flight orders inside the resolver.
- Fog lives in BattleRules.visible_cells/visible_enemy_ids; main.gd caches Blue's view in _refresh_visibility() and hides unseen Red units in drawing, _unit_at, previews, memory and the log (`BattleRoundLog.fogged_log_lines()`). The AI filters Blue units with the same helper.
- Command points (COMMAND_POINTS) replace 'every unit gets an order': _set_player_order() returns false when refused, and the AI trims via BattleRules.limit_orders().


## Extending (data-driven layout)

| File | Owns |
|---|---|
| `unit_types.gd` | Per-type stats and flags (hp, move, ranges, damage, reload, volley, charge, hedge, allowed `actions`, AI hints) |
| `unit_actions.gd` | Action registry (label, order kind, targeting) and `unavailable_reason()` used by the click menu |
| `terrain.gd` | Terrain types (blocks movement / sight, colour, glyph) |
| `game_config.gd` | Board size, objective, command points, vision, morale constants, lineup, terrain generation, `spawn_units()` |
| `enemy_ai.gd` | Red planning with `WEIGHTS` and per-type `ai_*` hints |

- **New unit type:** add an entry to `UnitTypes.TYPES` (missing keys use `DEFAULTS`), then add it to `GameConfig.LINEUP`.
- **Change ranges/stats:** edit the type's `move`, `attack_range`, `min_attack_range`, `damage`, `hp`.
- **New action:** add to `UnitActions.ACTIONS` and `ORDER_ACTION`, list its id in the type's `actions`; add resolution in `battle_resolution.gd` if it needs new behaviour.
- **Enemy behaviour:** tune `EnemyAI.WEIGHTS` or the type's `ai_charge_penalty` / `ai_idle`.
- **Rules:** constants in `GameConfig`; mechanics flags (`volley`, `counter_charge`, `can_overrun`, `hedge`) on the unit type.
- **New terrain:** add to `Terrain.TYPES` and to `GameConfig.TERRAIN_GENERATION`.
- After adding a `class_name` script, run `godot --headless --path . --import` (or open the editor once) to refresh the class cache.
