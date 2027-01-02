# Minute Battle

A self-contained, turn-based strategy prototype made with Godot 4.8. Battles are fought with simultaneous orders on a continuous 300 x 300 m battlefield: Blue is controlled by the player and Red by a single-player AI.

## Running

Open the project in Godot 4.8 and run the main scene (`main.tscn`). Press F11 or Alt+Enter to toggle fullscreen, and F3 for an input debug overlay.

## Battlefield

- The battlefield is 300 x 300 m. Blue deploys in the bottom 80 m and Red in the top 80 m; Red's units are placed automatically but stay hidden until plans lock.
- Before round 1, drag your blue units to any spot inside the blue zone. Units cannot overlap each other or terrain. Click **Start Battle** when ready. Before starting, **New Location** re-rolls the terrain while keeping your deployed units.
- The objective is a 15 m radius circle at the centre. A side controls it when it has at least one unit (not routing) inside the circle and the opponent has none.
- Win by defeating every enemy unit, or by controlling the objective for four consecutive rounds. The counter resets when the objective is empty or the opposing side controls it.
- Every battle generates two walls (40-100 m long, 8 m thick, 15 HP), two forest patches (30-60 m), one water body (40-80 m) and two mud patches (30-50 m).
- **Walls** block movement, charges, sight and shots. Cannon and Light Gun fire can breach them: each breaching hit weakens an 8 m circle of the wall (drawn orange). Overlapping weakened circles add up, and once they reach the wall's 15 HP a hole opens at that point.
- **Water** blocks movement and charges. It does not block sight or shots.
- **Mud** does not block anything, but units move at half speed inside it. Every metre walked in mud counts as two metres of movement.
- **Forest** does not block movement. It blocks sight, except for viewers and targets within 10 m of its edge.
- **Smoke** is left by every shot and volley along the line of fire (spawned at 10, 20 and 30 m from the shooter). It blocks sight for two rounds but not movement or shots. Each battle has a random **wind** (shown in the board corner); smoke drifts downwind every round.

## Scale and timing

One round is 15 seconds. Units are 9 m discs (radius 4.5 m). Movement is measured in metres along the route around walls and water.

| Unit | Move | Attack range | Notes |
|---|---|---|---|
| Pikemen | 30 m | 12 m | Defend (pike hedge) |
| Musketeers | 30 m | 100 m | Reload, defensive volley; cannot Defend; Overwatch |
| Cannon (heavy) | 0 m | 30-200 m | Reload 3 rounds after firing, 5 damage, penetrates up to 3 units (-1 damage per unit after the first); breaches walls; cannot Defend or charge; spiked by cavalry; Overwatch |
| Light Gun | 20 m | 20-110 m | Reload after firing, 2 damage; breaches walls; cannot Defend or charge; Overwatch |
| Cavalry | 80 m | 12 m | Charge (60 m) |

Units see 190 m with clear sight, in a 180-degree cone facing the way they are turned.

## Orders

Each side gives orders to at most 4 units per round (command points). Click one of your units to open its order menu.

- **Move:** up to full Move along the shortest route around obstacles. Normal moves face the direction walked when they finish.
- **March (flank march):** up to half Move, keeping the current facing.
- **Attack:** target a visible enemy within range and the 90 degree firing arc (45 degrees either side of facing), or fire at open ground (ranged units only). A shot hits the first unit its line passes through.
- **Charge:** cavalry only. A straight charge within 60 m and the forward firing arc. Its route must not cross walls or water.
- **Defend:** pikemen only. Reduces damage taken by 1 and reflects front charge damage.
- **Overwatch:** ranged units fire once at the first enemy that enters their range, firing arc and sight during the round.
- **Rotate:** turn to face any chosen spot on the board, at any angle (click the spot after choosing Rotate). Rotations do not move the unit. Before the battle starts, the same applies: click a blue unit, choose Rotate, then click a spot.
- **Hold (menu):** removes the unit's order and frees its command point.

A unit that receives no order stays where it is.

## Resolution

A round is simulated as 30 steps of 0.5 seconds:

1. Rotations are applied first (each turns the unit to its chosen facing).
2. Units advance along their routes at their Move speed (Move / 15 m per second). Normal movers turn to face their direction of travel.
3. Units that touch are resolved:
   - A charging cavalry hitting an enemy resolves a **charge impact**. Front (within 45 degrees of the target's facing) deals x1 damage, side (45-135 degrees) x2, rear (over 135 degrees) x3. A front charge into Defend is reflected back to the charger. A musketeer volley hits a front charge before impact if loaded. A front target that survives stops the charger touching it. A flank or rear kill lets the charger carry on along its route.
   - Any other collision is settled by momentum (weight + current speed). The heavier unit shoves the lighter one aside; if they tie or the shove is blocked by terrain, both halt for that step.
   - Overwatch shots fire at the first qualifying enemy as it moves into the watcher's sight, range and arc.
4. Ranged attacks are resolved from the final positions. A shot that a target's route crossed the line of fire of deals half damage. A target that finished outside the firing arc takes reduced damage in proportion to how much of its movement was spent inside the arc.
5. Damage is accumulated and applied at the end of the round, so units that are fatally hit still complete their movement. Spikes and wall damage are applied after that.

The log summarizes each step. Blue only sees Red's actions that were within its sight.

## Morale and command

- Units lose 10 morale per HP lost (20 when hit from the side and 40 from behind by a charge). They recover 10 when unhurt.
- At 0 morale a unit routs: for 2 rounds it ignores orders and flees toward its home edge, dies if hit, then rallies at 30 morale. Nearby friends (within 40 m) lose 15 morale, which can chain.
- Army morale (starts at 30) drops with HP lost, routs and defeats. Holding the objective drains the enemy's army morale by 2 per round. A side at 0 army morale loses.

## Fog of war and Red's plans

- You can see enemies within 190 m with clear sight, inside a 180-degree cone in front of your units. Unseen Red units are not drawn, and their orders and log lines are hidden until the battle ends.
- Red plans from the round-start snapshot only. It never sees Blue's submitted orders.

## Controls

- **Left click:** select a unit, choose a destination or target.
- **Right click:** inspect a unit (its legal actions and current order).
- **Lock Plans / Resolve Round:** lock your orders, inspect Red's plan, then resolve.
- **Replan:** clear all Blue orders before locking.
- **Rules:** show this summary in-game.
- Mouse wheel over the battle log scrolls through earlier rounds.
