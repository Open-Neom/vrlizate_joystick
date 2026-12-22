# vrlizate_joystick

![Arquitectura de vrlizate_joystick](doc/overview.png)

Entrada universal para el **VRlizate SDK** (`v1.0.0`): convierte cualquier segundo smartphone en un **mando VR dual-analógico 3DoF** (con perfiles automáticos *Joystick*, *Volante 3DoF* y *NES Retro*) o conecta mandos Bluetooth/USB reales (**LinYuvo KS31/KS42/KS52/KS53**, DualSense PS5, Xbox, Switch Pro y mini controles VR) sin configuración manual.

> Versión actual: **1.0.0**. Consulta [CHANGELOG.md](CHANGELOG.md).

---

## ¿Qué resuelve y cuándo usarlo?

- **VR inmersivo a 2 manos con tu teléfono actual:** usa un segundo smartphone como mando horizontal **Yin-Yang OLED** (sticks progresivos, vista/láser 3DoF, háptica radial, vista previa Wi-Fi del visor y **offload remoto de manos/vMudras por cámara frontal** enviando telemetría `lM`/`rM` sin miniaturas de imagen para liberar la cámara del visor a 120 Hz).
- **Mandos físicos Plug & Play:** `HardwareGamepadAdapter` detecta y fusiona automáticamente controles separables de 2 manos (`LinYuvo KS31/42/52/53`) y gamepads estándar con giroscopio de 6 ejes.
- **Perfiles controlados por la experiencia:** cuando el usuario entra a una pista de carreras o a un emulador retro, el visor cambia la pantalla del mando automáticamente (`joystick`, `driving`, `nes`).
- **Comodidad y accesibilidad:** giro anti-mareo *Comfort Snap-Turn*, *Flick Stick*, *Auto-Walk Lock*, remapeo de botones (`VrButtonMapping`) y sincronización del botón de Passthrough (*Breakthrough*).

---

## Estándar Oficial Dual-Hand (LinYuvo KS31)

VRlizate adopta el par Bluetooth separable **LinYuvo KS31** (`0x057E:0x2006` Izq + `0x2007` Der) como **estándar oficial Dual-Hand** con **Dual-IMU de 6 ejes simultáneo** (giroscopio + acelerómetro en ambas manos), desinversión automática de letras Nintendo (`A/B/X/Y` según letra impresa), y medición de distancia entre controles (fusión biomecánica + tracking óptico de anillos LED RGB en `vrlizate_tracking`):

- **Láser 3DoF:** mantén **`R`** = Láser ON (`0 ms`), suelta `R` = OFF, doble toque **`2×R`** = Fijar Láser ON/OFF, **`ZR`** = Clic / Disparo primario.
- **Atrás / Adelante global:** **`L`** y **`D-Pad ←`** = Atrás / Página anterior · **`SR` (Izq/Der)** y **`D-Pad →`** = Adelante / Página siguiente.
- **Sistema y VR:** **`+`** = Menú Principal / Biblioteca VRlizate · **`−`** = Ajustes / HUD · **`O`** = Micrófono / Asistente IA · **`SL Izq`** = Cortina Passthrough · **`ZL` / `SL Der`** = Agarre Izq / Der · **`L3`** = Sprint · **`R3`** = Recentrar vista + ambos IMUs · **`L3 + R3`** = Calibrar distancia entre controles.

Consulta la especificación completa de los 22 botones y arquitectura Dual-IMU en [KS31_CONTROLLER_STANDARD.md](../docs/KS31_CONTROLLER_STANDARD.md).

## Controles físicos recomendados (Plug & Play)

| Dispositivo de referencia | Perfil recomendado | Características clave |
| --- | --- | --- |
| **LinYuvo KS31** | **Inicial · Delgado** | 2 manos separables (40 mm), sticks Hall Effect, giroscopio 6 ejes, USB-C independiente |
| **LinYuvo KS42** | **Ergonómico** | 2 manos separables de mayor agarre, Hall Effect, 500 mAh por lado, giroscopio 6 ejes |
| **LinYuvo KS52** | **Pro · Precisión** | 2 manos separables, sticks/gatillos lineales Hall Effect, botones microswitch, 6 ejes |
| **LinYuvo KS53** | **Pro · Ergonómico** | 2 manos separables en negro/blanco, ergonomía Pro, 500 mAh por lado, 6 ejes |

Además soporta **PlayStation DualSense (PS5), DualShock 4 (PS4), Nintendo Switch Pro** (con giroscopio 6 ejes en Android 12+), **Xbox / 8BitDo / GameSir**, Air Mouse 3DoF y mini controles VR de 1 palanca (VR-PARK / VR Box / Shinecon).

---

## Instalación

```yaml
dependencies:
  vrlizate_joystick: ^1.0.0
  vector_math: ^2.1.4
```

---

## Ejemplos de implementación

Consulta los 3 escenarios verificables en [example/vrlizate_joystick_example.dart](example/vrlizate_joystick_example.dart) y el emparejamiento visor ↔ teléfono mando a continuación.

### 1. En el visor: iniciar servidor WebSocket + mostrar QR y cambiar de perfil

```dart
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

final service = VrRemoteControllerService();
await service.startServer();
await service.refreshLocalAddress();
RemoteControllerQrDialog.show(context, service: service);

// Cambia el layout del mando según la experiencia abierta:
service.requestControllerMode(RemoteControllerMode.driving);
service.requestControllerMode(RemoteControllerMode.nes);
service.requestControllerMode(RemoteControllerMode.joystick);
```

*(En apps móviles con transporte Bluetooth LE, `vrlizate_ble` transporta este mismo contrato de estados y perfiles).*

### 2. En el segundo smartphone: abrir escáner QR o interfaz de mando directa (con SINT)

```dart
// Escáner QR con liberación automática de cámara al enlazar:
Sint.to(() => const VrControllerPairingPage());

// O abrir la interfaz Yin-Yang directamente:
Sint.to(
  () => const PhoneControllerPage(
    initialMode: RemoteControllerMode.joystick,
  ),
);
```

### 3. Remapeo accesible de botones + giro *Comfort Snap-Turn* / *Flick Stick*

```dart
const mapping = VrButtonMapping(
  swapConfirmCancel: true,
  buttonOverrides: {'Y': 'R'},
);
final mappedState = mapping.applyToState(incomingState);

final look = VrFlickStickController();
final yawDelta = look.update(
  mode: VrRightStickLookMode.comfortSnapTurn,
  x: mappedState.lookX,
  y: mappedState.lookY,
  dtSeconds: 1 / 60,
);
```

---

## Contratos clave de entrada, Passthrough y postura física

- **Roles independientes de botones:** `A` selecciona en UI, `B` cancela/regresa, `X` cambia modo, `Y` acción especial, `L` utilidad y `R` gatillo de juego. Mientras hay un mando conectado se suprime la selección automática por tiempo de mirada (*dwell*).
- **Seguridad en reconexión y cambios de modo:** todo cambio exige acuse en estado neutral; un watchdog de 500 ms neutraliza entradas obsoletas y `driving` inicia pausado hasta confirmar `CONTINUAR`.
- **Estado de Passthrough (*Breakthrough*):** el visor mantiene autoridad sobre su cámara y publica cambios con `service.setEffectivePassthroughState(mix: 0.65, cameraEnabled: true)` (`type: "vrlizate.passthrough.state"`, con contador `revision` monótono; OFF se envía inmediato y nunca se encolan órdenes durante desconexión).
- **Postura física del puntero (`VrPhonePointerPolicy`):** exige intención explícita de puntero, retroalimentación visible, estado no neutralizado y `RemoteControllerState.pointerPoseReady` (orientación horizontal verticalmente erguida `±X` dominante durante 200 ms; caduca tras 150 ms sin muestras). Es una compuerta de inclinación (no tracking 6DoF calibrado).

---

## Verificación

```sh
flutter analyze
flutter test
```

## Licencia

Apache License 2.0 — consulta [LICENSE](LICENSE).
