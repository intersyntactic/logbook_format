import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_release_check/is_driver_release_check.dart';
import 'package:is_logbook_format/is_logbook_format.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';
import 'package:test/test.dart';

void main() {
  final proposal = ObjectId.of(Uint8List.fromList('proposal'.codeUnits));
  final pool = DriverPoolName.parse('web-request')!;
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  test('the new kinds parse as kinds a sender may write', () {
    for (final k in [
      Kind.airlockDecisionOnAction,
      Kind.take,
      Kind.outcomeOfProposedAction,
      Kind.driverReleaseExpected,
      Kind.dispatchThroughLogbookStarted,
    ]) {
      expect(Kind.parse(k.name), k);
    }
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

  group('DriverPoolName', () {
    test('refuses spaces, empty names and other characters', () {
      for (final bad in ['', 'a b', 'a/b', 'pööl']) {
        expect(DriverPoolName.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('DecisionBody', () {
    final until = DateTime.utc(2026, 12, 5, 2, 30, 0, 123);

    test('an Allow is parent, pool, valid-until, then the rest', () {
      final body = DecisionBody(
        proposal,
        AllowHead(pool, until),
        bytes('human line\n{"json":1}'),
      ).encode();
      expect(
        utf8.decode(body),
        '${proposal.hex}\npool web-request\n'
        'valid-until ${until.millisecondsSinceEpoch}\n'
        'human line\n{"json":1}',
      );
      final read = DecisionBody.parse(body)!;
      expect(read.proposal, proposal);
      final head = read.head as AllowHead; // cast-ok: asserting the case read
      expect(head.pool, pool);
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

    test('a broken pool head is refused, never read as a deny', () {
      for (final head in [
        'pool web-request\n',
        'pool web-request\nvalid-until soon\n',
        'pool web-request\nvalid-until 01\n',
        'pool web-request\nvalid-until -5\n',
        'pool a b\nvalid-until 5\n',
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
      final head = AllowHead(pool, local);
      expect(head.validUntil.isUtc, isTrue);
      expect(head.validUntil.millisecondsSinceEpoch, 1000);
    });
  });

  group('TakeNonce', () {
    test('is sixteen bytes, read back from its hex', () {
      final n = TakeNonce.generate(Random(1));
      expect(n.bytes.length, TakeNonce.length);
      expect(TakeNonce.parse(n.hex), n);
    });

    test('refuses hex of the wrong length or case', () {
      for (final bad in ['', 'ab', 'A' * 32, 'g' * 32, '0' * 34]) {
        expect(TakeNonce.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('DriverReleaseExpectedBody', () {
    final id = '${'a' * 40}-${'b' * 12}';
    final release = DriverRelease.parseExpected(id)!;

    test('is exactly the pool and release lines, read back', () {
      final body = DriverReleaseExpectedBody(pool, release).encode();
      expect(utf8.decode(body), 'pool web-request\nrelease $id\n');
      final read = DriverReleaseExpectedBody.parse(body)!;
      expect(read.pool, pool);
      expect(read.release.matches(release), isTrue);
    });

    test('never writes a unit, even for a release read from a cgroup', () {
      final observed = DriverRelease.parse(
        '0::/system.slice/system-release_${'a' * 40}_${'b' * 12}.slice/'
        'intersyntactic-web-request-driver.service',
      )!;
      final body = DriverReleaseExpectedBody(pool, observed).encode();
      expect(utf8.decode(body), 'pool web-request\nrelease $id\n');
    });

    test('refuses extra lines, a bad release and a bad pool', () {
      for (final bad in [
        'pool web-request\nrelease $id\nmore\n',
        'pool web-request\nrelease ${'a' * 40}\n',
        'pool a b\nrelease $id\n',
        'release $id\npool web-request\n',
      ]) {
        expect(
          DriverReleaseExpectedBody.parse(bytes(bad)),
          isNull,
          reason: bad,
        );
      }
    });
  });

  group('TakeBody', () {
    final nonce = TakeNonce.generate(Random(2));
    final user = UserId.parse(1001)!;

    test('is exactly the user and nonce lines, read back', () {
      final body = TakeBody(user, nonce).encode();
      expect(utf8.decode(body), 'user 1001\nnonce ${nonce.hex}\n');
      final read = TakeBody.parse(body)!;
      expect(read.user.number, 1001);
      expect(read.nonce, nonce);
    });

    test('refuses extra lines, a refused uid and a missing newline', () {
      for (final bad in [
        'user 1001\nnonce ${nonce.hex}\nmore\n',
        'user 65534\nnonce ${nonce.hex}\n',
        'user 01001\nnonce ${nonce.hex}\n',
        'user 1001\nnonce ${nonce.hex}',
        'nonce ${nonce.hex}\nuser 1001\n',
      ]) {
        expect(TakeBody.parse(bytes(bad)), isNull, reason: bad);
      }
    });
  });
}
