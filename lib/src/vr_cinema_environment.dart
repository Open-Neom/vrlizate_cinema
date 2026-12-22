import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate_scene/vrlizate_scene.dart';

/// Static auditorium around the cinema's existing world-anchored screen.
///
/// The caller owns the poster, sky, and lights. This builder adds no lights:
/// aisle markers are emissive surfaces, leaving the lighting budget available
/// for one directional light and the screen's area light. All scenery is
/// excluded from gaze picking.
class VrCinemaEnvironment {
  VrCinemaEnvironment(this.scene) {
    _build();
  }

  static const screenHeight = 5.0;
  static const screenWidth = screenHeight * 16 / 9;
  static const screenCenterY = 3.4;
  static const screenZ = -10.5;
  static const seatCount = 44;

  final Scene scene;
  final Geometry _unitBox = CuboidGeometry(vm.Vector3.all(1));
  final Geometry _plushUnit = VrSculptedGeometry.beveledBox(
    vm.Vector3.all(1),
    cornerRadius: 0.22,
    bevelZ: 0.18,
    cornerSegments: 4,
  );
  final Geometry _frameUnit = VrSculptedGeometry.beveledBox(
    vm.Vector3.all(1),
    cornerRadius: 0.14,
    bevelZ: 0.12,
    cornerSegments: 3,
  );

  late final PhysicallyBasedMaterial floorMaterial;
  late final PhysicallyBasedMaterial tierMaterial;
  late final PhysicallyBasedMaterial seatMaterial;
  late final PhysicallyBasedMaterial acousticMaterial;

  /// Counts the authored instances and material batches, not GPU draw calls.
  int instanceCount = 0;
  int batchCount = 0;

  static PhysicallyBasedMaterial _material(
    double r,
    double g,
    double b, {
    double roughness = .9,
    double metallic = 0,
  }) => PhysicallyBasedMaterial()
    ..baseColorFactor = vm.Vector4(r, g, b, 1)
    ..roughnessFactor = roughness
    ..metallicFactor = metallic
    ..vertexColorWeight = 0;

  static vm.Matrix4 _box(
    double x,
    double y,
    double z,
    double width,
    double height,
    double depth, {
    double tilt = 0,
  }) => vm.Matrix4.translationValues(x, y, z)
    ..rotateX(tilt)
    ..multiply(vm.Matrix4.diagonal3Values(width, height, depth));

  void _batch(
    String name,
    PhysicallyBasedMaterial material,
    Iterable<vm.Matrix4> transforms, {
    Geometry? geometry,
  }) {
    final mesh = InstancedMesh(
      geometry: geometry ?? _unitBox,
      material: material,
      cullInstances: true,
    );
    for (final transform in transforms) {
      mesh.addInstance(transform);
      instanceCount++;
    }
    scene.add(
      Node(name: 'cinema_$name')
        ..raycastable = false
        ..addComponent(InstancedMeshComponent(mesh)),
    );
    batchCount++;
  }

  void _build() {
    floorMaterial = _material(.035, .045, .067);
    tierMaterial = _material(.035, .045, .067);
    seatMaterial =
        PhysicallyBasedMaterial(definition: VrPbrDefinitions.sheen)
          ..baseColorFactor = vm.Vector4(.22, .045, .085, 1)
          ..roughnessFactor = .88
          ..metallicFactor = 0
          ..vertexColorWeight = 0
          ..sheenColor = vm.Vector4(.55, .14, .22, 1.0)
          ..sheenRoughness = .60;
    acousticMaterial = _material(.055, .068, .09, roughness: .98);
    final shell = _material(.021, .025, .035);
    final trim = _material(.065, .045, .034, roughness: .65);
    final seatFrame = _material(
      .018,
      .021,
      .027,
      roughness: .65,
      metallic: .12,
    );
    final aisleLight = _material(.25, .13, .045)
      ..emissiveFactor = vm.Vector4(.62, .27, .065, 1);
    final screenFrame = _material(.008, .009, .012, roughness: .97);

    // Interior: 14.4 m wide, 20.8 m deep. Outer dark light-seal shell rises
    // cleanly above the 9.6 m barrel vault & 10.4 m ribbed dome rotunda so no
    // exterior sky leaks through the architectural arches or dome ribs.
    _batch('shell', shell, [
      _box(-7.3, 4.9, -.8, .2, 9.8, 20.8),
      _box(7.3, 4.9, -.8, .2, 9.8, 20.8),
      _box(0, 4.9, -11.3, 14.8, 9.8, .2),
      _box(0, 4.9, 9.7, 14.8, 9.8, .2),
      _box(0, 10.6, -.8, 14.8, .2, 21.2),
    ]);
    _batch('carpet', floorMaterial, [_box(0, -.06, -.8, 14.4, .12, 20.8)]);

    // Sculpted Neo-Byzantine Grand Theater Interior: vaulted barrel ceiling,
    // central overhead ribbed dome rotunda, arched side box-loge colonnades,
    // stepped burnished-bronze cornices, and sculpted proscenium arch (4 draw calls).
    final theaterInterior = VrMonumentBuilder.buildGrandTheaterCinemaInterior();
    scene.add(
      theaterInterior.mountToNode(
        name: 'cinema_grand_theater_architecture',
        shadowStatic: true,
        raycastable: false,
      ),
    );
    batchCount += theaterInterior.drawCallCount;

    final tiers = <vm.Matrix4>[];
    final upholstery = <vm.Matrix4>[];
    final chairFrames = <vm.Matrix4>[];
    final markers = <vm.Matrix4>[];

    void chair(double x, double z, double elevation) {
      // Chairs face -Z, toward the screen. The tilted back rises behind
      // the cushion; separate armrests keep the silhouette recognisable.
      upholstery.addAll([
        _box(x, elevation + .46, z, .72, .19, .67),
        _box(x, elevation + .91, z + .31, .76, .9, .19, tilt: .1),
        _box(x, elevation + 1.28, z + .34, .66, .22, .23, tilt: .1),
      ]);
      chairFrames.addAll([
        _box(x, elevation + .23, z + .1, .16, .46, .32),
        _box(x, elevation + .06, z + .1, .58, .12, .45),
        for (final dx in [-.45, .45])
          _box(x + dx, elevation + .68, z + .04, .14, .13, .76),
      ]);
    }

    // Five raked rows behind the rig. Seat blocks leave a 2.4 m central
    // aisle and outer aisles; the rig remains on the flat floor at z=0.
    for (var row = 0; row < 5; row++) {
      final z = 1.6 + row * 1.5;
      final elevation = (row + 1) * .22;
      for (final side in [-1.0, 1.0]) {
        tiers.add(_box(side * 3.7, elevation / 2, z, 4.8, elevation, 1.5));
        for (var seat = 0; seat < 4; seat++) {
          chair(side * (1.8 + seat * 1.1), z, elevation);
        }
      }
      // Two shallow treads per row; light strips stay on the tread nose.
      for (var tread = 0; tread < 2; tread++) {
        final top = row * .22 + (tread + 1) * .11;
        final treadZ = z - .375 + tread * .75;
        for (final x in [-6.65, 0.0, 6.65]) {
          final width = x == 0 ? 2.6 : 1.1;
          tiers.add(_box(x, top / 2, treadZ, width, top, .75));
          markers.add(
            _box(x, top + .009, treadZ - .34, width - .16, .018, .035),
          );
        }
      }
    }

    // Peripheral seats establish scale in the initial view without putting
    // a chair, railing or riser between the viewer and the screen/catalog.
    for (final x in [-5.1, -4.0, 4.0, 5.1]) {
      chair(x, -1.5, 0);
    }
    // A rear landing closes the raked seating platform at the back wall.
    tiers.add(_box(0, .55, 8.95, 14.4, 1.1, 1.2));
    _batch('raked_floor', tierMaterial, tiers);
    _batch('seat_velvet', seatMaterial, upholstery, geometry: _plushUnit);
    _batch('seat_frames', seatFrame, chairFrames, geometry: _frameUnit);

    // Broad acoustic absorbers, separated by timber reveals. Panels and
    // rails are instanced rather than dozens of independent drawables.
    final absorbers = <vm.Matrix4>[];
    final timber = <vm.Matrix4>[];
    for (final side in [-1.0, 1.0]) {
      for (var bay = 0; bay < 8; bay++) {
        final z = -8.5 + bay * 2.35;
        absorbers.add(_box(side * 7.12, 3.25, z, .12, 3.9, 1.95));
        timber.add(_box(side * 7.035, 3.25, z + 1.07, .13, 4.15, .075));
        markers.add(_box(side * 7.025, 1.04, z, .035, .045, .62));
      }
      timber.addAll([
        _box(side * 7.04, .64, -.8, .15, .25, 20.8),
        _box(side * 7.04, 5.5, -.8, .15, .13, 20.8),
      ]);
      markers.add(_box(side * 1.28, .012, -4.05, .035, .024, 9.7));
    }
    for (final x in [-5.4, -2.7, 0.0, 2.7, 5.4]) {
      absorbers.add(_box(x, 4.1, 9.54, 2.3, 3.6, .12));
    }
    // Low stage platform beneath the sculpted proscenium arch.
    timber.add(_box(0, .16, -10.15, 10.6, .32, 2.1));
    _batch('acoustic_panels', acousticMaterial, absorbers);
    _batch('timber_reveals', trim, timber);
    _batch('aisle_markers', aisleLight, markers);

    // Open frame, not a slab: it cannot cover the caller's 16:9 poster.
    // The opening is exactly 8.888... × 5 m at (0, 3.4, -10.5).
    const rail = .18;
    _batch('screen_frame', screenFrame, [
      for (final side in [-1.0, 1.0])
        _box(
          side * (screenWidth + rail) / 2,
          screenCenterY,
          screenZ - .12,
          rail,
          screenHeight + 2 * rail,
          .22,
        ),
      for (final side in [-1.0, 1.0])
        _box(
          0,
          screenCenterY + side * (screenHeight + rail) / 2,
          screenZ - .12,
          screenWidth,
          rail,
          .22,
        ),
    ]);
  }

  /// Optional 256 px fabric sets, cached/shared by [PbrTextureLibrary].
  /// Flat authored colors render immediately while these textures load.
  Future<void> dressMaterials({required bool Function() isCurrent}) async {
    const carpet = PbrTextureRequest(
      PbrSurface.fabric,
      size: 256,
      primary: 0xFF263146,
      secondary: 0xFF121B2B,
      seed: 71,
    );
    await Future.wait([
      PbrTextureLibrary.apply(
        floorMaterial,
        carpet,
        isCurrent: isCurrent,
        tiles: PbrTextureLibrary.tilesFor(14.4, 20.8, tileMeters: 1.5),
        normalScale: .35,
        metallicFactor: 0,
      ),
      PbrTextureLibrary.apply(
        tierMaterial,
        carpet,
        isCurrent: isCurrent,
        tiles: vm.Vector2(3, 1),
        normalScale: .35,
        metallicFactor: 0,
      ),
      PbrTextureLibrary.apply(
        seatMaterial,
        const PbrTextureRequest(
          PbrSurface.fabric,
          size: 256,
          primary: 0xFF6A2944,
          secondary: 0xFF301423,
          seed: 72,
        ),
        isCurrent: isCurrent,
        tiles: vm.Vector2(1, 1),
        normalScale: .45,
        metallicFactor: 0,
      ),
      PbrTextureLibrary.apply(
        acousticMaterial,
        const PbrTextureRequest(
          PbrSurface.fabric,
          size: 256,
          primary: 0xFF343E4C,
          secondary: 0xFF19212B,
          seed: 73,
        ),
        isCurrent: isCurrent,
        tiles: vm.Vector2(2, 3),
        normalScale: .35,
        metallicFactor: 0,
      ),
    ]);
  }
}
