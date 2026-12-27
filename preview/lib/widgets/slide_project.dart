import 'package:smart_report_preview/project_json.dart';


/// プロジェクト JSON から 1 スライド分のタイトル・見解を読む（展開はしない）。
class SlideProjectValues {
  const SlideProjectValues({required this.title, required this.caption});

  final String title;
  final String caption;
}

SlideProjectValues? slideProjectValues(String? projectJson, String? slideId) {
  if (projectJson == null || slideId == null) return null;
  try {
    final decoded = decodeProjectJson(projectJson);
    if (decoded is! Map) return null;
    final slides = decoded['slides'];
    Map<String, Object?>? slide;
    if (slides is List) {
      for (final raw in slides) {
        if (raw is Map && '${raw['id']}' == slideId) {
          slide = Map<String, Object?>.from(raw['slide'] as Map? ?? const {});
          break;
        }
      }
    } else if (decoded['slide'] is Map) {
      slide = Map<String, Object?>.from(decoded['slide'] as Map);
    }
    if (slide == null) return null;
    var caption = '';
    final bindings = slide['bindings'];
    if (bindings is List) {
      for (final raw in bindings) {
        if (raw is Map && raw['elementId'] == 'text-caption' && raw['text'] is String) {
          caption = raw['text'] as String;
          break;
        }
      }
    }
    return SlideProjectValues(
      title: '${slide['title'] ?? ''}',
      caption: caption,
    );
  } on FormatException {
    return null;
  }
}

String? firstSlideIdInProject(String? projectJson) {
  if (projectJson == null) return null;
  try {
    final decoded = decodeProjectJson(projectJson);
    if (decoded is! Map) return null;
    final slides = decoded['slides'];
    if (slides is List && slides.isNotEmpty) {
      return '${(slides.first as Map)['id']}';
    }
    return '${(decoded['slide'] as Map?)?['id'] ?? ''}';
  } on FormatException {
    return null;
  }
}