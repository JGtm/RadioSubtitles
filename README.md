<!-- portwatch-verify-jdu4aahimxri -->

> **Subtítulos de radio policial para GTA VI 1.0.2.1 (VODKA / VISE) — v1.1**
> Usa ventana o ventana sin bordes; el modo exclusivo puede ocultar los subtítulos. Solo para partidas locales.

# Radio Subtitles | GTA VI

![Radio Subtitles](assets/banner.png)

**Download:** get `RadioSubtitles_v1.1.zip` from the [Releases](../../releases/latest) page, extract it and run `Install_Mod.bat`. See [`screenshots/`](screenshots) for more images.

## Contributing

Bug reports, ideas, translations and pull requests are welcome. Open an issue or a discussion, or read [CONTRIBUTING.md](CONTRIBUTING.md) to send a pull request.

## Screenshots

| In-game subtitles | Settings menu |
| --- | --- |
| ![Subtitle over gameplay](screenshots/RadioSubtitles_05.jpg) | ![Settings menu General tab](screenshots/RadioSubtitles_07.jpg) |
| ![Subtitle at gas station](screenshots/RadioSubtitles_02.jpg) | ![Settings menu Appearance tab](screenshots/RadioSubtitles_08.jpg) |

## Español

Subtítulos en tiempo real para la radio policial de GTA VI. El mod escucha los eventos de reproducción del juego (sin micrófono, sin captura de audio y sin servicios externos) y muestra el texto traducido en pantalla.

**Requisitos**
- Windows 10/11.
- GTA VI build 1.0.2.1 ejecutado con VODKA (u otro runner VISE) con `vise-luau.asi` y el overlay DX12 activos.
- No requiere ScriptHook, Python, permisos de administrador ni conexión a internet.

**Instalación**
1. Cierra el juego y el launcher. Guarda una copia de los archivos que vayas a reemplazar.
2. Si ya tenías una versión anterior, mueve `scripts\radio_subtitles.luau` fuera de `scripts` antes de instalar.
3. Ejecuta `Install_Mod.bat` y elige la carpeta del runner (la que contiene `vise.ini`, `plugins` y `scripts`). Se copiarán los archivos del mod sin tocar los demás.
4. Abre el juego con normalidad.

**Uso**
- Pulsa `Insert` para abrir o cerrar el menú de ajustes.
- Arriba/Abajo eligen la opción; Izquierda/Derecha cambian el valor y lo guardan en `plugins\radio_subtitles.ini`.
- `Language` cambia el idioma; `Enabled` activa o desactiva los subtítulos; `Size`, `X`, `Y`, `Color` y `Panel` ajustan la apariencia; `Prefix` añade `[RADIO]`; `History` muestra el mensaje anterior mientras siga vigente; `Estilo del juego` usa los subtítulos nativos del juego; `También sin búsqueda` muestra avisos aunque no te busque la policía; `Reset` restaura los valores predeterminados.
- Otros mods (por ejemplo, un menú de ajustes nativo) pueden cambiar estos ajustes con el evento VISE `radio_subtitles.set`, y desactivar el atajo `Insert` con `menu_shortcut = false`. Las claves aceptadas están en `radio_subtitles.luau`, encima de `apply_external`.
- Un plugin nativo puede indicar con el evento VISE `radio_subtitles.message` si cada mensaje de radio trata del jugador (`mine = true` o `false`). Sin ese evento, el filtro no cambia.
- Idiomas incluidos: inglés original, español de España, francés, alemán, italiano, portugués de Brasil, ruso e hindi. `Auto` intenta detectar el idioma del juego y puede recurrir al español.
- El menú está en español, inglés, francés, portugués, alemán e italiano; con el juego en ruso o hindi el menú usa inglés como respaldo.
- Los subtítulos se muestran cuando el juego reproduce avisos de la central y respuestas de unidades. Algunas respuestas pregrabadas de agentes pueden no aparecer; las frases compuestas pueden contener errores o conservar palabras en inglés. La duración en pantalla se estima según el texto.

**Desinstalación**
1. Cierra el juego y el launcher.
2. Ejecuta `Uninstall_Mod.bat` y elige la misma carpeta del runner. Se eliminarán los archivos del mod, el registro `plugins\radio_subtitles_asi.log` y la configuración guardada del mod.
3. Si quieres conservar tus ajustes, guarda antes `plugins\radio_subtitles.ini`. Los idiomas y la fuente compartidos solo se eliminan si no fueron modificados.

---

## English

Real-time police radio subtitles for GTA VI. The mod listens to the game's playback events (no microphone, no audio capture, no external services) and displays translated text on screen.

**Requirements**
- Windows 10/11.
- GTA VI build 1.0.2.1 running through VODKA (or another VISE runner) with `vise-luau.asi` and the DX12 overlay enabled.
- No ScriptHook, Python, administrator rights or internet connection required.

**Installation**
1. Close the game and launcher. Back up any files you will replace.
2. If you had an older version, move `scripts\radio_subtitles.luau` outside `scripts` first.
3. Run `Install_Mod.bat` and select the runner folder (the one containing `vise.ini`, `plugins` and `scripts`). The mod files are copied without touching the others.
4. Launch the game normally.

**Usage**
- Press `Insert` to open or close the settings menu.
- Up/Down select an option; Left/Right change the value and save it to `plugins\radio_subtitles.ini`.
- `Language` switches language; `Enabled` turns subtitles on/off; `Size`, `X`, `Y`, `Color` and `Panel` adjust appearance; `Prefix` adds `[RADIO]`; `History` shows the previous message while still relevant; `Game subtitle style` uses the game's native subtitles; `Even when not wanted` shows radio lines even when not wanted; `Reset` restores defaults.
- Other mods (for example a native settings menu) can change these settings with the VISE event `radio_subtitles.set`, and turn the `Insert` shortcut off with `menu_shortcut = false`. The accepted keys are listed in `radio_subtitles.luau`, above `apply_external`.
- A native plugin can say with the VISE event `radio_subtitles.message` whether each radio message is about the player (`mine = true` or `false`). Without that event, the filter does not change.
- Included languages: original English, European Spanish, French, German, Italian, Brazilian Portuguese, Russian and Hindi. `Auto` tries to detect the game language and may fall back to Spanish.
- The menu is available in Spanish, English, French, Portuguese, German and Italian; with the game in Russian or Hindi the menu falls back to English.
- Subtitles appear for dispatch messages and unit replies played by the game. Some pre-recorded agent lines may be missing; combined phrases can contain errors or English words. On-screen duration is estimated from the text.

**Uninstallation**
1. Close the game and launcher.
2. Run `Uninstall_Mod.bat` and select the same runner folder. The mod files, the `plugins\radio_subtitles_asi.log` log and the mod's saved configuration are removed.
3. Back up `plugins\radio_subtitles.ini` first if you want to keep your settings. Shared language packs and font are only removed if unmodified.
