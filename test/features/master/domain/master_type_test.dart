// Phase 621 (MED-10) — every master type has a personal portfolio.

import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hasPersonalPortfolio is true for every master type, owner-as-master '
      'included', () {
    expect(MasterType.values, hasLength(3));
    for (final MasterType t in MasterType.values) {
      expect(t.hasPersonalPortfolio, isTrue, reason: t.name);
    }
    expect(MasterType.salonOwner.hasPersonalPortfolio, isTrue);
  });
}
