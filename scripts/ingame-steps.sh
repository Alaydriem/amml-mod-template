# The steps of __MOD__'s in-game run, for amml's runner (docs/ingame.md in amml). The logs are `loader`, `modmanager`
# and `__MOD__`. Add the mod's actions to ingame_play and its proof lines to ingame_check.

ingame_play() {
  wait_line __MOD__ "first tick" 180 || true
}

ingame_check() {
  check __MOD__ "first tick" "first tick"
  return 0
}
