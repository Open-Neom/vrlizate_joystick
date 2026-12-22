# Changelog

## Unreleased (Remote 2D vMudras Offload) - 2026-12-22

- Stream 2D front-camera **vMudras** hand telemetry (`lM`/`rM`) from `VrJoystickCameraVisionService` / `PhoneControllerPage` without sending unnecessary camera preview thumbnails over the wire, enabling the visor to release its local camera and preserve 120 Hz rendering while retaining backward-compatible preview packet parsing.

## 1.0.0 - 2026-11-25

- Redesign the 2D controller into full-screen symmetrical Yin-Yang OLED dual decks aligned to the 1D layout with oversized sticks, concave Yin-Yang button clusters, halo capture, touch-intent arbiter, double-tap Turbo/Laser, and hardened auto-reconnect.
- Add native 21-point MediaPipe hand & 4-finger pinch telemetry (30 Hz `handTracking` budget preset), 15 Hz 2nd-phone hand/ademán analysis, and compact edge-computed vMudra wire streaming (`lM`/`rM`) carrying isotropic 3D `worldLandmarks21`.
- Add embedded responsive mode to `VrControllerPairingPage` for tabbed QR camera scanning, sync dynamic contextual `A/B/X/Y` captions for host controller mode, and disable unsupported `reusePort` on Android UDP auto-discovery with safe fallback.
- Require `vrlizate ^1.13.0` for the `edgeTurnEnabled` gamepad input API used by
  digital controller adapters, and isolate optional radial gesture keyboard adapters so `vrlizate_joystick` builds standalone without private packages.

- Add 5 open-source-inspired VR thumbstick & look enhancements:
  1. **Dynamic / Floating Touch Origin (`VirtualThumbstick.dynamicTouchOrigin`)**: inspired by `nipplejs` and `AirConsole`, anchors `(0, 0)` where the thumb lands on the stick when wearing a VR visor so off-center blind contact does not cause unintended movement or camera jumps.
  2. **Radial & Cardinal Haptic Detents (`VrThumbstickHapticDetentController`)**: inspired by `Steam Controller` and `VirtualGamePad`, fires subtle haptic ticks at the 50% walk ring, 92% sprint rim, and 4 cardinal axes ($0^\circ, 90^\circ, 180^\circ, 270^\circ$) with hysteresis.
  3. **Flick Stick & Comfort Snap-Turn (`VrFlickStickController`, `VrRightStickLookMode`)**: inspired by `JibbSmart/JoyShockMapper`, adds configurable right-stick look modes (`smoothDualAxis`, `comfortSnapTurn`, `flickStick`, `inertialTrackball`).
  4. **Double-Tap (`L3`/`R3` `stickClick`) & Auto-Walk / Sprint Lock (`VrAutoWalkLockController`)**: inspired by `moonlight-android`, emits `stickClick` pulses on double-tap and latches hands-free forward sprint when pushed to the upper rim on the second tap, cancelling on the next touch.
  5. **Inertial Virtual Trackball (`VrInertialTrackballController`)**: inspired by `Steam Controller`, allows flicking the right look stick so angular momentum glides with exponential friction decay and stops immediately on touch.
- Adopt Open Neom modular directory structure (`lib/utils/constants/`,
  `lib/utils/enums/`, `lib/domain/models/`, `lib/domain/services/`, `lib/ui/`)
  with one class/enum per file and backward-compatible `lib/src/` barrels.
- Enable horizontal left/right turning (`_horizontalLookEnabled = true`) on the right thumbstick of `PhoneControllerPage` by default alongside vertical pitch, while keeping relative gyro tilt scoped to vertical pitch and starting `VrJoystickCameraVisionService` on demand when the 3-Camera Spatial HUD is toggled.
- Add `VrJoystickCameraVisionService` for dual-camera computer vision on the Joystick smartphone (rear camera floor-plane & shoe/foot tracking, front camera hands, torso & visor tracking) and ultrasonic 20 kHz acoustic ping emission.
- Add `VrPassthroughSplitGestureDetector` for dual-thumb center-to-lateral curtain split gesture (fast toggle, slow continuous 0..100% blend, ultra-slow 0->100->0% sweep, vertical style modulation across camera/hybrid/wireframe, and center double-tap sonar pulse).
- Add `VrOneHandedLaserDetector`, `VrLaserSteadyDwellController` (5-second steady auto-click), `VrLaserPointingView`, and `VrWordsphereSearchSheet` (long-press free hand opens Wordsphere spatial search).
- Add `HardwareGamepadAdapter` and `HardwareGamepadKeyBindings` for physical Bluetooth/USB gamepads.
- Centralize all protocol keys, HTML5 fallback templates, and UI translations in
  `VrJoystickConstants` and `VrJoystickTranslationConstants`.
- Add `VrGamepadLayoutPreset` (`dualStickVr`, `retroArcade8Way`,
  `steeringWheel`, `mediaRemote`), `VrHapticPatternPreset` (`lightTap`,
  `buttonPress`, `portalEnter`, `collisionBump`, `holdExitWarning`), and
  `VrButtonMapping` with configurable `holdCenterForHomeDuration`.
- Keep the full-size left walking/turning stick, reduce the right to 78%, and
  combine vertical `Vista` and touch `Láser` there with an explicit selector.
  Free the center for experience actions; changes release old gestures/grip.
  Add `VirtualThumbstick.horizontalEnabled` for matching vertical visuals/input.

- Add an explicit `horizontalLook` experience profile for games that retain
  independent horizontal right-stick turning. New requests default off; older
  requests retain two-axis behavior. Profile changes require neutral input.
- Expose optional raw left-stick rim intent separately from its progressive
  speed: enter at 92%, release below 84%, and clear on release/lifecycle/mode
  changes. Hosts can time a turn without waiting for full movement speed.
  Older snapshots keep a null hint; BLE transports must negotiate support.
- Soften native analog sticks with radial response and a 1.8-second hold ramp.
  Add optional motion look while the right thumb owns its stick, including a
  stationary center press. Phone deflection from the press posture requests a
  sustained look rate, including while held still; returning to center stops
  it. Relative orientation mixes with thumb look, with angular deadzone 3° and
  full output at 25° without clipping the stored pose. Each press recenters;
  release, resize, lifecycle/profile changes and stale sensors clear motion.
  Preserve digital NES controls and driving controls; BLE stays 21 bytes.
- Add an experience-selected NES controller profile with digital D-pad, B/A,
  Select/Start and separate Home. Keep native Bluetooth pairing and the existing
  wire contract, including neutral acknowledgement on layout changes.
- Pace native controller traffic: unchanged state uses a 200 ms keepalive and
  BLE analog changes are capped at 30 Hz. Buttons, neutral releases, mode ACKs
  and lifecycle safety snapshots bypass pacing; the 500 ms watchdog remains.
- Continue transient reconnection attempts at a capped 10-second delay while
  foreground, instead of abandoning a valid pairing after six attempts.
- Repaint driving telemetry only when values change and at most 30 Hz.

## 0.2.0 - 2026-09-22

- Request portrait while the QR scanner is the active route; the controller
  requests landscape on entry. Do not overwrite a replacement route's
  orientation when an old controller disposes after its navigation animation.

- Recover transient native-controller disconnections with six bounded retries;
  pause releases input while preserving a live link, and resume rearms recovery.
  Cancel obsolete attempts on destination changes and reject stale completions.
- Add authenticated-target callbacks for host-owned invitation storage and
  receiver telemetry for input age, accepted/rejected states, watchdog releases
  and disconnect reasons. Input age uses local time and is not RTT.

- Prefer Wi-Fi/hotspot LAN addresses for pairing; never advertise cellular,
  VPN or loopback addresses. Refresh the advertised address without rotating
  the token or disconnecting a controller; show guidance when no LAN is available.
- Add persistent `controllerVisible` snapshots and a manual settings fallback.
  Shake now shows/hides viewer feedback in joystick and driving, never recenters;
  gravity-aware detection debounces vigorous movement without ordinary tilt.
- Native laser aiming is touch-only, including after releasing the aiming pad;
  retain gyroscope integration for wheel steering and generic wire pose support.
- Keep enlarged Y/B regions on the outer edges; assign the upper-inner circular
  surrounds to L/R for both paint and touch, preserving sticks and X/A geometry.
- Frame each circular joystick with concave edge bands: L/R above, Y/B on the
  outer sides, X/A across bottom edges and corners. Use the same paths for paint
  and hit testing; move status/settings centrally to free physical edges.
  Preserve landscape on return and independent multi-touch/cancellation.
- Add explicit A selection in driving without resuming stale held pedals.
- Add `VrControllerPairingPage`: bundled native QR reader (mobile_scanner 7.4.1),
  permission/manual fallback, strict child/localSocket validation and camera
  release before automatic connection. Clipboard reads require a button press.
- Simplify the viewer's QR page: in-app instructions, separate browser fallback,
  larger adaptive QR and optional advanced links, preserving server ownership.
- Default to the dual joystick with integrated aiming; remove the separate
  laser layout from mode settings, including legacy initial-mode requests.
- Add authenticated, revisioned host layout recommendations: neutral ACK on
  change/reconnection and paused driving before a fresh resume/accelerator press.
  Native and browser controllers follow the active app; browser steering is touch.
- Add calibrated motion steering (55° full lock, progressive response 1.15),
  touch fallback, independent pedals, pause and lifecycle-safe input release.
- Ignore cancellation callbacks from replaced/disposed controller surfaces.
- ES: joystick inicial, volante contextual más suave y liberación segura al
  cambiar de demo, desconectar o cerrar la pantalla del mando.
- Require vrlizate 1.12.0; move workspace overrides out of the public manifest.
- Keep A/L/R independent: L never activates the primary trigger; A is exposed
  through btnA, R through btnR (also primary trigger). Hosts map one semantic action.
- Add validated `laserSlideActive`; touch aiming owns native joystick pose
  without IMU pose writes or prediction velocity, including after release.
- Validate every navigation/look/laser axis and preserve release on pause.
- Fix experimental binary sequence wrap, exact-size checks, stick endpoints and
  per-connection format consistency. Update both binary endpoints together.
- JSON remains the complete native/browser controller protocol; the 28-byte
  binary pose path omits controls and is not a drop-in replacement or Zero-GC.
- ES: botones independientes, exclusión pad/IMU y validación de red. El nuevo
  mínimo del core debe publicarse primero; estas versiones aún no están publicadas.

## 0.1.0

- Initial modular release extracted from `VRlizate_app`.
- Symmetrical Dual Joystick layout (Left 3D navigation, Right 360°/180° view & tilt).
- 4 Top ergonomic action buttons (`RT`, `GRIP`, `A`, `B`).
- Accelerometer shake-to-recenter gesture with haptic feedback.
- Dedicated modal Settings bottom sheet (⚙️).
- `VirtualThumbstick` analog widget with deadzone and animated spring return.
- `VrRemoteControllerService` with 60 FPS WebSocket sync and embedded HTML5 canvas fallback.
- `RemoteControllerQrDialog` for fast QR scanning and deep link pairing.
