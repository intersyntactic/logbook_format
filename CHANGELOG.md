# Changelog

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
