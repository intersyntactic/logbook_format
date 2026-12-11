import 'dart:convert';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart';

import 'attached_body.dart';

/// The name of a driver, as the sender table's `driver:` line and an
/// `Allow` decision's `driver` line write it: letters, digits, `.`, `_`
/// and `-`.
final class DriverName {
  DriverName._(this.name);

  final String name;

  static final _name = RegExp(r'^[A-Za-z0-9._-]+$');

  /// [s] as a driver name; null unless it is one.
  static DriverName? parse(String s) =>
      _name.hasMatch(s) ? DriverName._(s) : null;

  @override
  bool operator ==(Object other) => other is DriverName && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

/// The lines of a decision the logbook reads, after its parent line. An
/// `Allow` names the driver that may take it, the instant it stops being
/// takeable and the entries the driver may get; a deny writes no lines.
sealed class DecisionHead {
  const DecisionHead();
}

/// An `Allow`'s head: `driver <name>`, `valid-until <milliseconds>`, then a
/// `reads <id>` line for each entry the driver may get, in order.
final class AllowHead extends DecisionHead {
  AllowHead._(this.driver, this.validUntil, this.reads);

  /// [validUntil] as UTC, to the millisecond. Throws [ArgumentError] when
  /// [reads] names an id twice, which [DecisionBody.parse] refuses.
  factory AllowHead(
    DriverName driver,
    DateTime validUntil, {
    required List<ObjectId> reads,
  }) {
    if (reads.toSet().length != reads.length) {
      throw ArgumentError.value(reads, 'reads', 'names an id twice');
    }
    return AllowHead._(
      driver,
      DateTime.fromMillisecondsSinceEpoch(
        validUntil.millisecondsSinceEpoch,
        isUtc: true,
      ),
      List.unmodifiable(reads),
    );
  }

  final DriverName driver;

  /// The last instant a take is accepted, by the logbook's clock.
  final DateTime validUntil;

  /// The entries the driver may `get` under this Allow, possibly none, each
  /// once, in the order written.
  final List<ObjectId> reads;
}

/// A deny's head, which has no lines.
final class DenyHead extends DecisionHead {
  const DenyHead._();

  static const deny = DenyHead._();
}

/// The body of an [Kind.airlockDecisionOnAction] entry: the proposal it
/// attaches to, its [DecisionHead], and the airlock's own lines after it.
final class DecisionBody {
  const DecisionBody._(this.proposal, this.head, this.rest);

  /// Throws [ArgumentError] when [rest] starts with a line that would be
  /// read back as part of the head: `driver ` after a deny, `reads ` after
  /// an Allow.
  factory DecisionBody(ObjectId proposal, DecisionHead head, Uint8List rest) {
    final next = switch (head) {
      AllowHead() => _reads,
      DenyHead() => _driver,
    };
    if (_startsWith(rest, next)) {
      throw ArgumentError.value(
        'starts "$next"',
        'rest',
        'would be read back as part of the head',
      );
    }
    return DecisionBody._(proposal, head, rest);
  }

  final ObjectId proposal;
  final DecisionHead head;

  /// The airlock's lines after the head, which the logbook never reads.
  final Uint8List rest;

  static const _driver = 'driver ';
  static const _validUntil = 'valid-until ';
  static const _reads = 'reads ';

  /// [body] read back; null when it has no parent line, when a line where
  /// the head goes starts `driver ` or `reads ` but is not a whole head
  /// line, or when it names a `reads` id twice.
  static DecisionBody? parse(Uint8List body) {
    final attached = AttachedBody.parse(body);
    if (attached == null) return null;
    final rest = attached.rest;
    if (!_startsWith(rest, _driver)) {
      return DecisionBody._(attached.parent, DenyHead.deny, rest);
    }
    final (driverLine, afterDriver) = _line(rest);
    final (untilLine, afterUntil) = _line(afterDriver);
    if (driverLine == null ||
        untilLine == null ||
        !untilLine.startsWith(_validUntil)) {
      return null;
    }
    final driver = DriverName.parse(driverLine.substring(_driver.length));
    final ms = _natural(untilLine.substring(_validUntil.length));
    if (driver == null || ms == null) return null;
    final reads = <ObjectId>[];
    var after = afterUntil;
    while (_startsWith(after, _reads)) {
      final (readsLine, next) = _line(after);
      final id = readsLine == null
          ? null
          : ObjectId.parse(readsLine.substring(_reads.length));
      if (id == null || reads.contains(id)) return null;
      reads.add(id);
      after = next;
    }
    return DecisionBody._(
      attached.parent,
      AllowHead._(
        driver,
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        List.unmodifiable(reads),
      ),
      after,
    );
  }

  Uint8List encode() => AttachedBody(
    proposal,
    Uint8List.fromList([
      ...ascii.encode(switch (head) {
        AllowHead(:final driver, :final validUntil, :final reads) => [
          '$_driver$driver\n',
          '$_validUntil${validUntil.millisecondsSinceEpoch}\n',
          for (final id in reads) '$_reads${id.hex}\n',
        ].join(),
        DenyHead() => '',
      }),
      ...rest,
    ]),
  ).encode();
}

/// The body of a [Kind.driverProcessServing] or [Kind.driverProcessStopped]
/// entry: `driver <name>`, the driver the entry speaks for, then the
/// airlock API's lines, which the logbook never reads. For a suit's driver
/// it is the driver derived from the suit, so the logbook checks the
/// sender against the sender table without knowing suits.
final class DriverHeadedBody {
  const DriverHeadedBody(this.driver, this.rest);

  final DriverName driver;
  final Uint8List rest;

  static const _driver = 'driver ';

  /// [body] read back; null unless its first line is a whole
  /// `driver <name>`.
  static DriverHeadedBody? parse(Uint8List body) {
    final (driverLine, rest) = _line(body);
    if (driverLine == null || !driverLine.startsWith(_driver)) return null;
    return switch (DriverName.parse(driverLine.substring(_driver.length))) {
      final driver? => DriverHeadedBody(driver, rest),
      null => null,
    };
  }

  Uint8List encode() =>
      Uint8List.fromList([...ascii.encode('$_driver$driver\n'), ...rest]);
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

/// Whether [bytes] starts with the ASCII [prefix].
bool _startsWith(Uint8List bytes, String prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix.codeUnitAt(i)) return false;
  }
  return true;
}
