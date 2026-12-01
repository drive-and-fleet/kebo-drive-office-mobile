import 'package:ff_iroda/ui/labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('domain codes read in Hungarian, as on the web', () {
    expect(label('COMPLETED'), 'Teljesítve');
    expect(label('READY_FOR_SERVICE_REVIEW'), 'Szolgálati ellenőrzésre');
    expect(label('UNKNOWN_CODE'), 'UNKNOWN_CODE');
    expect(label(null), '');
  });

  test('status signals follow the web families', () {
    expect(signalOf('REQUESTED'), Signal.amberSolid);
    expect(signalOf('IN_PROGRESS'), Signal.blue);
    expect(signalOf('COMPLETED'), Signal.greenSolid);
    expect(signalOf('nope'), Signal.neutral);
  });
}
