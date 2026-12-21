import '../data/settings_repo.dart';

const double _metersPerMile = 1609.344;
const double _metersPerFoot = 0.3048;
const double _lbPerKg = 2.2046226218;

/// "0.7 mi" / "1.1 km". Short hops read as feet / metres ("350 ft", "120 m")
/// so a nearby place never shows as "0.0 mi".
String formatDistance(double meters, DistanceUnit u) {
  final m = meters.isNaN || meters < 0 ? 0.0 : meters;
  switch (u) {
    case DistanceUnit.imperial:
      final miles = m / _metersPerMile;
      if (miles < 0.1) {
        final ft = (m / _metersPerFoot / 10).round() * 10;
        return '$ft ft';
      }
      return '${miles.toStringAsFixed(1)} mi';
    case DistanceUnit.metric:
      if (m < 950) {
        return '${(m / 10).round() * 10} m';
      }
      return '${(m / 1000).toStringAsFixed(1)} km';
  }
}

/// "2.3 lb" / "1.0 kg" (one decimal; whole numbers from 10 up).
String formatWeight(double kg, DistanceUnit u) {
  final v = kg.isNaN || kg < 0 ? 0.0 : kg;
  final value = u == DistanceUnit.imperial ? v * _lbPerKg : v;
  final unit = u == DistanceUnit.imperial ? 'lb' : 'kg';
  final text = value >= 10
      ? value.round().toString()
      : value.toStringAsFixed(1);
  return '$text $unit';
}

/// A search radius given in km, shown in the user's unit ("10 km" / "6 mi").
String formatRadius(double km, DistanceUnit u) => switch (u) {
  DistanceUnit.metric => '${km.round()} km',
  DistanceUnit.imperial => '${(km * 1000 / _metersPerMile).round()} mi',
};
