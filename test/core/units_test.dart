import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/units.dart';
import 'package:second_look/data/settings_repo.dart';

void main() {
  group('formatDistance', () {
    test('imperial uses miles with one decimal', () {
      expect(formatDistance(1127, DistanceUnit.imperial), '0.7 mi');
      expect(formatDistance(1609.344, DistanceUnit.imperial), '1.0 mi');
      expect(formatDistance(16093, DistanceUnit.imperial), '10.0 mi');
    });

    test('metric uses km with one decimal', () {
      expect(formatDistance(1130, DistanceUnit.metric), '1.1 km');
      expect(formatDistance(10000, DistanceUnit.metric), '10.0 km');
    });

    test('short hops read as feet or metres, never 0.0', () {
      expect(formatDistance(100, DistanceUnit.imperial), '330 ft');
      expect(formatDistance(0, DistanceUnit.imperial), '0 ft');
      expect(formatDistance(120, DistanceUnit.metric), '120 m');
      expect(formatDistance(949, DistanceUnit.metric), '950 m');
    });

    test('negative and NaN clamp to zero', () {
      expect(formatDistance(-5, DistanceUnit.metric), '0 m');
      expect(formatDistance(double.nan, DistanceUnit.imperial), '0 ft');
    });
  });

  group('formatWeight', () {
    test('imperial shows pounds', () {
      expect(formatWeight(1, DistanceUnit.imperial), '2.2 lb');
      expect(formatWeight(0.5, DistanceUnit.imperial), '1.1 lb');
      expect(formatWeight(10, DistanceUnit.imperial), '22 lb');
    });

    test('metric shows kilograms', () {
      expect(formatWeight(1, DistanceUnit.metric), '1.0 kg');
      expect(formatWeight(2.34, DistanceUnit.metric), '2.3 kg');
      expect(formatWeight(12.4, DistanceUnit.metric), '12 kg');
      expect(formatWeight(0, DistanceUnit.metric), '0.0 kg');
    });
  });

  test('formatRadius converts km to the chosen unit', () {
    expect(formatRadius(10, DistanceUnit.metric), '10 km');
    expect(formatRadius(10, DistanceUnit.imperial), '6 mi');
    expect(formatRadius(2, DistanceUnit.imperial), '1 mi');
    expect(formatRadius(25, DistanceUnit.imperial), '16 mi');
  });
}
