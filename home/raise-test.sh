#!/bin/sh
# Check home/scripts/raise's pick/cycle logic against a fake hyprctl. Run: sh home/raise-test.sh
set -e
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cat >"$d/hyprctl" <<'EOF'
#!/bin/sh
case $1 in clients) echo "$CLIENTS" ;; dispatch) echo "$2" | grep -o 'address:0x[0-9a-f]*' >"$LOG" ;; esac
EOF
printf '#!/bin/sh\nshift; echo launch "$@"\n' >"$d/uwsm-app"
chmod +x "$d/hyprctl" "$d/uwsm-app"
export PATH="$d:$PATH" LOG="$d/log"
raise="$(dirname "$0")/scripts/raise"
c() { echo "{\"address\":\"$1\",\"class\":\"$2\",\"focusHistoryID\":$3}"; }

# no match focused: go to most recently used match
export CLIENTS="[$(c 0xa term 0),$(c 0xb Code 2),$(c 0xc code 1)]"; bash "$raise" '^code$' code; out=$(cat "$LOG")
[ "$out" = address:0xc ] || { echo "MRU: got $out"; exit 1; }
# match focused: cycle to least recently used match
export CLIENTS="[$(c 0xa code 0),$(c 0xb Code 2),$(c 0xc code 1)]"; bash "$raise" '^code$' code; out=$(cat "$LOG")
[ "$out" = address:0xb ] || { echo "cycle: got $out"; exit 1; }
# nothing matches: launch
export CLIENTS="[$(c 0xa term 0)]"; out=$(bash "$raise" '^code$' code --new-window)
[ "$out" = "launch code --new-window" ] || { echo "launch: got $out"; exit 1; }
echo ok
