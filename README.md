# SamsungMirror

<img src="Assets/AppIcon-1024.png" width="128" align="right" alt="Ícono">

Duplica la pantalla (y el audio) de la Mac en una tele por DLNA/UPnP. Funciona con Samsung anteriores y posteriores a 2018, y con casi cualquier tele DLNA. Requiere macOS 13 o superior (Apple Silicon o Intel).

## Descargar

1. Baja el `.dmg` de la [última versión](../../releases/latest).
2. Ábrelo y arrastra **SamsungMirror** a **Aplicaciones**.
3. **La primera vez:** la app no está firmada por Apple, así que macOS la bloquea con un aviso
   de que no puede verificarla. Cierra el aviso y ve a **Ajustes del sistema → Privacidad y
   seguridad**; abajo aparece un aviso de que se bloqueó SamsungMirror: pulsa el botón junto a él para
   abrirla de todos modos (*Open Anyway*) y confirma.
   (Alternativa en Terminal: `xattr -dr com.apple.quarantine /Applications/SamsungMirror.app`)
4. Permite la **Grabación de pantalla y audio** y la **Red local** cuando la app lo pida, y vuelve a abrirla.

Cada versión nueva que instales puede volver a pedir el permiso de Grabación de pantalla.

Cómo funciona: ScreenCaptureKit → H.264 + AAC por hardware (VideoToolbox) → MPEG-TS → HTTP desde la Mac → la tele lo reproduce (UPnP AVTransport `SetAVTransportURI` + `Play`).

## Compilar desde el código

```sh
./build_app.sh --install  # crea SamsungMirror.app para tu Mac y la copia a Aplicaciones
open /Applications/SamsungMirror.app
VERSION=1.0.0 ./make_dmg.sh   # versión para distribuir: universal, en dist/*.dmg
```

`build_app.sh` firma con un certificado local que crea en tu llavero la primera vez, para que
macOS no vuelva a pedir el permiso de pantalla en cada compilación. No tengas instaladas a la vez
la versión del DMG y una compilada por ti: comparten identificador pero no firma, y macOS solo
le respeta el permiso de pantalla a una. En Xcode abre `Package.swift`;
las previews de SwiftUI están en `Sources/MirrorKit/GUI/Previews.swift` (esquema **MirrorKit**).

## Uso

Elige la tele, ajusta fps / calidad / audio y pulsa **TRANSMITIR**. La ventana muestra
la resolución, el tráfico en vivo, la URL del stream (con botón para copiarla) y un registro.
**REENVIAR** vuelve a mandar el stream si la tele dejó de reproducir. Al cerrar la app se
detiene la reproducción en la tele.

## Consola

```sh
swift build -c release
.build/release/SamsungMirror --cli          # busca la tele y empieza a transmitir
.build/release/SamsungMirror --list         # solo lista teles
.build/release/SamsungMirror --tv 1 --bitrate 8 --fps 30
.build/release/SamsungMirror --serve-only   # sin tele: abre la URL que imprime en VLC
```

Sin argumentos el binario abre la interfaz gráfica. Ctrl+C detiene la transmisión y la reproducción en la tele.

## Permisos (la primera vez)
- **Grabación de pantalla y audio**: Ajustes del sistema → Privacidad y seguridad → activa *Samsung Mirror* (si usas la app) o tu Terminal (si usas la consola) y reiníciala.
- **Red local**: acepta el aviso (o actívalo en Privacidad → Red local).
- La tele puede preguntar si permites el dispositivo: acepta.

## Limitaciones
- La latencia es de unos 2 a 8 s, por el buffer del reproductor de la tele. Sirve para presentaciones o video, no para jugar.
- Video limitado a 1920x1080 (H.264 High, nivel 4.1) para compatibilidad con teles viejas.

---

Proyecto independiente, no afiliado ni respaldado por Samsung. "Samsung" es una marca de Samsung Electronics Co., Ltd.
