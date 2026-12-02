# MiSide Shell

A 3D desktop environment that replaces Hyprland. You boot into Mita's apartment from the game MiSide. Apps live as books on shelves. You walk between rooms. Mita is an AI assistant (future).

## The Vision

Instead of a tiling WM with floating windows:
- You stand in Mita's living room (first-person, 3D)
- Apps are physical books on shelves — open one, the real app renders on the pages
- Different rooms = different workspaces (bedroom = code, kitchen = terminal, etc.)
- The room is always visible behind open apps — you live in the space
- Mita walks around and eventually talks to you / assists you

## Tech Stack

- **Godot 4.7** — 3D world, rooms, books, walking, animations
- **GDScript** — all room/scene logic built procedurally (not hand-written .tscn)
- **Renderer**: GL Compatibility (Intel HD 4600 — no Vulkan support)
- **Wayland bridge** (Phase 3) — app surfaces as textures on book pages
- Controls: WASD walk, mouse look, E interact, ESC release mouse

## Roadmap

```
PHASE 1 — The World (no apps yet)
  1.1  ✅ Godot project + MiSide lighting/colors + GL compat
  1.2  ✅ Main room geometry (walls, floor, furniture, ceiling fan)
  1.3  🔲 First-person walk + look (player script exists, needs testing)

PHASE 2 — Interactables
  2.1  🔲 Books on shelf (hover = highlight)
  2.2  🔲 Pick up + open book animation
  2.3  🔲 Placeholder texture inside open book (blank white rect)

PHASE 3 — Live Apps in Books
  3.1  🔲 Wayland surface → Godot texture bridge
  3.2  🔲 App renders inside open book pages (live)
  3.3  🔲 Input routing (keyboard+mouse → focused book)

PHASE 4 — All Rooms
  4.1  🔲 Kitchen (left of main hall, offset back)
  4.2  🔲 Bedroom (right of main hall)
  4.3  🔲 Bathroom (right of bedroom, narrow)
  4.4  🔲 Door transitions between rooms

PHASE 5 — Widgets
  5.1  🔲 Boombox on dresser = music player
  5.2  🔲 Wall clock = live time
  5.3  🔲 TV = video/media

PHASE 6 — Mita
  6.1  🔲 3D model + idle animations
  6.2  🟡 AI assistant: Gemini Live voice + agent tools built (needs API key; tested against a mock server only)

PHASE 7 — System Integration
  7.1  🔲 Launches on boot (replaces Hyprland session)
  7.2  🔲 Session save (which books/apps were open)
  7.3  🔲 Performance tuning
```

## Floor Plan

```
[Kitchen]──door──[Main Hall]──door──[Bedroom]──door──[Bathroom]
  ~12×12           ~12×10            ~12×10            ~4×8
  offset back
```

World coordinates (Main Hall = origin):
- Kitchen center: (-14, 0, -3)
- Main Hall center: (0, 0, 0)
- Bedroom center: (+14, 0, 0)
- Bathroom center: (+22, 0, +1)

Doors: left wall of Main Hall Z≈+3.4 → Kitchen | right wall Z≈+3.4 → Bedroom | Bedroom right wall → Bathroom

## MiSide Aesthetic Reference

### Color Palette (all rooms share warm peach base)
| Token      | Color (hex) | Usage |
|------------|-------------|-------|
| C_WALL     | #F4C9B6     | All walls |
| C_CEILING  | #FAD8CB     | Ceiling panels |
| C_MOLDING  | #DE9972     | Crown molding / tray ceiling trim |
| C_FLOOR    | #CDA168     | Hardwood floor |
| C_WOOD     | #C78E51     | All furniture (consistent oak tone) |
| C_DOOR     | #E06E52     | Coral/salmon doors (all rooms) |
| C_SOFA     | #F5EBDF     | Cream sofa fabric |
| C_CURTAIN  | #BDD594     | Green gauzy curtains (living room) |

### Art Style
- 3D cel-shaded / anime aesthetic — smooth textures, subtle dark outlines
- Mimics hand-painted anime background art rendered in 3D
- Objects feel rounded, soft, slightly stylized

### Lighting (golden hour)
- Dominant: warm peach/amber tint over everything
- Strong sun shafts from left-wall windows
- Ceiling fan + recessed lights + accent lamps
- Late afternoon feel — cozy, dreamy

### Main Room Details
- Tray ceiling with honey molding on 4 sides
- Two 3×3 grid windows on left wall, green curtains
- Cream sectional sofa + coffee table (center)
- TV unit + flat screen (back wall, center between windows)
- Tall bookcase (right wall, back) — colourful book spines
- Chest of drawers + boombox + green lamp (right wall, front)
- Green armchair + side lamp (left wall)
- Wooden ceiling fan (center ceiling)
- Two coral doors: left wall (→ Kitchen), right wall (→ Bedroom)

### Kitchen Details
- Pink tablecloth dining table, 4 oak chairs, teddy bear on one chair
- Anime "SUMMER" tapestry on left wall, rubber plant
- Tall narrow windows with sheer white/pink curtains
- Teal/mint retro rounded fridge (main color accent)
- Oak cabinets with glass fronts, island counter, gas range, kettle
- Two industrial dome pendant lights (dark metal)
- Walls: peach with visible vertical stripe wallpaper

### Bedroom Details
- More intensely pink/rose than other rooms
- Vaulted ceiling on left side, flat on right
- Coral conical pendant light, crescent moon decor on ceiling
- Pink floral wallpaper
- White desk + monitor + pink drawer unit + gaming chair (left)
- White bed frame, striped bedding, coral floor cushions, pink slippers
- Tall window with pink curtains, strong backlight, flowers on sill
- White double wardrobe, blue uniform hanging outside
- White vanity + pink stool
- Coral door (right wall → Bathroom)

## Project Structure

```
miside-land/
  CLAUDE.md                  ← this file
  project/
    project.godot            ← Godot 4.7, GL Compatibility renderer
    scenes/
      main_room.tscn         ← minimal scene, delegates to main_room.gd
      world_env.tres         ← (unused — env built in script)
    scripts/
      main_room.gd           ← builds entire room + player procedurally
      player.gd              ← WASD + mouse look + E interact + ESC
      ceiling_fan.gd         ← simple rotation script (not yet attached)
```

## Running

```bash
godot --editor project/project.godot   # open editor
# then F5 to play, or run directly:
godot project/project.godot
```

In editor: click **3D** tab (not 2D) to see the scene. Press **F5** to play.

## Known Issues / Next Debug Steps

- Player script uses `find_child` after one frame delay — camera/raycast may be null on first input frame (benign, resolves itself)
- `ceiling_fan.gd` written but not yet attached to the fan node in scene (attach manually or wire in `main_room.gd`)
- Room geometry not yet tested visually — first run shows peach background correctly, geometry render TBD
- `world_env.tres` unused — environment is built inline in `main_room.gd._setup_environment()`


## Mita Live (voice + agent)

- `scripts/mita_live.gd` — realtime voice over a raw WebSocket to the Gemini Live API (`BidiGenerateContent`, v1beta).
  Mic 16 kHz PCM16 in, 24 kHz PCM out, lip-sync, subtitles, session resumption, reconnect, game events to the model.
- `scripts/mita_agent.gd` — tool declarations + executors (walk_to, come_to_me, follow_me, make_coffee, get_snack,
  set_atmosphere, curtains, emote, remember, get_house_state, stop_current_task) plus built-in Google Search.
- `scripts/mita.gd` — body API the tools call (`start_goto`, `emote`, `follow_player`, `talk_amp`, `chore_finished`).
- Key: env `GEMINI_API_KEY` or `user://gemini_api_key.txt`. Model default `gemini-3.8-live` (env `GEMINI_LIVE_MODEL`),
  voice `Leda` (env `GEMINI_LIVE_VOICE`). Controls: hold **T** to talk, **Enter** to type.
- Test without a key: `python3 tools/mock_gemini_live.py 8765` then run Godot with `MITA_LIVE_URL=ws://127.0.0.1:8765`.
- Memory of the player is stored in `user://mita_memory.json` and fed into the system prompt.
- Agent tools added later: bring_item (fetch a book/cup/food and hand it over or put it on a nearby table), find_items,
  make_coffee(deliver: table|hand|myself), music (cassette deck), come_sit / stand_up (uses the game's SitIdle clip on the
  sofa/chair slots), plus A* path planning in `mita.gd` (`_astar`, `_plan_leg`) so she walks around furniture.
- Spatial voice: `mita_live.gd::_update_spatial` — follows her head, muffled/quieter through walls and closed doors.

## VR (phone in a cardboard box)
- `scripts/vr_bridge.gd` + `vr/index.html`: press **F10** (or run with `MITA_VR=1`) to serve side-by-side stereo JPEG frames over
  plain HTTP on port 8484; the phone page applies lens distortion, sends its gyro back, a tap toggles walking.
- Chrome on Android hides the gyro on http pages: enable `chrome://flags/#unsafely-treat-insecure-origin-as-secure` for the printed address.
