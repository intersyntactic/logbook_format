/// The kind of an entry, the first line of its bytes: a name of letters,
/// digits, `.`, `_` and `-`. Never `-`, which reads as "no previous entry".
/// A sender never writes [started], which only the service writes.
final class Kind {
  Kind._(this.name);

  final String name;

  /// The kind of the entry the service adds on every start.
  static final started = Kind._('started');

  /// The kind that roots a trajectory's chain and names the one user who
  /// may extend it.
  static final usersAssignedToTrajectory = Kind._(
    'users-assigned-to-trajectory',
  );

  /// The kind that closes every chain of a mission.
  static final missionEnded = Kind._('mission-ended');

  /// The kind that closes every chain of one trajectory.
  static final trajectoryClosed = Kind._('trajectory-closed');

  /// The airlock's decision on one proposed action, attached to the
  /// proposal; its body is a `DecisionBody`.
  static final airlockDecisionOnAction = Kind._('airlock-decision-on-action');

  /// A driver claiming an `Allow` decision, extending its chain; its body
  /// is a `TakeBody`.
  static final take = Kind._('take');

  /// What happened to a proposed action, extending its decision's chain.
  /// Only the chain's owner may write one.
  static final outcomeOfProposedAction = Kind._('outcome-of-proposed-action');

  /// The release a driver pool is expected to run.
  static final driverReleaseExpected = Kind._('driver-release-expected');

  /// The airlock's marker after which decisions are dispatched through the
  /// logbook; chains begun before it keep the rules they began under.
  static final dispatchThroughLogbookStarted = Kind._(
    'dispatch-through-logbook-started',
  );

  /// A run of a driver pool's unit started serving; its body is a
  /// `DriverPoolHeadedBody`. Only a user the sender table's `driver:` line
  /// gives that pool may write one.
  static final driverPoolServing = Kind._('driver-pool-serving');

  /// A run of a driver pool's unit stopped; its body is a
  /// `DriverPoolHeadedBody`, written by the same users as
  /// [driverPoolServing].
  static final driverPoolStopped = Kind._('driver-pool-stopped');

  static final _name = RegExp(r'^[A-Za-z0-9._-]+$');

  /// [s] as a kind a sender may write; null unless it is one. Never
  /// [started].
  static Kind? parse(String s) =>
      s != '-' && s != started.name && _name.hasMatch(s) ? Kind._(s) : null;

  /// [s] as the kind of an entry the logbook holds: any kind [parse] takes,
  /// and [started]. Null unless it is one.
  static Kind? read(String s) => s == started.name ? started : parse(s);

  @override
  bool operator ==(Object other) => other is Kind && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}
