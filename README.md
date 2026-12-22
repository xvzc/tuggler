# tuggler

A tiling window manager for macOS. tuggler lays out windows in a binary split tree,
keeps up to ten workspaces on the main monitor, and is driven by key bindings and rules
in a TOML config. It lives in the menu bar, where a badge shows the active workspace.

- Tiling with `longest_side` or `spiral` splits, gaps, padding, and resizable dividers
- Workspaces: windows on inactive workspaces are parked out of sight, not minimized
- Key bindings for focus, swap, resize, rotate, flip, float, fullscreen, and workspaces
- Rules by bundle ID or window title: float, ignore, or send to a workspace
- An optional border around the focused window, and optional animation
- The config reloads when the file changes; an invalid config keeps the previous one

## Requirements

- macOS 15 or later, on Apple silicon or Intel

## Install

1. Download `tuggler-<version>.zip` from the
   [latest release](https://github.com/xvzc/tuggler/releases/latest).
2. Unzip it and move `tuggler.app` to `/Applications`.
3. Open `tuggler.app`.

tuggler is signed with its own certificate but is not notarized by Apple, so macOS
blocks the first launch. To allow it, open System Settings, go to Privacy & Security,
and click Open Anyway next to the message about tuggler. Or remove the quarantine
attribute before the first launch:

```bash
xattr -d com.apple.quarantine /Applications/tuggler.app
```

To check the download, compare its checksum with the `.sha256` file from the release:

```bash
shasum -a 256 -c tuggler-<version>.zip.sha256
```

To update, replace `tuggler.app` with the new version. Every release is signed with the
same certificate, so the permissions below carry over.

## Permissions

tuggler asks for these in System Settings, under Privacy & Security. Until they are
granted, its menu shows what is missing.

| Permission       | Used for                                           |
| ---------------- | -------------------------------------------------- |
| Accessibility    | Reading, moving, resizing, and focusing windows    |
| Input Monitoring | Key bindings and mouse moves and resizes           |

Key bindings are suspended while macOS Secure Input is on, for example while a password
field has focus. The menu shows a note while it is active.

## Configuration

tuggler reads `~/.config/tuggler/tuggler.toml`. Without the file, it tiles windows with
the default layout and has no key bindings. Start from the example:

```bash
mkdir -p ~/.config/tuggler
curl -fsSL https://raw.githubusercontent.com/xvzc/tuggler/main/examples/tuggler.toml \
  -o ~/.config/tuggler/tuggler.toml
```

[`examples/tuggler.toml`](examples/tuggler.toml) documents every key: workspaces,
layout, border, animation, key bindings, and rules. Unknown keys are errors. When the
config has an error, tuggler keeps the previous config and shows the error in its menu.

## Build from source

Building needs the Swift 6 toolchain from Xcode or the Command Line Tools.

```bash
./scripts/test.sh                 # run the tests
./scripts/make-signing-cert.sh    # once: create the local tuggler-dev signing identity
./scripts/bundle.sh --install     # build, sign, and copy to ~/Applications/tuggler.app
```

A local build uses the bundle ID `io.github.xvzc.tuggler.dev`, so its permissions stay
apart from those of a release. It must be signed with a stable identity, not ad hoc:
macOS ties the permissions to the signing certificate, and an ad hoc signature changes
on every build.

Releases are automated with [release-please](https://github.com/googleapis/release-please).
PR titles follow [Conventional Commits](https://www.conventionalcommits.org/), and PRs are
squash-merged. release-please keeps a release PR open with the next version and changelog;
merging it publishes the release, and the [release workflow](.github/workflows/release.yml)
attaches the signed app.

## License

[MIT](LICENSE)
