<p align="center"><img src="docs/icon.png" width="140" alt="Icono de Winery"></p>

<h1 align="center">Winery</h1>

<p align="center">Programas y juegos de Windows en macOS con Wine.</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-7D1538?style=flat-square&logo=apple&logoColor=white">
  <img alt="Apple silicon e Intel" src="https://img.shields.io/badge/Apple%20silicon%20e%20Intel-compatible-7D1538?style=flat-square">
  <img alt="Liquid Glass" src="https://img.shields.io/badge/dise%C3%B1o-Liquid%20Glass-E3C7D0?style=flat-square">
  <a href="LICENSE"><img alt="Licencia MIT" src="https://img.shields.io/badge/licencia-MIT-555?style=flat-square"></a>
</p>

<p align="center">
  <a href="../../releases"><b>Descargar</b></a> ·
  <a href="#empezar">Empezar</a> ·
  <a href="#funciones">Funciones</a> ·
  <a href="README.md">English</a>
</p>

---

## Qué hace

Winery es una interfaz para Mac del Wine oficial de [WineHQ](https://www.winehq.org/). Los programas viven en **botellas**: instalaciones de Windows separadas, cada una con su versión de Windows y sus componentes, aisladas entre sí y del resto del Mac.

Cuando añades la carpeta de un programa, Winery elige el ejecutable principal, averigua de qué componentes depende (Visual C++, .NET, DirectX, XNA…), los instala, copia el programa a la botella y le crea una pequeña app de Mac, para que se abra desde el Launchpad, el Dock o Spotlight como cualquier otra app.

Además incluye dos cosas que los juegos recientes necesitan en macOS y que Wine no trae por sí solo: DXVK, para DirectX 10 y 11, y un arreglo para los juegos de Unity 6, que si no ignoran los clics del ratón.

## Empezar

1. **Instala Wine y Winetricks** (una sola vez, [mira abajo](#requisitos)).
2. **Descarga Winery** desde [Releases](../../releases) y muévelo a `/Aplicaciones`.
3. **Crea una botella** con **+**, por ejemplo «Juegos» con Windows 10.
4. **Añadir carpeta…** y elige la carpeta del programa (o suéltala en la ventana). Revisa lo que ha encontrado Winery y pulsa **Dejar listo**.
5. **A jugar.** Ábrelo desde la botella o desde su nueva app en el Launchpad.

> [!TIP]
> ¿Ya tienes un instalador? Ábrelo con **Abrir archivo…**. Lo que instale aparece en **Instalados (menú Inicio)**.

## Funciones

**Botellas**
- Tantos Windows aislados como quieras, de Windows XP a Windows 11.
- Elige un icono y un color para cada una, para distinguir de un vistazo juegos, trabajo y herramientas.
- Cámbiales el nombre o la versión de Windows, o envíalas a la Papelera.

**Añadir carpeta**
- Encuentra el ejecutable principal, también en juegos de Unity y Unreal, y descarta desinstaladores, gestores de errores e instaladores.
- Detecta los requisitos por las DLL que usa el programa, los instaladores que trae y su configuración de .NET.
- Lo instala todo en un paso, aprovechando los instaladores de la carpeta cuando son los de Microsoft, así que nada se descarga dos veces.
- Copia el programa a la botella y le crea una app de Mac en `~/Aplicaciones/Winery`.

**Apps**
- Una cuadrícula con el icono de cada programa; un clic y se abre.
- Las mismas apps se despliegan bajo cada botella en la barra lateral, para abrirlas sin entrar en la botella.
- Clic derecho para cambiarle el nombre o crear o quitar su app de Mac.
- También aparecen los accesos del menú Inicio que crean los instaladores.

**Juegos**
- **DirectX 10/11** con [DXVK-macOS](https://github.com/Gcenx/DXVK-macOS) y MoltenVK, activado en las botellas nuevas.
- **Clics de ratón en juegos de Unity 6**, que Wine por sí solo ignora.

**Requisitos**
- Visual C++, .NET, DirectX, XNA, OpenAL, PhysX, fuentes de Microsoft o cualquier componente de [Winetricks](https://github.com/Winetricks/winetricks) con un clic.
- Muestra lo que ya está instalado, y cualquier instalación se puede parar.

**Y además**
- Abre archivos `.exe`, `.msi`, `.bat` y `.lnk` con **Abrir archivo…**, soltándolos en la ventana o en el icono del Dock, o con **Abrir con → Winery** en el Finder.
- **Herramientas:** configuración de Wine, Editor del Registro, Símbolo del sistema, Explorador de archivos, Administrador de tareas, Agregar o quitar programas, disco C: en el Finder y forzar la salida de toda una botella.
- **Registro** con la salida de Wine en directo y un modo detallado para resolver problemas.
- Diseño **Liquid Glass** en macOS 26, materiales translúcidos en versiones anteriores.
- En **español e inglés**, según el idioma del sistema.

## Requisitos

| | |
|---|---|
| **macOS** | 14 Sonoma o posterior (Liquid Glass necesita macOS 26) |
| **Rosetta 2** | En Apple silicon: `softwareupdate --install-rosetta` |
| **Wine** | De WineHQ, en `/Aplicaciones` (`Wine Stable`, `Wine Staging` o `Wine Devel`) |
| **Winetricks** | Para los requisitos y Añadir carpeta |

### Instalar Wine y Winetricks

1. Descarga `wine-stable-…-macos-x64.tar.xz` de las [compilaciones oficiales de WineHQ para macOS](https://github.com/Gcenx/macOS_Wine_builds/releases).
2. Descomprímelo y mueve `Wine Stable.app` a `/Aplicaciones`.
3. Wine no está notarizado por Apple. Si macOS lo bloquea, quítale la cuarentena:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Wine Stable.app"
   ```
4. Instala Winetricks con [Homebrew](https://brew.sh):
   ```bash
   brew install winetricks
   ```

### Instalar Winery

Descarga `Winery.zip` desde [Releases](../../releases), descomprímelo y mueve `Winery.app` a `/Aplicaciones`.

> [!NOTE]
> Winery no está notarizado. La primera vez, haz clic derecho en la app y elige **Abrir**, o ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

## Conviene saber

- Las botellas están en `~/Library/Application Support/Winery/Bottles`. Cada una es un `WINEPREFIX` normal, así que también funciona con Wine desde la Terminal.
- Los programas se ejecutan con tus permisos y pueden leer tu carpeta personal. Abre solo programas de fuentes en las que confíes.
- Winery desactiva `winemenubuilder`, así que Wine nunca crea accesos ni asociaciones de archivos fuera de la botella, y nunca ejecuta los instaladores de una carpeta sin enseñártelo antes.

<details>
<summary><b>Por dentro</b></summary>

<br>

- **DirectX 11:** el Direct3D propio de Wine no puede crear dispositivos DirectX 11 en macOS. Winery incluye DXVK-macOS (fijado a una versión y comprobado por SHA-256 al compilar) y lo activa por botella en **Herramientas**.
- **Ratón en Unity 6:** Unity 6 lee el ratón como «puntero» (`EnableMouseInPointer`), algo que Wine no admite ([bug 53847](https://bugs.winehq.org/show_bug.cgi?id=53847)), así que los clics nunca llegan. Winery abre los programas con `winerylaunch.exe`, que carga `winerypointer.dll` para convertir el ratón en entrada de puntero como hace Windows. Los programas que no lo piden no notan nada. El código está en `Native/`.
- **Instaladores de la carpeta:** las copias idénticas a las de Microsoft (comprobadas por SHA-256) pasan por la caché de Winetricks; las de Visual C++, DirectX y OpenAL se instalan directamente con los mismos ajustes que usa Winetricks.
- **Ver qué detectaría Añadir carpeta**, sin abrir la app:
  ```bash
  /Applications/Winery.app/Contents/MacOS/Winery --analyze "/ruta/a/la/carpeta"
  ```

</details>

## Compilar desde el código

Necesitas Xcode o las Command Line Tools (Swift 5.10 o posterior; Liquid Glass necesita el SDK de macOS 26).

```bash
git clone https://github.com/aldanlt/winery.git
cd winery
./build.sh
```

La app queda en `build.noindex/Winery.app`. Con [mingw-w64](https://www.mingw-w64.org/) instalado (`brew install mingw-w64`), `build.sh` también recompila las piezas de Windows de `Native/`; sin él, usa las copias ya compiladas de `Resources/native`.

## Traducciones

El inglés es el idioma de origen. Las traducciones están en `Resources/<idioma>.lproj/Localizable.strings`. Para añadir una, copia `Resources/es.lproj`, traduce la parte derecha de cada línea y añade el código del idioma a `CFBundleLocalizations` en `Resources/Info.plist`. Los pull requests son bienvenidos.

## Licencia

[MIT](LICENSE). Winery no está afiliado a WineHQ, CodeWeavers, Whisky ni Microsoft.
