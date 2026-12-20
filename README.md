# Basilisk68k AppImage

[Basilisk68k](https://github.com/nerdistmonk/basilisk68k) emulates a Macintosh IIci (68030) or
Quadra 650 (68040) and runs 68k-era Mac OS. This project packs it as an AppImage: one file that
runs on most Linux desktops, with nothing to install.

## What you need

- A 64-bit x86 PC running Linux with glibc 2.35 or newer. That includes Ubuntu 22.04 and newer,
  Debian 12 and newer, and current Fedora, Arch and openSUSE.
- A Macintosh ROM file for a IIci or Quadra 650. The AppImage does not include one.
- A bootable Mac OS disk image. The IIci needs System 7.0 or newer, and the Quadra 650 needs
  System 7.5 or newer. System 7.6.1 works on both.

## Getting started

1. Download the latest
   [Basilisk68k-x86_64.AppImage](https://github.com/Korkman/basilisk68k-appimage/releases/latest/download/Basilisk68k-x86_64.AppImage).
   Every upstream release gets an AppImage here within about an hour, with the same version
   number; older ones are on the [releases page](https://github.com/Korkman/basilisk68k-appimage/releases).
2. Make it executable, either in your file manager (Properties → Permissions) or in a terminal:
   ```
   chmod +x Basilisk68k-x86_64.AppImage
   ```
3. Double-click it, or run `./Basilisk68k-x86_64.AppImage`.

The settings window opens. Choose your ROM file, add your disk image on the Volumes tab, and
click Start. The upstream [user manual](https://github.com/nerdistmonk/basilisk68k/blob/master/docs/user_manual.md)
explains every setting. The
[upstream readme](https://github.com/nerdistmonk/basilisk68k/blob/master/readme.md) covers
networking, printing, serial ports, CD-ROMs, floppies, gamepads and multiple monitors.

### Checking the download (optional)

Each release lists the AppImage's SHA-256 checksum, and has a signed attestation which shows the
AppImage was built by this project's release workflow on GitHub, from the source code in this
repository. With the [GitHub CLI](https://cli.github.com/), check it with:
```
gh attestation verify Basilisk68k-x86_64.AppImage -R Korkman/basilisk68k-appimage
```
The builds are also reproducible: the release notes explain how to build the same file yourself.

## Adding it to your application menu

The AppImage does not add itself to the menu. Any of these will do it:

- [Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) or
  [AppImageLauncher](https://github.com/TheAssassin/AppImageLauncher), which move AppImages to one
  folder and add menu entries for them.
- A menu entry you write yourself. Save this as `~/.local/share/applications/basilisk68k.desktop`,
  with `Exec` set to where you keep the AppImage:
  ```
  [Desktop Entry]
  Type=Application
  Name=Basilisk68k
  Comment=Emulator of 68k-era Mac OS
  Exec=/home/you/Applications/Basilisk68k-x86_64.AppImage
  Categories=System;Emulator;
  ```

To update, replace the AppImage file with the new one. Your settings stay where they are.
Gear Lever, AppImageLauncher and [AppImageUpdate](https://github.com/AppImageCommunity/AppImageUpdate)
can also update it in place, downloading only the parts that changed.

## Settings

Settings are saved in `~/.config/basilisk68k/prefs`, and the Mac's PRAM in
`~/.config/basilisk68k/xpram`. The AppImage creates this folder when it starts, and copies
`appimage-keycodes` and `appimage-tunconfig` into it (see Questions below). If a
`~/.basilisk68k_prefs` file exists, it is used instead. Settings from Basilisk II (`~/.basilisk_ii_prefs` or `~/.config/BasiliskII/`) are copied over
the first time.

To keep several Mac setups, give each one its own settings file:
```
./Basilisk68k-x86_64.AppImage --config ~/Macs/quadra/prefs
```

To skip the settings window and start the Mac right away, add `nogui true` to the settings file.

### Relative paths

Paths in the settings, such as the ROM, disks and keycodes file, can be relative. They are
relative to the folder the AppImage is in, however you start it: from a terminal, a menu entry or
a file manager. With no ROM set, the emulator uses a file named `ROM` next to the AppImage.
`~` does not work in the settings file.

Relative paths make a portable setup easy (see Portable mode): keep the ROM, disks and settings in
the folder with the AppImage and write their paths relative to it, for example
`rom ROMs/quadra650.rom` and `disk Disks/System761.img`. The whole folder can then move to
another place or computer.

Paths on the command line are relative to the AppImage's folder too, not to your current folder:
run from somewhere else, `--config prefs` means `prefs` next to the AppImage. Give full paths
there, for example `--config "$PWD/prefs"`.

To use another folder, set `B68K_WORKDIR`. `B68K_WORKDIR=.` keeps the folder the AppImage was
started from, so relative paths work as in other programs:
```
B68K_WORKDIR=~/Macs ./Basilisk68k-x86_64.AppImage
B68K_WORKDIR=. ./Basilisk68k-x86_64.AppImage --config prefs
```

### Portable mode

To keep the settings next to the AppImage instead of in your home folder, for example on a
USB stick, create a folder named after the AppImage with `.config` added:
```
./Basilisk68k-x86_64.AppImage --appimage-portable-config
```
This creates `Basilisk68k-x86_64.AppImage.config`, which the emulator then uses in place of
`~/.config`. `--appimage-portable-home` does the same for your whole home folder: it creates a
`.home` folder, which also holds the default shared folder and screenshots.

## Command line

```
./Basilisk68k-x86_64.AppImage --help             # the emulator's options
./Basilisk68k-x86_64.AppImage --build-info       # versions and commits it was built from
./Basilisk68k-x86_64.AppImage --appimage-help    # options of the AppImage runtime
```
`--version` is the same as `--build-info`.

## Questions

### Where do I get a ROM file?
Mac ROMs are copyrighted by Apple and cannot be included. Read the ROM from a Mac you own. The
[E-Maculation](https://www.emaculation.com/) wiki and forum explain how and help with setting up
Mac OS.

### The AppImage does not start
- Check that it is executable (see Getting started).
- AppImages need FUSE, which nearly every desktop has. Without it, run
  `./Basilisk68k-x86_64.AppImage --appimage-extract-and-run`.
- A message about `GLIBC` means your distribution is older than the AppImage supports.
- A message about a missing `.so` library means the AppImage expected your system to provide it.
  Please [report it](https://github.com/Korkman/basilisk68k-appimage/issues), with your
  distribution, the message, and the output of `--build-info`.

### My scanner is not found
The emulated HP ScanJet scans through SANE with the scanner drivers installed on your system. The
AppImage finds them where Debian, Ubuntu and their derivatives install them. On Fedora, Arch,
openSUSE and others, the emulator runs normally but finds no scanners.

### How do I use a keycodes file?
A keycodes file maps your keyboard by key position rather than by character. It can help with
non-US keyboards. Each time it starts, the AppImage copies its own keycodes file to
`~/.config/basilisk68k/appimage-keycodes`. To use it, open the settings window, tick
**Use keycode file**, and enter the file's full path, or find it with **Browse...**. Or add these
lines to the settings file:
```
keycodes true
keycodefile /home/you/.config/basilisk68k/appimage-keycodes
```
Write the path out in full, or relative to the AppImage's folder (see Relative paths): `~` does
not work there. In portable home mode, the relative path is
`Basilisk68k-x86_64.AppImage.home/.config/basilisk68k/appimage-keycodes`.

### What is appimage-tunconfig for?
Only the legacy `tun` network mode uses it. The `slirp` and `tapN` modes, the ones to prefer,
need no script. In `tun` mode, the emulator runs the script to set up the `tunN` device. It uses
`sudo ip`, so it needs root or passwordless sudo for `ip`. To use the AppImage's copy, add this
line to the settings file:
```
etherconfig /home/you/.config/basilisk68k/appimage-tunconfig
```
Set `TUNCONFIG_NAT=yes` in the environment if you also want masquerading (NAT). See the
upstream readme's Ethernet section for details.

### Can I change appimage-keycodes or appimage-tunconfig?
Not where they are: the AppImage writes both files again each time it starts, unless the copy is
already identical or you made it read-only. To change one, copy it to another name in the same
folder, for example `my-keycodes`, edit the copy, and point `keycodefile` or `etherconfig` to it.

Both files are kept in the emulator's settings folder, so in portable mode they are in the
portable folder instead (see Portable mode).

### A serial port or CD drive cannot be opened
Your user usually needs to be in the `dialout` group for serial ports and the `cdrom` group for
CD drives. The emulator tells you which group is missing.

## Building it yourself

See [BUILD.md](BUILD.md).

## License and credits

Basilisk68k is licensed under the GPL, version 2, and is designed by R.Shaklfrd and developed
with Claude, based on 30 years of Basilisk II. Its readme, license and
[credits](https://github.com/nerdistmonk/basilisk68k/blob/master/docs/credits.md) are also inside
the AppImage, in `usr/share/doc/basilisk68k`.

## AI usage disclosure

_Applies to this repository's build scripts only, not to Basilisk68k itself._

The build scripts and documentation in this repository were written with Claude (AI), under
human direction and review.
