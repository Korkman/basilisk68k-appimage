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
./build.sh -i build-inputs.env      # pin the build environment (see Reproducible builds)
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
  change: base packages, toolchain, SDL build dependencies, SDL itself, the AppImage tools
  and runtime, then basilisk68k's own dependencies. Changing a layer only rebuilds it and the ones after it.
  Changing `SDL_VERSION` keeps the package layers; changing basilisk68k's packages keeps SDL.

`cache/` is in `.gitignore`. Delete it to start over. `build.sh` mounts `cache/` and `scripts/`
into `podman build` (the SDL step clones through the git cache), so build the image through
`build.sh` rather than with `podman build` alone. Once the image and caches exist, a build needs
no network.

Without `-i`, the build environment takes the latest of everything (see Reproducible builds),
and a cached layer keeps what it got when it was built: the Ubuntu packages, the newest SDL
release and the `continuous` AppImage tools of that day. `./build.sh -n` gets the current
ones. With `-i`, every changed value rebuilds the layers that use it.

## Reproducible builds

A build is reproducible when its inputs are pinned. Building the same basilisk68k version with
the same commit of this repository and the same inputs then gives a bit-identical AppImage, on
any machine, with or without caches. Every release is built this way, so anyone can check that
it was built from the sources it claims (see Reproducing a release).

Two things make this work:

- **Pinned inputs.** By default, the Containerfile takes the latest of everything: the
  `ubuntu:22.04` image, the live Ubuntu archive, the newest SDL 3 release and the `continuous`
  linuxdeploy, appimagetool and AppImage runtime. Its build arguments pin each of them:

  | Argument | Pins |
  |---|---|
  | `BASE_IMAGE` | the base image, by digest |
  | `UBUNTU_SNAPSHOT` | the Ubuntu packages, to a dated [archive snapshot](https://snapshot.ubuntu.com/) |
  | `SDL_VERSION` | the SDL release |
  | `LINUXDEPLOY_URL`, `APPIMAGETOOL_URL`, `RUNTIME_URL` | the AppImage tools and runtime |
  | `LINUXDEPLOY_SHA256`, `APPIMAGETOOL_SHA256`, `RUNTIME_SHA256` | their checksums, which are verified |

  [scripts/resolve-inputs.sh](scripts/resolve-inputs.sh) looks up the current value of each
  input: the base image digest, a snapshot of now, the latest SDL release, and the latest
  dated release of each tool with its checksum. It skips `continuous`, because that release
  keeps changing and a checksum taken from it would stop matching. `./build.sh -i FILE` passes
  the values to the build, and `-a KEY=VALUE` sets a single one:
  ```sh
  scripts/resolve-inputs.sh > build-inputs.env    # needs curl, jq and sha256sum
  ./build.sh -i build-inputs.env
  ```
- **Fixed timestamps.** `SOURCE_DATE_EPOCH` is set to the time of the basilisk68k commit being
  built. GCC uses it for `__DATE__`, which upstream compiles in. Every file in the AppImage
  gets it as its modification time, and so do the squashfs and the `.zsync` file.

Other things must match too:
- **Update information:** set `B68K_UPDATE_INFORMATION` exactly as the release did, because
  it is embedded in the AppImage.
- **Local source trees:** `-s` builds are reproducible only if the tree is a git checkout.
  Otherwise the build uses the current time and prints a warning.
- **Extra CMake options** change the result, as they should.

### Reproducing a release

Every AppImage records what it was built from. Print it with `--build-info`:
```
$ ./Basilisk68k-x86_64.AppImage --build-info
Basilisk68k:       v3.05
  commit:          736223a6b7cbaedc290e3db44bdbc3316bb1dbdc
AppImage recipe:   a5d34af6cf525dda8f65bf6e61ac1bf64aedaf60fbcb1694066d84ec79f43ad1
Update info:       gh-releases-zsync|Korkman|basilisk68k-appimage|latest|Basilisk68k-x86_64.AppImage.zsync
Build inputs (see BUILD.md, Reproducing a release):
  BASE_IMAGE=docker.io/library/ubuntu:22.04@sha256:...
  ...
```
(This is shortened. The file is also in the AppImage, at `usr/share/basilisk68k/build-info.txt`.)
Each release also has its inputs as `build-inputs.env`. To rebuild a release, check out the
recipe commit, then build the same tag with the release's inputs and update information:
```sh
git clone https://github.com/Korkman/basilisk68k-appimage && cd basilisk68k-appimage
git checkout <AppImage recipe commit>
curl -fsSLO https://github.com/Korkman/basilisk68k-appimage/releases/download/<tag>/build-inputs.env
B68K_UPDATE_INFORMATION='<Update info>' ./build.sh -i build-inputs.env -r <tag>
sha256sum out/Basilisk68k-x86_64.AppImage
```
The checksum matches the one in the release notes and in the release's `.sha256` file. For a
release, the inputs block of `--build-info` is the same as `build-inputs.env`, so it can be saved
and passed to `-i` instead.

A build with unpinned inputs records them too: the tag of the base image, an empty
`UBUNTU_SNAPSHOT` for the live archive, and the checksums of the `continuous` tools it
downloaded. That shows what was used, but such a build cannot be repeated once those move on.

## Automatic releases

[.github/workflows/upstream-release.yml](.github/workflows/upstream-release.yml) checks every day
whether upstream's latest release (not a draft or prerelease) has a release here with the same
tag. If not, it pins the build inputs with `scripts/resolve-inputs.sh`, runs
`./build.sh -i build-inputs.env -r <tag>`, and publishes a release with that tag. The release
contains the AppImage, its `.sha256` and `.zsync` files, and `build-inputs.env`. Its notes link to
the upstream release, give the checksum and point to Reproducing a release.

The AppImage also gets a signed [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations)
(SLSA provenance, signed keylessly through Sigstore with the workflow's identity). It records which
workflow, commit and run built the file, and `gh attestation verify Basilisk68k-x86_64.AppImage
-R <owner>/<repo>` checks it. The attestation sits beside the AppImage, not inside it, so
signing doesn't affect reproducibility. The AppImage
carries update information pointing to the latest release here. The `cache/` directory is kept
between runs with `actions/cache`. The container image is built from scratch each time.

To run it by hand, use **Run workflow** on the Actions tab. **tag** builds a given upstream
release instead of the latest, and **replace** rebuilds a release that already exists here,
for example after a fix to the build. Only the latest upstream release is checked, so if
upstream publishes two releases between two daily checks, the older one is skipped. Build it by hand if
it is needed.

[.github/workflows/build-bot.yml](.github/workflows/build-bot.yml) runs the same check when
Korkman or nerdistmonk (the author of basilisk68k) comments `Hey build bot, please build!` on an
issue. It reacts with a rocket and replies with the result. Comments from anyone else are ignored.
It only builds the latest upstream release, and only if it is missing here. To replace an existing
release, for example after a fix to the build, write `Hey build bot, please rebuild!`.

GitHub turns off scheduled workflows in a public repository after 60 days without activity in it.
It then shows a button on the Actions tab to turn the workflow back on.

## Layout

| Path | Purpose |
|---|---|
| `build.sh` | Host side: builds the container image and runs the build in it |
| `containers/<distro>/Containerfile` | One build environment per directory, chosen with `-d <distro>` |
| `scripts/build-appimage.sh` | Container side: fetch, configure, build, install to an AppDir, run linuxdeploy |
| `scripts/git-cache.sh` | Checks out a ref (or the newest matching tag) through the bare mirror in `cache/git/` |
| `scripts/resolve-inputs.sh` | Prints the current concrete value of every build input, for `./build.sh -i` |
| `.github/workflows/upstream-release.yml` | Daily check for upstream releases; builds and releases the AppImage |
| `appimage/AppRun` | AppImage entry point: answers `--build-info`, copies `appimage-keycodes` and `appimage-tunconfig`, changes to the AppImage's folder (or `$B68K_WORKDIR`) so relative paths are relative to it, then starts the emulator |
| `appimage/` | Desktop file, AppStream metadata and icon |

## Build environments

**ubuntu-22.04** (default): GCC 12 from the Ubuntu archive, and SDL3 built from source
(`SDL_VERSION` build argument in the Containerfile), because Ubuntu 22.04 does not package SDL3.
Packages come from the live Ubuntu archive, or from the snapshot at `UBUNTU_SNAPSHOT`.
The AppImage needs glibc 2.35 or newer. It has been tested starting on
Debian 12, Ubuntu 24.04, Fedora, Arch and openSUSE Tumbleweed.

To add another environment, create `containers/<name>/Containerfile`. It must provide:
- a C/C++ toolchain (with `CC`/`CXX` set if it isn't the default), CMake, Ninja and pkg-config
- SDL3 found through pkg-config, plus glib, and optionally SANE, development files
- `linuxdeploy`, `appimagetool` and `zsyncmake` on `PATH` (extracted, since there is no FUSE in
  the container), `APPIMAGE_RUNTIME` pointing to a downloaded AppImage runtime, `rsvg-convert`,
  `git` and `ccache`
- build arguments that pin its inputs, if its builds are to be reproducible (see Reproducible
  builds). `scripts/resolve-inputs.sh` resolves the ubuntu-22.04 ones.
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
