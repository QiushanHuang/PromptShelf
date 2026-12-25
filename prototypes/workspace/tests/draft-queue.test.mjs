import assert from "node:assert/strict"
import test from "node:test"
import { setImmediate } from "node:timers/promises"
import { DraftQueue } from "../src/draft-queue.ts"

const delay = 100
const original = { id: "a", title: "复核", body: "原文", folder: "work", tags: "科研", pinned: true, updated: "v1" }
const other = { ...original, id: "b" }
const draft = (body, title = original.title) => ({ title, body, folder: original.folder, tags: original.tags })

function setup(t, save = async ({ edited }) => ({ ...edited, updated: "v2" })) {
  t.mock.timers.enable({ apis: ["setTimeout"] })
  const writes = []
  const reports = []
  const queue = new DraftQueue({
    async keep(edit, revision) { writes.push({ kind: "keep", ...edit, revision }) },
    async save(edit, revision) {
      writes.push({ kind: "save", ...edit, revision })
      return save(edit, revision)
    },
    async discard(id, revision) { writes.push({ kind: "discard", id, revision }) },
    report(id, status, saved) { reports.push({ id, status, saved }) },
  }, delay)
  queue.reset(7)
  async function tick(ms = delay) {
    t.mock.timers.tick(ms)
    // Let each chain of storage promises settle without advancing debounce time.
    await setImmediate()
  }
  return { queue, tick, writes, reports }
}

test("repeated typing restarts only the current card's timer and commits its latest text", async (t) => {
  const { queue, tick, writes, reports } = setup(t)
  queue.schedule(original, draft("草"))
  queue.schedule(other, draft("另一条"))
  await tick(60)
  queue.schedule(original, draft("草拟完毕"))
  await tick(39)
  assert.deepEqual(writes, [])
  await tick(1)
  assert.deepEqual(writes.map(w => [w.kind, w.edited.id]), [["keep", "b"], ["save", "b"]])
  await tick(60)
  const edited = { ...original, body: "草拟完毕" }
  assert.deepEqual(writes.slice(2), ["keep", "save"].map(kind => ({ kind, original, edited, revision: 7 })))
  assert.deepEqual(reports.slice(-2).map(r => r.status), ["saving", "committed"])
  assert.deepEqual(reports.at(-1).saved, { ...edited, updated: "v2" })
})

for (const [field, incomplete] of [["title", draft("待命名", "  ")], ["body", draft(" \n ")]]) {
  test(`blank ${field} stays recoverable as a draft, then a revert clears only that draft`, async (t) => {
    const { queue, tick, writes, reports } = setup(t)
    queue.schedule(original, incomplete)
    await tick()
    assert.deepEqual(writes, [{ kind: "keep", original, edited: { ...original, ...incomplete }, revision: 7 }])
    assert.equal(reports.at(-1).status, "saved")
    queue.schedule(original, draft(original.body))
    await tick()
    assert.deepEqual(writes.slice(1), [{ kind: "discard", id: original.id, revision: 7 }])
    assert.equal(reports.at(-1).status, "committed")
  })
}

for (const nextBody of ["继续修改", original.body]) {
  test(`editing to “${nextBody}” during save uses the acknowledged version as baseline`, async (t) => {
    const first = Promise.withResolvers()
    const { queue, tick, writes, reports } = setup(t, async ({ edited }) =>
      edited.body === "第一版" ? first.promise : { ...edited, updated: "v3" })
    queue.schedule(original, draft("第一版"))
    await tick()
    assert.equal(writes.at(-1).kind, "save")
    queue.schedule(original, draft(nextBody))
    await tick()
    assert.equal(writes.length, 2)
    const saved = { ...original, body: "第一版", updated: "v2" }
    first.resolve(saved)
    await tick(0)
    assert.ok(reports.some(r => r.status === "pending" && r.saved?.updated === saved.updated))
    const edited = { ...saved, body: nextBody }
    assert.deepEqual(writes.slice(2), ["keep", "save"].map(kind => ({ kind, original: saved, edited, revision: 7 })))
    assert.deepEqual(reports.filter(r => r.status === "committed").map(r => r.saved), [{ ...edited, updated: "v3" }])
  })
}

test("IME composition blocks pending and immediate writes until the final text is ready", async (t) => {
  const { queue, tick, writes } = setup(t)
  queue.schedule(original, draft("先前输入"))
  queue.composition(original.id, true)
  await tick()
  queue.schedule(original, draft("yan jiu"), true)
  await tick()
  queue.schedule(original, draft("研究"))
  await tick()
  assert.deepEqual(writes, [])
  queue.composition(original.id, false)
  await tick()
  assert.deepEqual(writes.map(w => [w.kind, w.edited.body]), [["keep", "研究"], ["save", "研究"]])
})

test("a write conflict keeps the edited draft and reports the reason without committing", async (t) => {
  const message = "提示词已在其他窗口更改"
  const { queue, tick, writes, reports } = setup(t, async () => { throw Error(message) })
  queue.schedule(original, draft("保留这条"), true)
  await tick(0)
  assert.deepEqual(writes.map(w => [w.kind, w.edited.body]), [["keep", "保留这条"], ["save", "保留这条"]])
  assert.deepEqual(reports.at(-1), { id: original.id, status: message, saved: undefined })
})

test("reset invalidates timers and ignores a late response even when the same ID is edited again", async (t) => {
  const old = Promise.withResolvers()
  const { queue, tick, writes, reports } = setup(t, async ({ edited }, revision) =>
    revision === 7 ? old.promise : { ...edited, updated: "fresh" })
  queue.schedule(original, draft("旧库"), true)
  queue.schedule(other, draft("旧库待保存"))
  await tick(0)
  assert.equal(writes.at(-1).kind, "save")
  queue.reset(8)
  const restored = { ...original, updated: "restored" }
  queue.schedule(restored, draft("新库"))
  const count = reports.length
  old.resolve({ ...original, updated: "stale" })
  await tick(0)
  assert.equal(reports.length, count)
  await tick()
  assert.deepEqual(writes.slice(2).map(w => [w.kind, w.revision, w.original]),
    [["keep", 8, restored], ["save", 8, restored]])
})

test("discard confirmation pauses one card, then resumes only if cancelled", async (t) => {
  const { queue, tick, writes } = setup(t)
  queue.schedule(original, draft("继续保留"))
  queue.pause(original.id, true)
  queue.schedule(other, draft("将被丢弃"))
  queue.pause(other.id, true)
  await tick()
  assert.deepEqual(writes, [])
  await queue.beforeWrite(other.id)
  queue.pause(other.id, false)
  queue.pause(original.id, false)
  await tick()
  assert.deepEqual(writes.map(w => [w.kind, w.edited.id]), [["keep", "a"], ["save", "a"]])
})

test("beforeWrite cancels scheduled edits and waits for in-flight storage without publishing stale status", async (t) => {
  const inflight = Promise.withResolvers()
  const { queue, tick, writes, reports } = setup(t, () => inflight.promise)
  queue.schedule(original, draft("进行中"), true)
  await tick(0)
  queue.schedule(original, draft("取消这次"))
  const count = reports.length
  let done = false
  const cancelled = queue.beforeWrite(original.id).then(() => { done = true })
  await tick()
  assert.equal(done, false)
  inflight.resolve({ ...original, updated: "stale" })
  await cancelled
  await tick()
  assert.equal(reports.length, count)
  assert.deepEqual(writes.map(w => [w.kind, w.edited.body]), [["keep", "进行中"], ["save", "进行中"]])
})
