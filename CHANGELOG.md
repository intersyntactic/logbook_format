# Changelog

## 0.2.2

- `WriteAnswer`: the one line the logbook's write socket answers with, so
  the service writes it and a client reads it from the same code. It is
  `EntryAdded`, `WriteFailure`, or a sealed `WriteRefusal` with one case
  per reason: `RefusedWithoutDetail` for the fifteen whose line is only
  the reason (`RefusalWithoutDetail`), and a class for each that carries
  an id, a kind and user, or a user name. `toLine` writes it, and
  `WriteAnswer.parse` reads it back, null for any other line.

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
