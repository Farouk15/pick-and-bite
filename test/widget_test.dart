import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/api.dart';
import 'package:pick_and_bite/ui.dart';

void main() {
  test('numbers from MySQL can be text', () {
    expect(n('135.00'), 135);
    expect(n(null), 0);
  });

  test('prices are easy to read', () {
    expect(egp('135.00'), '135 EGP');
    expect(egp(3655), '3,655 EGP');
    expect(egp(1234.5), '1,234.50 EGP');
  });

  test('a short server address is completed', () {
    expect(AppState.cleanAddress('192.168.1.5'), 'http://192.168.1.5/msa-pickup');
    expect(AppState.cleanAddress('http://10.0.2.2/msa-pickup/'), 'http://10.0.2.2/msa-pickup');
  });

  test('Arabic text reads right to left', () {
    expect(directionOf('بطاطس'), TextDirection.rtl);
    expect(directionOf('I want fries'), TextDirection.ltr);
  });
}
