<p align="center">
  <img src="assets/logo.png" width="112" alt="">
</p>

<h1 align="center">TwinLensX</h1>

<p align="center">
  Compare and merge files and folders, side by side.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/platforms-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20Android-7c3aed" alt="macOS, Windows, Linux and Android">
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter" alt="Flutter 3.50">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/compare_dark.png">
  <img src="docs/images/compare_light.png" alt="Two versions of a PL/SQL package side by side, with changed, added and removed lines coloured">
</picture>

TwinLensX shows what changed between two files, two folders or two pieces of pasted text, and
lets you move changes across and edit in place. It also resolves three-way merges, and works as
the diff and merge tool of Git and Sourcetree. Files stay on your computer: the app sends nothing anywhere.

[Features](#features) · [Install](#install) · [Git and Sourcetree](#git-and-sourcetree) · [Shortcuts](#shortcuts) · [Development](#development)

## Features

**Files**
- Changes marked line by line and word by word; blocks that only moved are shown in purple.
- Edit in either pane, or move a whole difference or just the selected lines to the other side.
- An outline of procedures, classes, keys or headings, each marked changed, new, moved or removed.
- A strip beside the scrollbar with every difference in the file, and a view that hides unchanged lines.
- Ignore whitespace, blank lines, letter case or comments. This never changes the files.
- Colours for SQL and PL/SQL, Java, C#, Dart, JavaScript and similar, Python, HTML, XML, JSON, YAML and properties.
- Export the comparison as an HTML report.

**Folders**
- Two trees lined up row by row, with sizes, dates and the number of files that differ.
- Copy single items, or sync one side to the other after seeing what that will do.
- Replaced and removed files are kept in `~/.twinlens_backup`.
- Hide names with patterns such as `*.log, build/`.

**Merging**
- Yours, theirs and the common base above the result. Only real conflicts are left for you to decide.

**Other files**
- CSV and Excel as tables, Word by its text, PDF by its text (macOS only), pictures by pixel, anything else as bytes.

**The app**
- Tabs, recent comparisons, light and dark themes, and dropping files onto the window (macOS only).

| Folders | Three-way merge |
|---|---|
| ![Two folder trees side by side](docs/images/folders.png) | ![A merge with one conflict left](docs/images/merge.png) |

## Install

Download the file for your system from [Releases](../../releases), or [build it yourself](docs/BUILDING.md).

| System | File | Then |
|---|---|---|
| macOS 12 or newer, Apple silicon | `-apple-silicon.dmg` | Drag TwinLensX to Applications |
| macOS 12 or newer, Intel | `-intel.dmg` | The same |
| Windows (64-bit) | `-setup.exe` | Run it |
| Debian, Ubuntu | `.deb` | `sudo apt install ./TwinLensX-*.deb` |
| Other Linux | `.tar.gz` | Unpack it and run `twinlens` |
| Android (made for tablets) | `.apk` | Open it, then allow "All files access" for TwinLensX in the system settings |

The apps are not signed with a paid certificate, so macOS and Windows warn the first time.
On macOS choose System Settings → Privacy & Security → Open Anyway. On Windows choose More info → Run anyway.

> [!NOTE]
> TwinLensX is developed and used on macOS. The Windows and Linux versions have had little testing so far.

## Git and Sourcetree

Add this to `~/.gitconfig`, with the program's path on your system:

```ini
[diff]
    tool = twinlensx
[difftool]
    prompt = false
[difftool "twinlensx"]
    cmd = /Applications/TwinLensX.app/Contents/MacOS/twinlens \"$LOCAL\" \"$REMOTE\"
[merge]
    tool = twinlensx
[mergetool "twinlensx"]
    cmd = /Applications/TwinLensX.app/Contents/MacOS/twinlens --merge \"$LOCAL\" \"$REMOTE\" \"$BASE\" \"$MERGED\"
    trustExitCode = true
```

| System | Program |
|---|---|
| macOS | `/Applications/TwinLensX.app/Contents/MacOS/twinlens` |
| Windows | `%LOCALAPPDATA%\Programs\TwinLensX\twinlens.exe`, written out in full with `/` instead of `\` |
| Linux | `twinlensx` from the `.deb`, or the path of the unpacked `twinlens` |

```sh
git difftool                                              # changes not yet committed
git mergetool                                             # conflicts of a merge
git difftool --dir-diff origin/main...origin/my-branch    # everything a pull request changes
```

With `--dir-diff` the changed files are listed on the left, with the diff of the chosen one beside them.
Git compares temporary copies there, so changes saved in them are lost.

**Sourcetree:** in Settings → Diff, set both tools to Custom and enter the program's path, then these arguments.

| | Arguments |
|---|---|
| Diff | `"$LOCAL" "$REMOTE"` |
| Merge | `--merge "$LOCAL" "$REMOTE" "$BASE" "$MERGED"` |

**From a terminal**, give the program two files or two folders.

## Shortcuts

On Windows and Linux use Ctrl instead of ⌘, and Alt instead of ⌥.

| Keys | What they do |
|---|---|
| ⌘T, ⌘W | Open or close a tab |
| ⌥⌘↓, ⌥⌘↑ | Next or previous difference |
| ⌥⌘→, ⌥⌘← | Move the difference, or the selected lines, right or left |
| ⌘F, ⌘G | Find in both panes, next match |
| ⌘L | Go to a line |
| ⌘S, ⌘Z, ⌘R | Save, undo, read the files again |
| ⌘A, ⌘C, ⌘V | Select all, copy, paste |
| ⌘+, ⌘−, ⌘0 | Larger, smaller or normal text |

Click a line to type in it. Drag over lines, or Shift-click, to select several; right-click for more.

## Development

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer.

```sh
flutter run -d macos          # or windows, linux
flutter analyze
flutter test
dart tool/build.dart macos    # makes the dmgs in dist/
```

[Building and releasing](docs/BUILDING.md) covers every platform, signing and the GitHub workflow.

### How the code is arranged

Everything points towards `domain`, and `test/layers_test.dart` fails when a file breaks that.

| Folder | Holds | May use |
|---|---|---|
| `lib/presentation` | Screens and widgets | `application`, `domain`, Flutter |
| `lib/application` | Riverpod controllers and their state | `domain`, Riverpod |
| `lib/data` | Files, folders, settings, Git and system calls | `domain` |
| `lib/domain` | Diff, merge, syntax and report rules, and the interfaces that `data` fulfils | nothing |

`lib/main.dart` joins the layers. Tests replace the outer ones, so the logic runs without a screen or a disk.

### Contributing

Bug reports and pull requests are welcome. For a bug, say which system you use and, if you can,
attach two small files that show it, without anything confidential. For a pull request, add a
test for what you change, and make sure `flutter analyze` and `flutter test` pass.

## License

[MIT](LICENSE) © 2026 Md. Asaduzzaman
