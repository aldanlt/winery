# Barrica

Interfaz gráfica para macOS que abre programas de Windows con el [Wine](https://www.winehq.org/) oficial de WineHQ. Organiza los programas en **botellas** (Windows aislados) e instala sus requisitos (Visual C++, .NET, DirectX…) con un clic.

*A native macOS GUI for running Windows programs with the official WineHQ Wine build: isolated bottles, one-click requirements via Winetricks. See [English](#english) below.*

## Qué hace

- **Botellas:** crea varios Windows aislados, cada uno con su versión (XP a Windows 11). Puedes renombrarlas, cambiar la versión o mandarlas a la Papelera.
- **Abrir programas:** con el botón **Abrir archivo…**, arrastrando a la ventana o con **Abrir con → Barrica** en el Finder. Admite `.exe`, `.msi`, `.bat` y `.lnk`.
- **Requisitos:** instala Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, fuentes de Microsoft y cualquier otro componente de [Winetricks](https://github.com/Winetricks/winetricks), y muestra lo que ya está instalado.
- **Programas:** fija los que uses a menudo y ve los que aparecen en el menú Inicio de la botella al instalarlos.
- **Herramientas:** configuración de Wine, editor del registro, consola, explorador, administrador de tareas, desinstalar programas, abrir el disco C: y cerrar todos los procesos de una botella.
- **Registro:** salida de Wine y Winetricks en directo, con modo detallado para diagnosticar problemas.

## Requisitos

- macOS 14 (Sonoma) o posterior.
- En Mac con Apple Silicon, Rosetta 2 (`softwareupdate --install-rosetta`).
- **Wine** de WineHQ en `/Applications` (`Wine Stable.app`, `Wine Staging.app` o `Wine Devel.app`).
- **Winetricks** para la pestaña de requisitos.

### Instalar Wine y Winetricks

1. Descarga `wine-stable-…-macos-x64.tar.xz` de las [compilaciones oficiales de WineHQ para macOS](https://github.com/Gcenx/macOS_Wine_builds/releases).
2. Descomprímelo y mueve `Wine Stable.app` a `/Applications`.
3. Wine no está notarizado por Apple. Si macOS lo bloquea, quita la cuarentena:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Wine Stable.app"
   ```
4. Instala Winetricks con [Homebrew](https://brew.sh):
   ```bash
   brew install winetricks
   ```

## Instalar Barrica

Descarga `Barrica.zip` de [Releases](../../releases), descomprímelo y mueve `Barrica.app` a `/Applications`.

Barrica no está notarizada. La primera vez, haz clic derecho sobre la app → **Abrir**, o ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

### Compilar desde el código

Necesitas Xcode o las Command Line Tools (Swift 5.10 o posterior).

```bash
git clone https://github.com/aldanlt/barrica.git
cd barrica
./build.sh
```

La app queda en `build/Barrica.app`.

## Cómo se usa

1. Pulsa **+** y crea una botella (por ejemplo, «Juegos» con Windows 10).
2. Si el programa necesita algo, instálalo en la pestaña **Requisitos** (lo más habitual es `vcrun2022`).
3. Pulsa **Abrir archivo…** y elige el instalador o el `.exe`.
4. Lo que instales aparece en **Programas**. Fija lo que uses a menudo.

Las botellas se guardan en `~/Library/Application Support/Barrica/Bottles`. Cada una es un `WINEPREFIX` normal, así que también puedes usarla con Wine desde la terminal.

## Seguridad

Los programas que abres con Wine se ejecutan con tus permisos y pueden leer y escribir en tu carpeta de usuario. Abre solo programas de fuentes de confianza. Barrica desactiva `winemenubuilder` para que Wine no cree accesos directos ni asociaciones de archivos fuera de la botella.

## Licencia

[MIT](LICENSE). Barrica no está afiliada a WineHQ, CodeWeavers, Whisky ni Microsoft.

---

## English

**Barrica** is a SwiftUI front-end for the official WineHQ macOS build.

- Create isolated **bottles** (Wine prefixes) with a chosen Windows version.
- Open `.exe`, `.msi`, `.bat` and `.lnk` files with a button, by drag and drop, or with Finder's *Open With*.
- Install common requirements (Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, core fonts, or any Winetricks verb) with one click.
- Pin programs, list Start Menu shortcuts, launch Wine tools, and watch a live log.

**Requirements:** macOS 14+, Rosetta 2 on Apple Silicon, `Wine Stable.app` (or Staging/Devel) from the [WineHQ macOS builds](https://github.com/Gcenx/macOS_Wine_builds/releases) in `/Applications`, and `brew install winetricks`.

**Build:** `./build.sh` → `build/Barrica.app`. Licensed under MIT.
