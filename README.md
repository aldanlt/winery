<p align="center"><img src="docs/icon.png" width="128" alt="Winery icon"></p>

<h1 align="center">Winery</h1>

<p align="center">Run Windows programs on your Mac with the official <a href="https://www.winehq.org/">WineHQ</a> Wine, through a native Liquid Glass interface.</p>

<p align="center"><b>English</b> · <a href="README.es.md">Español</a></p>

---

Winery keeps your Windows programs in **bottles**: isolated Windows environments, each with its own programs and requirements. Add a program folder and Winery finds its main executable, installs what it needs (Visual C++, .NET, DirectX…) and leaves it ready to open with one click.

## Features

- **Bottles:** create as many isolated Windows environments as you like, each with its own Windows version (XP to Windows 11). Rename them, switch their version or move them to the Trash.
- **Add Folder:** choose or drop a program folder and Winery will:
  - find the main executable (it recognises Unity and Unreal layouts and skips uninstallers, crash handlers and setup files);
  - detect its requirements from the DLLs it imports, the redistributable installers it ships with and its .NET configuration;
  - install them with Winetricks, from the official sources, without running the installers bundled in the folder;
  - pin the program so it opens with one click. You can also copy the folder into the bottle.
- **Open files:** use **Open File…**, drop files on the window or the Dock icon, or pick **Open With → Winery** in Finder. Works with `.exe`, `.msi`, `.bat` and `.lnk`.
- **Requirements:** install Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, Microsoft fonts or any other [Winetricks](https://github.com/Winetricks/winetricks) component with one click, and see what is already installed. Installs can be stopped at any time, and .NET installs skip the precompilation step that hangs under Wine.
- **Programs:** pinned programs plus the Start Menu shortcuts that installers create in the bottle.
- **Tools:** Wine configuration, Registry Editor, Command Prompt, File Explorer, Task Manager, Add or Remove Programs, Drive C: in Finder, and force-quit for every process in a bottle.
- **Log:** live Wine and Winetricks output, with a detailed mode for troubleshooting.
- **Liquid Glass** design on macOS 26, translucent materials on earlier versions.
- **English and Spanish**, following your system language.

## Requirements

- macOS 14 (Sonoma) or later. Liquid Glass needs macOS 26.
- Rosetta 2 on Apple silicon Macs (`softwareupdate --install-rosetta`).
- **Wine** from WineHQ in `/Applications` (`Wine Stable.app`, `Wine Staging.app` or `Wine Devel.app`).
- **Winetricks**, for requirements and Add Folder.

### Install Wine and Winetricks

1. Download `wine-stable-…-macos-x64.tar.xz` from the [official WineHQ macOS builds](https://github.com/Gcenx/macOS_Wine_builds/releases).
2. Extract it and move `Wine Stable.app` to `/Applications`.
3. Wine is not notarized by Apple. If macOS blocks it, remove the quarantine flag:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Wine Stable.app"
   ```
4. Install Winetricks with [Homebrew](https://brew.sh):
   ```bash
   brew install winetricks
   ```

## Install Winery

Download `Winery.zip` from [Releases](../../releases), unzip it and move `Winery.app` to `/Applications`.

Winery is not notarized. The first time, right-click the app and choose **Open**, or go to **System Settings → Privacy & Security → Open Anyway**.

### Build from source

You need Xcode or the Command Line Tools (Swift 5.10 or later; the Liquid Glass look needs the macOS 26 SDK).

```bash
git clone https://github.com/aldanlt/winery.git
cd winery
./build.sh
```

The app is written to `build.noindex/Winery.app`.

## How to use it

1. Click **+** and create a bottle (for example "Games" with Windows 10).
2. Click **Add Folder…** (or drop a folder on the window) and choose the program's folder. Check the main file and requirements, then click **Get Ready**.
3. When it finishes, open the program from **Programs → Pinned**.

You can also install a program with **Open File…** and its installer; it will show up under **Installed (Start Menu)**.

Bottles live in `~/Library/Application Support/Winery/Bottles`. Each one is a regular `WINEPREFIX`, so you can also use it with Wine from Terminal.

To see what Add Folder would detect without opening the interface:

```bash
/Applications/Winery.app/Contents/MacOS/Winery --analyze "/path/to/folder"
```

## Translations

English is the source language. Translations live in `Resources/<language>.lproj/Localizable.strings`. To add a language, copy `Resources/es.lproj`, translate the right-hand side of each line and add the language code to `CFBundleLocalizations` in `Resources/Info.plist`.

## Security

Programs you open with Wine run with your permissions and can read and write your home folder. Only open programs from sources you trust. Winery turns off `winemenubuilder` so Wine does not create shortcuts or file associations outside the bottle, and it never runs the redistributable installers bundled in a folder.

## License

[MIT](LICENSE). Winery is not affiliated with WineHQ, CodeWeavers, Whisky or Microsoft.
