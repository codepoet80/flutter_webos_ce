import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/run.dart';
import 'package:test/test.dart';

const _list = 'List of devices attached\n';

Matcher _failure(String part) => throwsA(
  isA<BuildError>().having((e) => e.message, 'message', contains(part)),
);

void main() {
  test('the one connected phone is used', () {
    expect(pickDevice('${_list}R5GL\tdevice\nold\toffline\n\n', null), 'R5GL');
  });

  test('with several phones one has to be named', () {
    const two = '${_list}one\tdevice\ntwo\tdevice\n';
    expect(() => pickDevice(two, null), _failure('one, two'));
    expect(pickDevice(two, 'two'), 'two');
    expect(() => pickDevice(two, 'three'), _failure('three'));
  });

  test('no phone is said so', () {
    expect(() => pickDevice(_list, null), _failure('No phone'));
    expect(
      () => pickDevice('${_list}x\tunauthorized\n', null),
      _failure('No phone'),
    );
  });

  test('the address of the VM service is read from the log', () {
    const log =
        '  1.4   | flutter: The Dart VM service is listening on '
        'http://127.0.0.1:40123/a_b-c=/\n  2.0 launcher: sound opened\n';
    expect(vmServiceUrl(log), 'http://127.0.0.1:40123/a_b-c=/');
    expect(vmServiceUrl('  0.0 launcher: starting ./flutter_host\n'), isNull);
  });
}
