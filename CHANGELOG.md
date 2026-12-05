# Changelog

## 0.2.1

- Kinds the logbook rules on when the airlock dispatches through it:
  `Kind.airlockDecisionOnAction`, `take`, `outcomeOfProposedAction`,
  `driverReleaseExpected` and `dispatchThroughLogbookStarted`.
- `AttachedBody`: an attaching entry's parent line and the rest.
- `DecisionBody`: a decision's parent, its `DecisionHead` (`AllowHead`
  with a `DriverPoolName` and `validUntil` in UTC milliseconds, or
  `DenyHead`, which writes no lines), and the airlock's lines after it.
- `TakeBody`: the taker's `UserId` and a `TakeNonce`.
- `DriverReleaseExpectedBody`: a pool and the release its drivers must
  run, as infra's `<sha>-<digest>` id.
- Depends on is_unix_socket_user_check for `UserId` and
  is_driver_release_check for `DriverRelease`.

## 0.2.0

- Breaking: no longer re-exports is_content_id. A program that names
  `ObjectId`, `FileSetId` or `Sha256Name` depends on is_content_id and
  imports it itself.

## 0.1.0

- `LogbookEntry`, `EntryHash` and `Kind`, moved out of is_logbook 0.3.0
  unchanged, so a program that talks to the logbook's service can depend
  on the format without depending on the writer.
- `Kind.read`: a kind an entry is recorded with, `started` included. It
  replaces `name == Kind.started.name ? Kind.started : Kind.parse(name)`,
  which the service and the client each wrote out.
