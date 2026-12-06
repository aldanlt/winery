<p align="center"><img src="docs/icon.png" width="128" alt="Icono de Winery"></p>

<h1 align="center">Winery</h1>

<p align="center">Abre programas de Windows en tu Mac con el Wine oficial de <a href="https://www.winehq.org/">WineHQ</a>, desde una interfaz nativa con estilo Liquid Glass.</p>

<p align="center"><a href="README.md">English</a> · <b>Español</b></p>

---

Winery guarda tus programas de Windows en **botellas**: Windows aislados, cada uno con sus programas y requisitos. Mete la carpeta de un programa y Winery instala el programa y todo lo que necesita (Visual C++, .NET, DirectX…) en una botella, y te deja un icono de app que lo abre con un clic, desde Winery o directamente desde el Launchpad, el Dock o Spotlight.

## Qué hace

- **Botellas:** crea todos los Windows aislados que quieras, cada uno con su versión (de XP a Windows 11). Puedes renombrarlas, cambiar la versión o mandarlas a la Papelera.
- **Añadir carpeta:** elige o arrastra la carpeta de un programa y Winery:
  - encuentra el ejecutable principal (reconoce juegos de Unity y Unreal y descarta desinstaladores, crash handlers e instaladores);
  - detecta sus requisitos por las DLL que importa, los instaladores de requisitos que trae y su configuración de .NET;
  - los instala de una vez. Si la carpeta trae sus propios instaladores, Winery los usa: las copias idénticas a las de Microsoft (comprobadas por SHA-256) pasan por Winetricks sin descargar nada, y las de Visual C++, DirectX y OpenAL se instalan directamente con los mismos ajustes que aplica Winetricks. El resto se descarga con Winetricks;
  - instala el programa en la botella (`C:\Games`) y lo añade a las apps de la botella;
  - crea una **app de Mac** en `~/Applications/Winery`, con el icono del programa, para abrirlo desde el Launchpad, el Dock o Spotlight.
- **Abrir archivos:** con **Abrir archivo…**, arrastrándolos a la ventana o al icono del Dock, o con **Abrir con → Winery** en el Finder. Admite `.exe`, `.msi`, `.bat` y `.lnk`.
- **Requisitos:** instala Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, fuentes de Microsoft o cualquier otro componente de [Winetricks](https://github.com/Winetricks/winetricks) con un clic, y muestra lo que ya está instalado. Puedes detener una instalación en cualquier momento, y las de .NET se saltan la precompilación que se cuelga en Wine.
- **DirectX 11:** las botellas pueden ejecutar DirectX 10/11 por Vulkan con [DXVK-macOS](https://github.com/Gcenx/DXVK-macOS), sobre Metal mediante MoltenVK. El Direct3D propio de Wine no puede crear dispositivos DirectX 11 en macOS, así que la mayoría de juegos recientes (Unity, Unreal…) lo necesitan. Viene activado en las botellas nuevas y se cambia en **Herramientas**. DXVK va incluido en Winery (licencia zlib).
- **Ratón en juegos de Unity 6:** Unity 6 y otros programas leen el ratón como «puntero» (`EnableMouseInPointer`), algo que Wine no admite ([bug 53847](https://bugs.winehq.org/show_bug.cgi?id=53847)): el cursor se mueve pero los clics se ignoran. Winery abre los programas con un pequeño lanzador (`winerylaunch.exe`) que carga `winerypointer.dll`, que convierte el ratón en entrada de puntero como hace Windows. Los programas que no lo piden no notan nada. El código está en `Native/`; `build.sh` lo recompila si mingw-w64 está instalado (`brew install mingw-w64`).
- **Apps:** cada botella tiene una cuadrícula de apps con el icono de cada programa; un clic y se abre. Con clic derecho las renombras o creas y quitas su app de Mac. Los nombres no se repiten, y si añades la misma carpeta otra vez se reutiliza el programa en lugar de duplicarlo. Los accesos del menú Inicio que crean los instaladores también aparecen ahí.
- **Herramientas:** configuración de Wine, editor del registro, consola, explorador, administrador de tareas, desinstalar programas, disco C: en el Finder y cerrar a la fuerza todos los procesos de una botella.
- **Registro:** salida de Wine y Winetricks en directo, con modo detallado para diagnosticar problemas.
- Diseño **Liquid Glass** en macOS 26, y materiales translúcidos en versiones anteriores.
- **En inglés y en español**, según el idioma del sistema.

## Requisitos

- macOS 14 (Sonoma) o posterior. El estilo Liquid Glass necesita macOS 26.
- En Mac con Apple Silicon, Rosetta 2 (`softwareupdate --install-rosetta`).
- **Wine** de WineHQ en `/Applications` (`Wine Stable.app`, `Wine Staging.app` o `Wine Devel.app`).
- **Winetricks**, para los requisitos y Añadir carpeta.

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

## Instalar Winery

Descarga `Winery.zip` de [Releases](../../releases), descomprímelo y mueve `Winery.app` a `/Applications`.

Winery no está notarizada. La primera vez, haz clic derecho sobre la app → **Abrir**, o ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

### Compilar desde el código

Necesitas Xcode o las Command Line Tools (Swift 5.10 o posterior; el estilo Liquid Glass necesita el SDK de macOS 26).

```bash
git clone https://github.com/aldanlt/winery.git
cd winery
./build.sh
```

La app queda en `build.noindex/Winery.app`.

## Cómo se usa

1. Pulsa **+** y crea una botella (por ejemplo, «Juegos» con Windows 10).
2. Pulsa **Añadir carpeta…** (o arrastra una carpeta a la ventana) y elige la carpeta del programa. Revisa el archivo principal y los requisitos, y pulsa **Dejar listo**.
3. Cuando termine, abre el programa desde **Programas → Fijados**.

También puedes instalar un programa con **Abrir archivo…** y su instalador; aparecerá en **Instalados (menú Inicio)**.

Las botellas se guardan en `~/Library/Application Support/Winery/Bottles`. Cada una es un `WINEPREFIX` normal, así que también puedes usarla con Wine desde la terminal.

Para ver qué detectaría Añadir carpeta sin abrir la interfaz:

```bash
/Applications/Winery.app/Contents/MacOS/Winery --analyze "/ruta/a/la/carpeta"
```

## Traducciones

El idioma original es el inglés. Las traducciones están en `Resources/<idioma>.lproj/Localizable.strings`. Para añadir un idioma, copia `Resources/es.lproj`, traduce la parte derecha de cada línea y añade el código del idioma a `CFBundleLocalizations` en `Resources/Info.plist`.

## Seguridad

Los programas que abres con Wine se ejecutan con tus permisos y pueden leer y escribir en tu carpeta de usuario. Abre solo programas de fuentes de confianza. Winery desactiva `winemenubuilder` para que Wine no cree accesos directos ni asociaciones de archivos fuera de la botella, y nunca ejecuta los instaladores de requisitos que trae una carpeta.

## Licencia

[MIT](LICENSE). Winery no está afiliada a WineHQ, CodeWeavers, Whisky ni Microsoft.
