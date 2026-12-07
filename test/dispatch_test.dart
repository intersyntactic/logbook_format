import 'dart:convert';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart';
import 'package:is_logbook_format/is_logbook_format.dart';
import 'package:test/test.dart';

void main() {
  final proposal = ObjectId.of(Uint8List.fromList('proposal'.codeUnits));
  final driver = DriverName.parse('web-request')!;
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  test('the new kinds parse as kinds a sender may write', () {
    for (final k in [
      Kind.airlockDecisionOnAction,
      Kind.take,
      Kind.outcomeOfProposedAction,
      Kind.driverVersionExpected,
      Kind.driverProcessServing,
      Kind.driverProcessStopped,
    ]) {
      expect(Kind.parse(k.name), k);
    }
  });

  group('DriverHeadedBody', () {
    test('is the driver line, then the rest', () {
      final body = DriverHeadedBody(driver, bytes('{"run":"r"}\n'));
      final encoded = body.encode();
      expect(utf8.decode(encoded), 'driver web-request\n{"run":"r"}\n');
      final read = DriverHeadedBody.parse(encoded)!;
      expect(read.driver, driver);
      expect(utf8.decode(read.rest), '{"run":"r"}\n');
    });

    test('keeps an empty rest', () {
      final read = DriverHeadedBody.parse(bytes('driver web-request\n'))!;
      expect(read.driver, driver);
      expect(read.rest, isEmpty);
    });

    test('refuses a body whose first line is not a whole driver line', () {
      for (final bad in [
        '',
        'driver web-request',
        'driver \n',
        'driver web request\n',
        'driver  web-request\n',
        'Driver web-request\n',
        'pool web-request\n',
        '{"driver":"web-request"}\n',
        'driver wéb\n',
      ]) {
        expect(DriverHeadedBody.parse(bytes(bad)), isNull, reason: bad);
      }
    });
  });

  group('AttachedBody', () {
    test('reads back the parent and the rest', () {
      final body = AttachedBody(proposal, bytes('hello\n')).encode();
      final read = AttachedBody.parse(body)!;
      expect(read.parent, proposal);
      expect(utf8.decode(read.rest), 'hello\n');
    });

    test('refuses a first line that is not an id', () {
      expect(AttachedBody.parse(bytes('nope\nrest')), isNull);
      expect(AttachedBody.parse(bytes(proposal.hex)), isNull);
    });
  });

  group('DriverName', () {
    test('refuses spaces, empty names and other characters', () {
      for (final bad in ['', 'a b', 'a/b', 'drïver']) {
        expect(DriverName.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('DecisionBody', () {
    final until = DateTime.utc(2026, 12, 5, 2, 30, 0, 123);

    // A new head breaks every switch that names each head, so it ships as
    // a minor release (0.2.x -> 0.3.0), never a patch. This test fails to
    // compile until the head is added here.
    test('a switch over a head names every head', () {
      bool allows(DecisionHead head) => switch (head) {
        AllowHead() => true,
        DenyHead() => false,
      };
      expect(allows(DenyHead.deny), isFalse);
    });

    test('an Allow is parent, driver, valid-until, then the rest', () {
      final body = DecisionBody(
        proposal,
        AllowHead(driver, until),
        bytes('human line\n{"json":1}'),
      ).encode();
      expect(
        utf8.decode(body),
        '${proposal.hex}\ndriver web-request\n'
        'valid-until ${until.millisecondsSinceEpoch}\n'
        'human line\n{"json":1}',
      );
      final read = DecisionBody.parse(body)!;
      expect(read.proposal, proposal);
      final head = read.head as AllowHead; // cast-ok: asserting the case read
      expect(head.driver, driver);
      expect(head.validUntil, until);
      expect(head.validUntil.isUtc, isTrue);
      expect(utf8.decode(read.rest), 'human line\n{"json":1}');
    });

    test('a deny is parent, then the rest', () {
      final body = DecisionBody(
        proposal,
        DenyHead.deny,
        bytes('t@1 reads x -> deny\n'),
      ).encode();
      expect(utf8.decode(body), '${proposal.hex}\nt@1 reads x -> deny\n');
      final read = DecisionBody.parse(body)!;
      expect(read.head, DenyHead.deny);
      expect(utf8.decode(read.rest), 't@1 reads x -> deny\n');
    });

    test('a broken driver head is refused, never read as a deny', () {
      for (final head in [
        'driver web-request\n',
        'driver web-request\nvalid-until soon\n',
        'driver web-request\nvalid-until 01\n',
        'driver web-request\nvalid-until -5\n',
        'driver a b\nvalid-until 5\n',
      ]) {
        expect(
          DecisionBody.parse(bytes('${proposal.hex}\n${head}rest')),
          isNull,
          reason: head,
        );
      }
    });

    test('an AllowHead keeps its instant as UTC milliseconds', () {
      final local = DateTime.fromMicrosecondsSinceEpoch(1000999);
      final head = AllowHead(driver, local);
      expect(head.validUntil.isUtc, isTrue);
      expect(head.validUntil.millisecondsSinceEpoch, 1000);
    });
  });
}
