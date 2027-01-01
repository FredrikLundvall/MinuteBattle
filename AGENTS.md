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
- Orders are `BattleOrder` objects from `battle_order.gd`. Their `Kind` enum, typed target point (`Vector2` metres), and typed target ID are the canonical order data.
- `battle_rules.gd` is a facade keeping the `BattleRules.*` API stable. The rules live in `battle_geometry.gd` (shapes, sight, firing arcs, routes), `battle_unit_stats.gd` (unit stats and abilities), `battle_unit_state.gd` (unit lookups, footprints and shot lines), `battle_order_rules.gd` (order priority and copies), `battle_visibility.gd` (fog) and `battle_actions.gd` (legal actions and sampled candidate points). Add new rules to the matching module and expose them through the facade. AI choices and the unit inspector should both use `BattleActions.enumerate_unit_actions()` (via `BattleRules`) rather than duplicating candidate loops.
- `tests/test_battle_rules.gd` is the persistent, dependency-free headless rule test suite.
- Positions are `Vector2` metres on a 300 x 300 m board (x grows right, y grows down). `GameConfig.OBJECTIVE_POS` is the objective centre. `BattleGeometry.point_name()` formats points for the log.
- The game still uses one main scene/controller, but order data and common rules are separate modules. Keep rule calculations independent of rendering and use typed order objects throughout the round lifecycle.

## Important state and round lifecycle

- `units` is the live board state; `terrain` is an Array of feature dictionaries (walls as segments, forest and water as rectangles, smoke as circles; see `terrain.gd`).
- `_start_battle()` resets the battle, creates the starting units, generates walls, then calls `_prepare_enemy_plan()`.
- `_prepare_enemy_plan()` stores a deep round-start snapshot and generates `locked_enemy_orders` from that snapshot before Blue plans. Do not make AI order generation depend on `player_orders` or later live-board changes.
- Blue orders are stored in `player_orders` until **Lock Plans**. `_lock_and_resolve()` copies them to `locked_player_orders` and enters the review phase; it does not resolve the board.
- `_resolve_locked_round()` passes the saved round-start snapshot and both locked order sets to `BattleResolution.resolve()`, then installs its result, clears planning state, and prepares the next round.
- Keep the review phase non-mutable: once `orders_locked` is true, the player should only inspect plans or resolve them.

## Gameplay invariants and shared rules

- Every surviving unit receives one order each round. Pikemen can defend; cavalry and Musketeers cannot. Both sides use the same move, attack, rotation, and charge restrictions.
- Scale is 1 world unit = 1 m and 15 s per round. Pikemen and Musketeers move 30 m, Cavalry 80 m, Cannon 0 m (kind `"Cannon"`: heavy; attack range 30-200 m; damage 5; reloads for 3 rounds (`reload_rounds`, countdown `reload_left`); penetrates up to 3 units along its line of fire with 1 less damage per unit after the first (`penetration`, `BattleResolution._penetrating_hits()`); cannot Defend; `spikeable`). LightGun moves 20 m, range 20-110 m, damage 2, reloads. Pikemen and Cavalry attack range is 12 m, Musketeers 100 m; vision is 190 m. Cavalry charge range is 0.75 x Move (60 m) and must stay in the 90 degree firing arc. Cavalry attacks that land on an adjacent spikeable unit set its `spiked` flag at the end of the round (`spikes`/`spikeable` in unit_types.gd). Every shot or volley leaves `smoke` circles at 10, 20 and 30 m along the line of fire (`BattleResolution._add_firing_smoke()`); smoke counts down `rounds_left` and clears after two rounds. Musketeers reload one round after firing and volley (2 damage, `volley_damage`) at a front charge if loaded and not ordered to attack. Units are 4.5 m-radius discs. `BattleResolution` simulates each round in 30 sub-steps (`_simulate_round()`): walkers advance, collisions and overwatch are checked each step, and damage is applied last.
- `BattleOrder.keep_facing` marks a flank march (half move): `BattleRules.movement_range_for()` halves the range (rounded down) and `facing_after_move()` keeps the facing. Normal moves face the last step of `walk_path()`.
- `BattleGeometry.walk_path()` is the shortest route around walls and water (a visibility graph whose nodes sit just outside each obstacle). Move legality, previews and Red's planning all use it. `BattleGeometry.path_clear()` checks a straight sweep for charges and each leg of a route. Keep them consistent across their callers.
- `BattleRules.enumerate_unit_actions()` is the common source of legal move, charge, and attack candidates, plus defend and rotation availability. The main-script wrappers remain for resolution and interaction call sites; keep their behavior aligned with `battle_rules.gd`.
- Walls (8 m thick segments) and water block unit footprints and charge sweeps (`BattleGeometry.position_clear()`, `path_clear()`). Walls, forest and smoke block sight (`BattleGeometry.sight_blocked()`). Keep terrain away from starting units and the objective in `_feature_fits()`.
- Attacks use a 45-degree half-angle forward arc. Cavalry charges use the same arc. Attack interception is handled by `BattleRules.first_unit_on_attack_line()`; `can_attack_target()` and the resolver both enforce wall line of sight.
- Cavalry charge damage and traversal are handled in `BattleResolution._resolve_cavalry_charges()`. Preserve the front/side/rear rules, defend reflection, counter-damage, mutual charges, and flank/rear continuation when changing this function.
- `BattleResolution.resolve()` gathers intents, resolves charges and destination collisions, updates movement and rotations, applies attacks and accumulated damage, removes defeated units, then updates objective control and victory.
- The objective win counter increments only for consecutive rounds of control; it resets when uncontrolled or controlled by the opposing side.

## Where to make common changes

- Board/panel/menu/log geometry: constants in `battle_layout.gd`. Colors and drawing: `battle_renderer.gd`. Objective, HP and command constants: top of `main.gd`.
- Starting force composition and spawn positions: `_start_battle()`.
- Random terrain counts, sizes and placement exclusions: `GameConfig.TERRAIN_GENERATION`, `_random_feature()` and `_feature_fits()` in `main.gd`.
- Unit balance and order legality: the range helpers in `main.gd` and shared geometry/candidate logic in `battle_rules.gd`.
- Order fields and constructors: `battle_order.gd`; update its enum and dictionary adapter together if a new order kind is added.
- Red AI priorities and weights: `_generate_enemy_orders()`, `_enemy_charge_score()`, `_enemy_position_score()`, `_enemy_threat_level()`.
- Movement, collision, combat, charge, and objective resolution: `battle_resolution.gd`.
- Input and order assignment: `_gui_input()`, `_handle_board_click()`, `_set_player_order()`. Unit orders are chosen from a popup menu opened by clicking a Blue unit (`_build_unit_menu()`, `BattleRenderer._draw_unit_menu()`, `_activate_menu_item()`); the panel only has Lock/Replan/Rules buttons.
- Planned attack lines come from `BattleRenderer._draw_attack_link()`; planned moves and charges use `_draw_move_markers()`, with a distance marker every 10 m along the route.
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

- Board scale: `BattleLayout.PX_PER_METRE` (3.4 px per metre, a 1020 px board). `BattleLayout.to_screen()` and `to_world()` convert between screen and metres; the renderer draws directly in screen space (no transforms), and hit-testing uses `to_world()`.

- Display: the viewport is 1920x1080 (project.godot, stretched to the window). The orders panel is drawn right of the board and The unit inspector sits under it (`BattleRenderer._unit_inspector_rect()`); the panel is drawn and hit-tested with PANEL_OFFSET (panel code uses its original 564-based coordinates; click tests subtract the offset).

## Morale, fog and command

- Units may carry morale (default 100) and 
outing (rounds left, default 0); BattleResolution.resolve() takes an optional trailing army_morale dictionary (empty disables the pool) and returns the updated pool. Routing units' orders are replaced by flight orders inside the resolver.
- Fog lives in BattleVisibility.can_see()/visible_enemy_ids() (exposed as BattleRules.visible_enemy_ids); main.gd caches Blue's view in _refresh_visibility() and hides unseen Red units in drawing, _unit_at, previews, memory and the log (`BattleRoundLog.fogged_log_lines()`). The AI filters Blue units with the same helper.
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
