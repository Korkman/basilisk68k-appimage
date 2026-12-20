# Building the basilisk68k AppImage

The AppImage of [basilisk68k](https://github.com/nerdistmonk/basilisk68k) is built inside a
podman container, so the host only needs podman. For using the AppImage, see [README.md](README.md).

## Usage

```sh
./build.sh                          # upstream default branch, Ubuntu 22.04 environment
./build.sh -r v3.0                  # a branch, tag or commit
./build.sh -s ~/src/basilisk68k     # a local source tree instead of git
./build.sh -- -DENABLE_SANE=OFF     # extra CMake options after --
./build.sh -n                       # rebuild the container image without the layer cache
```

The result is written to `out/Basilisk68k-x86_64.AppImage`, along with a `.sha256` file. Each
build replaces the previous one. The build log shows the version built (from `git describe`).

To embed AppImage update information, set `B68K_UPDATE_INFORMATION`, for example
`B68K_UPDATE_INFORMATION='gh-releases-zsync|owner|repo|latest|Basilisk68k-x86_64.AppImage.zsync' ./build.sh`.
The build then also writes `out/Basilisk68k-x86_64.AppImage.zsync`, which must be published next
to the AppImage. Local builds leave it out by default, so they don't offer updates to the
official releases. The release workflow sets it to this repository's latest release.

## Caching

Rebuilding an unchanged source takes about 10 seconds. Three caches make that possible:

- **Git mirrors** in `cache/git/`, one bare mirror per repository with all branches and tags,
  for basilisk68k and SDL. They are updated at each build. Without network, the cached copy is
  used with a warning. The full history also lets `git describe` name the version after upstream's tags.
- **ccache** in `cache/ccache` (2 GB maximum; set `CCACHE_MAXSIZE` in the container script to
  change it) for the basilisk68k compile.
- **Podman layers** for the build environment, ordered from the least to the most likely to
  change: toolchain, SDL build dependencies, SDL itself, linuxdeploy and the AppImage runtime,
  then basilisk68k's own dependencies. Changing a layer only rebuilds it and the ones after it.
  Changing `SDL_VERSION` keeps the package layers; changing basilisk68k's packages keeps SDL.

`cache/` is in `.gitignore`. Delete it to start over. `build.sh` mounts `cache/` and `scripts/`
into `podman build` (the SDL step clones through the git cache), so build the image through
`build.sh` rather than with `podman build` alone. Once the image and caches exist, a build needs
no network.

Cached layers that download something keep what they downloaded: SDL at the pinned version,
and the `continuous` linuxdeploy and AppImage runtime from when the layer was built.
`./build.sh -n` fetches them again.

## Automatic releases

[.github/workflows/upstream-release.yml](.github/workflows/upstream-release.yml) checks every hour
whether upstream's latest release (not a draft or prerelease) has a release here with the same
tag. If not, it runs `./build.sh -r <tag>` and publishes the AppImage, its `.sha256` file and
its `.zsync` file as a release with that tag, linking to the upstream release. The AppImage
carries update information pointing to the latest release here. The `cache/` directory is kept
between runs with `actions/cache`. The container image is built from scratch each time.

To run it by hand, use **Run workflow** on the Actions tab. **tag** builds a given upstream
release instead of the latest, and **replace** rebuilds a release that already exists here,
for example after a fix to the build. Only the latest upstream release is checked, so if
upstream publishes two releases within the hour, the older one is skipped. Build it by hand if
it is needed.

GitHub turns off scheduled workflows in a public repository after 60 days without activity in it.
It then shows a button on the Actions tab to turn the workflow back on.

## Layout

| Path | Purpose |
|---|---|
| `build.sh` | Host side: builds the container image and runs the build in it |
| `containers/<distro>/Containerfile` | One build environment per directory, chosen with `-d <distro>` |
| `scripts/build-appimage.sh` | Container side: fetch, configure, build, install to an AppDir, run linuxdeploy |
| `scripts/git-cache.sh` | Checks out a ref through the bare mirror in `cache/git/` |
| `.github/workflows/upstream-release.yml` | Hourly check for upstream releases; builds and releases the AppImage |
| `appimage/AppRun` | AppImage entry point: copies `appimage-keycodes` and `appimage-tunconfig`, changes to the AppImage's folder (or `$B68K_WORKDIR`) so relative paths are relative to it, then starts the emulator |
| `appimage/` | Desktop file, AppStream metadata and icon |

## Build environments

**ubuntu-22.04** (default): GCC 12 from the Ubuntu archive, and SDL3 built from source
(`SDL_VERSION` build argument in the Containerfile), because Ubuntu 22.04 does not package SDL3.
The AppImage needs glibc 2.35 or newer. It has been tested starting on
Debian 12, Ubuntu 24.04, Fedora, Arch and openSUSE Tumbleweed.

To add another environment, create `containers/<name>/Containerfile`. It must provide:
- a C/C++ toolchain (with `CC`/`CXX` set if it isn't the default), CMake, Ninja and pkg-config
- SDL3 found through pkg-config, plus glib, and optionally SANE, development files
- `linuxdeploy` on `PATH` (extracted, since there is no FUSE in the container), `LDAI_RUNTIME_FILE`
  pointing to a downloaded AppImage runtime, `rsvg-convert`, `git` and `ccache`
- a world-writable `/work`, because the build runs as your user (`--userns=keep-id`)

Build on the oldest distribution you want to support: the AppImage runs only on systems with
the same glibc version as the build environment, or a newer one.

## What is bundled

SDL3, libsane (and its libusb, libxml2 and ICU dependencies), and libudev are bundled.
SDL itself loads X11, Wayland, OpenGL, Vulkan and the audio libraries
(PipeWire, PulseAudio, ALSA) from the host when it starts, as other AppImages do.

## Known limitations

- **Scanning**: the bundled libsane loads scanner backends from `/usr/lib/x86_64-linux-gnu/sane`,
  the Debian/Ubuntu path. On distributions that keep them elsewhere (Fedora, Arch, openSUSE) the
  emulator runs, but finds no scanners.
- **`keycodes` and `tunconfig`**: upstream compiles in the absolute path `/usr/share/basilisk68k`
  for these files, which is not inside the AppImage. The build therefore ships them as
  `appimage-keycodes` and `appimage-tunconfig`, each with a header saying it is overwritten.
  [appimage/AppRun](appimage/AppRun) copies them into the emulator's settings folder
  (`$XDG_CONFIG_HOME/basilisk68k`, or `~/.config/basilisk68k`) at every start, unless a copy is
  identical or read-only. The user points `keycodefile` or `etherconfig` to them. The gamepad
  database is found beside the executable and needs none of this.
- **Size**: about 16 MB, most of it ICU, which comes in through libsane → libxml2.
