# Native Direct Video regression

The board starts VSync at the bottom of its 640 × 256 picture. At the default
position the Direct Video window closes two lines early. In native Direct Video
the output stage delays VSync ten lines, leaving two lines at the earliest
vertical setting (−8). This changes the sync reference for any output sharing
that signal while Direct Video is enabled. Reset the old +2 workaround to 0.
The interlaced path and operation with Direct Video disabled retain their
existing timing. Negative native offsets with Direct Video disabled can still
put VSync inside the picture.

## Full core

With the normal MSYS2 UCRT64 toolchain and the two generated ROM streams in
build/, run from the project root on Windows.

```sh
python tools/test_mister_integration.py native_dv vmode
```

The native_dv test loads the game ID from the stream and sets the native bit.
It changes V from 0 to −8 to +7, waits four frames each time and measures two.
It checks active pixels against the board, sync periods and the vertical
window from sim/dv_window.v, then swaps to the interlaced picture and back
and turns Direct Video off. It writes one raw board frame per game in the
local build directory. These traces contain game imagery and stay local.
The vmode test checks that MiSTer remeasures the position after an offset change.

## Sweep

With the same toolchain, after the native_dv test.

```sh
python tools/test_native_window.py
```

Expected per game: 96 settings and zero failures. Columns in order are width
adjustment enabled, H offset, V offset, visible lines before windowing, active
samples, samples outside the window, samples during VSync, mismatched pixels,
and HSync count. The width adjustment uses its neutral value to exercise both
line-buffer paths while preserving the original pixels.

To check the detector, the script also runs with the ten-line adjustment
disabled and expects 60 failing settings per game. H offsets are −8, 0 and +7.
V covers every integer from −8 to +7. The test replays the board frame through
deathrac_video and the Direct Video window, measuring the sixth frame. It
does not emulate the external scaler or check lock during transitions.

## Hardware check

With Direct Video on, scan doubling off and the scaler's own crop disabled,
check both edges of the native picture at V 0, −8 and +7. Verify lock after
changing offsets and switching between native and interlaced output.
