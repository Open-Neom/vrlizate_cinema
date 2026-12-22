## Unreleased (flutter_scene 0.25.1) - 2026-12-22

- Upgrade to `flutter_scene ^0.25.1` and wire `@RecordUse()`-compatible `VrPbrDefinitions` in `VrCinemaEnvironment`.

## 1.0.0

- Extracted stereoscopic VR cinema, 360°/180° spherical video pose engine, and LAN Watch Party synchronization into the public VRlizate SDK:
  - `VrCinemaEnvironment` (low-draw-call instanced 44-seat 3D auditorium for `flutter_scene`) and `VrCinemaComfortTheme` (low-glare optical palette).
  - `VrYoutube360PoseEngine`, `VrYoutube360SphericalPose`, `VrYoutube360Format`, `VrYoutube360Entry`, `VrYoutube360Catalog`, `VrYoutube360BookmarkStore`, and `extractYoutubeVideoId`.
  - `VrWatchPartySyncService`, `VrWatchPartyPacket`, and `VrWatchPartyRole` for drift-compensated LAN UDP multi-device viewing.
