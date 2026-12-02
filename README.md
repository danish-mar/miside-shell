# MiSide Shell

A fan-made 3D desktop inside Mita's apartment from **MiSide** — walk around the apartment, run real Windows/Linux desktop & browser apps inside 3D screens and books, customize graphics (NVIDIA RTX/DLSS/Reflex or `iGPU` low-res mode), switch between 9 Mita variants, and talk to Mita by voice (Gemini Live). Built with **Godot 4.7.2 (Forward+ Vulkan)**.

![Living Room](docs/screenshots/living_room.png)

## Screenshots

| Pause Menu & Graphics (`RTX / DLSS / iGPU`) | 3D Mita Wardrobe (`F3`) |
| :---: | :---: |
| ![Pause Menu](docs/screenshots/pause_menu.png) | ![Mita Showcase](docs/screenshots/mita_showcase.png) |

| Window Sunflare & Sunbeams |
| :---: |
| ![Window Sunflare](docs/screenshots/window_sunflare.png) |

## Features
- **Real Apps Inside 3D World (Windows & Linux):**
  - Open any **shelf book** to launch installed desktop apps (`PowerShell`, `Chrome`, `Firefox`, `Edge`, `VS Code`, `Blender`, `Notepad`, `OBS`, etc.) rendered live onto the 3D pages via `miside_app_bridge.exe` / `miside_app_bridge`.
  - Turn on the **Living Room / Kitchen TVs** (YouTube in Chrome/Edge) or the **Bedroom PC** (Firefox/Zen) with interactive mouse/keyboard input and `Shift+F` fullscreen zoom.
- **MiSide Pause Menu (`Esc`):**
  - Frosted backdrop blur, MiSide pause audio (`stream_paused` resume), and GTA-style smooth `Engine.time_scale` slow-motion transition.
  - **Graphics Presets & Controls:** One-click `iGPU`, `Low`, `Med`, `High`, `Ultra`, and `RTX Max` presets, NVIDIA **DLSS / DLAA** (Presets Default/J/K/L/M), **NVIDIA Reflex**, **Display Resolution** (`960x540` up to `Native`), **3D Render Scale** (`40%–150%`), Shadows, SSAO, SSIL, SSR, Motion Blur, and VSync.
- **9 Mita Variants, Expressions & Animations:**
  - Press **`F3`** (or open **3D Showcase** in Pause → Game Settings) to pick between `Ponytail`, `Sleepy`, `Long-Haired`, `Short-Hair`, `Cap`, `Glasses`, `Bob-Cut`, `Twin-Tails`, and `Hairclip` Mita with live 3D intro animations.
  - Switch Mita's **facial expression** (`Happy`, `Excited`, `Playful`, `Yandere`, `Puff Cheeks`, `Tongue Out`, etc.) and **pose/action** (`Hello`, `Cheerful`, `Selfie`, `Monitor`, `Oi`, `Gift`, `Wait`) from the Pause Menu, with 3D spatial wood/carpet footsteps.
- **Atmospheric Lighting:**
  - Dynamic weather presets (`Shift+F7`: Golden Sunset, Clear Afternoon, Rainy, Night, etc.), window sunbeams with dust motes, and an occlusion-aware optical sunflare through sunlit windows.

## Controls
- **`WASD` / Mouse:** Walk & look around
- **`E` / `LMB` / `F`:** Interact (doors, curtains, chairs, bed, shelf app books, TVs, Bedroom PC, coffee maker)
- **`Shift+F` / `C`:** Zoom into / close active screen or book app
- **`Esc`:** Pause Menu (release cursor / settings)
- **`F3`:** Open 3D Mita Wardrobe
- **`Shift+F7`:** Cycle weather & lighting presets
- **`T` (hold) / `Enter`:** Voice / text chat with Mita (`Shift+C` to reconnect voice)
- **`F10`:** Phone-VR server

## Voice Setup (Optional)
Mita's voice uses your own free Gemini API key (<https://aistudio.google.com>): set environment variable `GEMINI_API_KEY`, or save it in `gemini_api_key.txt` inside the user data directory:
- **Windows:** `%APPDATA%\Godot\app_userdata\MiSide Shell\`
- **Linux:** `~/.local/share/godot/app_userdata/MiSide Shell/`

## Run from Source
1. Open or run with **Godot 4.7.2**:
   ```powershell
   godot --path project
   ```
2. On Windows, the offscreen app bridge binary (`project/bin/miside_app_bridge.exe`) is compiled from `tools/miside_app_bridge_win.cs`.
3. See [CLAUDE.md](CLAUDE.md) for architecture details.

## Disclaimer
This is an unofficial, non-commercial fan project. **MiSide, Mita, the apartment, characters, models, textures and audio belong to AIHASO / the MiSide developers and publishers.** The Sketchfab Mita variants in `project/assets/mitas/` are CC-BY 4.0 (see `project/assets/credits/` and in-game credits). Please support the original game. Only the GDScript/shader/bridge code under `project/scripts`, `project/shaders`, `project/vr`, and `tools` is original work.
