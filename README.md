# SamsungMirror

Duplica la pantalla (y el audio) de la Mac en una tele por DLNA/UPnP. Funciona con Samsung anteriores y posteriores a 2018, y con casi cualquier tele DLNA.

Cómo funciona: ScreenCaptureKit → H.264 + AAC por hardware (VideoToolbox) → MPEG-TS → HTTP desde la Mac → la tele lo reproduce (UPnP AVTransport `SetAVTransportURI` + `Play`).

## App (interfaz gráfica)

```sh
./build_app.sh            # compila y crea SamsungMirror.app
open SamsungMirror.app
```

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
