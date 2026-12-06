<p align="center"><img src="docs/icon.png" width="128" alt="Winery icon"></p>

<h1 align="center">Winery</h1>

<p align="center">Run Windows programs on your Mac with the official <a href="https://www.winehq.org/">WineHQ</a> Wine, through a native Liquid Glass interface.</p>

<p align="center"><b>English</b> · <a href="README.es.md">Español</a></p>

---

Winery keeps your Windows programs in **bottles**: isolated Windows environments, each with its own programs and requirements. Drop in a program's folder and Winery installs the program and everything it needs (Visual C++, .NET, DirectX…) in a bottle, then gives you an app icon that opens it with one click, from Winery or straight from Launchpad, the Dock or Spotlight.

## Features

- **Bottles:** create as many isolated Windows environments as you like, each with its own Windows version (XP to Windows 11). Rename them, switch their version or move them to the Trash.
- **Add Folder:** choose or drop a program folder and Winery will:
  - find the main executable (it recognises Unity and Unreal layouts and skips uninstallers, crash handlers and setup files);
  - detect its requirements from the DLLs it imports, the redistributable installers it ships with and its .NET configuration;
  - install them in one go. If the folder ships its own installers, Winery uses them: copies identical to Microsoft's (checked by SHA-256) go through Winetricks without downloading anything, and Visual C++, DirectX and OpenAL ones are installed directly with the same settings Winetricks applies. Anything else is downloaded with Winetricks;
  - install the program in the bottle (`C:\Games`) and add it to the bottle's apps;
  - make a **Mac app** for it in `~/Applications/Winery`, with the program's own icon, so it opens from Launchpad, the Dock or Spotlight.
- **Open files:** use **Open File…**, drop files on the window or the Dock icon, or pick **Open With → Winery** in Finder. Works with `.exe`, `.msi`, `.bat` and `.lnk`.
- **Requirements:** install Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, Microsoft fonts or any other [Winetricks](https://github.com/Winetricks/winetricks) component with one click, and see what is already installed. Installs can be stopped at any time, and .NET installs skip the precompilation step that hangs under Wine.
- **DirectX 11:** bottles can run DirectX 10/11 through Vulkan with [DXVK-macOS](https://github.com/Gcenx/DXVK-macOS), on Metal via MoltenVK. Wine's own Direct3D cannot create DirectX 11 devices on macOS, so most recent games (Unity, Unreal…) need it. It is on by default in new bottles and can be switched in **Tools**. DXVK ships inside Winery (zlib licence).
- **Mouse in Unity 6 games:** Unity 6 and other programs read the mouse as a "pointer" (`EnableMouseInPointer`), which Wine does not support ([bug 53847](https://bugs.winehq.org/show_bug.cgi?id=53847)): the cursor moves but clicks are ignored. Winery starts programs through a small launcher (`winerylaunch.exe`) that loads `winerypointer.dll`, which turns mouse input into pointer input as Windows does. Programs that do not ask for it see no change. Source in `Native/`; rebuilt by `build.sh` when mingw-w64 is installed (`brew install mingw-w64`).
- **Apps:** each bottle has an app grid with the programs' own icons; one click opens them. Right-click to rename them or to make or remove a Mac app. Names are unique, and adding the same folder again reuses the program instead of duplicating it. The Start Menu shortcuts that installers create show up there too.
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
