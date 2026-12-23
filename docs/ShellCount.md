# Shell `count` command

Plan for routing `db.<collection>.count(query, options)`, `cursor.count(applySkipLimit)`,
and `cursor.size()` to the MongoDB `count` command instead of `countDocuments`.

## Problem

`db.c.count({})` and `db.c.find({}).count()` previously called `host.countDocuments(...)`.
`countDocuments` runs an aggregation pipeline (`$match` followed by `$group: { _id: 1, n: { $sum: 1 } }`),
which scans every document in the collection even when the filter is empty. On large collections
this exceeded the default shell timeout (15 s, sent as `maxTimeMS: 15500`) or the bridge cap
(`NativeMongoTransport::kMaxOpTimeMs = 50000`) and failed with `MaxTimeMSExpired` or responded slowly.

## Decision

- `db.c.count(query, options)`, `cursor.count(applySkipLimit)`, and `cursor.size()` send the
  MongoDB `count` command (`{ count: <coll>, query: <filter>, ... }`), matching legacy `mongo`
  and `mongosh`. For an empty filter the server answers from collection metadata in O(1).
- `db.c.countDocuments(query, options)` keeps its exact `$match + $group` aggregation behavior.
- `db.c.explain().count(q)` already sends `{ explain: { count: <coll>, query: <q> } }` and is unchanged.

## Steps

1. **C++ (`ShellHost.h`, `ShellHost.cpp`)**: add `Q_INVOKABLE double count(db, collection, filter, options)`
   building the `count` command with `query`, positive `skip`/`limit`, `hint`, `collation`, and bounded
   `maxTimeMS`. Share a `replyCount()` helper with `estimatedDocumentCount`'s transport path.
2. **JS (`src/ragoshell/core/engine/js/02-cursors-collection.js`)**: route collection `count()` and
   `QueryCursor.count()` to `host.count(...)`. Forward `hint`, `maxTimeMS`, and `collation` from
   `QueryCursor` as well as `skip`/`limit` when `applySkipLimit` is truthy.
3. **Tests (`src/ragoshell/core/engine/ShellHost_test.cpp`)**: verify with a recording demo transport
   that `count()` and `cursor.count()` emit the `count` command (with options forwarded correctly)
   while `countDocuments()` emits `aggregate`; verify non-finite `skip`/`limit` handling; extend the
   live `aggregate_count_distinct_and_listings` test.
4. **Docs (`docs/Shell.md`)**: note that `count` goes through `runCommand` (primary on direct
   connections) and explain metadata-count accuracy vs `countDocuments`.

## Edge cases and threats

- **Metadata accuracy**: An empty-filter `count` reads collection metadata. It can be inaccurate after
  an unclean shutdown or count orphan documents on sharded clusters. Use `countDocuments` when an
  exact count is required.
- **Transactions**: The `count` command is not allowed inside multi-document transactions. The shell
  does not support sessions or transactions today.
- **Read preference**: On a direct driver connection `ShellHost::count` uses
  `database::run_command`, which is libmongoc's generic command path and targets the primary instead
  of the URI's read preference (unlike `countDocuments`).
- **Timeouts and caps**: Default `maxTimeMS` (`defaultMaxTime()`) is attached when the caller omits
  it, and clamped to `[0, INT32_MAX]` (omitted when `<= 0`). Over the bridge,
  `NativeMongoTransport::kMaxOpTimeMs` (50000 ms) still caps every command.
- **Non-finite / negative options**: `NaN`, `Infinity`, and non-positive `skip`/`limit` are ignored,
  matching `countDocuments`.
- **Error redaction**: All exceptions still pass through `ShellHost::throwError`, which redacts URI
  user info.
- **Large counts**: Return values are JavaScript numbers (`double`), so counts above `2^53` lose
  integer precision, matching the existing `countDocuments` and `estimatedDocumentCount` APIs.
