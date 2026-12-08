# Changelog

## Unreleased

Initial release for WoW Forever.

- Metronome for lava, slime and fire on the ground: a vertical bar whose marker bounces up and lands on the bottom once per damage tick, with the jump window as a green zone at the bottom
- The window is shifted by your ping, the press point includes the ~0.7s the server shows damage late (measured in game), every hit resyncs the beat, and the real tick length (about 2.02s) is learned from your hits, so it does not drift into a plain 2s metronome
- Six display styles (Display → Style): Bounce, Side to side, Closing ring, Fill and reset, Pulse, Scrolling beats
- Dodged / hit marks for each tick, optional sound and JUMP text when the window opens
- Test mode (a start/stop toggle) to place the metronome and practice on land
- Options under Esc → Options → AddOns: Display, Timing, Alerts, Minimap
