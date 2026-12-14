# omarchy-hyprland-window-minimize [window-address], shadowing Omarchy's script (first on Hyprland's PATH), so every
# minimize (Super+M, gestures, titlebar button, apps' own minimize via hypr-genie) goes through the dock.
#   1. hypr-genie loaded: the dock reserves the window's tile and Hyprland genies the window into it
#   2. otherwise: the dock's own overlay animation (wmertens.dock minimize)
#   3. no shell, or not a regular workspace: Omarchy's script
real="$OMARCHY_PATH/bin/omarchy-hyprland-window-minimize"

if [[ -n ${1:-} ]]; then
  info=$(hyprctl clients -j | jq -c --arg a "$1" 'first(.[] | select(.address == $a))')
else
  info=$(hyprctl activewindow -j)
fi
read -r addr ws x y w h < <(jq -r '"\(.address // "") \(.workspace.id // 0) \(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' <<<"$info")
[[ -n $addr && $ws -ge 1 ]] || exec "$real" "$@"

# Without a dock there is nowhere to bring a window back from (as Omarchy's script).
[[ $(omarchy-dock visibility) != "off" ]] || exit 0

if [[ $(hyprctl genie ping 2>/dev/null) == ok* ]] &&
  tile=$(omarchy-shell omarchy.dock claimTile "$addr" "$x" "$y" "$w" "$h" 2>/dev/null) && [[ -n $tile ]]; then
  # Omarchy remembers which workspace a minimized window came from.
  for tag in $(jq -r '(.tags // [])[] | select(test("^omarchy-minimized-from-[0-9]+$"))' <<<"$info"); do
    hyprctl dispatch "hl.dsp.window.tag({ tag = \"-$tag\", window = \"address:$addr\" })" >/dev/null
  done
  hyprctl dispatch "hl.dsp.window.tag({ tag = \"+omarchy-minimized-from-$ws\", window = \"address:$addr\" })" >/dev/null
  # shellcheck disable=SC2086 # the tile is four numbers
  if [[ $(hyprctl genie minimize "$addr" $tile) == ok* ]]; then
    # Focus would otherwise stay with the minimized window, and the next window opened would join it.
    hyprctl dispatch "hl.dsp.focus({ workspace = \"$ws\" })" >/dev/null
    exit 0
  fi
fi

omarchy-shell omarchy.dock minimize "$addr" "$x" "$y" "$w" "$h" 2>/dev/null && exit 0
exec "$real" "$@"
