import 'dart:io';

import 'package:flutter/material.dart';

/// 同じファイルの解像度だけが変わる間は、表示中の画像を保つ。
/// 別のファイルに変わった場合は、前の画像を直ちに消す。
class StableSlideImage extends StatelessWidget {
  const StableSlideImage({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
  });

  final String path;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final int? cacheHeight;

  @override
  Widget build(BuildContext context) {
    return Image.file(
      File(path),
      key: ValueKey(path),
      width: width,
      height: height,
      fit: BoxFit.fill,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
