import 'package:flutter_test/flutter_test.dart';
import 'package:solperu/api.dart';

void main() {
  test('Datos de la app', () {
    expect(kAppName, 'SolPerú');
    expect(kAppVersion, '2.0.1');
  });
}
