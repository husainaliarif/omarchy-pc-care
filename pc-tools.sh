#!/bin/bash
# Every tab but Clean.
#
#   pc-tools.sh storage                what fills the home folder, by game and app, as JSON
#   pc-tools.sh show <path>            show a file or folder in the file manager
#   pc-tools.sh open <app>             start the app that manages a game or its files
#   pc-tools.sh apps                   installed apps and their size, as JSON
#   pc-tools.sh uninstall <package>    open a terminal where pacman asks first
#   pc-tools.sh startup                what starts at login, as JSON
#   pc-tools.sh startup-set <id> on|off
#   pc-tools.sh running                open apps and their memory, as JSON
#   pc-tools.sh close <id>             ask one of those apps to close
#
# Ids are only ever looked up in the list this script makes itself. Nothing here
# deletes a file, uses the network, or kills a program by force. Only pacman, in
# its own terminal, asks for a password.
set -u
export LC_ALL=C
shopt -s nullglob

[[ ${HOME:-} == /?* && -d $HOME ]] || { echo "HOME is not set to a folder" >&2; exit 1; }
STATE="$HOME/.local/state/omarchy-pc-care"
OFF_LIST="$STATE/startup-off"
AUTOSTART="$HOME/.config/autostart"
UNITS="$HOME/.config/systemd/user"
MARK="X-PC-Care-Off=true"
# Lets the tests stand in their own /proc, /sys and /etc.
ROOT=${PC_TOOLS_TEST_ROOT:-}

# ---------------------------------------------------------------- storage

# One value from a Steam manifest: "key"  "value"
steam_value() { sed -n 's/^[[:space:]]*"'"$1"'"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$2" | head -n 1; }

# Folders this script knows, as: path, kind, name, app that manages it.
# A second folder of the same game has the kind "part" and the first one's path
# as its name.
known_places() {
  local steam=.local/share/Steam heroic=heroic file name folder id dir app
  [[ -d $HOME/.var/app/com.heroicgameslauncher.hgl ]] && heroic=com.heroicgameslauncher.hgl
  for file in "$HOME/$steam"/steamapps/appmanifest_*.acf; do
    name=$(steam_value name "$file"); folder=$(steam_value installdir "$file"); id=$(steam_value appid "$file")
    [[ -n $name && -n $folder && $folder != */* && $id =~ ^[0-9]+$ ]] || continue
    # What Steam needs to run games is counted as Steam itself.
    case $name in Proton*|"Steam Linux Runtime"*|Steamworks*) continue ;; esac
    printf '%s\tsteam\t%s\tsteam\n' "$steam/steamapps/common/$folder" "$name"
    printf '%s\tpart\t%s\t\n' "$steam/steamapps/compatdata/$id" "$steam/steamapps/common/$folder"
  done
  for dir in "$HOME"/Games/*/ "$HOME"/Games/Heroic/*/; do
    dir=${dir%/}; name=${dir##*/}
    [[ -L $dir || $dir == "$HOME/Games/Heroic" ]] && continue
    if [[ -d $dir/.egstore ]]; then app=epic-games-launcher
    elif [[ $dir == "$HOME"/Games/Heroic/* ]]; then app=$heroic
    else app=""; fi
    printf '%s\t%s\t%s\t%s\n' "${dir#"$HOME"/}" "$([[ $app == epic* ]] && echo epic || { [[ -n $app ]] && echo heroic || echo game; })" "$name" "$app"
  done
  printf '%s\t%s\t%s\t%s\n' \
    "$steam" steam-itself Steam steam \
    .local/share/com.epicgames.eglv2 appdata "Epic Games Launcher" epic-games-launcher \
    .android/avd emulator "" android-studio \
    .android sdk-data "" "" \
    Android/Sdk sdk "" android-studio \
    .lmstudio/models models "" ai.elementlabs.lmstudio \
    .lmstudio appdata "LM Studio" "" \
    .ollama ollama Ollama "" \
    .gradle dev Gradle "" .npm dev npm "" .rustup dev Rust "" .cargo dev Cargo "" .local/share/mise dev mise ""
}

# Everything in the home folder, each byte counted once: a folder inside another
# listed one is taken off the outer one. Caches and trash belong to Clean.
storage_json() {
  local dir file
  {
    known_places | sed 's/^/place\t/'
    for dir in "$HOME"/*/; do
      dir=${dir%/}
      [[ -L $dir || $dir == "$HOME/Games" || $dir == "$HOME/Android" ]] && continue
      find "$dir" -xdev -type f -size +102399k ! -path $'*\n*' ! -path $'*\t*' -printf 'file\t%P\t%k\t'"${dir##*/}"'\n' 2>/dev/null
    done
    find "$HOME" -maxdepth 1 -type f -size +102399k ! -name $'*\n*' ! -name $'*\t*' -printf 'file\t%P\t%k\t\n' 2>/dev/null
    du -xk --max-depth=6 -- "$HOME" 2>/dev/null | sed 's/^/size\t/'
  } | iconv -c -f UTF-8 -t UTF-8 | awk -F '\t' -v OFS='\t' -v home="$HOME" '
    $1 == "place" { place[$2] = 1; kind[$2] = $3; name[$2] = $4; app[$2] = $5; next }
    $1 == "file"  { path = ($4 == "" ? "" : $4 "/") $2; place[path] = 1; size[path] = $3; kind[path] = "file"; name[path] = path; sub(/.*\//, "", name[path]); next }
    $1 == "size" && NF == 3 {
      if ($3 == home) { all = $2; next }
      if (index($3, home "/") != 1) next
      path = substr($3, length(home) + 2); size[path] = $2
      if (path in place) next
      count = split(path, part, "/")
      if (count == 1 && path !~ /^(\.local|\.config|\.cache|\.var|Games|Android)$/) kind[path] = (path ~ /^\./ ? "hidden" : "folder")
      else if (count == 2 && part[1] == ".config") kind[path] = "appdata"
      else if (count == 3 && part[1] == ".local" && part[2] == "share" && part[3] != "Trash") kind[path] = "appdata"
      else if (count == 3 && part[1] == ".var" && part[2] == "app") kind[path] = "appdata"
      else next
      place[path] = 1; name[path] = part[count]
    }
    END {
      for (path in place) {
        if (!(path in size)) continue
        own[path] += size[path]
        # The nearest listed folder around this one gives up its share.
        outer = path
        while (sub(/\/[^\/]*$/, "", outer)) if ((outer in place) && (outer in size)) { own[outer] -= size[path]; break }
      }
      for (path in place) if (kind[path] == "part" && (path in size) && (name[path] in size)) own[name[path]] += size[path]
      print "all", all
      for (path in place) {
        if (kind[path] == "part" || !(path in size)) continue
        if (own[path] >= (kind[path] == "file" ? 102400 : 204800)) printf "item\t%s\t%s\t%s\t%s\t%.0f\n", path, kind[path], name[path], app[path], own[path]
      }
    }' | jq -Rn --arg home "$HOME" '
      [inputs | split("\t")] as $rows
      | {total: (([$rows[] | select(.[0] == "all") | .[1] | tonumber] | first // 0) * 1024),
         items: ([$rows[] | select(.[0] == "item") | {id: ($home + "/" + .[1]), folder: ("~/" + .[1] | sub("/[^/]*$"; "")), kind: .[2], name: .[3][0:80], app: .[4], size: ((.[5] | tonumber) * 1024)}
           # Deleting an AppImage removes an app, so it is not one of your files.
           | if .kind == "file" and (.name | test("\\.appimage$"; "i")) then .kind = "appimage" else . end
           | .group = (if (.kind | IN("steam", "epic", "heroic", "game")) then "games" elif (.kind | IN("file", "folder")) then "files" else "apps" end)]
           | sort_by(-.size))}'
}

show_file() {
  local uri method=ShowItems
  [[ $1 == "$HOME"/* && $1 != */../* && -e $1 && ! -L $1 ]] || { echo "not in your home folder" >&2; exit 2; }
  uri=$(jq -rn --arg path "$1" '"file://" + ($path | split("/") | map(@uri) | join("/"))')
  [[ -d $1 ]] && method=ShowFolders
  # Opens a folder, or highlights a file where the file manager can, else opens its folder.
  busctl --user call org.freedesktop.FileManager1 /org/freedesktop/FileManager1 org.freedesktop.FileManager1 "$method" ass 1 "$uri" "" >/dev/null 2>&1 ||
    xdg-open "$([[ -d $1 ]] && echo "$1" || echo "${1%/*}")" >/dev/null 2>&1
}

open_app() {
  case $1 in
    steam|epic-games-launcher|heroic|com.heroicgameslauncher.hgl|android-studio|ai.elementlabs.lmstudio) ;;
    *) echo "not an app this opens: $1" >&2; exit 2 ;;
  esac
  setsid uwsm-app -- gtk-launch "$1.desktop" >/dev/null 2>&1 &
}

# ---------------------------------------------------------------- apps

# Apps the user added: packages installed on purpose that put something in the
# app menu, that nothing else needs, and that did not come with Omarchy.
apps_json() {
  local defaults owners
  defaults=$(omarchy-pkg-defaults 2>/dev/null) && [[ -n $defaults ]] || { echo "could not read Omarchy's own packages" >&2; exit 1; }
  # package <tab> desktop file, first one that shows in a menu
  owners=$(pacman -Ql 2>/dev/null | sed -n 's|^\([^ ]*\) \(/usr/share/applications/[^/]*\.desktop\)$|\1\t\2|p' |
    while IFS=$'\t' read -r package file; do
      file="$ROOT$file"
      [[ -f $file && $(entry NoDisplay "$file") != true && $(entry Hidden "$file") != true ]] || continue
      printf '%s\t%s\t%s\n' "$package" "${file##*/}" "$(entry Name "$file")"
    done | sort -u -t $'\t' -k1,1)
  [[ -n $owners ]] || { echo '{"items":[]}'; return; }
  cut -f1 <<<"$owners" | xargs pacman -Qi -- 2>/dev/null | awk -F ' +: ' '
    /^Name /           { name = $2 }
    /^Required By /    { needed = $2 }
    /^Installed Size / { split($2, part, " "); size = part[1] * 1024 ^ index("KMGT", substr(part[2], 1, 1)) }
    /^Install Reason / { if ($2 == "Explicitly installed" && needed == "None") printf "%s\t%.0f\n", name, size }' |
    jq -Rn --arg owners "$owners" --arg defaults "$defaults" '
      ($defaults | split("\n") | map({key: ., value: true}) | from_entries) as $own
      | ($owners | split("\n") | map(split("\t") | {key: .[0], value: {desktop: .[1], name: .[2]}}) | from_entries) as $menu
      | {items: ([inputs | split("\t") | {id: .[0], size: (.[1] | tonumber)}
          | select($own[.id] or (.id | startswith("omarchy")) | not)
          | . + {desktop: $menu[.id].desktop, name: ($menu[.id].name[0:60])}] | sort_by(-.size))}'
}

uninstall_app() {
  local id=$1
  [[ $id =~ ^[a-z0-9@_+][a-z0-9@._+-]*$ ]] &&
    apps_json | jq -e --arg id "$id" 'any(.items[]; .id == $id)' >/dev/null || { echo "not an app to uninstall: $id" >&2; exit 2; }
  # Without --noconfirm: pacman lists what would go and waits for a yes.
  omarchy-launch-floating-terminal-with-presentation "sudo pacman -Rns $id" >/dev/null 2>&1 &
}

# ---------------------------------------------------------------- startup

# One key from the [Desktop Entry] group.
entry() {
  awk -F= -v key="$1" '
    /^\[/ { inside = ($0 == "[Desktop Entry]"); next }
    inside && $1 == key { sub(/^[^=]*=/, ""); value = $0 }
    END { print value }' "$2"
}

# True when this desktop would start the entry.
applies() {
  local only not try desktops=":${XDG_CURRENT_DESKTOP:-Hyprland}:" name found=0
  only=$(entry OnlyShowIn "$1"); not=$(entry NotShowIn "$1"); try=$(entry TryExec "$1")
  if [[ -n $only ]]; then
    while read -r -d ';' name; do [[ -n $name && $desktops == *":$name:"* ]] && found=1; done <<<"$only;"
    (( found )) || return 1
  fi
  while read -r -d ';' name; do [[ -n $name && $desktops == *":$name:"* ]] && return 1; done <<<"$not;"
  [[ -z $try ]] || command -v "$try" >/dev/null
}

item() { jq -cn --arg id "$1" --arg name "$2" --arg hint "$3" --argjson on "$4" '{$id, name: $name[0:60], hint: $hint[0:120], $on}'; }

# The desktop keeps working without anything that gets past this.
essential() {
  case $1 in
    pipewire*|wireplumber*|xdg-*|gnome-keyring*|p11-kit*|dbus*|bt-agent*|gcr-*|uwsm*|wayland-*|hypridle*|hyprpolkit*|polkit*) return 0 ;;
    # A service with Omarchy's prefix is Omarchy's own unless the user added it.
    omarchy-*) [[ ! -f $UNITS/$1 ]] ;;
    *) return 1 ;;
  esac
}

startup_items() {
  local file base name unit seen=" " link
  for file in "$AUTOSTART"/*.desktop "$ROOT"/etc/xdg/autostart/*.desktop; do
    base=${file##*/}
    [[ $seen == *" $base "* ]] && continue
    seen+="$base "
    [[ -L $file ]] && continue
    name=$(entry Name "$file")
    if grep -qxF "$MARK" "$file"; then
      item "app:$base" "${name:-${base%.desktop}}" "$(entry Comment "$file")" false
      continue
    fi
    # Hidden by someone else, or not something a person would recognise.
    [[ -n $name && $(entry Hidden "$file") != true && $(entry NoDisplay "$file") != true ]] || continue
    applies "$file" || continue
    item "app:$base" "$name" "$(entry Comment "$file")" true
  done

  seen=" "
  for link in "$UNITS"/*.wants/*.service; do
    unit=${link##*/}
    [[ $seen == *" $unit "* ]] && continue
    seen+="$unit "
    essential "$unit" && continue
    # Turning off a linked unit would delete the link itself.
    [[ -L $UNITS/$unit ]] && continue
    item "service:$unit" "${unit%.service}" "$(systemctl --user show "$unit" -p Description --value 2>/dev/null)" true
  done
  [[ -f $OFF_LIST ]] || return 0
  while read -r unit; do
    [[ $unit =~ ^[A-Za-z0-9_.@:-]+\.service$ && $seen != *" $unit "* ]] || continue
    seen+="$unit "
    [[ $(systemctl --user show "$unit" -p LoadState --value 2>/dev/null) == loaded ]] || continue
    item "service:$unit" "${unit%.service}" "$(systemctl --user show "$unit" -p Description --value 2>/dev/null)" false
  done < "$OFF_LIST"
}

set_app() {
  local base=$1 want=$2 mine="$AUTOSTART/$1" system="$ROOT/etc/xdg/autostart/$1" new
  [[ ! -L $mine ]] || return 1
  mkdir -p -- "$AUTOSTART"
  new=$(mktemp -- "$AUTOSTART/.pc-care.XXXXXX") || return 1
  if [[ $want == off ]]; then
    if [[ -f $mine ]]; then
      # Kept as it was, apart from two lines that turning it on takes out again.
      awk -v mark="$MARK" '/^Hidden=/ { next } { print } $0 == "[Desktop Entry]" { print "Hidden=true"; print mark }' "$mine" > "$new"
      grep -qxF "$MARK" "$new" || { rm -f -- "$new"; return 1; }
      chmod --reference="$mine" -- "$new"
    else
      printf '[Desktop Entry]\nType=Application\nName=%s\nComment=%s\nHidden=true\n%s\nX-PC-Care-Made=true\n' \
        "$(entry Name "$system")" "$(entry Comment "$system")" "$MARK" > "$new"
      chmod 644 -- "$new"
    fi
    mv -f -- "$new" "$mine"
  else
    if grep -qxF 'X-PC-Care-Made=true' "$mine"; then
      rm -f -- "$new" "$mine"
    else
      awk -v mark="$MARK" '$0 == mark || $0 == "Hidden=true" { next } { print }' "$mine" > "$new"
      chmod --reference="$mine" -- "$new"
      mv -f -- "$new" "$mine"
    fi
  fi
}

set_service() {
  local unit=$1 want=$2 now
  if [[ $want == off ]]; then
    # Written down first, so a service can always be found again.
    mkdir -p -- "$STATE" && { grep -qxF -- "$unit" "$OFF_LIST" 2>/dev/null || printf '%s\n' "$unit" >> "$OFF_LIST"; } || return 1
    systemctl --user disable -- "$unit" >/dev/null 2>&1
    now=$(systemctl --user is-enabled -- "$unit" 2>/dev/null)
    [[ $now != enabled ]]
  else
    systemctl --user enable -- "$unit" >/dev/null 2>&1 || return 1
    grep -vxF -- "$unit" "$OFF_LIST" > "$OFF_LIST.new"
    mv -f -- "$OFF_LIST.new" "$OFF_LIST"
  fi
}

startup_set() {
  local id=$1 want=$2 known
  [[ $want == on || $want == off ]] || { echo "say on or off" >&2; exit 2; }
  known=$(startup_items | jq -r --arg id "$id" 'select(.id == $id) | if .on then "on" else "off" end')
  [[ -n $known ]] || { echo "not a startup app: $id" >&2; exit 2; }
  [[ $known == "$want" ]] && return 0
  case $id in
    app:*)     set_app "${id#app:}" "$want" ;;
    service:*) set_service "${id#service:}" "$want" ;;
  esac
}

# ---------------------------------------------------------------- running

# Tab-separated: app, memory in KB, its top processes, other names it goes by
# (its windows' class, what its scope is called), its window addresses. The last
# is the only one that can be empty: read skips an empty field between tabs.
running_apps() {
  local -A names
  local slice="$ROOT/sys/fs/cgroup/user.slice/user-$UID.slice/user@$UID.service/app.slice" scope pids pid comm parent main name memory windows found clients class unit
  clients=$(hyprctl clients -j 2>/dev/null | jq -r '.[] | "\(.pid) \(.address) \(.class | gsub("[^A-Za-z0-9._-]"; ""))"' 2>/dev/null)
  while IFS= read -r scope; do
    mapfile -t pids < "$scope/cgroup.procs" 2>/dev/null
    (( ${#pids[@]} )) || continue
    main="" name="" memory=0 windows="" class="" names=()
    for pid in $(printf '%s\n' "${pids[@]}" | sort -n); do
      read -r comm < "$ROOT/proc/$pid/comm" 2>/dev/null || continue
      names[$pid]=$comm
      found=$(awk '/^Pss:/ { print $2 }' "$ROOT/proc/$pid/smaps_rollup" 2>/dev/null)
      memory=$(( memory + ${found:-0} ))
      found=$(awk -v pid="$pid" '$1 == pid && $2 ~ /^0x[0-9a-f]+$/ { printf "%s ", $2 }' <<<"$clients")
      windows+=$found
      [[ -n $class || -z $found ]] || class=$(awk -v pid="$pid" '$1 == pid { print $3; exit }' <<<"$clients")
      # Launch scripts, wrappers and crash reporters are not what the app is called.
      case $comm in bash|sh|env|srt-*|pv-*|steam-runtime*|*-linux-gn*|chrome_crashpad*|crashpad*|gtk-launch|uwsm*) continue ;; esac
      [[ -n $name ]] || name=$comm
    done
    [[ -n $name ]] || continue
    # An app can sit inside a launcher of the same name, or have helpers of its
    # own: take each process with the app's name that such a process did not start.
    for pid in "${!names[@]}"; do
      [[ ${names[$pid]} == "$name" ]] || continue
      parent=$(awk '/^PPid:/ { print $2 }' "$ROOT/proc/$pid/status" 2>/dev/null)
      [[ -n $parent && ${names[$parent]:-} == "$name" ]] || main+="$pid "
    done
    # Omarchy's own helpers run beside the apps.
    [[ ${scope##*/} == *omarchy* && -z $windows ]] && continue
    # app-com.example.App-1234.scope; Electron apps can all claim to be Chromium.
    unit=${scope##*/app-}; unit=${unit%-*}
    [[ $unit == *.*.* && $unit != org.chromium.Chromium && $unit != *\\* ]] || unit=""
    printf '%s\t%s\t%s\t%s\t%s\n' "${name//$'\t'/ }" "$memory" "$main" "$class $unit" "$windows"
  done < <(find "$slice" -type d -name 'app-*.scope' 2>/dev/null)
}

running_json() {
  running_apps | jq -Rcs '
    [split("\n")[] | select(. != "") | split("\t") | {name: .[0], kb: (.[1] | tonumber), windows: (.[4] | split(" ") | map(select(. != "")) | length), aliases: (.[3] | split(" ") | map(select(. != "")))}]
    | group_by(.name)
    | map({id: .[0].name, size: (map(.kb) | add * 1024), windows: (map(.windows) | add), aliases: (map(.aliases[]) | unique)})
    | {items: sort_by(-.size)}'
}

# Steam and others go on without a window. Once an app has had time to save and
# shows no window, it is told to quit. One that still has a window, perhaps
# asking about unsaved work, is left alone.
quit_leftover() {
  local id=$1 name memory main aliases windows list left=()
  sleep "${PC_TOOLS_GRACE:-4}"
  # Without an answer about windows, nothing can be said to have none.
  hyprctl clients -j 2>/dev/null | jq -e 'type == "array"' >/dev/null 2>&1 || return 0
  list=$(running_apps)
  while IFS=$'\t' read -r name memory main aliases windows; do
    [[ -n $name && $name == "$id" ]] || continue
    [[ -z $windows ]] || return 0
    left+=($main)
  done <<<"$list"
  for main in "${left[@]}"; do kill -TERM -- "$main" 2>/dev/null; done
}

close_app() {
  local id=$1 name memory main aliases windows list address asked=0 mains=()
  list=$(running_apps)
  while IFS=$'\t' read -r name memory main aliases windows; do
    [[ -n $name && $name == "$id" ]] || continue
    mains+=($main)
    for address in $windows; do
      asked=1
      hyprctl dispatch "hl.dsp.window.close({ window = \"address:$address\" })" >/dev/null 2>&1
    done
  done <<<"$list"
  (( ${#mains[@]} )) || { echo "not a running app: $id" >&2; exit 2; }
  # With a window, the app itself decides, and can ask about unsaved work.
  if (( asked )); then quit_leftover "$id" </dev/null >/dev/null 2>&1 & return 0; fi
  for main in "${mains[@]}"; do kill -TERM -- "$main" 2>/dev/null; done
  return 0
}

case "${1:-} $#" in
  "storage 1")     storage_json ;;
  "show 2")        show_file "$2" ;;
  "open 2")        open_app "$2" ;;
  "apps 1")        apps_json ;;
  "uninstall 2")   uninstall_app "$2" ;;
  "startup 1")     startup_items | jq -cs '{items: sort_by(.name | ascii_downcase)}' ;;
  "startup-set 3") startup_set "$2" "$3" ;;
  "running 1")     running_json ;;
  "close 2")       close_app "$2" ;;
  *) echo "usage: pc-tools.sh storage | show <path> | open <app> | apps | uninstall <package> | startup | startup-set <id> on|off | running | close <id>" >&2; exit 2 ;;
esac
