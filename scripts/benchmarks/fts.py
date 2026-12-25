"""Paired SQLite-only benchmark. No path input and no application database access.

Run from any directory with python3 scripts/benchmarks/fts.py.
The simulator mirrors DatabaseManager's external-content FTS5 table, the three
GRDB synchronization triggers and PromptRepository's count / pin writes.
The SQL timings include a durable file-backed transaction, not Swift or WebKit.
"""

import datetime as dt
import hashlib
import json
import math
import platform
import sqlite3
import statistics
import tempfile
import time
from contextlib import closing
from pathlib import Path

OUTPUT = Path(__file__).resolve().parents[2] / "build/verification/product12/bench/fts.json"
SIZES = (100, 1_000)
KINDS = ("copy", "pin", "content")
REPEATS, WARMUP, TRANSACTIONS = 6, 8, 80

# DatabaseManager.swift v1 and v2. SQLite's hidden rowid is the FTS key.
SCHEMA = """
CREATE TABLE folders (id TEXT PRIMARY KEY);
CREATE TABLE prompts (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, content TEXT NOT NULL,
    folderId TEXT REFERENCES folders(id) ON DELETE SET NULL,
    tagsJSON TEXT NOT NULL DEFAULT '[]', useCount INTEGER NOT NULL DEFAULT 0,
    lastUsedAt DATETIME, isFavorite BOOLEAN NOT NULL DEFAULT 0,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, pinOrder INTEGER
);
CREATE VIRTUAL TABLE "prompt_fts" USING fts5(
    name, content, tagsJSON, tokenize='''porter''', content='prompts'
);
"""
# Vendor/GRDB/GRDB/FTS/FTS5.swift, external-content synchronization.
INSERT = """INSERT INTO "prompt_fts"("rowid", "name", "content", "tagsJSON")
VALUES (new."rowid", new."name", new."content", new."tagsJSON");"""
DELETE = """INSERT INTO "prompt_fts"("prompt_fts", "rowid", "name", "content", "tagsJSON")
VALUES('delete', old."rowid", old."name", old."content", old."tagsJSON");"""
GUARD = """WHEN old.rowid IS NOT new.rowid OR old.name IS NOT new.name
OR old.content IS NOT new.content OR old.tagsJSON IS NOT new.tagsJSON"""
WRITE = """UPDATE prompts SET name=?, content=?, folderId=?, tagsJSON=?, useCount=?,
lastUsedAt=?, isFavorite=?, createdAt=?, updatedAt=?, pinOrder=? WHERE id=?"""
FIELDS = "name, content, folderId, tagsJSON, useCount, lastUsedAt, isFavorite, createdAt, updatedAt, pinOrder"
STAMP = "2026-01-01 00:00:00.000"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def update_sql(guarded, probe=False):
    # Only instrument an independent untimed replay. The callback runs after
    # both FTS commands have executed successfully.
    mark = "SELECT index_updated();" if probe else ""
    return f'''CREATE TRIGGER "__prompt_fts_au" AFTER UPDATE ON "prompts"
    {GUARD if guarded else ""} BEGIN {DELETE} {INSERT} {mark} END'''


def install(db, guarded=True, probe=False):
    db.execute("SAVEPOINT change_trigger")
    try:
        db.execute('DROP TRIGGER "__prompt_fts_au"')
        db.execute(update_sql(guarded, probe))
        db.execute("RELEASE change_trigger")
    except BaseException:
        db.execute("ROLLBACK TO change_trigger")
        db.execute("RELEASE change_trigger")
        raise


def make_row(i):
    paragraph = f"检查假设与边界。Compare controls, evidence and costs for run {i}. 写清结论与下一步。\n"
    body = f"条目 {i} beforetoken{i} " + paragraph * (1, 2, 5, 12, 32)[i % 5]
    return str(i), f"研究计划 snippet{i}", body, f'["tag{i}", "验证"]', STAMP, STAMP


def seed(db, count):
    db.executescript(SCHEMA)
    db.execute(f'CREATE TRIGGER "__prompt_fts_ai" AFTER INSERT ON "prompts" BEGIN {INSERT} END')
    db.execute(f'CREATE TRIGGER "__prompt_fts_ad" AFTER DELETE ON "prompts" BEGIN {DELETE} END')
    db.execute(update_sql(False))
    db.execute("BEGIN IMMEDIATE")
    db.executemany(
        "INSERT INTO prompts(id,name,content,tagsJSON,createdAt,updatedAt) VALUES(?,?,?,?,?,?)",
        map(make_row, range(count)),
    )
    db.commit()


def write(db, kind, key, step):
    # Time one user operation per transaction. The pin path deliberately
    # rebinds ALL columns, including unchanged FTS columns, as GRDB update does.
    stamp = f"2026-01-02 00:00:00.{step:03}"
    db.execute("BEGIN IMMEDIATE")
    if kind == "copy":
        db.execute(
            "UPDATE prompts SET useCount=useCount+1,lastUsedAt=?,updatedAt=? WHERE id=?",
            (stamp, stamp, key),
        )
    else:
        row = list(db.execute(f"SELECT {FIELDS} FROM prompts WHERE id=?", (key,)).fetchone())
        row[8] = stamp
        if kind == "pin":
            row[6] = int(not row[6])
            row[9] = db.execute(
                "SELECT COALESCE(MAX(pinOrder), -1)+1 FROM prompts WHERE isFavorite=1"
            ).fetchone()[0] if row[6] else None
        else:
            row[1] += f" edited{step}"
        db.execute(WRITE, [*row, key])
    db.commit()


def check(db):
    db.execute("INSERT INTO prompt_fts(prompt_fts, rank) VALUES('integrity-check', 1)")
    require(db.execute("PRAGMA integrity_check").fetchall() == [("ok",)], "SQLite integrity failure")
    require(not db.execute("PRAGMA foreign_key_check").fetchall(), "foreign key failure")


def digest(db):
    check(db)
    result = hashlib.sha256()
    # Compare all records, the complete vocabulary and exact match sets for
    # representative Chinese, English, title, tag, edit and missing queries.
    db.execute("CREATE VIRTUAL TABLE temp.vocab USING fts5vocab('main','prompt_fts','row')")
    for query in ["SELECT rowid,* FROM prompts ORDER BY rowid", "SELECT * FROM vocab ORDER BY term"]:
        for row in db.execute(query):
            result.update(repr(row).encode())
    for term in ("研究计划", "验证", "controls", "tag0", "beforetoken13", "edited78", "absent"):
        rows = db.execute("SELECT rowid FROM prompt_fts WHERE prompt_fts MATCH ? ORDER BY rowid", (term,))
        result.update(repr(rows.fetchall()).encode())
    return result.hexdigest()


def workload(source, path, count, kind, guarded, repeat, probe=False):
    with closing(sqlite3.connect(path, isolation_level=None)) as db:
        source.backup(db)
        db.execute("PRAGMA foreign_keys=ON")
        if not probe:
            require(db.execute("PRAGMA journal_mode=DELETE").fetchone()[0] == "delete", "journal")
            db.execute("PRAGMA synchronous=FULL")
        fired = []
        if probe:
            db.create_function("index_updated", 0, lambda: fired.append(True))
        # Give both variants the identical DDL setup, excluded from timing.
        install(db, guarded, probe)
        timings = []
        for step in range(WARMUP + TRANSACTIONS):
            # Every fourth operation revisits the last row (pin + unpin).
            index = step - 1 if step % 4 == 3 else step
            key = str((index * 37 + repeat * 13) % count)
            if step == WARMUP:
                start = db.total_changes
                fired.clear()
            t0 = time.perf_counter_ns()
            write(db, kind, key, step)
            elapsed = time.perf_counter_ns() - t0
            if step >= WARMUP:
                timings.append(elapsed / 1000)
        # Each transaction updates exactly one prompt. All other SQLite row
        # changes come from FTS (including internal bookkeeping and merges).
        extra = db.total_changes - start - TRANSACTIONS
        should_index = not guarded or kind == "content"
        require(extra > 0 if should_index else extra == 0, "unexpected FTS write count")
        if probe:
            require(len(fired) == (TRANSACTIONS if should_index else 0), "unexpected trigger firings")
        return timings, extra, len(fired), digest(db)


def verify_recovery(source):
    with closing(sqlite3.connect(":memory:", isolation_level=None)) as db:
        source.backup(db)
        trigger = "SELECT sql FROM sqlite_master WHERE name='__prompt_fts_au'"
        before = db.execute(trigger).fetchone()
        db.set_authorizer(lambda op, *_: sqlite3.SQLITE_DENY if op == sqlite3.SQLITE_CREATE_TRIGGER
                          else sqlite3.SQLITE_OK)
        try:
            install(db)
            raise AssertionError("creation failure was not injected")
        except sqlite3.DatabaseError as error:
            require(error.sqlite_errorcode == sqlite3.SQLITE_AUTH, "unexpected install error")
        finally:
            db.set_authorizer(None)
        require(before == db.execute(trigger).fetchone(), "failed install lost original trigger")
        install(db)
        db.execute("BEGIN")
        db.execute("UPDATE prompts SET content='shouldrollback' WHERE id='0'")
        db.rollback()

        def hits(term):
            return db.execute(
                "SELECT rowid FROM prompt_fts WHERE prompt_fts MATCH ?", (term,)
            ).fetchall()

        require(hits("beforetoken0") == [(1,)] and not hits("shouldrollback"), "write rollback")
        db.execute("UPDATE prompts SET rowid=10001 WHERE id='0'")
        require(hits("beforetoken0") == [(10001,)], "rowid changed")
        db.execute("UPDATE prompts SET name='newtitle', tagsJSON='[\"newtag\"]' WHERE id='0'")
        require(hits("newtitle") == hits("newtag") == [(10001,)], "title and tag update")
        require(not hits("snippet0") and not hits("tag0"), "obsolete title or tag")
        db.execute("DELETE FROM prompts WHERE id='0'")
        require(not hits("newtitle"), "deletion")
        db.execute("INSERT INTO prompts(id,name,content) VALUES ('0','recreated','afterinsert')")
        require(len(hits("afterinsert")) == 1, "reinsertion")
        check(db)
    return ["denied_trigger_creation_rollback", "content_rollback", "rowid", "title", "tags",
            "delete", "reinsert", "external_content_integrity"]


def stats(times):
    return {
        "median_us": round(statistics.median(times), 3),
        "p95_us": round(sorted(times)[math.ceil(len(times) * 0.95) - 1], 3),
        "mean_us": round(statistics.mean(times), 3),
    }


def compare(source, directory, count, kind):
    samples = {name: [] for name in ("baseline", "conditional")}
    rounds = []
    for repeat in range(REPEATS):
        order = [False, True] if repeat % 2 == 0 else [True, False]
        pair = {"order": [], "equivalent": False}
        digests = []
        for guarded in order:
            name = "conditional" if guarded else "baseline"
            path = directory / f"{count}-{kind}-{repeat}-{name}.sqlite"
            times, mutations, _, checksum = workload(source, path, count, kind, guarded, repeat)
            digests.append(checksum)
            samples[name].extend(times)
            pair["order"].append(name)
            pair[name] = {**stats(times), "fts_auxiliary_changes": mutations}
        require(len(set(digests)) == 1, "data, vocabulary or search results differ")
        pair["equivalent"] = True
        pair["result_sha256"] = digests[0]
        rounds.append(pair)
    summary = {}
    for name, times in samples.items():
        _, _, fired, checksum = workload(source, ":memory:", count, kind, name == "conditional", 0, True)
        require(checksum == rounds[0]["result_sha256"], "untimed replay diverged")
        summary[name] = {
            **stats(times),
            "fts_auxiliary_changes_per_tx": sum(p[name]["fts_auxiliary_changes"] for p in rounds) / len(times),
            "fts_reindex_pairs_per_tx": fired / TRANSACTIONS,
        }
    old, new = summary["baseline"], summary["conditional"]
    summary["median_change_pct"] = round(100 * (new["median_us"] / old["median_us"] - 1), 2)
    summary["faster_rounds"] = sum(r["conditional"]["median_us"] < r["baseline"]["median_us"] for r in rounds)
    return {"rows": count, "workload": kind, **summary, "pairs": rounds}


class ProfiledConnection(sqlite3.Connection):
    """Time the COMMIT boundary only for the separate tail-latency check."""

    def commit(self):
        self.split_wall = time.perf_counter_ns()
        self.split_cpu = time.process_time_ns()
        super().commit()


def body_tail_check():
    """Post-hoc check prompted by the first 1,000-row p95 for content updates.

    Pre-commit CPU increases would support overhead in the conditional trigger.
    A large wall-time-only difference at COMMIT would implicate transaction waits.
    A fresh paired run need not reproduce an earlier tail on a shared filesystem.
    """
    outcomes = {}
    for medium in ("file", "memory"):
        rounds = []
        names = ("baseline", "conditional")
        metrics = ("wall", "before_commit_wall", "commit_wall", "before_commit_cpu", "commit_cpu")
        samples = {name: {metric: [] for metric in metrics} for name in names}
        with tempfile.TemporaryDirectory(prefix="promptshelf-tail-") as directory, closing(
            sqlite3.connect(":memory:", isolation_level=None)
        ) as source:
            seed(source, 1_000)
            for repeat in range(REPEATS):
                pair, checksums = {}, []
                for name in (names if repeat % 2 == 0 else reversed(names)):
                    path = Path(directory) / f"{name}-{repeat}.sqlite" if medium == "file" else ":memory:"
                    with closing(sqlite3.connect(path, isolation_level=None, factory=ProfiledConnection)) as db:
                        source.backup(db)
                        db.execute("PRAGMA foreign_keys=ON")
                        if medium == "file":
                            require(db.execute("PRAGMA journal_mode=DELETE").fetchone()[0] == "delete", "journal")
                        db.execute("PRAGMA synchronous=FULL")
                        install(db, name == "conditional")
                        for step in range(WARMUP + TRANSACTIONS):
                            index = step - 1 if step % 4 == 3 else step
                            key = str((index * 37 + repeat * 13) % 1_000)
                            wall0, cpu0 = time.perf_counter_ns(), time.process_time_ns()
                            write(db, "content", key, step)
                            wall1, cpu1 = time.perf_counter_ns(), time.process_time_ns()
                            if step >= WARMUP:
                                elapsed = (wall1 - wall0, db.split_wall - wall0, wall1 - db.split_wall,
                                           db.split_cpu - cpu0, cpu1 - db.split_cpu)
                                for field, value in zip(metrics, elapsed):
                                    samples[name][field].append(value / 1000)
                        checksums.append(digest(db))
                    pair[name] = {field: stats(samples[name][field][-TRANSACTIONS:]) for field in metrics}
                require(len(set(checksums)) == 1, "diagnostic replay differs")
                pair["equivalent"] = True
                pair["result_sha256"] = checksums[0]
                rounds.append(pair)
        outcomes[medium] = {name: {k: stats(v) for k, v in times.items()} for name, times in samples.items()}
        outcomes[medium]["pairs"] = rounds
    return {
        "measured_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "question": "Does 1,000-row content-write tail latency follow pre-COMMIT CPU or COMMIT wall time?",
        "method": "Post-hoc matched AB/BA replay stratified by file or memory. Same size, keys and writes as "
                  "primary content workload. Pre-COMMIT includes BEGIN, lookup, UPDATE. COMMIT includes "
                  "deferred SQLite work and journal sync. Segment percentiles cannot be added.",
        "results": outcomes,
    }


def main():
    report = {
        "measured_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "platform": platform.platform(), "architecture": platform.machine(),
        "python": platform.python_version(), "sqlite": sqlite3.sqlite_version,
        "dataset": "Synthetic mixed Chinese/English prompts, 1/2/5/12/32 paragraphs in equal proportions.",
        "scope": "SQLite + Python only. Separate temporary files, DELETE journal, FULL sync. No GUI or app data.",
        "method": "Alternating AB/BA matched writes. Each sample times BEGIN IMMEDIATE through COMMIT. "
                  "Pin/edit include read and full-row update. p95 is nearest rank. Negative delta means faster.",
        "index_accounting": "Timed total_changes minus direct prompts updates counts all FTS-related row changes, "
                            "including shadow tables and merges, not disk bytes. Reindex pairs are measured by "
                            "a separate untimed replay of pair 0 with a trigger callback after delete and insert.",
        "workloads": list(KINDS), "warmup_per_round": WARMUP, "pairs_per_workload": REPEATS,
        "timed_transactions_per_variant_per_pair": TRANSACTIONS, "mean_body_bytes": {}, "benchmarks": [],
    }
    with tempfile.TemporaryDirectory(prefix="promptshelf-fts-") as directory:
        for count in SIZES:
            with closing(sqlite3.connect(":memory:", isolation_level=None)) as source:
                seed(source, count)
                report["recovery_checks"] = verify_recovery(source)
                report["mean_body_bytes"][str(count)] = source.execute(
                    "SELECT avg(length(CAST(content AS BLOB))) FROM prompts"
                ).fetchone()[0]
                for kind in KINDS:
                    scenario = compare(source, Path(directory), count, kind)
                    report["benchmarks"].append(scenario)
                    print(count, kind, scenario["baseline"]["median_us"], scenario["conditional"]["median_us"],
                          scenario["median_change_pct"], scenario["faster_rounds"], flush=True)
    report["body_tail_check"] = body_tail_check()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    pending = OUTPUT.with_suffix(".json.tmp")
    pending.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    pending.replace(OUTPUT)


if __name__ == "__main__":
    main()
