<p align="center"><img src="docs/icon.png" width="140" alt="Winery icon"></p>

<h1 align="center">Winery</h1>

<p align="center"><b>Windows programs and games on your Mac, one click away.</b><br>
Drop in a folder. Winery sets everything up and gives you a Mac app that just opens it.</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-7D1538?style=flat-square&logo=apple&logoColor=white">
  <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-supported-7D1538?style=flat-square">
  <img alt="Liquid Glass" src="https://img.shields.io/badge/design-Liquid%20Glass-E3C7D0?style=flat-square">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-555?style=flat-square"></a>
</p>

<p align="center">
  <a href="../../releases"><b>Download</b></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#features">Features</a> ·
  <a href="README.es.md">Español</a>
</p>

---

## Why Winery

<table>
<tr>
<td width="33%" valign="top">

### 📂 Drop a folder, done
Winery finds the program, works out what it needs (Visual C++, .NET, DirectX…) and installs it all in one go.

</td>
<td width="33%" valign="top">

### 🍷 Real Mac apps
Every program gets its own app with its own icon, ready in Launchpad, the Dock and Spotlight.

</td>
<td width="33%" valign="top">

### 🎮 Made for modern games
DirectX 11 through Vulkan and Metal, plus mouse support for Unity 6 games, working out of the box.

</td>
</tr>
</table>

Winery runs on the official [WineHQ](https://www.winehq.org/) Wine and keeps each set of programs in its own **bottle**: an isolated Windows with its own version, programs and requirements. Nothing spills into the rest of your Mac.

## Quick start

1. **Install Wine and Winetricks** (one-time, [see below](#requirements)).
2. **Download Winery** from [Releases](../../releases) and move it to `/Applications`.
3. **Create a bottle** with **+**, for example "Games" on Windows 10.
4. **Add Folder…** and choose the program's folder (or drop it on the window). Check what Winery found and click **Get Ready**.
5. **Play.** Open it from the bottle, or from its new app in Launchpad.

> [!TIP]
> Already have an installer? Use **Open File…** with it. What it installs shows up under **Installed (Start Menu)**.

## Features

**Bottles**
- As many isolated Windows as you like, from Windows XP to Windows 11.
- Pick an icon and colour for each one, so games, work and tools are easy to tell apart.
- Rename them, switch their Windows version or move them to the Trash.

**Add Folder**
- Finds the main executable, including Unity and Unreal layouts, and skips uninstallers, crash handlers and setup files.
- Detects requirements from the DLLs the program uses, the installers it ships with and its .NET settings.
- Installs everything in one step, reusing the installers in the folder when they're Microsoft's own, so nothing is downloaded twice.
- Copies the program into the bottle and makes a Mac app for it in `~/Applications/Winery`.

**Apps**
- A grid with every program's own icon; one click opens it.
- Right-click to rename it, or to make or remove its Mac app.
- Start Menu shortcuts created by installers show up too.

**Games**
- **DirectX 10/11** through [DXVK-macOS](https://github.com/Gcenx/DXVK-macOS) and MoltenVK, on by default in new bottles.
- **Mouse clicks in Unity 6 games**, which plain Wine ignores.

**Requirements**
- Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, Microsoft fonts or any [Winetricks](https://github.com/Winetricks/winetricks) component with one click.
- Shows what's already installed, and any install can be stopped.

**Everything else**
- Open `.exe`, `.msi`, `.bat` and `.lnk` files with **Open File…**, by dropping them on the window or Dock icon, or with **Open With → Winery** in Finder.
- **Tools:** Wine configuration, Registry Editor, Command Prompt, File Explorer, Task Manager, Add or Remove Programs, drive C: in Finder, and force-quit for a whole bottle.
- **Log** with live Wine output, and a detailed mode for troubleshooting.
- **Liquid Glass** design on macOS 26, translucent materials on earlier versions.
- In **English and Spanish**, following your system language.

## Requirements

| | |
|---|---|
| **macOS** | 14 Sonoma or later (Liquid Glass needs macOS 26) |
| **Rosetta 2** | On Apple silicon: `softwareupdate --install-rosetta` |
| **Wine** | From WineHQ, in `/Applications` (`Wine Stable`, `Wine Staging` or `Wine Devel`) |
| **Winetricks** | For requirements and Add Folder |

### Install Wine and Winetricks

1. Download `wine-stable-…-macos-x64.tar.xz` from the [official WineHQ macOS builds](https://github.com/Gcenx/macOS_Wine_builds/releases).
2. Extract it and move `Wine Stable.app` to `/Applications`.
3. Wine isn't notarized by Apple. If macOS blocks it, remove the quarantine flag:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Wine Stable.app"
   ```
4. Install Winetricks with [Homebrew](https://brew.sh):
   ```bash
   brew install winetricks
   ```

### Install Winery

Download `Winery.zip` from [Releases](../../releases), unzip it and move `Winery.app` to `/Applications`.

> [!NOTE]
> Winery isn't notarized. The first time, right-click the app and choose **Open**, or go to **System Settings → Privacy & Security → Open Anyway**.

## Good to know

- Bottles live in `~/Library/Application Support/Winery/Bottles`. Each one is a regular `WINEPREFIX`, so it also works with Wine from Terminal.
- Programs run with your permissions and can read your home folder. Only open programs from sources you trust.
- Winery turns off `winemenubuilder`, so Wine never creates shortcuts or file associations outside the bottle, and it never runs installers from a folder without showing you first.

<details>
<summary><b>Under the hood</b></summary>

<br>

- **DirectX 11:** Wine's own Direct3D can't create DirectX 11 devices on macOS. Winery bundles DXVK-macOS (pinned to one release, checked by SHA-256 at build time) and switches it per bottle in **Tools**.
- **Unity 6 mouse:** Unity 6 reads the mouse as a "pointer" (`EnableMouseInPointer`), which Wine doesn't support ([bug 53847](https://bugs.winehq.org/show_bug.cgi?id=53847)), so clicks never arrive. Winery starts programs through `winerylaunch.exe`, which loads `winerypointer.dll` to turn mouse input into pointer input as Windows does. Programs that don't ask for it see no change. Source in `Native/`.
- **Installers from the folder:** copies identical to Microsoft's (checked by SHA-256) go through Winetricks' cache; Visual C++, DirectX and OpenAL ones are installed directly with Winetricks' own settings.
- **See what Add Folder would detect**, without opening the app:
  ```bash
  /Applications/Winery.app/Contents/MacOS/Winery --analyze "/path/to/folder"
  ```

</details>

## Build from source

You need Xcode or the Command Line Tools (Swift 5.10 or later; Liquid Glass needs the macOS 26 SDK).

```bash
git clone https://github.com/aldanlt/winery.git
cd winery
./build.sh
```

The app is written to `build.noindex/Winery.app`. With [mingw-w64](https://www.mingw-w64.org/) installed (`brew install mingw-w64`), `build.sh` also rebuilds the Windows parts in `Native/`; without it, it uses the prebuilt copies in `Resources/native`.

## Translations

English is the source language. Translations live in `Resources/<language>.lproj/Localizable.strings`. To add one, copy `Resources/es.lproj`, translate the right-hand side of each line and add the language code to `CFBundleLocalizations` in `Resources/Info.plist`. Pull requests welcome.

## License

[MIT](LICENSE). Winery isn't affiliated with WineHQ, CodeWeavers, Whisky or Microsoft.
