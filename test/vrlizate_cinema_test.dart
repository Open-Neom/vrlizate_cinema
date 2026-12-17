import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate_cinema/vrlizate_cinema.dart';

void main() {
  test('extractYoutubeVideoId parses watch, short, embed, and bare IDs', () {
    expect(extractYoutubeVideoId('0sv9x0DaWvs'), '0sv9x0DaWvs');
    expect(
      extractYoutubeVideoId('https://youtu.be/0sv9x0DaWvs?t=12'),
      '0sv9x0DaWvs',
    );
    expect(
      extractYoutubeVideoId('https://www.youtube.com/watch?v=0sv9x0DaWvs&feature=share'),
      '0sv9x0DaWvs',
    );
    expect(extractYoutubeVideoId('not-a-valid-video'), isNull);
  });

  test('VrYoutube360PoseEngine clamps 180° dome and wraps 360° sphere with horizon lock', () {
    final engine = VrYoutube360PoseEngine(
      format: VrYoutube360Format.vr180,
      horizonLock: true,
    );
    engine.applyManualLookDegrees(140, 95);
    final domePose = engine.currentPose();
    expect(domePose.pitchDeg, lessThanOrEqualTo(75.0));
    expect(domePose.rollDeg, 0.0);

    engine.setFormat(VrYoutube360Format.sphere360);
    engine.applyHeadDeltaRadians(math.pi / 2, 0.0, dRollRad: 0.4);
    expect(engine.currentPose().rollDeg, 0.0);
    expect(engine.currentPose().toSetSphericalPropertiesJs(), contains('setSphericalProperties'));
  });

  test('VrWatchPartyPacket serializes and compensates playback drift', () {
    const pkt = VrWatchPartyPacket(
      roomCode: 'VR24',
      hostName: 'Cine Sala 1',
      mediaKind: 'youtube360',
      videoId: '0sv9x0DaWvs',
      title: 'ISS 360',
      formatId: 'sphere360',
      playing: true,
      positionSeconds: 45.0,
      sentAtMs: 10000,
    );
    final parsed = VrWatchPartyPacket.tryFromJson(pkt.toJson());
    expect(parsed, isNotNull);
    expect(parsed!.roomCode, 'VR24');
    expect(parsed.effectivePositionSeconds(nowMs: 12500), closeTo(47.5, 1e-6));
  });
}
