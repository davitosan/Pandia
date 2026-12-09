# Changelog

## Unreleased

Initial release for WoW Forever.

- Metronome for lava, slime and fire on the ground: a vertical bar whose marker bounces up and lands on the bottom once per damage tick, with the jump window as a green zone at the bottom
- The window is shifted by your ping, the press point includes the ~0.7s the server shows damage late (measured in game), every hit resyncs the beat, and the real tick length (about 2.02s) is learned from your hits, so it does not drift into a plain 2s metronome
- Display styles (Display → Style): Scrolling beats (default, beats in your class color), Slider, Fill and reset, Closing ring, Pulse
- Layout for Scrolling beats, Slider and Fill: horizontal or vertical, jump at either end; the Slider can also jump at both ends; Closing ring and Pulse can shrink or grow
- Dodged / hit marks for each tick, JUMP text when the window opens, and an optional sound (same list, channel and Preview button as Quest Markers) played when the window opens or when the marker lands
- Live preview of the chosen style on the Display page
- Test mode (a start/stop toggle that turns itself off after 60s) to place the metronome and practice on land
- Options under Esc → Options → AddOns: Display, Timing, Alerts, Minimap
