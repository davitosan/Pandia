# Changelog

## 1.0.12

- No changes in this addon; version matches the other Pandia addons

## 1.0.11

Initial release for WoW Forever.

- Metronome for lava, slime and fire on the ground: one beat per damage tick, with a green jump zone. A mob's fire spells (Fireball, Flamestrike) and the burns they leave are told apart from lava and ignored
- The jump zone is shifted by your ping and by the ~0.7s the server takes to show damage (measured in game). Every hit resyncs the beat, and the real tick length (about 2.02s) is learned from your hits, so the beat does not drift
- Self-tuning: the jump zone learns from your own dodges and hits (when you pressed jump and when you landed) and moves to where your dodges happen, saved between sessions. "Too early" / "Too late" shows under the metronome after a hit, and the first session shows a one-line hint
- Display styles (Display → Style): Scrolling beats (default, beats in your class color), Slider, Fill and reset, Closing ring, Pulse
- Layout for Scrolling beats, Slider and Fill: horizontal or vertical, jump at either end; the Slider can also jump at both ends; Closing ring and Pulse can shrink or grow
- Dodged / hit marks for each tick, JUMP text, and a sound when the jump zone opens (same sound list, channels and Preview button as Quest Markers)
- Live preview of the chosen style on the Display page
- Test mode (a start/stop toggle that turns itself off after 60s) to place the metronome and practice on land; real lava during a test switches to a normal session
- Options under Esc → Options → AddOns: Display, Timing, Alerts, Minimap
