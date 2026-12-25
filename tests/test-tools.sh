#!/bin/bash
# Runs the tools behind every tab but Clean against a made-up system.
set -u
script=$(realpath "$(dirname "$0")/../pc-tools.sh")
box=$(mktemp -d)
home="$box/home"; bin="$box/bin"; root="$box/root"
mkdir -p "$home/.config/autostart" "$home/.config/systemd/user/default.target.wants" "$bin" "$root"/{proc,etc/xdg/autostart}
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
run() { HOME="$home" PATH="$bin:$PATH" PC_TOOLS_TEST_ROOT="$root" PC_TOOLS_GRACE=0.3 XDG_CURRENT_DESKTOP=Hyprland bash "$script" "$@"; }
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$bin/$1"; chmod +x "$bin/$1"; }

# --- storage
big() { mkdir -p "$(dirname "$1")"; fallocate -l "$2" "$1"; }
steam="$home/.local/share/Steam/steamapps"
game() { mkdir -p "$steam"; printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"name"\t\t"%s"\n\t"installdir"\t\t"%s"\n}\n' "$1" "$2" "$3" > "$steam/appmanifest_$1.acf"; }
game 1 'A "Fine" Game' fine; big "$steam/common/fine/deep/er/data" 300M; big "$steam/compatdata/1/pfx" 50M
game 2 "Proton 9" proton; big "$steam/common/proton/x" 210M
game 3 "Escape" ../../../../Documents
big "$home/Games/Big Game/.egstore/x" 1M; big "$home/Games/Big Game/a.ucas" 400M; big "$home/Games/Other/b" 220M
big "$home/.android/avd/phone.avd/disk" 260M; big "$home/.config/notes/db" 230M; big "$home/.oddtool/x" 240M
big "$home/.cache/huge" 500M; big "$home/.local/share/Trash/files/old" 300M
big "$home/Videos/film & co #1 100%.mkv" 130M; big "$home/Videos/small.mkv" 5M; big "$home/<img src=x>.iso" 120M
big "$home/Projects/one" 90M; big "$home/Projects/two" 90M; big "$home/Projects/three" 90M
big "$box/outside.iso" 120M; ln -s "$box/outside.iso" "$home/link.iso"; ln -s "$box" "$home/linkdir"; big "$home/bad"$'\n'"name" 105M
out=$(run storage)
has() { jq -e --arg n "$1" --arg k "$2" --argjson mb "$3" 'any(.items[]; .name == $n and .kind == $k and (.size / 1048576 | floor) >= $mb and (.size / 1048576 | floor) <= $mb + 1)' >/dev/null <<<"$out"; }
ok "a Steam game has its name and all its folders" 'has "A \"Fine\" Game" steam 350'
ok "Proton counts as Steam, the game does not" 'has Steam steam-itself 210'
ok "a game folder is named, with its launcher" 'has "Big Game" epic 401 && has Other game 220'
ok "known tools and app data" 'has "" emulator 260 && has notes appdata 230 && has .oddtool hidden 240'
ok "your big files are listed one by one" 'has "film & co #1 100%.mkv" file 130 && has "<img src=x>.iso" file 120'
ok "a big folder of small files is listed" 'has Projects folder 270'
ok "caches, trash, links and small things are not" '[[ $(jq ".items|length" <<<"$out") == 10 ]]'
ok "nothing is counted twice" 'jq -e "([.items[].size]|add) <= .total" >/dev/null <<<"$out"'
ok "each goes in the right group" '[[ $(jq -c "[.items[]|.group]|group_by(.)|map([.[0],length])" <<<"$out") == "[[\"apps\",4],[\"files\",3],[\"games\",3]]" ]]'
big "$home/Tools/Thing.AppImage" 105M
ok "an AppImage counts as an app" '[[ $(run storage | jq -r ".items[]|select(.kind==\"appimage\")|.name+\" \"+.group") == "Thing.AppImage apps" ]]'
ok "biggest first" 'jq -e "[.items[].size] as \$s | \$s == (\$s|sort|reverse)" >/dev/null <<<"$out"'
stub uwsm-app 'echo "$*" >> "'"$box"'/started"'
run open steam; sleep 0.3
ok "opens a launcher it knows" '[[ $(cat "$box/started") == "-- gtk-launch steam.desktop" ]]'
for bad in foot 'steam; id' ../steam ''; do run open "$bad" >/dev/null 2>&1; rc=$?; ok "refuses to open '$bad'" '[[ $rc == 2 ]]'; done
stub busctl 'echo "${@: -2:1}" >> "'"$box"'/shown"; [[ ! -e "'"$box"'/nofm" ]]'
stub xdg-open 'echo "$1" >> "'"$box"'/opened"'
run show "$home/Videos/film & co #1 100%.mkv"
ok "shows a file by a safe address" '[[ $(cat "$box/shown") == "file://$home/Videos/film%20%26%20co%20%231%20100%25.mkv" ]]'
touch "$box/nofm"; run show "$home/Videos/film & co #1 100%.mkv"
ok "or opens its folder" '[[ $(cat "$box/opened") == "$home/Videos" ]]'
for bad in "$box/outside.iso" "$home/link.iso" "$home/Videos/../../outside.iso" "$home" "$home/linkdir" /etc/passwd ''; do
  run show "$bad" >/dev/null 2>&1; rc=$?; ok "refuses to show '${bad#"$box"}'" '[[ $rc == 2 ]]'
done
ok "looking at storage deletes nothing" '[[ -e "$home/Videos/film & co #1 100%.mkv" && -e "$home/Videos/small.mkv" && -e "$box/outside.iso" ]]'

rm -rf -- "$home/Games" "$home/.cache" "$home/.local/share"

# --- apps
mkdir -p "$root/usr/share/applications"
menu() { printf '[Desktop Entry]\nName=%s\n%s\n' "$2" "${3:-}" > "$root/usr/share/applications/$1.desktop"; }
menu editor "My Editor"; menu game "Game"; menu foot "Terminal"; menu lib "Lib"; menu needed "Needed"; menu hiddenapp "Hidden" NoDisplay=true; menu omarchy-x "X"
stub omarchy-pkg-defaults '[[ -e "'"$box"'/nodefaults" ]] && exit 1; printf "foot\nbash\n"'
stub pacman 'case "$1" in
  -Ql) for p in editor game foot lib needed hiddenapp omarchy-x; do echo "$p /usr/share/applications/$p.desktop"; done; echo "bash /usr/bin/bash";;
  -Qi) shift 2; for p in "$@"; do r=None; why="Explicitly installed"; size="10.00 MiB"; [[ $p == needed ]] && r=game; [[ $p == lib ]] && why="Installed as a dependency for another package"; [[ $p == game ]] && size="1.50 GiB"
    printf "Name            : %s\nRequired By     : %s\nInstalled Size  : %s\nInstall Reason  : %s\n\n" "$p" "$r" "$size" "$why"; done;;
esac'
stub omarchy-launch-floating-terminal-with-presentation 'echo "$*" >> "'"$box"'/terminal"'
ok "lists added apps only, biggest first" '[[ $(run apps | jq -c "[.items[]|[.id,.name,.size]]") == "[[\"game\",\"Game\",1610612736],[\"editor\",\"My Editor\",10485760]]" ]]'
for bad in foot bash lib needed omarchy-x hiddenapp 'game; rm -rf ~' '--noconfirm' '$(id)' ''; do
  run uninstall "$bad" >/dev/null 2>&1; rc=$?; ok "refuses to uninstall '$bad'" '[[ $rc == 2 ]]'
done
touch "$box/nodefaults"; run apps >/dev/null 2>&1; rc=$?; ok "lists nothing when Omarchy's own apps are unknown" '[[ $rc == 1 ]]'; rm "$box/nodefaults"
ok "nothing was opened by a refusal" '[[ ! -e "$box/terminal" ]]'
run uninstall game; sleep 0.3
ok "uninstalling asks first, in a terminal" '[[ $(cat "$box/terminal") == "sudo pacman -Rns game" ]]'

# --- startup
stub systemctl '
units="'"$home"'/.config/systemd/user"; echo "$*" >> "'"$box"'/systemctl"
case "$*" in
  *Description*) echo "About it";;
  *LoadState*) echo loaded;;
  "--user disable"*) rm -f "$units/default.target.wants/${!#}";;
  "--user enable"*) ln -s /x "$units/default.target.wants/${!#}";;
  "--user is-enabled"*) [[ -L "$units/default.target.wants/${!#}" ]] && echo enabled || echo disabled;;
esac'
a="$home/.config/autostart"; u="$home/.config/systemd/user"
printf '[Desktop Entry]\nName=Mine <img src=x>\nExec=mine --tray\nX-Own=1\n\n[Desktop Action a]\nName=Other\n' > "$a/mine.desktop"; cp "$a/mine.desktop" "$box/mine.before"
printf '[Desktop Entry]\nName=Tray\nExec=tray\n' > "$root/etc/xdg/autostart/tray.desktop"
printf '[Desktop Entry]\nName=Gnome only\nOnlyShowIn=GNOME;\n' > "$root/etc/xdg/autostart/gnome.desktop"
printf '[Desktop Entry]\nName=Not here\nNotShowIn=KDE;Hyprland;\n' > "$root/etc/xdg/autostart/nothere.desktop"
printf '[Desktop Entry]\nName=Internal\nNoDisplay=true\n' > "$root/etc/xdg/autostart/internal.desktop"
printf '[Desktop Entry]\nName=Hidden\n' > "$root/etc/xdg/autostart/hidden.desktop"; echo Hidden=true > "$a/hidden.desktop"
ln -s "$box/mine.before" "$a/linked.desktop"
for s in mybot pipewire-pulse omarchy-sleep-lock omarchy-nap bt-agent; do ln -s /x "$u/default.target.wants/$s.service"; done
echo '[Service]' > "$u/omarchy-nap.service"
ids() { run startup | jq -r '[.items[]|"\(.id)=\(.on)"]|sort|join(" ")'; }
ok "lists what starts, and nothing the desktop needs" '[[ $(ids) == "app:mine.desktop=true app:tray.desktop=true service:mybot.service=true service:omarchy-nap.service=true" ]]'
for bad in app:hidden.desktop app:linked.desktop service:pipewire-pulse.service service:omarchy-sleep-lock.service 'app:../../x' '' 'service:--now'; do
  run startup-set "$bad" off >/dev/null 2>&1; rc=$?
  ok "refuses to turn off '$bad'" '[[ $rc == 2 ]]'
done
for id in app:mine.desktop app:tray.desktop service:mybot.service; do
  run startup-set "$id" off; rc=$?
  ok "$id turns off and stays listed" '[[ $rc == 0 && $(ids) == *"$id=false"* ]]'
done
ok "both files are really hidden" 'grep -qx Hidden=true "$a/mine.desktop" && grep -qx Hidden=true "$a/tray.desktop"'
ok "the service is off, not stopped" '[[ ! -L "$u/default.target.wants/mybot.service" ]] && ! grep -qE "stop|--now" "$box/systemctl"'
for id in app:mine.desktop app:tray.desktop service:mybot.service; do
  run startup-set "$id" on; rc=$?
  ok "$id turns back on" '[[ $rc == 0 && $(ids) == *"$id=true"* ]]'
done
ok "the user's own file is exactly as before" 'cmp -s "$a/mine.desktop" "$box/mine.before"'
ok "no leftovers" '[[ ! -e "$a/tray.desktop" && -z $(ls -A "$a" | grep pc-care) && ! -s "$home/.local/state/omarchy-pc-care/startup-off" ]]'

# --- running
# True once all of these processes have ended, within two seconds.
gone() { local pid i; for pid; do for i in {1..20}; do kill -0 "$pid" 2>/dev/null || continue 2; sleep 0.1; done; return 1; done; }
slice="$root/sys/fs/cgroup/user.slice/user-$UID.slice/user@$UID.service"
sleep 300 & editor=$!; sleep 300 & tray=$!; sleep 300 & system=$!; sleep 300 & helper=$!
trap 'kill $editor $tray $system $helper 2>/dev/null; rm -rf -- "$box"' EXIT
app() { mkdir -p "$slice/$1" "$root/proc/$2"; echo "$2" >> "$slice/$1/cgroup.procs"; echo "$3" > "$root/proc/$2/comm"; printf 'Pss: %s kB\n' "$4" > "$root/proc/$2/smaps_rollup"; }
app app.slice/app-a.scope "$editor" editor 2000; app app.slice/app-b.scope "$tray" 'odd "name' 1000
app session.slice/wm.service "$system" quickshell 9000; app 'app.slice/app-Hyprland-omarchy\x2dthing.scope' "$helper" helper 10
stub hyprctl 'case "$1" in clients) [[ -e "'"$box"'/nohypr" ]] && exit 1; [[ -e "'"$box"'/nowindow" ]] && { echo "[]"; exit; }; echo "[{\"pid\":'"$editor"',\"address\":\"0xabc1\",\"class\":\"org.Edit or;(x)\"},{\"pid\":'"$system"',\"address\":\"0xbad\",\"class\":\"\"}]";; dispatch) echo "$2" >> "'"$box"'/dispatch";; esac'
ok "lists apps only, biggest first" '[[ $(run running | jq -c "[.items[]|[.id,.size,.windows]]") == "[[\"editor\",2048000,1],[\"odd \\\"name\",1024000,0]]" ]]'
for bad in quickshell helper "$editor" '' 1; do
  run close "$bad" >/dev/null 2>&1; rc=$?; ok "refuses to close '$bad'" '[[ $rc == 2 ]]'
done
run close editor; sleep 1.5
ok "an app that keeps its window is asked, not killed" '[[ $(cat "$box/dispatch") == "hl.dsp.window.close({ window = \"address:0xabc1\" })" ]] && kill -0 $editor'
run close 'odd "name'
ok "a background app is ended, others go on" 'gone $tray && kill -0 $editor && kill -0 $system && kill -0 $helper'
sleep 300 & shim=$!; sleep 300 & real=$!; sleep 300 & child=$!
trap 'kill $editor $tray $system $helper $shim $real $child 2>/dev/null; rm -rf -- "$box"' EXIT
app app.slice/app-com.maker.Game-77.scope "$shim" game 10; app app.slice/app-com.maker.Game-77.scope 999999 x86_64-linux-gn 10
app app.slice/app-com.maker.Game-77.scope "$real" game 500; app app.slice/app-com.maker.Game-77.scope "$child" game 500
echo "PPid: 1" > "$root/proc/$shim/status"; echo "PPid: 999999" > "$root/proc/$real/status"; echo "PPid: $real" > "$root/proc/$child/status"
run close game
ok "an app inside a launcher is really quit" 'gone $shim $real'
ok "its helpers are left for it to end" 'kill -0 $child'
sed -i "/^$shim$/d" "$slice/app.slice/app-com.maker.Game-77.scope/cgroup.procs"
ok "an app is known by its other names too" '[[ $(run running | jq -c "[.items[]|select(.aliases!=[])|[.id,.aliases]]|sort") == "[[\"editor\",[\"org.Editorx\"]],[\"game\",[\"com.maker.Game\"]]]" ]]'
ok "a leftover launcher does not rename the app" '[[ $(run running | jq -c "[.items[].id]") == *"\"game\""* && $(run running) != *linux-gn* ]]'
run close editor; touch "$box/nohypr"; sleep 1.5; rm "$box/nohypr"
ok "an app is left alone when its windows are unknown" 'kill -0 $editor'
run close editor; touch "$box/nowindow"
ok "an app that hides in the background is quit" 'gone $editor && kill -0 $system'
ok "never forces" '! grep -qE "kill +-(9|KILL)|SIGKILL|pkill|killall" "$script"'
exit $fail
