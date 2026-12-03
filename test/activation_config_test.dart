import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/activation_config.dart';

void main() {
  test('المفتاح العام للتفعيل مضبوط وطوله 32 بايت', () {
    expect(isActivationConfigured, isTrue);
    final key = configuredActivationPublicKey();
    expect(key, isNotNull);
    expect(key!.length, 32);
  });
}
