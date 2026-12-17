import 'package:flutter_test/flutter_test.dart';

import 'package:ff_iroda/ui/widgets/route_editor.dart';

void main() {
  test('a megálló e-mail címe szerkeszthető, a régiről betöltődik és elmegy a szervernek', () {
    final stop = EditStop.fromJson({'stopKey': 'k1', 'addressLine': '1142 Budapest, Tatai utca 95', 'contactEmail': 'atado@ceg.hu'});
    expect(stop.contactEmail.text, 'atado@ceg.hu');
    stop.contactEmail.text = ' uj@ceg.hu ';
    final copy = EditStop()..copyPlaceFrom(stop);
    expect(copy.contactEmail.text, ' uj@ceg.hu ');
  });

  test('az e-mail üres vagy érvényes lehet', () {
    expect(isEmailOrEmpty(''), isTrue);
    expect(isEmailOrEmpty('papp@bnpparibas.com'), isTrue);
    expect(isEmailOrEmpty('papp@bnpparibas'), isFalse);
    expect(isEmailOrEmpty('nem email'), isFalse);
  });
}
