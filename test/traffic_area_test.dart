import 'package:flutter_test/flutter_test.dart';
import 'package:roadpulse_app/utils/traffic_area.dart';

void main() {
  test('a phone follows its own map square and the 8 around it', () {
    final topics = trafficTopicsAround(33.9, 35.5);
    expect(topics, hasLength(9));
    // The database test expects the same square for this position.
    expect(topics, contains('traffic_1130_1183'));
    expect(topics, containsAll(['traffic_1129_1182', 'traffic_1131_1184']));
  });

  test('works south of the equator and west of Greenwich', () {
    expect(trafficTopicsAround(-0.01, -0.01), contains('traffic_-1_-1'));
  });
}
