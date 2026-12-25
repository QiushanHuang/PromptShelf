import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { registerHooks } from "node:module"
import test from "node:test"
import { fileURLToPath } from "node:url"
import { createElement } from "react"
import { renderToStaticMarkup } from "react-dom/server"
import { transformWithOxc } from "vite"

// Render the same components as the bundled workspace with no app, database or browser.
const source = name => new URL("../src/" + name, import.meta.url)
const modules = new Map([[source("organize.css").href, ""]])
for (const name of ["organize.tsx", "library.ts", "components/ui/button.tsx", "components/ui/input.tsx", "lib/utils.ts"]) {
  const file = source(name)
  const { code } = await transformWithOxc(await readFile(file, "utf8"), fileURLToPath(file), { jsx: { runtime: "automatic" } })
  modules.set(file.href, code)
}
const hooks = registerHooks({
  resolve(specifier, context, next) {
    if (specifier === "./library" && context.parentURL === source("organize.tsx").href) {
      return { shortCircuit: true, url: source("library.ts").href }
    }
    if (specifier.startsWith("@/")) {
      for (const ext of [".tsx", ".ts"]) {
        const url = source(specifier.slice(2) + ext).href
        if (modules.has(url)) return { shortCircuit: true, url }
      }
    }
    return next(specifier, context)
  },
  load(url, context, next) {
    if (modules.has(url)) return { format: "module", shortCircuit: true, source: modules.get(url) }
    return next(url, context)
  },
})
const { Organize, organizeCandidates, checkPrompts, planMoves } = await import(source("organize.tsx").href)
  .finally(() => hooks.deregister())
const { searchPrompts } = await import(source("library.ts").href)
const folders = [{ id: "common", name: "常用指令" }, { id: "review", name: "复盘", parent: "common" }]
const base = { title: "研究回顾", body: "保留反例和边界", pinned: false, tags: "U3, 英文", updated: "2026-12-21T00:00:00Z" }
const first = { ...base, id: "a", folder: "review" }
const second = { ...base, id: "b", title: "核对目标", tags: "目标", folder: "" }
const third = { ...base, id: "c", title: "团队交接", tags: "协作", folder: "common" }
const all = [first, second, third]
const candidates = organizeCandidates(all, {})
const marked = checkPrompts(new Map(), all, true)

function html(props = {}) {
  return renderToStaticMarkup(createElement(Organize, {
    items: all, folders, drafts: {}, busy: false, error: "", close() {}, move() {}, ...props,
  }))
}

test("existing edits and new draft stubs are excluded before search and select all", () => {
  const blank = { ...second, id: "new", title: "" }
  const source = organizeCandidates([...all, blank], { a: { ...first, title: "未完成" } })
  assert.equal(source.excluded, 2)
  assert.deepEqual([...source.byID.keys()], ["b", "c"])
  assert.deepEqual([...checkPrompts(new Map(), source.rows, true)], [["b", ""], ["c", "common"]])
})

test("select or deselect a filtered result without losing earlier choices", () => {
  const matched = searchPrompts(candidates.rows, {}, folders, "u3")
  assert.deepEqual(matched.map(x => x.id), ["a"])
  const previous = checkPrompts(new Map(), [second], true)
  const combined = checkPrompts(previous, matched, true)
  assert.deepEqual([...combined], [["b", ""], ["a", "review"]])
  assert.deepEqual([...previous], [["b", ""]])
  assert.deepEqual([...checkPrompts(combined, matched, false)], [...previous])
  assert.deepEqual([...checkPrompts(combined, [], true)], [...combined])
})

test("a missing choice never means unfiled and only changed source folders are emitted", () => {
  assert.deepEqual(planMoves(marked, candidates.byID, folders, null).edits, [])
  const unfiled = planMoves(marked, candidates.byID, folders, "")
  assert.equal(unfiled.unchanged, 1)
  assert.deepEqual(unfiled.edits, [{ id: "a", from: "review", to: "" }, { id: "c", from: "common", to: "" }])
  const intoFolder = planMoves(marked, candidates.byID, folders, "review")
  assert.equal(intoFolder.unchanged, 1)
  assert.deepEqual(intoFolder.edits, [{ id: "b", from: "", to: "review" }, { id: "c", from: "common", to: "review" }])
  assert.equal(planMoves(marked, candidates.byID, folders, "removed").missingTarget, true)
  assert.deepEqual(planMoves(marked, candidates.byID, folders, "removed").edits, [])
})

test("select-all cannot rebase a checked row onto another window's new folder", () => {
  const moved = { ...second, folder: "common" }
  const before = checkPrompts(new Map(), [second], true)
  const updated = organizeCandidates([first, moved, third], {})
  const selected = checkPrompts(before, updated.rows, true)
  assert.equal(selected.get("b"), "")
  const plan = planMoves(selected, updated.byID, folders, "review")
  assert.deepEqual([...plan.conflicts], ["b"])
  assert.equal(plan.edits.some(e => e.id === "b"), false)
  const accepted = checkPrompts(checkPrompts(selected, [moved], false), [moved], true)
  assert.equal(accepted.get("b"), "common")
  assert.equal(planMoves(accepted, updated.byID, folders, "review").conflicts.size, 0)
})

test("removed records and later draft edits never appear in the move request", () => {
  const updated = organizeCandidates([second, third], { b: second })
  const plan = planMoves(marked, updated.byID, folders, "")
  assert.deepEqual([...plan.conflicts], ["a", "b"])
  assert.deepEqual(plan.edits, [{ id: "c", from: "common", to: "" }])
})

test("dialog keeps a disabled initial action, explicit unfiled option and accessible controls", () => {
  const page = html({ drafts: { a: first } })
  assert.match(page, /批量归类/)
  assert.match(page, /已排除 1 条草稿/)
  assert.match(page, /全选 2 条/)
  assert.match(page, /已选 0 条/)
  assert.match(page, /data-dialog-focus/)
  assert.match(page, /aria-label="筛选可移动的提示词"/)
  assert.match(page, /<option[^>]*value=""[^>]*selected=""[^>]*>选择分类/)
  assert.match(page, /<option value="id:">未分类/)
  assert.match(page, /常用指令 \/ 复盘/)
  assert.doesNotMatch(page, /研究回顾/)
  assert.match(page, /<button[^>]*disabled=""[^>]*>移动<\/button>/)
  assert.match(html({ items: [], error: "写入失败" }), /当前没有可移动的提示词.*role="alert">写入失败/)
  assert.match(html({ busy: true }), /aria-busy="true".*移动中…/)
})

test("a large result set keeps every row keyboard-reachable without 1,000 tab stops", () => {
  const items = Array.from({ length: 1100 }, (_, i) => ({ ...first, id: String(i), title: "提示词 " + i }))
  const page = html({ items })
  assert.equal((page.match(/class="organize-row"/g) ?? []).length, 1100)
  assert.equal((page.match(/type="checkbox" tabindex="0"/g) ?? []).length, 1)
  assert.match(page, /aria-label="提示词 1099"/)
  const selection = checkPrompts(new Map(), items, true)
  assert.equal(planMoves(selection, organizeCandidates(items, {}).byID, folders, "common").edits.length, 1100)
})
