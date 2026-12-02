# MiSide Shell

A fan-made 3D "desktop" in Mita's apartment from **MiSide**: walk around, sit, lie on the bed, and talk to Mita by
voice (Gemini Live). Built with Godot 4.7 (GL Compatibility).

## Disclaimer
This is an unofficial, non-commercial fan project. **MiSide, Mita, the apartment, characters, models, textures and
audio belong to AIHASO / the MiSide developers and publishers.** They are included here only for private sharing
among friends and are not licensed for any other use. If you are a rights holder and want this removed, open an
issue and it will be taken down. Please support the original game. Only the GDScript/shader code under
`project/scripts`, `project/shaders` and `project/vr` is original work.

## Play
Download the zip for your OS from Releases, unzip, run `MiSide-Shell`.
Controls: WASD walk, mouse look, E interact, ESC release mouse, hold T to talk, Enter to type, Shift+C reconnect voice,
F10 phone-VR server.

Mita's voice needs your own free Gemini API key (https://aistudio.google.com): set env `GEMINI_API_KEY`, or put the key
in `gemini_api_key.txt` in the game's user folder (Windows: `%APPDATA%\Godot\app_userdata\MiSide Shell\`,
Linux: `~/.local/share/godot/app_userdata/MiSide Shell/`).

## Run from source
`godot project/project.godot` (Godot 4.7.2). See CLAUDE.md for details.
