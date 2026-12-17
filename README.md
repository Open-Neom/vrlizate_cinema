# vrlizate_cinema

![Arquitectura de vrlizate_cinema](doc/overview.png)

Sala de cine estereoscópico 3D, motor de proyección esférica **360° / VR180**, paleta óptica de confort ocular y sincronización **Watch Party LAN por UDP** para el **VRlizate SDK** (`v1.0.0`).

> Versión actual: **1.0.0**. Consulta [CHANGELOG.md](CHANGELOG.md). Permite construir salas de cine VR, experiencias educativas en video 360°/180° y sesiones sincronizadas entre varios smartphones en la misma red Wi-Fi.

---

## ¿Qué resuelve y cuándo usarlo?

- **Auditorio 3D optimizado (`VrCinemaEnvironment`):** construye en una línea una sala de 44 butacas con pasillos emisivos y pantalla 16:9 instanciada sobre `flutter_scene` con mínimos *draw calls*.
- **Confort óptico en lentes VR (`VrCinemaComfortTheme`):** paleta cálida anti-halo OLED y perfil `VrLook` de bajo deslumbramiento para ver películas o videos largos sin fatiga visual.
- **Control esférico 360° y VR180 (`VrYoutube360PoseEngine`):** fusiona giroscopio de cabeza + stick/arrastre, aplica límites de domo `180°` o giro libre `360°`, mantiene bloqueo de horizonte (`roll = 0°`) y genera comandos JS seguros `setSphericalProperties`.
- **Watch Party multidispositivo en LAN (`VrWatchPartySyncService`):** sincroniza reproducción, pausa, cambio de video y deriva de tiempo (`effectivePositionSeconds`) entre visores `2D` y teléfonos `1D` por UDP local sin servidor en la nube.

---

## Instalación

```yaml
dependencies:
  vrlizate_cinema: ^1.0.0
  vrlizate_scene: ^1.0.0
```

---

## Ejemplos de implementación

Consulta los 3 escenarios verificables en [example/vrlizate_cinema_example.dart](example/vrlizate_cinema_example.dart).

### 1. Motor esférico 360° / VR180 con bloqueo de horizonte

```dart
import 'package:vrlizate_cinema/vrlizate_cinema.dart';

final poseEngine = VrYoutube360PoseEngine(
  format: VrYoutube360Format.sphere360,
  initialFovDeg: 95.0,
  horizonLock: true,
);
poseEngine.applyManualLookDegrees(45.0, 15.0);
final js = poseEngine.currentPose().toSetSphericalPropertiesJs();
```

### 2. Construir el auditorio 3D de cine en una escena `flutter_scene`

```dart
final auditorium = VrCinemaEnvironment(scene);
// Construye gradas, 44 butacas instanciadas, paneles acústicos y marco 16:9
// dejando libre el presupuesto de iluminación para la pantalla principal.
```

### 3. Sincronizar una sesión Watch Party LAN entre varios smartphones

```dart
final watchParty = VrWatchPartySyncService();
await watchParty.startHosting(hostName: 'Sala Principal');
await watchParty.broadcastState(
  mediaKind: 'youtube360',
  videoId: '0sv9x0DaWvs',
  title: 'ISS 360°',
  formatId: 'sphere360',
  playing: true,
  positionSeconds: 42.0,
);
```

---

## API principal

| Clase | Responsabilidad |
| --- | --- |
| `VrCinemaEnvironment` | Constructor instanciado del auditorio 3D (44 butacas, pantalla 16:9). |
| `VrCinemaComfortTheme` | Paleta cálida anti-halo OLED y perfil `VrLook` para lentes VR. |
| `VrYoutube360PoseEngine` & `VrYoutube360SphericalPose` | Motor de pose 360°/180° (IMU + joystick + bloqueo de horizonte + FOV). |
| `VrYoutube360Catalog` & `VrYoutube360BookmarkStore` | Formatos (`sphere360`, `vr180`, `vr180Sbs`), parser `extractYoutubeVideoId` y favoritos. |
| `VrWatchPartySyncService` & `VrWatchPartyPacket` | Sincronización UDP LAN host/invitado con compensación de reloj. |

---

## Verificación

```sh
flutter pub get
flutter analyze
flutter test
```

## Licencia

Apache License 2.0 — consulta [LICENSE](LICENSE).
