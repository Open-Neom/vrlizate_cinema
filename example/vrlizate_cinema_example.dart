import 'package:flutter/foundation.dart';
import 'package:vrlizate_cinema/vrlizate_cinema.dart';

/// Escenario 1: Motor de cámara esférica 360° y VR180 con seguimiento de cabeza
/// y bloqueo de horizonte anti-mareo (`VrYoutube360PoseEngine`).
void scenarioSpherical360PoseEngine() {
  final poseEngine = VrYoutube360PoseEngine(
    format: VrYoutube360Format.sphere360,
    initialFovDeg: 95.0,
    horizonLock: true,
  );
  poseEngine.applyManualLookDegrees(45.0, 15.0);
  final pose = poseEngine.currentPose();
  final jsCommand = pose.toSetSphericalPropertiesJs();

  assert(pose.rollDeg == 0.0 && jsCommand.contains('setSphericalProperties'));
  debugPrint(
    '[1] Pose 360°: yaw=${pose.yawDeg.toStringAsFixed(1)}°, '
    'pitch=${pose.pitchDeg.toStringAsFixed(1)}°, fov=${pose.fovDeg}°',
  );
}

/// Escenario 2: Parsear URLs de video compartidas y navegar el catálogo 360°/180°.
void scenarioCatalogAndUrlParsing() {
  final videoId = extractYoutubeVideoId('https://youtu.be/0sv9x0DaWvs');
  assert(videoId == '0sv9x0DaWvs');
  assert(VrYoutube360Catalog.curated.isNotEmpty);
  debugPrint(
    '[2] Video ID extraído: $videoId | Catálogo curado incluido: '
    '${VrYoutube360Catalog.curated.length} experiencias 360°/180°',
  );
}

/// Escenario 3: Sincronización Watch Party por UDP LAN con compensación de reloj.
void scenarioWatchPartyPacketDrift() {
  const packet = VrWatchPartyPacket(
    roomCode: 'CINE7',
    hostName: 'Anfitrión Sala',
    mediaKind: 'youtube360',
    videoId: '0sv9x0DaWvs',
    title: 'Estación Espacial Internacional 360°',
    formatId: 'sphere360',
    playing: true,
    positionSeconds: 120.0,
    sentAtMs: 50000,
    peerCount: 3,
  );
  final effectivePos = packet.effectivePositionSeconds(nowMs: 52500);
  assert((effectivePos - 122.5).abs() < 1e-6);
  debugPrint(
    '[3] Watch Party "${packet.roomCode}" (${packet.peerCount} dispositivos): '
    'posición sincronizada=${effectivePos.toStringAsFixed(1)} s',
  );
}

void main() {
  scenarioSpherical360PoseEngine();
  scenarioCatalogAndUrlParsing();
  scenarioWatchPartyPacketDrift();
}
