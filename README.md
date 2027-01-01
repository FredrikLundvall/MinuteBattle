# Minute Battle Prototype

A self-contained, turn-based strategy prototype made with Godot 4.8. The game is a simultaneous-order battle on a 30x30 grid: Blue is controlled by the player and Red by a single-player AI.

Open the repository root as a Godot project and run `main.tscn` (or press F6/F5). The game uses drawn placeholder graphics and has no external assets or dependencies.

1. **Deploy:** before round 1, drag your blue units to any empty square inside the blue deployment zone (the bottom 8 rows, shaded blue). Red's deployment zone (the top 8 rows) is shaded red; Red's units are placed at tactical positions automatically but stay hidden. Click **Start Battle** when ready. Terrain may lie inside a zone, but units cannot be dropped on blocking terrain (walls, water).

Each round:

1. At the start of a round, the game snapshots every unit and asks Red's AI to choose orders (at most 4 command points' worth, from what Red can see). These orders are fixed before the player submits anything; the AI does not inspect Blue's planned orders.
2. Left-click a surviving Blue unit to open its order menu (only the orders that unit can use are listed; ones not possible right now are greyed out) and pick one order for it. You only have **4 command points** per round, so at most 4 units get orders; the rest simply hold (Musketeers can still volley). Changing an existing order is free. Orders can be replaced during planning. **Hold** (in the unit's menu, only when it already has an order) removes that order and frees its command point. **Replan** clears the current Blue plan.
3. Click **Lock Plans** when you are happy with your orders (units without one hold position). This reveals both plans and the movement/attack previews. Orders can no longer be changed in this review phase.
4. Click **Resolve Round** to apply the locked orders together. Movement, charge interactions, attacks, damage, eliminations, and objective scoring are resolved. A new round then begins unless a victory condition was met.

Click **Rules** in the game for a short in-game reminder. Right-click either side's unit to open its action inspector in the fixed panel below the board. Right-click that unit again or right-click elsewhere to close the panel. Left-click remains reserved for selecting Blue units and choosing order targets.

## Board, walls, and victory

- The board is 30x30 (columns A-Z then AA-AD, rows 30 at the top to 1 at the bottom). The gold cell at O16 is the central objective.
- Each new battle creates exactly two straight stone-wall sections. Their lengths are independently randomized from 4–10 cells and their orientation is horizontal or vertical. Walls do not overlap or touch each other, and are kept away from the objective and starting units. They are drawn as gray masonry tiles marked with an X and have 15 HP.
- Each battle also places two forest patches (3–6 cells long) and one water body (4–8 cells long). Water blocks movement but not sight or shots. Forest does not block movement but blocks line of sight, so it hides units behind it.
- Walls block movement only along the walked route: movement range counts squares actually walked, so a unit can walk around a wall if it has enough movement (the shortest route is used and drawn). Cavalry charges are blocked if any cell on their straight route is walled. They also block attacks: if the straight line between the attacker's and target's cell centers crosses a wall, the target cannot be chosen, the target is not highlighted, and a wall-blocked attack deals no damage (checked against both the target's round-start and final positions). They also affect Red's movement planning and collision fallback. Straight routes take horizontal steps first, followed by vertical steps.
- Win by defeating every enemy unit, or by controlling O16 for four consecutive round resolutions. The control counter resets if the objective becomes empty or the opposing side controls it.
- The **New Battle** button starts a fresh battle, including new random wall positions and lengths.

## Units and orders

**Scale:** one square is 10 m x 10 m and one round is 15 seconds. Pikemen march 30 m (3 squares) per round, cavalry cover 80 m (8 squares), musketeers fire up to 100 m (10 squares), cavalry fight in melee (1 square), and units see 190 m (19 squares) over open ground. The 30x30 board is therefore 300 m x 300 m.

Each ordered unit (max 4 per side per round) performs one order. Blue and Red use the same shared legality and resolution rules.

| Unit | HP | Weight | Move | Attack range | Special orders |
|---|---:|---:|---:|---:|---|
| Pikemen | 4 | 1 | 3 cells | 1 cell | Defend (pike hedge) |
| Musketeers | 4 | 1 | 3 cells | 10 cells | Reload, defensive volley; cannot Defend; Overwatch |
| Cannon (heavy) | 4 | 3 | cannot move | 3-20 cells (min 3) | Reload 3 rounds after firing, 5 damage, shot penetrates up to 3 units in its line of fire (-1 damage per unit after the first), leaves smoke; can breach walls (15 HP); cannot Defend or charge; spiked by cavalry; Overwatch |
| Light Gun | 4 | 2 | 2 cells | 2-11 cells (min 2) | Reload after firing, 2 damage, leaves smoke; can breach walls (15 HP); cannot Defend or charge; Overwatch |
| Cavalry | 4 | 2 | 8 cells | 1 cell | Charge, 180° rotation |

Each side starts with Pikemen (P), a Light Gun (L), Musketeers (S), a heavy Cannon (A) and Cavalry (C). They form a triangle: Pikemen with Defend (the pike hedge) reflect a front charge back at the cavalry; Musketeers outrange Pikemen and punish cavalry; cavalry flank and charge the Musketeers' sides and rear and can spike the cannon.

- **Reload:** a Musketeers unit that fires cannot fire again the next round (marked `R` under its HP; it may still move or turn). A reloading Attack order does nothing. The board shows the rounds left as `R` plus a number (e.g. `R3`), and the unit inspector shows it in words. The Cannon takes 3 rounds to reload.
- **Penetration:** a Cannon shot keeps going past its target and hits up to two more units (friend or foe) in the same line of fire, within range and sight. Each unit hit after the first takes 1 less damage.
- **Overwatch:** instead of acting, a loaded, unspiked ranged unit (Musketeers, Cannon, Light Gun) can hold overwatch. If an enemy moves through its sight, range and firing arc during resolution, it fires once at the nearest such enemy and then reloads. A reloading or spiked unit cannot keep overwatch.
- **Defensive volley:** a loaded Musketeers unit not ordered to attack automatically fires at a cavalry unit charging into its front, dealing 2 damage to the charger before charge damage applies, and must then reload. Side and rear charges get no volley.
- **Smoke:** every shot and defensive volley leaves smoke on the three squares nearest the shooter along the line of fire, never on the shooter's own square. Smoke blocks line of sight for two rounds (drawn `%`, then `·` as it thins) but does not block movement or charges. Smoke on squares Blue cannot see is not drawn, so it does not reveal where fire came from.
- **Spiking:** a cavalry attack that lands on an adjacent cannon spikes it at the end of the round (marked `N` under its HP). A spiked cannon cannot fire for the rest of the battle, but it can still turn.

Both kinds may rotate 90° clockwise or counterclockwise. Rotation uses the unit's order for the round and does not move it. Cavalry may instead rotate 180°. A curved arrow previews a planned turn; the unit's facing arrow shows the resulting direction.

### Movement and facing

- Movement distance is the number of squares actually walked (4-direction steps) along the shortest route around walls, and may not exceed the unit's Move value. With no walls in the way this equals the Manhattan distance.
- **Flank march** (MARCH button): moves in any direction up to half the unit's Move value, rounded down, and keeps the unit's current facing. For example, cavalry's half move is one cell.
- A normal move (Move menu item) uses the full Move value in any direction and always turns the unit to face the direction of the last step it walks, including around walls.
- Move uses the shortest walkable route (straight horizontal-then-vertical when clear, otherwise a detour around walls); if no route within range exists the order is illegal. Charges use the straight horizontal-then-vertical route, and any wall on it makes the charge illegal.
- Pikemen must order an empty destination (as must Musketeers). Cavalry may order a destination occupied by a unit; ordinary Move does not cause overrun damage, and a living occupant still blocks the cavalry during collision resolution.
- If multiple units choose the same destination, each contender's score is its weight plus the distance it attempted to move. The highest score wins; ties prefer the contender that began closest to the destination, then are randomized. A losing unit is moved to a free adjacent cell toward its origin if one is available; otherwise it stays put. Wall cells cannot be used for fallback.
- Intermediate units do not by themselves prevent a normal Move; destination occupancy and wall traversal are checked separately.

### Attacks, facing, and defense

- An attack requires an opposing unit within attack range and inside a 90° forward cone (45° either side of the attacker's facing). Attacks do not turn the attacker.
- Attack range and the target's initial square are checked from round-start positions. The attacker's firing arc uses its facing after any simultaneous movement or rotation. If the intended target moves outside that arc during resolution, damage is reduced probabilistically based on its horizontal-first, then vertical route through the attacker's arc.
- **Firing at a square:** ranged units (attack range above 1) can also choose an empty square in range and arc, instead of a unit. The shot continues along its line of fire past that square and hits the first unit it meets within attack range; if there is none, it leaves smoke. Only Cannons and Light Guns can breach walls: a shot at a wall deals its damage to the wall, which has 15 HP and is removed (opening the square) when its HP reaches zero. Walls are drawn with their remaining HP.
- **Moving through the line of fire:** if a target's walked route this round crosses a square of the shot's line of fire, it takes half damage (rounded down), instead of the probabilistic rule below. The same applies to each unit a penetrating shot hits.
- Every route square the target traverses inside the firing arc is an independent 50% chance of full damage. With `n` such squares, the chance of at least one full-damage hit is `1 - (0.5 ^ n)`. If every attempt fails, the attack deals half damage rounded down. If it moved no squares inside the arc, the full-damage chance is zero.
- Attacks deal 2 damage. Pikemen Defend reduces each incoming attack's damage from 2 to 1. Cavalry and Musketeers cannot Defend. Damage from all sources is accumulated and applied together after attacks, so units that receive lethal damage still complete their already-locked order in that resolution.
- The first living unit on the direct grid line to an attack's intended target intercepts the hit—even if it is friendly to the attacker or target. The interceptor takes the attack instead. Walls instead block the attack entirely (see above).
- Hovering any unit highlights legal movement cells in blue (`M` = full move only, `H` = also reachable by Flank march), attack range/firing arc in red, and cavalry charge cells in orange. A right-click inspector lists legal destinations/targets and the unit's current or locked order.

### Cavalry charge and overrun

- **Charge** is separate from Move. It is available only to cavalry, has a range of three-quarters of Move rounded down (currently six cells), and its destination must be inside the forward firing cone. It is subject to walls along the route.
- An ordered charge follows the straight horizontal-then-vertical route. A unit met along the route is considered only if the step lies within the charger's forward firing arc. A friendly unit blocks the charge; cavalry cannot overrun allies.
- Against an enemy, the approach relative to that unit's facing determines the hit: front uses ×1 damage, side ×2, and rear ×3. The normal base is 2. Defending Pikemen reduce the base to 1 before a side/rear multiplier.
- A front hit does not let cavalry pass. If the front defender uses Defend, the reduced charge damage is reflected to the charging cavalry instead of the defender. A defeated front target leaves cavalry in the target's cleared cell.
- A front hit against non-defending cavalry deals normal charge damage and returns half that damage, rounded down, to the charger. If both cavalry charge each other head-on, both take their listed charge damage and this additional counter-damage is skipped.
- A side/rear target that survives stops the charger in the cell before it. If defeated, the charger enters the cleared cell and can continue along its route, potentially hitting another enemy.
- During planning, the Blue charge preview estimates the route, visible blockers, damage direction/multiplier, and stopping position. It is explicitly approximate: the enemy's order is hidden until locking and simultaneous movement can change the encounter.

## AI and previews

- Red plans from the round-start snapshot, before Blue orders are read. It considers legal charges and attacks, then movement toward the objective, occupied destinations, nearby threats, and defensive options. Small random score offsets make choices less deterministic.
- Right-clicking a Red unit before Blue locks shows its already-selected order; the inspector also lists its possible actions. This does not change how that order was chosen.
- **Lock Plans** shows the entire Red plan, its attack lines (red `F` squares), and Red Move/Charge routes. Resolved attacks and charges (including last round's enemy actions) use the same hover-style `F`/`C` square highlights rather than arrows. Blue movement paths are shown during planning. The review phase is for inspection only; orders cannot be edited until the next round.
- Move and Charge previews number each square of the route (Move shows its detour around walls). Move is shown in the team's color; Charge is orange and marked with `!` for Blue or `R!` for Red. Charge previews also mark visible blockers.
- The scrolling battle log records both sides' orders and resolution details. Damage summaries are grouped by target, identify each source, and use team colors; the log also includes charge formulas, collisions, eliminations, and objective progress.

## Changing rules or presentation

The main scene script coordinates the battle and presentation; `battle_rules.gd` owns reusable board legality and candidate enumeration, and `battle_order.gd` defines typed order values. Useful places to start:

- **Board/UI sizing, objective, HP, and palette:** `battle_layout.gd` (`BOARD_ORIGIN`, `CELL_SIZE`, panel and log geometry) and the color constants at the top of `battle_renderer.gd`; objective and HP constants are at the top of `main.gd`.
- **Starting units and random walls:** `_start_battle()` and `_generate_wall_segments()`. Wall count, length range, protected cells, and placement constraints are together in the wall generator.
- **Unit balance and common legality rules:** range helpers in `main.gd` and movement, attack, charge, and candidate-generation helpers in `battle_rules.gd`. The AI and action inspector share `BattleRules.enumerate_unit_actions()`.
- **Order data:** `battle_order.gd` defines the typed order kinds, targets, constructors, and legacy dictionary adapter.
- **Grid route shape:** `BattleRules.movement_path()` (straight horizontal-then-vertical; used by charges, damage exposure and wall checks) and `BattleRules.walk_path()` (shortest route around walls; used by Move legality and previews, via `_order_path()` in `main.gd`). Changing either affects all their callers.
- **Enemy decision weights:** `_generate_enemy_orders()`, `_enemy_charge_score()`, `_enemy_position_score()`, and `_enemy_threat_level()`.
- **Simultaneous resolution and combat:** `battle_resolution.gd`. `BattleResolution.resolve()` sequences movement/collision, rotations, attacks, damage application, and objective scoring; its charge routine advances cavalry through blockers.
- **Drawing and interaction:** `_draw_board()`, `_draw_panel()`, `_draw_unit_inspector()`, and `_gui_input()`.

Run the dependency-free rule tests with Godot 4.8:

```powershell
& "C:\path\to\Godot_v4.8-stable_win64.exe" --headless --path "D:\path\to\repo" --script res://tests/test_battle_rules.gd
```

They cover shared action candidates, wall/path legality, attack interception and simultaneous damage, cavalry overrun, and Red's independence from Blue's submitted orders. The `project.godot` and `main.tscn` files provide the standalone Godot project setup; no external test framework is required.

## Display

The game is laid out for 1920x1080; the window is resizable and scales with its aspect ratio kept. Press F11 or Alt+Enter to toggle fullscreen. F3 toggles an input debug overlay (mouse crosshair, hovered cell, window and viewport sizes).

## Morale, fog and command (roadmap steps 2 and 3)

- **Unit morale** (0-100, bar under each unit): -10 per HP lost, extra -20 for a side and -40 for a rear charge hit; +10 per round if not hit. At 0 the unit **routs**.
- **Rout:** for 2 rounds the unit ignores orders and flees toward its home edge at full move speed, does not hold the objective, and is destroyed by any damage. It then rallies at 30 morale. Each rout also costs friends within 4 squares 15 morale (which can chain).
- **Army morale** (30 per side, shown in the panel): drains 1 per HP lost, 4 per rout and 3 per destroyed unit; holding the objective drains the opponent 2 per round. At 0 that army breaks and the other side wins. Victory order: elimination, objective, army collapse.
- **Fog of war:** each side only sees enemies within 19 squares with clear line of sight (walls block). Unseen Red units are not drawn, cannot be inspected or targeted, and their orders and combat log lines stay hidden until the battle ends. Red's AI is under the same fog.
- **Command points:** 4 per side per round (fewer if fewer units can act). The AI keeps its highest-priority orders (charge, attack, move, defend, rotate).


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
