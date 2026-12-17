import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Extracts a canonical 11-character YouTube video ID from a bare ID or URL
/// (`youtube.com/watch?v=...`, `youtu.be/...`, `/embed/...`, `/shorts/...`, `/live/...`).
String? extractYoutubeVideoId(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final idRe = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (idRe.hasMatch(trimmed)) return trimmed;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasAuthority) return null;
  final host = uri.host.toLowerCase();
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    if (uri.pathSegments.isNotEmpty && idRe.hasMatch(uri.pathSegments.first)) {
      return uri.pathSegments.first;
    }
    return null;
  }
  if (host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com')) {
    final v = uri.queryParameters['v'];
    if (v != null && idRe.hasMatch(v)) return v;
    if (uri.pathSegments.length >= 2) {
      final kind = uri.pathSegments[0].toLowerCase();
      final candidate = uri.pathSegments[1];
      if ((kind == 'embed' || kind == 'shorts' || kind == 'live' || kind == 'v') &&
          idRe.hasMatch(candidate)) {
        return candidate;
      }
    }
  }
  return null;
}

/// Supported projection & stereo modes inside the **Sala YouTube 360° / 180° VR**.
enum VrYoutube360Format {
  sphere360(
    id: 'sphere360',
    badge: '360°',
    labelEs: '360° Esfera completa',
    shortLabelEs: '360° Esfera',
    maxYawDegrees: 180.0,
    maxPitchDegrees: 85.0,
    wrapsYaw: true,
    splitSideBySideStereo: false,
  ),
  vr180(
    id: 'vr180',
    badge: 'VR180',
    labelEs: '180° Domo frontal',
    shortLabelEs: '180° Domo',
    maxYawDegrees: 90.0,
    maxPitchDegrees: 75.0,
    wrapsYaw: false,
    splitSideBySideStereo: false,
  ),
  vr180Sbs(
    id: 'vr180_sbs',
    badge: 'VR180 3D',
    labelEs: '180° 3D SBS (Ojo Izq/Der)',
    shortLabelEs: '180° 3D SBS',
    maxYawDegrees: 90.0,
    maxPitchDegrees: 75.0,
    wrapsYaw: false,
    splitSideBySideStereo: true,
  );

  const VrYoutube360Format({
    required this.id,
    required this.badge,
    required this.labelEs,
    required this.shortLabelEs,
    required this.maxYawDegrees,
    required this.maxPitchDegrees,
    required this.wrapsYaw,
    required this.splitSideBySideStereo,
  });

  final String id;
  final String badge;
  final String labelEs;
  final String shortLabelEs;
  final double maxYawDegrees;
  final double maxPitchDegrees;
  final bool wrapsYaw;
  final bool splitSideBySideStereo;

  VrYoutube360Format get next =>
      VrYoutube360Format.values[(index + 1) % VrYoutube360Format.values.length];

  static VrYoutube360Format fromId(String? raw) {
    for (final value in values) {
      if (value.id == raw) return value;
    }
    return VrYoutube360Format.sphere360;
  }
}

/// Curated browsing categories for the YouTube 360° / 180° VR Room.
enum VrYoutube360Category {
  all('Todos', Icons.public_rounded, Color(0xFF38BDF8)),
  space('Espacio', Icons.rocket_launch_rounded, Color(0xFF818CF8)),
  nature('Océano y Naturaleza', Icons.water_rounded, Color(0xFF10B981)),
  travel('Viajes 4K/8K', Icons.flight_takeoff_rounded, Color(0xFFF59E0B)),
  adrenaline('Adrenalina y Música', Icons.bolt_rounded, Color(0xFFF43F5E)),
  vr180Only('VR180 3D', Icons.vrpano_rounded, Color(0xFF2DD4BF)),
  saved('Mis Guardados', Icons.bookmark_rounded, Color(0xFFA855F7));

  const VrYoutube360Category(this.labelEs, this.icon, this.accent);

  final String labelEs;
  final IconData icon;
  final Color accent;
}

/// Single YouTube 360° or VR180° experience entry.
///
/// Stores only a validated 11-character YouTube video identifier — never
/// arbitrary web hosts, download links, or stream extractors.
@immutable
class VrYoutube360Entry {
  const VrYoutube360Entry({
    required this.id,
    required this.youtubeVideoId,
    required this.title,
    required this.creator,
    required this.description,
    required this.category,
    required this.format,
    required this.accentColor,
    this.durationLabel = '',
    this.isUserSaved = false,
  });

  final String id;
  final String youtubeVideoId;
  final String title;
  final String creator;
  final String description;
  final VrYoutube360Category category;
  final VrYoutube360Format format;
  final Color accentColor;
  final String durationLabel;
  final bool isUserSaved;

  String get youtubeUrl => 'https://www.youtube.com/watch?v=$youtubeVideoId';

  String get thumbnailUrl =>
      'https://i.ytimg.com/vi/$youtubeVideoId/hqdefault.jpg';

  bool get isValid =>
      id.trim().isNotEmpty &&
      title.trim().isNotEmpty &&
      youtubeVideoId.length == 11 &&
      extractYoutubeVideoId(youtubeUrl) == youtubeVideoId;

  bool matchesFilter(VrYoutube360Category filter) {
    return switch (filter) {
      VrYoutube360Category.all => true,
      VrYoutube360Category.vr180Only =>
        format == VrYoutube360Format.vr180 ||
            format == VrYoutube360Format.vr180Sbs,
      VrYoutube360Category.saved => isUserSaved,
      _ => category == filter,
    };
  }

  /// Parses any user-pasted YouTube URL, `youtu.be` short link, or raw 11-char
  /// video ID into a validated [VrYoutube360Entry].
  factory VrYoutube360Entry.fromUserInput(
    String rawInput, {
    String? title,
    VrYoutube360Format format = VrYoutube360Format.sphere360,
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty || trimmed.length > 4096) {
      throw const FormatException('Enlace o ID de YouTube no válido.');
    }
    final parsedId = extractYoutubeVideoId(trimmed);
    if (parsedId == null || parsedId.length != 11) {
      throw const FormatException(
        'Ingresa un enlace válido de YouTube (youtube.com/watch?v=... o youtu.be/...).',
      );
    }
    final cleanTitle = _sanitizeLabel(
      (title == null || title.trim().isEmpty)
          ? 'Video ${format.badge} · $parsedId'
          : title,
      80,
    );
    return VrYoutube360Entry(
      id: 'user_$parsedId',
      youtubeVideoId: parsedId,
      title: cleanTitle,
      creator: 'Tu biblioteca YouTube VR',
      description: 'Experiencia ${format.labelEs} añadida por enlace directo.',
      category: VrYoutube360Category.saved,
      format: format,
      accentColor: format == VrYoutube360Format.sphere360
          ? const Color(0xFF00E5FF)
          : const Color(0xFF2DD4BF),
      durationLabel: format.badge,
      isUserSaved: true,
    );
  }

  Map<String, Object?> toJson() => {
    'youtubeVideoId': youtubeVideoId,
    'title': title,
    'format': format.id,
  };

  static VrYoutube360Entry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['youtubeVideoId'];
    if (videoId is! String) return null;
    try {
      return VrYoutube360Entry.fromUserInput(
        videoId,
        title: raw['title'] is String ? raw['title'] as String : null,
        format: VrYoutube360Format.fromId(
          raw['format'] is String ? raw['format'] as String : null,
        ),
      );
    } on FormatException {
      return null;
    }
  }

  static String _sanitizeLabel(String value, int maxLength) {
    final clean = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    return clean.length <= maxLength ? clean : clean.substring(0, maxLength);
  }
}

/// Curated catalog of real, live-embeddable official YouTube 360° and VR180°
/// experiences verified via YouTube oEmbed.
abstract final class VrYoutube360Catalog {
  static const List<VrYoutube360Entry> curated = [
    // ── ESPACIO 360° ──
    VrYoutube360Entry(
      id: 'yt360_nasa_artemis',
      youtubeVideoId: '9LFBFRH51Jo',
      title: 'Lanzamiento Lunar Artemis II (360°)',
      creator: 'NASA',
      description:
          'Vive el despegue lunar de la NASA desde la plataforma en 360° envolventes.',
      category: VrYoutube360Category.space,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF60A5FA),
      durationLabel: '360° · NASA',
    ),
    VrYoutube360Entry(
      id: 'yt360_nasa_spacewalk',
      youtubeVideoId: 'lil_I_-7aOM',
      title: 'Caminata Espacial · Entrenamiento NASA',
      creator: 'NASA',
      description:
          'Acompaña a astronautas en entrenamiento de caminata espacial en gravedad neutra.',
      category: VrYoutube360Category.space,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF818CF8),
      durationLabel: '360° · NASA',
    ),
    VrYoutube360Entry(
      id: 'yt360_nasa_parker',
      youtubeVideoId: 'BUClxcUbuNM',
      title: 'Sonda Parker · Tocar el Sol (360°)',
      creator: 'NASA',
      description:
          'Viaje inmersivo junto a la sonda solar más rápida jamás construida.',
      category: VrYoutube360Category.space,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFF59E0B),
      durationLabel: '360° · NASA',
    ),
    VrYoutube360Entry(
      id: 'yt360_nasa_exoplanets',
      youtubeVideoId: 'OOwI3nTAHIc',
      title: '5,000 Exoplanetas · Sonidos del Cosmos',
      creator: 'NASA',
      description:
          'Mapa esférico sonoro de miles de mundos descubiertos alrededor de nuestra galaxia.',
      category: VrYoutube360Category.space,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFA78BFA),
      durationLabel: '360° · NASA',
    ),

    // ── OCÉANO Y NATURALEZA 360° / VR180 ──
    VrYoutube360Entry(
      id: 'yt360_bbc_mantas_mexico',
      youtubeVideoId: 'MIFVtVYfU90',
      title: 'Mantarrayas Gigantes en México (3D 360°)',
      creator: 'BBC Earth',
      description:
          'Sumérgete en aguas mexicanas rodeado de mantarrayas gigantes en 360° inmersivo.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF06B6D4),
      durationLabel: '360° · BBC Earth',
    ),
    VrYoutube360Entry(
      id: 'yt360_natgeo_hammerhead',
      youtubeVideoId: 'rG4jSz_2HDY',
      title: 'Encuentro con Tiburón Martillo (360°)',
      creator: 'National Geographic',
      description:
          'Inmersión directa frente a tiburones martillo en arrecife abierto.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF0EA5E9),
      durationLabel: '360° · NatGeo',
    ),
    VrYoutube360Entry(
      id: 'yt360_natgeo_lions',
      youtubeVideoId: 'sPyAQQklc1s',
      title: 'Leones en la Sabana Africana (360°)',
      creator: 'National Geographic',
      description:
          'Observa una manada de leones a pocos metros con giro libre 360°.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFEAB308),
      durationLabel: '360° · NatGeo',
    ),
    VrYoutube360Entry(
      id: 'yt360_natgeo_volcano',
      youtubeVideoId: 'o3a1fkLsNS4',
      title: 'Volcán de Kamchatka en Erupción (360°)',
      creator: 'National Geographic',
      description:
          'Sobrevuela un volcán activo escupiendo lava en panorámica 360°.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFEF4444),
      durationLabel: '360° · NatGeo',
    ),
    VrYoutube360Entry(
      id: 'yt360_natgeo_antarctica',
      youtubeVideoId: 'XPhmpfiWEEw',
      title: 'Antártida · Tormenta de Nieve (360°)',
      creator: 'National Geographic',
      description:
          'Expedición polar entre icebergs, pingüinos y ventisca antártica.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF7DD3FC),
      durationLabel: '360° · NatGeo',
    ),
    VrYoutube360Entry(
      id: 'yt180_great_barrier_reef',
      youtubeVideoId: '72fg0n3FrYg',
      title: 'Gran Barrera de Coral (VR180 3D)',
      creator: 'ECOVR',
      description:
          'Buceo estereoscópico VR180 de alta nitidez entre corales y vida marina.',
      category: VrYoutube360Category.nature,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFF14B8A6),
      durationLabel: 'VR180 · 5.7K',
    ),

    // ── VIAJES 4K / 8K (360° Y VR180) ──
    VrYoutube360Entry(
      id: 'yt360_airpano_maldives',
      youtubeVideoId: 'AWxyLoi2g9s',
      title: 'Maldivas desde el Aire (8K 360°)',
      creator: 'AirPano VR',
      description:
          'Vuelo panorámico 8K sobre lagunas turquesa y atolones de Maldivas.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF22D3EE),
      durationLabel: '360° · 8K',
    ),
    VrYoutube360Entry(
      id: 'yt360_airpano_venice',
      youtubeVideoId: 'pwivE6bvD8w',
      title: 'Carnaval de Venecia, Italia (4K 360°)',
      creator: 'AirPano VR',
      description:
          'Recorre la Plaza de San Marcos y sus canales durante el carnaval.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFF59E0B),
      durationLabel: '360° · 4K',
    ),
    VrYoutube360Entry(
      id: 'yt360_airpano_victoria_falls',
      youtubeVideoId: '9hPgQ3SUdmI',
      title: 'Cataratas Victoria · África (360°)',
      creator: 'AirPano VR',
      description:
          'Sobrevolando una de las caídas de agua más imponentes del planeta.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF34D399),
      durationLabel: '360° · AirPano',
    ),
    VrYoutube360Entry(
      id: 'yt180_swiss_alps',
      youtubeVideoId: '0sv9x0DaWvs',
      title: 'Alpes Suizos · Sendero Cara Norte (VR180)',
      creator: 'Escape VR',
      description:
          'Caminata de alta montaña en 8K VR180 con profundidad natural alpina.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFF38BDF8),
      durationLabel: 'VR180 · 8K',
    ),
    VrYoutube360Entry(
      id: 'yt180_iceland_drone',
      youtubeVideoId: 'ky8O2H4zRqE',
      title: 'Islandia Aérea · Odisea Dron (VR180)',
      creator: 'On The Earth VR',
      description:
          'Glaciares, cascadas y costas volcánicas en formato envolvente VR180.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFF2DD4BF),
      durationLabel: 'VR180 · 3D',
    ),
    VrYoutube360Entry(
      id: 'yt180_tokyo_shibuya',
      youtubeVideoId: 'Si014y_6T2o',
      title: 'Tokio Nocturno · Shibuya y Shinjuku (VR180)',
      creator: 'Slice of life VR',
      description:
          'Camina por los cruces iluminados y callejones neón de Tokio en VR180.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFFEC4899),
      durationLabel: 'VR180 · Tokio',
    ),
    VrYoutube360Entry(
      id: 'yt180_barcelona_gaudi',
      youtubeVideoId: 'KJ-_LUrGhYE',
      title: 'Barcelona y Obras de Gaudí (VR180)',
      creator: 'Hugh Hou',
      description:
          'Tour arquitectónico inmersivo VR180 por las obras maestras de Gaudí.',
      category: VrYoutube360Category.travel,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFFFB923C),
      durationLabel: 'VR180 · 3D',
    ),

    // ── ADRENALINA Y CONCIERTOS 360° / VR180 ──
    VrYoutube360Entry(
      id: 'yt360_sheikra_coaster',
      youtubeVideoId: 'tR8ZtyhSDYw',
      title: 'Montaña Rusa SheiKra POV (8K 360°)',
      creator: 'Theme Park 360°',
      description:
          'Caída vertical de 90° en primera fila con vista libre de 360 grados.',
      category: VrYoutube360Category.adrenaline,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFFF43F5E),
      durationLabel: '360° · 8K POV',
    ),
    VrYoutube360Entry(
      id: 'yt360_jurassic_coaster',
      youtubeVideoId: 'kKgt_azwT0M',
      title: 'Montaña Rusa Jurásica VR (360°)',
      creator: 'Player One 360',
      description:
          'Recorrido sobre rieles entre dinosaurios gigantes en 360° inmersivo.',
      category: VrYoutube360Category.adrenaline,
      format: VrYoutube360Format.sphere360,
      accentColor: Color(0xFF22C55E),
      durationLabel: '360° · Aventura',
    ),
    VrYoutube360Entry(
      id: 'yt180_elton_john_concert',
      youtubeVideoId: '9r6NI9m_IxM',
      title: 'Elton John · Escenario en Vivo (VR180)',
      creator: 'EltonJohnVEVO',
      description:
          'Primera fila en el escenario de gira mundial en formato inmersivo VR180.',
      category: VrYoutube360Category.adrenaline,
      format: VrYoutube360Format.vr180,
      accentColor: Color(0xFFE879F9),
      durationLabel: 'VR180 · Concierto',
    ),
  ];

  static List<VrYoutube360Entry> filter(
    Iterable<VrYoutube360Entry> source,
    VrYoutube360Category category,
  ) => source.where((e) => e.matchesFilter(category)).toList(growable: false);

  /// Extracts a validated 11-character YouTube video ID from any supported
  /// YouTube URL, `youtu.be` short link, or raw ID; returns `null` if invalid.
  static String? extractVideoId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 4096) return null;
    final parsed = extractYoutubeVideoId(trimmed);
    return (parsed != null && parsed.length == 11) ? parsed : null;
  }

  /// Accent-folded search over [source] matching title, creator, description,
  /// category, and format (`360` / `vr180`).
  static List<VrYoutube360Entry> search(
    Iterable<VrYoutube360Entry> source, {
    VrYoutube360Category category = VrYoutube360Category.all,
    String query = '',
  }) {
    final byCategory = filter(source, category);
    final tokens = _fold(query)
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return byCategory;
    return byCategory
        .where((entry) {
          final haystack = _fold(
            '${entry.title} ${entry.creator} ${entry.description} '
            '${entry.category.labelEs} ${entry.format.labelEs} '
            '${entry.durationLabel}',
          );
          return tokens.every(haystack.contains);
        })
        .toList(growable: false);
  }

  /// Official YouTube search URL pre-filtered to 360° videos (`sp=EgJ4AQ==`)
  /// or VR180 videos for live discovery outside the curated showcase.
  static Uri youtube360SearchUri(String query, {bool vr180 = false}) {
    final cleaned = query.trim();
    final effective = cleaned.isEmpty
        ? (vr180 ? 'VR180 3D 8K' : '360 VR 8K')
        : (vr180 ? '$cleaned VR180' : '$cleaned 360 VR');
    return Uri.https('www.youtube.com', '/results', <String, String>{
      'search_query': effective,
      if (!vr180) 'sp': 'EgJ4AQ==',
    });
  }

  static String _fold(String raw) => raw
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');
}

/// Persists user-added YouTube 360° / 180° URLs locally so users build their
/// own spatial playlist inside VRlizate without leaving the platform.
class VrYoutube360BookmarkStore {
  static const String _prefsKey = 'vrlizate_youtube_360_bookmarks_v1';
  static const int maxBookmarks = 32;

  Future<List<VrYoutube360Entry>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <VrYoutube360Entry>[];
      final seen = <String>{};
      for (final item in decoded) {
        final entry = VrYoutube360Entry.tryFromJson(item);
        if (entry != null && seen.add(entry.youtubeVideoId)) {
          out.add(entry);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<VrYoutube360Entry>> save(VrYoutube360Entry entry) async {
    final existing = await load();
    final updated = <VrYoutube360Entry>[
      entry,
      ...existing.where((e) => e.youtubeVideoId != entry.youtubeVideoId),
    ].take(maxBookmarks).toList(growable: false);
    await _persist(updated);
    return updated;
  }

  Future<List<VrYoutube360Entry>> remove(String youtubeVideoId) async {
    final existing = await load();
    final updated = existing
        .where((e) => e.youtubeVideoId != youtubeVideoId)
        .toList(growable: false);
    await _persist(updated);
    return updated;
  }

  Future<void> _persist(List<VrYoutube360Entry> entries) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode([for (final e in entries) e.toJson()]),
      );
    } catch (_) {}
  }
}
