import 'dart:convert';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart';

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

/// The body of a [Kind.driverPoolServing] or [Kind.driverPoolStopped]
/// entry: `pool <name>`, the pool the entry speaks for, then the airlock
/// API's lines, which the logbook never reads. For a suit's pool it is the
/// pool derived from the suit, so the logbook checks the sender against the
/// sender table without knowing suits.
final class DriverPoolHeadedBody {
  const DriverPoolHeadedBody(this.pool, this.rest);

  final DriverPoolName pool;
  final Uint8List rest;

  static const _pool = 'pool ';

  /// [body] read back; null unless its first line is a whole `pool <name>`.
  static DriverPoolHeadedBody? parse(Uint8List body) {
    final (poolLine, rest) = _line(body);
    if (poolLine == null || !poolLine.startsWith(_pool)) return null;
    return switch (DriverPoolName.parse(poolLine.substring(_pool.length))) {
      final pool? => DriverPoolHeadedBody(pool, rest),
      null => null,
    };
  }

  Uint8List encode() =>
      Uint8List.fromList([...ascii.encode('$_pool$pool\n'), ...rest]);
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
