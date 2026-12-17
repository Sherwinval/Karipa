import 'package:latlong2/latlong.dart';

class PopularCorridorModel {
  final String id, title, intensity;
  final List<String> activityTypes;
  final List<LatLng> coordinates;
  final int uniqueUserCount;
  final double approximateLengthKm;

  PopularCorridorModel.fromJson(Map<String, dynamic> json)
      : id = json['id'] as String? ?? '',
        title = json['title'] as String? ?? 'Community road corridor',
        intensity = json['intensity'] as String? ?? 'low',
        uniqueUserCount = (json['uniqueUserCount'] as num?)?.toInt() ?? 0,
        approximateLengthKm =
            (json['approximateLengthKm'] as num?)?.toDouble() ?? 0,
        activityTypes =
            (json['activityTypes'] as List? ?? []).whereType<String>().toList(),
        coordinates = [
          for (final pair in json['coordinates'] as List? ?? [])
            if (pair is List && pair.length == 2 && pair.every((v) => v is num))
              LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble())
        ];
}

typedef PopularCorridorPage = ({
  List<PopularCorridorModel> corridors,
  bool includesDemoData
});
