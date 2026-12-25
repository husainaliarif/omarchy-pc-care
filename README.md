# PC Care for Omarchy

Clean caches, see what uses your storage, uninstall apps, and manage startup and running apps, from the Omarchy bar.

![PC Care popup](preview.png)

## Install

```sh
omarchy plugin add https://github.com/husainaliarif/omarchy-pc-care.git --enable
```

## Clean

Click the broom in the bar. Tick what you want gone, press **Clean**, then **Delete** to confirm. Deleted files do not go to the trash.

| Cache | What is removed | Ticked at first |
|---|---|---|
| Chrome, Chromium, Brave, Firefox | Saved pages and images. Logins, history and settings stay | Yes |
| Thumbnails | File previews | Yes |
| AUR builds | Built packages and build folders from yay and paru. PKGBUILDs stay | Yes |
| npm, pip, uv | Downloaded packages | Yes |
| Electron, node-gyp, mise | Downloads used for building and installing. Installed tools stay | Yes |
| Graphics shaders | Mesa's shader cache. Games may stutter until it is rebuilt | No |
| Gradle | Downloaded dependencies. The next Android build fetches them again | No |
| Android Studio | Caches and indexes. Projects are indexed again; Local History stays | No |
| Old app packages | Pacman packages older than the last two versions of each. Asks for your password | No |
| Trash | Your own deleted files in the home trash | No |

Caches under 1 MB are not listed. Browsers can stay open while you clean them. The other caches are greyed out while a program that uses them is running.

### Deep clean

**Show** beside Deep clean adds these to the list:

| Cache | What is removed | Ticked at first |
|---|---|---|
| App caches | Saved files of Electron apps such as Obsidian and VS Code. Logins and settings stay | Yes |
| Cargo, Go, Yarn | Downloaded packages and build caches | Yes |
| Steam shaders | Games rebuild or download them again | No |
| Old system logs | Journal files older than two weeks. Asks for your password | No |
| Removed app packages | Pacman packages of apps you uninstalled. Asks for your password | No |

The popup also shows how much you have cleaned in total.

## Reminder

The broom turns red when your caches pass 5 GB. Click the size in the popup to change it, or turn it off. The same setting from a terminal, in GB, with 0 for off:

```sh
omarchy bar set io.github.husainaliarif.pc-care remindAtGb 10 --json
```

## Storage

What fills your home folder, under names you know: games, your own files, and apps and tools. Each row says how to remove it safely. **Open** starts the app that manages it, such as Steam, and **Show** opens the folder. This tab never deletes anything.

Listed are games, apps and folders of 200 MB or more, and single files of 100 MB or more in your own folders. Steam games are named from Steam's records, and games in `~/Games` after their folder. Steam libraries on other drives are not included. Caches and trash are left to Clean.

## Apps

Apps you added yourself and the space they take. **Uninstall** opens a terminal where `pacman -Rns` lists what it would remove and waits for your answer and password. Your own files and settings stay. Apps that came with Omarchy, apps something else needs, web apps, Flatpaks and AppImages are not listed.

## Startup

Turns off apps and user services that start when you log in, and on again. A change applies at the next login and never stops what is running now. Left out on purpose: parts of the desktop such as audio, linked autostart files, and anything started from your Hyprland config.

## Running

Open apps and the memory each uses. **Close** asks an app's windows to close, so it can still offer to save your work. An app that goes on in the background without a window is told to quit a few seconds later. If a window stays open, the app comes back in the list. Nothing is ever killed by force, and system processes are not listed.

## Safety

- Only the folders above can be cleaned. The script takes a cache's name, never a path.
- Linked folders are skipped, and links inside a cache are never followed.
- Three caches need root, each through the system's password prompt and one fixed command: `paccache -rk2`, `paccache -ruk0` and `journalctl --vacuum-time=2weeks`.
- It never cleans by itself. With the reminder on, it measures the caches a minute after login and every six hours; with it off, only when you open it.
- Uninstalling is left to pacman in its own terminal, never done silently.
- It uses no network. The total, and the services you turned off, are kept in `~/.local/state/omarchy-pc-care/`.

`bash tests/test.sh` and `bash tests/test-tools.sh` check this against a made-up system in a temporary folder.

## Dependencies

Omarchy with Hyprland and systemd. Bash, coreutils, findutils, gawk, procps-ng, jq and pacman, plus polkit and pacman-contrib for old app packages. Omarchy already has them all.

## Remove

Turn back on anything you turned off under Startup first.

```sh
omarchy plugin remove io.github.husainaliarif.pc-care
rm -r ~/.local/state/omarchy-pc-care
```

## License

MIT
