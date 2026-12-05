import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_release_check/is_driver_release_check.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';

import 'attached_body.dart';

/// The name of a pool of drivers, as the sender table's `driver:` line and
/// an `Allow` decision's `pool` line write it: letters, digits, `.`, `_`
/// and `-`.
final class DriverPoolName {
  DriverPoolName._(this.name);

  final String name;

  static final _name = RegExp(r'^[A-Za-z0-9._-]+$');

  /// [s] as a pool name; null unless it is one.
  static DriverPoolName? parse(String s) =>
      _name.hasMatch(s) ? DriverPoolName._(s) : null;

  @override
  bool operator ==(Object other) =>
      other is DriverPoolName && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

/// The lines of a decision the logbook reads, after its parent line. An
/// `Allow` names the pool that may take it and the instant it stops being
/// takeable; a deny writes neither line.
sealed class DecisionHead {
  const DecisionHead();
}

/// An `Allow`'s head: `pool <name>` and `valid-until <milliseconds>`.
final class AllowHead extends DecisionHead {
  AllowHead._(this.pool, this.validUntil);

  /// [validUntil] as UTC, to the millisecond.
  factory AllowHead(DriverPoolName pool, DateTime validUntil) => AllowHead._(
    pool,
    DateTime.fromMillisecondsSinceEpoch(
      validUntil.millisecondsSinceEpoch,
      isUtc: true,
    ),
  );

  final DriverPoolName pool;

  /// The last instant a take is accepted, by the logbook's clock.
  final DateTime validUntil;
}

/// A deny's head, which has no lines.
final class DenyHead extends DecisionHead {
  const DenyHead._();

  static const deny = DenyHead._();
}

/// The body of an [Kind.airlockDecisionOnAction] entry: the proposal it
/// attaches to, its [DecisionHead], and the airlock's own lines after it.
final class DecisionBody {
  const DecisionBody(this.proposal, this.head, this.rest);

  final ObjectId proposal;
  final DecisionHead head;

  /// The airlock's lines after the head, which the logbook never reads.
  final Uint8List rest;

  static const _pool = 'pool ';
  static const _validUntil = 'valid-until ';

  /// [body] read back; null when it has no parent line, or starts a `pool`
  /// line that is not a whole [AllowHead].
  static DecisionBody? parse(Uint8List body) {
    final attached = AttachedBody.parse(body);
    if (attached == null) return null;
    final rest = attached.rest;
    final (poolLine, afterPool) = _line(rest);
    if (poolLine == null || !poolLine.startsWith(_pool)) {
      return DecisionBody(attached.parent, DenyHead.deny, rest);
    }
    final (untilLine, afterUntil) = _line(afterPool);
    if (untilLine == null || !untilLine.startsWith(_validUntil)) return null;
    return switch ((
      DriverPoolName.parse(poolLine.substring(_pool.length)),
      _natural(untilLine.substring(_validUntil.length)),
    )) {
      (final pool?, final ms?) => DecisionBody(
        attached.parent,
        AllowHead(pool, DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)),
        afterUntil,
      ),
      _ => null,
    };
  }

  Uint8List encode() => AttachedBody(
    proposal,
    Uint8List.fromList([
      ...ascii.encode(switch (head) {
        AllowHead(:final pool, :final validUntil) =>
          '$_pool$pool\n'
              '$_validUntil${validUntil.millisecondsSinceEpoch}\n',
        DenyHead() => '',
      }),
      ...rest,
    ]),
  ).encode();
}

/// Sixteen random bytes a driver's process mints once at start and names
/// in each take, so the logbook tells one process's takes from another's.
final class TakeNonce {
  TakeNonce._(this.bytes);

  static const length = 16;

  final Uint8List bytes;

  /// A fresh nonce from [random].
  factory TakeNonce.generate([Random? random]) {
    final r = random ?? Random.secure();
    return TakeNonce._(
      Uint8List.fromList(List.generate(length, (_) => r.nextInt(256))),
    );
  }

  /// [s] as a nonce: [length] bytes in lowercase hex. Null otherwise.
  static TakeNonce? parse(String s) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(s)) return null;
    return TakeNonce._(
      Uint8List.fromList([
        for (var i = 0; i < s.length; i += 2)
          int.parse(s.substring(i, i + 2), radix: 16),
      ]),
    );
  }

  String get hex =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  @override
  bool operator ==(Object other) => other is TakeNonce && other.hex == hex;

  @override
  int get hashCode => hex.hashCode;

  @override
  String toString() => hex;
}

/// The body of a [Kind.take] entry: `user <uid>` and `nonce <hex>`, and
/// nothing else.
final class TakeBody {
  const TakeBody(this.user, this.nonce);

  /// The uid of the user taking, which the logbook checks against the
  /// writer's own.
  final UserId user;
  final TakeNonce nonce;

  static const _user = 'user ';
  static const _nonce = 'nonce ';

  /// [body] read back; null unless it is exactly the two lines.
  static TakeBody? parse(Uint8List body) {
    final (userLine, afterUser) = _line(body);
    final (nonceLine, afterNonce) = _line(afterUser);
    if (userLine == null ||
        nonceLine == null ||
        afterNonce.isNotEmpty ||
        !userLine.startsWith(_user) ||
        !nonceLine.startsWith(_nonce)) {
      return null;
    }
    final uid = _natural(userLine.substring(_user.length));
    return switch ((
      uid == null ? null : UserId.parse(uid),
      TakeNonce.parse(nonceLine.substring(_nonce.length)),
    )) {
      (final user?, final nonce?) => TakeBody(user, nonce),
      _ => null,
    };
  }

  Uint8List encode() =>
      ascii.encode('$_user${user.number}\n$_nonce${nonce.hex}\n');
}

/// The body of a [Kind.driverReleaseExpected] entry: `pool <name>` and
/// `release <sha>-<digest>`, infra's release id, and nothing else.
final class DriverReleaseExpectedBody {
  const DriverReleaseExpectedBody(this.pool, this.release);

  final DriverPoolName pool;

  /// The release the pool's drivers must run; its unit is never written.
  final DriverRelease release;

  static const _pool = 'pool ';
  static const _release = 'release ';

  /// [body] read back; null unless it is exactly the two lines.
  static DriverReleaseExpectedBody? parse(Uint8List body) {
    final (poolLine, afterPool) = _line(body);
    final (releaseLine, afterRelease) = _line(afterPool);
    if (poolLine == null ||
        releaseLine == null ||
        afterRelease.isNotEmpty ||
        !poolLine.startsWith(_pool) ||
        !releaseLine.startsWith(_release)) {
      return null;
    }
    return switch ((
      DriverPoolName.parse(poolLine.substring(_pool.length)),
      DriverRelease.parseExpected(releaseLine.substring(_release.length)),
    )) {
      (final pool?, final release?) => DriverReleaseExpectedBody(pool, release),
      _ => null,
    };
  }

  /// Writes the release as `sha-digest` itself, since
  /// [DriverRelease.toString] puts a unit in front when it has one.
  Uint8List encode() =>
      ascii.encode('$_pool$pool\n$_release${release.sha}-${release.digest}\n');
}

/// The first line of [bytes] without its newline, and what follows it; a
/// null line when [bytes] has no newline or the line is not ASCII.
(String?, Uint8List) _line(Uint8List bytes) {
  final nl = bytes.indexOf(0x0a);
  if (nl < 0) return (null, bytes);
  final line = Uint8List.sublistView(bytes, 0, nl);
  if (line.any((b) => b > 0x7f)) return (null, bytes);
  return (ascii.decode(line), Uint8List.sublistView(bytes, nl + 1));
}

/// [s] as a non-negative integer written one way only: digits, no sign, no
/// leading zero, at most 16 of them so it fits a Dart int. Null otherwise.
int? _natural(String s) =>
    RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(s) ? int.parse(s) : null;
