import assert from "node:assert/strict"
import test from "node:test"
import { NoteViewport, notePaths, orderChanged, textOffsetAt } from "../src/note-viewport.ts"

test("editing or refreshing in the same order never requests a layout snapshot", () => {
  const before = [{ id: "a", body: "之前" }, { id: "b" }]
  assert.equal(orderChanged(before, before), false)
  assert.equal(orderChanged(before, [{ id: "a", body: "之后" }, { id: "b" }]), false)
  assert.equal(orderChanged(before, [...before].reverse()), true)
  assert.equal(orderChanged(before, [...before, { id: "c" }]), true)
  assert.equal(orderChanged(before, before.slice(0, 1)), true)
})

test("one observer prepares nearby cards and tears down when the last one leaves", (t) => {
  const original = globalThis.IntersectionObserver
  const observers = []
  globalThis.IntersectionObserver = class {
    targets = new Set()
    disconnected = false
    constructor(callback, options) {
      this.options = options
      this.callback = callback
      observers.push(this)
    }
    observe(card) { this.targets.add(card) }
    unobserve(card) { this.targets.delete(card) }
    disconnect() { this.disconnected = true; this.targets.clear() }
    emit(target, isIntersecting) { this.callback([{ target, isIntersecting }], this) }
  }
  t.after(() => {
    if (original === undefined) delete globalThis.IntersectionObserver
    else globalThis.IntersectionObserver = original
  })

  const root = {}
  const first = { closest: () => root }
  const last = { closest: () => root }
  const events = []
  const viewport = new NoteViewport()
  const stopFirst = viewport.watch(first, near => events.push(["first", near]))
  const stopLast = viewport.watch(last, near => events.push(["last", near]))
  assert.equal(observers.length, 1)
  const [observer] = observers
  assert.equal(observer.options.root, root)
  assert.ok(parseInt(observer.options.rootMargin) > 0)
  assert.deepEqual([...observer.targets], [first, last])
  observer.emit(first, true)
  observer.emit(first, false)
  observer.emit(last, true)
  stopFirst()
  assert.deepEqual([...observer.targets], [last])
  observer.emit(first, true)
  assert.equal(observer.disconnected, false)
  stopLast()
  assert.equal(observer.disconnected, true)
  assert.deepEqual(events, [["first", true], ["first", false], ["last", true]])

  // A callback queued before StrictMode's unmount/remount must not revive a stale card.
  const stopNew = viewport.watch(first, near => events.push(["new", near]))
  stopFirst()
  observer.emit(first, false)
  assert.equal(events.length, 3)
  observers[1].emit(first, true)
  assert.deepEqual(events.at(-1), ["new", true])
  stopNew()
  assert.equal(observers[1].disconnected, true)
})

test("folder breadcrumbs follow IDs, terminate on cycles, and reflect a renamed snapshot", () => {
  const folders = [
    { id: "root", name: "常用指令" }, { id: "leaf", name: "规划", parent: "root" },
    { id: "a", name: "A", parent: "b" }, { id: "b", name: "B", parent: "a" },
    { id: "orphan", name: "保留", parent: "missing" },
  ]
  const path = notePaths(folders)
  assert.equal(path("leaf"), "常用指令 / 规划")
  assert.equal(path("leaf"), "常用指令 / 规划")
  assert.equal(path("a"), "B / A")
  assert.equal(path("b"), "A / B")
  assert.equal(path("orphan"), "保留")
  assert.equal(path(""), "未分类")
  assert.equal(path("unknown"), "未分类")
  assert.equal(notePaths([{ ...folders[0], name: "指令" }, ...folders.slice(1)])("leaf"), "指令 / 规划")
})

test("first-click caret offsets preserve Chinese, emoji and textarea newline normalization", () => {
  const node = { nodeType: 3, nodeValue: "你🙂\r\n下一行\n\n" }
  const doc = {
    caretPositionFromPoint: (x, y) => {
      assert.equal(x, 400)
      assert.equal(y, 300)
      return { offsetNode: node, offset: 5 }
    },
  }
  assert.equal(textOffsetAt({ firstChild: node, ownerDocument: doc }, 400, 300), 4)
  assert.equal(textOffsetAt({ firstChild: {}, ownerDocument: doc }, 400, 300), undefined)
  const olderWebKit = { caretRangeFromPoint: () => ({ startContainer: node, startOffset: 3 }) }
  assert.equal(textOffsetAt({ firstChild: node, ownerDocument: olderWebKit }, 0, 0), 3)
  assert.equal(textOffsetAt({ firstChild: node, ownerDocument: {} }, 0, 0), undefined)
})
