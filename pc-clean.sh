#!/bin/bash
# Measures and cleans a fixed list of cache folders in the user's home.
#
#   pc-clean.sh scan            print sizes as JSON
#   pc-clean.sh clean <id>...   empty the named caches, print the result
#
# Only the ids below are accepted; a path can never be passed in. Symlinked
# folders are skipped, and links inside a cache are removed without following
# them. Three need root, each for one fixed command that polkit asks about.
set -u
export LC_ALL=C
shopt -s nullglob

IDS=(chrome chromium brave firefox thumbnails aur npm pip uv electron node-gyp mise shaders gradle android-studio pacman trash)
# Shown only when the user asks for a deep clean.
DEEP=(apps steam-shaders cargo go yarn logs removed-packages)

[[ ${HOME:-} == /?* && -d $HOME ]] || { echo "HOME is not set to a folder" >&2; exit 1; }
PACMAN_LOCK=/var/lib/pacman/db.lck
HOME_REAL=$(realpath -e -- "$HOME") || exit 1
[[ $HOME_REAL != / ]] || { echo "refusing to run with / as HOME" >&2; exit 1; }

TOTAL_FILE="$HOME_REAL/.local/state/omarchy-pc-care/cleaned"

# Fills TARGETS with the files and folders that belong to one cache.
targets_for() {
  local c="$HOME_REAL/.cache"
  case $1 in
    chrome)     TARGETS=("$c"/google-chrome/*/{Cache,"Code Cache",image_cache}) ;;
    chromium)   TARGETS=("$c"/chromium/*/{Cache,"Code Cache",image_cache}) ;;
    brave)      TARGETS=("$c"/BraveSoftware/Brave-Browser/*/{Cache,"Code Cache",image_cache}) ;;
    firefox)    TARGETS=("$c"/mozilla/firefox/*/cache2) ;;
    thumbnails) TARGETS=("$c/thumbnails") ;;
    # Built packages and build folders only: a PKGBUILD the user edited stays.
    aur)        TARGETS=("$c"/{yay,paru/clone}/*/{src,pkg} "$c"/{yay,paru/clone}/*/*.pkg.tar*) ;;
    npm)        TARGETS=("$HOME_REAL/.npm/_cacache") ;;
    pip)        TARGETS=("$c/pip") ;;
    uv)         TARGETS=("$c/uv") ;;
    electron)   TARGETS=("$c/electron") ;;
    node-gyp)   TARGETS=("$c/node-gyp") ;;
    # The rest of mise's cache holds lockfiles and package stores.
    mise)       TARGETS=("$c/mise/downloads-cas") ;;
    # LocalHistory sits beside these and is the user's own undo history.
    android-studio) TARGETS=("$c"/Google/AndroidStudio*/{caches,index}) ;;
    shaders)    TARGETS=("$c/mesa_shader_cache") ;;
    gradle)     TARGETS=("$HOME_REAL/.gradle/caches") ;;
    # Folders laid out the way Electron and Chromium do it, beside their settings.
    apps)
      TARGETS=()
      local app
      for app in "$HOME_REAL"/.config/*/; do
        [[ -d $app/"Local Storage" && -d $app/"Code Cache" ]] || continue
        TARGETS+=("${app%/}"/{Cache,"Code Cache"})
      done ;;
    steam-shaders) TARGETS=("$HOME_REAL/.local/share/Steam/steamapps/shadercache") ;;
    cargo)      TARGETS=("$HOME_REAL"/.cargo/registry/{cache,src}) ;;
    go)         TARGETS=("$c/go-build") ;;
    yarn)       TARGETS=("$c/yarn") ;;
    trash)      TARGETS=("$HOME_REAL"/.local/share/Trash/{files,info,expunged}) ;;
    *)          return 1 ;;
  esac
  local kept=() t
  for t in "${TARGETS[@]}"; do
    [[ -e $t && ! -L $t ]] || continue
    # A link anywhere along the way would make these differ.
    [[ $(realpath -e -- "$t") == "$t" ]] || continue
    kept+=("$t")
  done
  TARGETS=("${kept[@]}")
}

running() { pgrep -u "$UID" -x "$1" >/dev/null 2>&1; }

# True while the program that owns the cache is using it. Browsers are not here:
# they treat a missing cache file as one to fetch again.
busy() {
  case $1 in
    aur)      running 'yay|paru|makepkg' ;;
    # Tools started with npx stay up as "npm exec" and do not need the cache.
    npm|electron|node-gyp) pgrep -u "$UID" -f '^npm (install|i|ci|add|update)( |$)' >/dev/null 2>&1 ;;
    pip)      running 'pip|pip3' ;;
    uv)       running 'uv|uvx' ;;
    mise)     running mise ;;
    android-studio) pgrep -u "$UID" -f 'android-studio/(bin/studio|jbr/bin/java)' >/dev/null 2>&1 ;;
    pacman|removed-packages) [[ -e $PACMAN_LOCK ]] ;;
    steam-shaders) running steam ;;
    cargo)    running 'cargo|rustc' ;;
    go)       running go ;;
    yarn)     pgrep -u "$UID" -f '(^|/)yarn(\.js)?( |$)' >/dev/null 2>&1 ;;
    gradle)   pgrep -u "$UID" -f 'GradleDaemon|GradleWrapperMain' >/dev/null 2>&1 ;;
    *)        return 1 ;;
  esac
}

# What paccache would remove with the given options.
paccache_size() {
  command -v paccache >/dev/null || { echo 0; return; }
  paccache -d "$@" --nocolor 2>/dev/null | awk '
    match($0, /disk space saved: [0-9.]+ [KMGT]?i?B/) {
      split(substr($0, RSTART + 18, RLENGTH - 18), part, " ")
      power = index("KMGT", substr(part[2], 1, 1))
      bytes = part[1] * 1024 ^ power
    }
    END { printf "%.0f\n", bytes }'
}

# Closed journal files last written over two weeks ago.
old_log_size() {
  find /var/log/journal -name '*@*.journal*' -mtime +14 -printf '%b\n' 2>/dev/null |
    awk '{ blocks += $1 } END { printf "%.0f\n", blocks * 512 }'
}

# The only commands that ever run as root.
clean_as_root() {
  case $1 in
    pacman)           pkexec /usr/bin/paccache -rk2 ;;
    removed-packages) pkexec /usr/bin/paccache -ruk0 ;;
    logs)             pkexec /usr/bin/journalctl --vacuum-time=2weeks ;;
  esac >/dev/null 2>&1
}

cleaned_so_far() {
  local value=0
  [[ -f $TOTAL_FILE ]] && read -r value < "$TOTAL_FILE"
  [[ $value =~ ^(0|[1-9][0-9]{0,16})$ ]] || value=0
  echo "$value"
}

add_to_total() {
  mkdir -p -- "${TOTAL_FILE%/*}" && printf '%s\n' "$(( $(cleaned_so_far) + $1 ))" > "$TOTAL_FILE.new" &&
    mv -f -- "$TOTAL_FILE.new" "$TOTAL_FILE"
}

size_of() {
  case $1 in
    pacman)           paccache_size -k2; return ;;
    removed-packages) paccache_size -uk0; return ;;
    logs)             old_log_size; return ;;
  esac
  targets_for "$1"
  (( ${#TARGETS[@]} )) || { echo 0; return; }
  du -scx --block-size=1 -- "${TARGETS[@]}" 2>/dev/null | awk 'END { printf "%.0f\n", $1 }'
}

scan() {
  local id size sep="" is_busy is_deep disk
  disk=$(df --block-size=1 --output=size,avail -- "$HOME_REAL" | awk 'NR == 2 { print $1, $2 }')
  printf '{"total":%s,"free":%s,"cleaned":%s,"items":[' "${disk% *}" "${disk#* }" "$(cleaned_so_far)"
  for id in "${IDS[@]}" "${DEEP[@]}"; do
    size=$(size_of "$id")
    # An emptied folder still takes a few blocks; that is not worth listing.
    (( size >= 1048576 )) || continue
    is_busy=false; busy "$id" && is_busy=true
    is_deep=false; [[ " ${DEEP[*]} " == *" $id "* ]] && is_deep=true
    printf '%s{"id":"%s","size":%s,"busy":%s,"deep":%s}' "$sep" "$id" "$size" "$is_busy" "$is_deep"
    sep=,
  done
  printf ']}\n'
}

clean() {
  local id t before after freed total=0 sep="" status known keep
  for id in "$@"; do
    known=0
    for t in "${IDS[@]}" "${DEEP[@]}"; do [[ $t == "$id" ]] && known=1; done
    (( known )) || { echo "unknown cache: $id" >&2; exit 2; }
  done
  printf '{"results":['
  for id in "$@"; do
    status=ok; freed=0
    if busy "$id"; then
      status=busy
    else
      before=$(size_of "$id")
      if [[ $id == pacman || $id == removed-packages || $id == logs ]]; then
        TARGETS=()
        # 126 and 127 are pkexec's own: the prompt was dismissed or refused.
        clean_as_root "$id"
        case $? in 0) ;; 126|127) status=denied ;; *) status=partial ;; esac
      else
        targets_for "$id"
      fi
      for t in "${TARGETS[@]}"; do
        if [[ -d $t ]]; then
          # An open browser or app cannot save to a cache folder that has gone, so
          # those lose the files and keep the folders.
          case $id in
            chrome|chromium|brave|firefox|apps) keep=(! -type d) ;;
            *) keep=() ;;
          esac
          find "$t" -ignore_readdir_race -xdev -mindepth 1 "${keep[@]}" -delete 2>/dev/null || status=partial
        else
          rm -f -- "$t" 2>/dev/null || status=partial
        fi
      done
      after=$(size_of "$id")
      freed=$(( before > after ? before - after : 0 ))
      total=$(( total + freed ))
    fi
    printf '%s{"id":"%s","freed":%s,"status":"%s"}' "$sep" "$id" "$freed" "$status"
    sep=,
  done
  (( total > 0 )) && add_to_total "$total"
  printf '],"freed":%s}\n' "$total"
}

case ${1:-} in
  scan)  scan ;;
  clean) shift; (( $# )) || { echo "nothing to clean" >&2; exit 2; }; clean "$@" ;;
  *)     echo "usage: pc-clean.sh scan | clean <id>..." >&2; exit 2 ;;
esac
