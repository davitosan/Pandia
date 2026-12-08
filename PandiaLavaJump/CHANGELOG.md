# Changelog

## Unreleased

Initial release for WoW Forever.

- Metronome for lava, slime and fire on the ground: a marker bounces end to end once per damage tick, with a jump window at each end
- The window is shifted by your ping, every hit resyncs the beat, and the real tick length (about 2.02s) is learned from your hits, so it does not drift into a plain 2s metronome
- Dodged / hit marks for each tick, optional sound and JUMP text when the window opens
- Test mode to place the metronome and practice on land
- Options under Esc → Options → AddOns: Display, Timing, Alerts, Minimap
