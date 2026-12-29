derive_pll_clocks
derive_clock_uncertainty

# core specific constraints

# game_dr selects Death Race or Derby. It is written once, by the first byte of the ROM
# download, and the game is held in reset for the whole download, so it never changes while
# the game runs and no path from it needs to settle in one clock.
set_false_path -from [get_registers {*|deathrac_game:game|game_dr}]
