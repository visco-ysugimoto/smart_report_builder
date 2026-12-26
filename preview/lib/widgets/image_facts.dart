
import 'package:flutter/material.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';

/// 選択中の画像枠に割り当てられた素材の判定。
class ImageFact {
  const ImageFact({required this.assetId, required this.verdict});

  final String assetId;
  final String verdict;
}

ImageFact? imageFactForFrame(
  String? projectJson,
  String? slideId,
  String? frameId,
) {
  if (projectJson == null || frameId == null || frameId.isEmpty) return null;
  final Object? decoded;
  try {
    decoded = decodeProjectJson(projectJson);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final slide = _slideMap(decoded, slideId);
  if (slide == null) return null;
  final bindings = (slide['bindings'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  var assetId = _boundAsset(bindings, frameId);
  if (assetId == null) {
    final source = _zoomSource(slide, frameId);
    if (source != null) assetId = _boundAsset(bindings, source);
  }
  if (assetId == null) return null;
  Map? asset;
  for (final item
      in (decoded['assets'] as List? ?? const []).whereType<Map>()) {
    if (item['id'] == assetId) {
      asset = item;
      break;
    }
  }
  if (asset == null) return null;
  final verdict = asset['verdict'];
  return ImageFact(assetId: assetId, verdict: verdict is String ? verdict : '');
}

Map? _slideMap(Map decoded, String? slideId) {
  final slides = decoded['slides'];
  if (slides is List && slides.isNotEmpty) {
    final maps = slides.whereType<Map>().toList();
    final found = slideId == null
        ? maps.first
        : maps.cast<Map?>().firstWhere(
            (item) => item?['id'] == slideId,
            orElse: () => maps.first,
          );
    final slide = found?['slide'];
    return slide is Map ? slide : null;
  }
  final single = decoded['slide'];
  return single is Map ? single : null;
}

String? _boundAsset(List<Map> bindings, String frameId) {
  for (final binding in bindings) {
    if (binding['elementId'] == frameId && binding['assetId'] is String) {
      return binding['assetId'] as String;
    }
  }
  return null;
}

String? _zoomSource(Map slide, String frameId) {
  for (final roi in (slide['rois'] as List? ?? const []).whereType<Map>()) {
    if (roi['zoomElementId'] == frameId && roi['sourceElementId'] is String) {
      return roi['sourceElementId'] as String;
    }
  }
  return null;
}

/// 画像の左上に判定を重ねる。操作は下の画像へ通す。
class ImageMarkOverlay extends StatelessWidget {
  const ImageMarkOverlay({super.key, required this.element});

  final PlacedElement element;

  @override
  Widget build(BuildContext context) {
    final verdict = switch (element.verdict) {
      'OK' => ('OK', const Color(0xFF1B7F3A)),
      'NG' => ('NG', const Color(0xFFC62828)),
      'hold' => ('保留', const Color(0xFFE65100)),
      _ => null,
    };
    if (verdict == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Container(
            key: Key('image-mark-verdict:${element.elementId}'),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: verdict.$2,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              verdict.$1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppTheme.badgeSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 選択中の画像に判定を付ける。
class ImageFactsPanel extends StatelessWidget {
  const ImageFactsPanel({super.key, required this.fact});

  final ImageFact fact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final service = AppScope.serviceOf(context);
    final busy = AppScope.stateOf(context).busy;
    final choices = <(String, String)>[
      ('', l10n.noneLabel),
      ('OK', 'OK'),
      ('NG', 'NG'),
      ('hold', l10n.verdictHold),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.verdictLabel,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            for (final (index, choice) in choices.indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              Expanded(
                child: ChoiceChip(
                  key: Key(
                    'image-verdict:${choice.$1.isEmpty ? 'none' : choice.$1}',
                  ),
                  label: Center(
                    child: Text(
                      choice.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  labelPadding: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  selected: fact.verdict == choice.$1,
                  onSelected: busy
                      ? null
                      : (_) => service.setAssetMeta(
                          assetId: fact.assetId,
                          verdict: choice.$1.isEmpty ? 'none' : choice.$1,
                        ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
