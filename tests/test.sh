#!/bin/bash
# Runs the cleaner against a throwaway home folder, never the real one.
set -u
script=$(realpath "$(dirname "$0")/../pc-clean.sh")
box=$(mktemp -d); trap 'rm -rf -- "$box"' EXIT
home="$box/home"; bin="$box/bin"; outside="$box/outside"
mkdir -p "$home" "$bin" "$outside"
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
fill() { mkdir -p "$(dirname "$1")"; head -c 2000000 /dev/urandom > "$1"; }
# Stands in for pgrep: finds the pattern in $box/running instead of real programs.
cat > "$bin/pgrep" <<P
#!/bin/bash
grep -qE -- "\${@: -1}" "$box/running" 2>/dev/null
P
cat > "$bin/paccache" <<P
#!/bin/bash
[[ "\$*" == *-uk0* ]] && { echo "(disk space saved: 10.00 MiB)"; exit; }
[[ -e "$box/old-packages" ]] && echo "==> finished dry run: 7 candidates (disk space saved: 269.03 MiB)" || echo "==> no candidate packages found for pruning"
P
cat > "$bin/pkexec" <<P
#!/bin/bash
echo "\$*" >> "$box/root-commands"
[[ -e "$box/refuse" ]] && exit 126
rm -f "$box/old-packages"
P
touch "$box/old-packages"
chmod +x "$bin"/*; : > "$box/running"
run() { HOME="$home" PATH="$bin:$PATH" bash "$script" "$@"; }

c="$home/.cache"
fill "$c/google-chrome/Profile 1/Cache/a"; fill "$c/google-chrome/Default/Code Cache/js/b"
fill "$c/google-chrome/Default/Storage/keep"
fill "$home/.config/google-chrome/Default/Login Data"
fill "$c/yay/app/app-1.pkg.tar.zst"; fill "$c/yay/app/src/s"; echo mine > "$c/yay/app/PKGBUILD"
fill "$home/.npm/_cacache/x"; echo token > "$home/.npmrc"
fill "$home/.gradle/caches/g"; echo k > "$home/.gradle/gradle.properties"
fill "$home/.local/share/Trash/files/old file"; mkdir -p "$home/.local/share/Trash/info"; echo i > "$home/.local/share/Trash/info/old.trashinfo"
fill "$home/Documents/important"; fill "$outside/precious"
fill "$c/thumbnails/t"; ln -s "$outside" "$c/thumbnails/link"
ln -s "$outside" "$c/pip"
mkdir -p "$box/linked"; fill "$box/linked/_x/y"; ln -s "$box/linked" "$c/uv"

g="$c/Google/AndroidStudio2026.2.2"
fill "$g/caches/a"; fill "$g/index/b"; fill "$g/LocalHistory/mine"
fill "$c/mise/downloads-cas/d"; fill "$c/mise/lockfiles/l"; fill "$c/electron/e"; fill "$c/node-gyp/n"

out=$(run scan)
ok "scan reads the package size" 'jq -e ".items[]|select(.id==\"pacman\" and .size==282098401)" >/dev/null <<<"$out"'
ok "scan never asks for root" '[[ ! -e "$box/root-commands" ]]'
ok "total starts at zero" 'jq -e ".cleaned==0" >/dev/null <<<"$out"'
ok "scan is valid JSON" 'jq -e . >/dev/null <<<"$out"'
ok "scan finds chrome" 'jq -e ".items[]|select(.id==\"chrome\" and .size>=4000000)" >/dev/null <<<"$out"'
ok "scan leaves out linked folders" '! grep -qE "\"(pip|uv)\"" <<<"$out"'
ok "scan deletes nothing" '[[ -e "$c/google-chrome/Profile 1/Cache/a" ]]'

echo makepkg > "$box/running"
out=$(run clean aur)
ok "a build in progress is skipped" '[[ -e "$c/yay/app/src/s" ]] && grep -q "\"busy\"" <<<"$out"'
: > "$box/running"

for bad in / .. ../Documents '*' "$home/Documents" 'chrome;rm' ''; do
  run clean "$bad" >/dev/null 2>&1; rc=$?
  ok "refuses '$bad'" '[[ $rc == 2 ]]'
done
run clean thumbnails bogus >/dev/null 2>&1
ok "one bad id stops the whole request" '[[ -e "$c/thumbnails/t" ]]'
ok "refuses / as home" '! HOME=/ bash "$script" scan >/dev/null 2>&1'

touch "$box/refuse"
out=$(run clean pacman)
ok "a refused password is reported and frees nothing" 'jq -e ".freed==0 and .results[0].status==\"denied\"" >/dev/null <<<"$out"'
rm "$box/refuse"
out=$(run clean pacman); first=$(jq .freed <<<"$out")
ok "old packages cleaned" '[[ $first == 282098401 ]]'
ok "root runs one fixed command" '[[ $(sort -u "$box/root-commands") == "/usr/bin/paccache -rk2" ]]'
out=$(run clean logs removed-packages)
ok "root only ever runs the three fixed commands" '[[ $(sort -u "$box/root-commands") == "/usr/bin/journalctl --vacuum-time=2weeks
/usr/bin/paccache -rk2
/usr/bin/paccache -ruk0" ]]'

fill "$home/.config/Notes/Cache/a"; fill "$home/.config/Notes/Code Cache/js/b"; mkdir -p "$home/.config/Notes/Local Storage"
fill "$home/.config/Notes/Local Storage/login"; fill "$home/.config/Notes/Cookies"
fill "$home/.config/other/Cache/mine"
fill "$home/.local/share/Steam/steamapps/shadercache/s"; fill "$home/.local/share/Steam/steamapps/common/game"
fill "$home/.cargo/registry/cache/c"; fill "$home/.cargo/bin/tool"; fill "$c/go-build/g"; fill "$c/yarn/y"
out=$(run scan)
ok "deep caches are marked" '[[ $(jq -c "[.items[]|select(.deep and .id!=\"logs\" and .id!=\"removed-packages\").id]" <<<"$out") == "[\"apps\",\"steam-shaders\",\"cargo\",\"go\",\"yarn\"]" ]]'
echo steam > "$box/running"; run clean steam-shaders >/dev/null; : > "$box/running"
ok "Steam shaders wait for Steam to close" '[[ -e "$home/.local/share/Steam/steamapps/shadercache/s" ]]'
run clean apps steam-shaders cargo go yarn >/dev/null
ok "app caches gone, app logins kept" '[[ ! -e "$home/.config/Notes/Cache/a" && ! -e "$home/.config/Notes/Code Cache/js/b" && -e "$home/.config/Notes/Local Storage/login" && -e "$home/.config/Notes/Cookies" ]]'
ok "a Cache folder that is not an app cache stays" '[[ -e "$home/.config/other/Cache/mine" ]]'
ok "Steam games and cargo tools stay" '[[ ! -e "$home/.local/share/Steam/steamapps/shadercache/s" && ! -e "$home/.cargo/registry/cache/c" && -e "$home/.local/share/Steam/steamapps/common/game" && -e "$home/.cargo/bin/tool" ]]'
echo "$first" > "$home/.local/state/omarchy-pc-care/cleaned"
out=$(run clean android-studio mise electron node-gyp)
ok "Android Studio caches gone, LocalHistory kept" '[[ ! -e "$g/caches/a" && ! -e "$g/index/b" && -e "$g/LocalHistory/mine" ]]'
ok "mise downloads gone, lockfiles kept" '[[ ! -e "$c/mise/downloads-cas/d" && -e "$c/mise/lockfiles/l" ]]'
ok "electron and node-gyp emptied" '[[ ! -e "$c/electron/e" && ! -e "$c/node-gyp/n" ]]'
ok "total adds up" '[[ $(run scan | jq .cleaned) == $(( first + $(jq .freed <<<"$out") )) ]]'
state="$home/.local/state/omarchy-pc-care/cleaned"
for junk in 'x[$(touch '"$box"'/pwned)]' 08 -5 99999999999999999999 ''; do
  echo "$junk" > "$state"
  ok "damaged total '$junk' counts as zero" '[[ $(run scan | jq .cleaned) == 0 && ! -e "$box/pwned" ]]'
done

out=$(run clean chrome aur npm gradle trash thumbnails pip uv)
ok "clean is valid JSON and counts what it freed" 'jq -e ".freed>=14000000" >/dev/null <<<"$out"'
ok "chrome caches emptied" '[[ ! -e "$c/google-chrome/Profile 1/Cache/a" && ! -e "$c/google-chrome/Default/Code Cache/js/b" ]]'
ok "browser cache folders stay" '[[ -d "$c/google-chrome/Default/Code Cache/js" ]]'
ok "chrome storage and logins kept" '[[ -e "$c/google-chrome/Default/Storage/keep" && -e "$home/.config/google-chrome/Default/Login Data" ]]'
ok "AUR packages gone, PKGBUILD kept" '[[ ! -e "$c/yay/app/app-1.pkg.tar.zst" && ! -e "$c/yay/app/src/s" && -e "$c/yay/app/PKGBUILD" ]]'
ok "npm and gradle settings kept" '[[ -e "$home/.npmrc" && -e "$home/.gradle/gradle.properties" && ! -e "$home/.gradle/caches/g" ]]'
ok "trash emptied" '[[ -z $(ls "$home/.local/share/Trash/files" "$home/.local/share/Trash/info" | grep old) ]]'
ok "links never followed" '[[ -e "$outside/precious" && -e "$box/linked/_x/y" ]]'
ok "documents untouched" '[[ -e "$home/Documents/important" ]]'
ok "nothing left to list" '[[ $(run scan | jq "[.items[]|select(.id!=\"logs\" and .id!=\"removed-packages\")]|length") == 0 ]]'
exit $fail
