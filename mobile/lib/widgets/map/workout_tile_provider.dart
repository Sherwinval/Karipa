import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

class WorkoutTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _WorkoutTileImage(getTileUrl(coordinates, options));
}

class _WorkoutTileImage extends ImageProvider<String> {
  const _WorkoutTileImage(this.url);

  final String url;

  @override
  Future<String> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture('workout:$url');

  @override
  ImageStreamCompleter loadImage(String key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    try {
      final cache = BuiltInMapCachingProvider.getOrCreateInstance();
      final tile = await cache.getTile(url);
      if (tile != null) {
        return await decode(await ui.ImmutableBuffer.fromUint8List(tile.bytes));
      }
    } catch (_) {
      // Unavailable or damaged basemap tiles leave the overlays visible.
    }
    await evict(); // A later preview may populate the disk cache for this tile.
    return decode(
        await ui.ImmutableBuffer.fromUint8List(TileProvider.transparentImage));
  }
}
