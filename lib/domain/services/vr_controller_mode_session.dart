import '../models/vr_controller_mode_request.dart';

/// One instance per native/web-equivalent socket session. Reset only after
/// accepting a new authenticated connection so old messages cannot undo a mode.
class VrControllerModeSession {
  int? _revision;
  int? get revision => _revision;

  VrControllerModeRequest? accept(Object? wire, {void Function(int)? onClock}) {
    final request = VrControllerModeRequest.tryParse(wire);
    if (request == null ||
        (_revision != null && request.revision < _revision!)) {
      return null;
    }
    // A clock refresh reuses the active mode revision. It must not release
    // held controls, reapply captions, or generate another mode ACK.
    final clock = request.hostClockUs;
    if (clock != null) onClock?.call(clock);
    if (_revision == request.revision) return null;
    _revision = request.revision;
    return request;
  }

  void reset() => _revision = null;
}
