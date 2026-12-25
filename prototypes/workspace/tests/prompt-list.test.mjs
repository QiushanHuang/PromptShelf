import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { registerHooks } from "node:module"
import test from "node:test"
import { fileURLToPath } from "node:url"
import { createElement } from "react"
import { renderToStaticMarkup } from "react-dom/server"
import { transformWithOxc } from "vite"

// Render the actual TSX with the project's compiler. No browser, dev server,
// downloaded packages or generated bundles are needed for these structural tests.
const file = new URL("../src/prompt-list.tsx", import.meta.url)
const style = new URL("../src/prompt-list.css", import.meta.url)
const { code } = await transformWithOxc(await readFile(file, "utf8"), fileURLToPath(file), { jsx: { runtime: "automatic" } })
const hooks = registerHooks({ load(url, context, next) {
  if (url === file.href || url === style.href) {
    return { format: "module", source: url === file.href ? code : "", shortCircuit: true }
  }
  return next(url, context)
} })
const { PromptList, listDestination, listCopyTarget, prepareRows } = await import(file.href).finally(() => hooks.deregister())

const sample = { id: "a", title: "核对目标", body: "## 核查\n  client-server 与 C#  保留原文。", folder: "leaf",
  tags: "U3, 英文, Pstack", updated: "2026-12-01T12:00:00Z", pinned: true }
const folders = [{ id: "root", name: "常用指令" }, { id: "leaf", name: "规划", parent: "root" }]
function markup(props = {}) {
  return renderToStaticMarkup(createElement(PromptList, {
    items: [sample], folders, scope: "all", selection: "a", drafts: {}, query: "", busy: false,
    copy: async () => true, select: () => {}, clear: () => {}, ...props,
  }))
}

test("all results keep named selection and copy buttons with one keyboard entry point", () => {
  const items = Array.from({ length: 1000 }, (_, i) => ({
    ...sample, pinned: false, title: "提示词 " + i, id: String(i),
  }))
  const html = markup({ items, selection: "999" })
  assert.equal(html.match(/role="listitem"/g)?.length, 1000)
  assert.equal(html.match(/class="prompt-row"/g)?.length, 1000)
  assert.equal(html.match(/class="row-copy-action"/g)?.length, 1000)
  assert.equal(html.match(/aria-pressed="true"/g)?.length, 1)
  assert.equal(html.match(/tabindex="0"/g)?.length, 2)
  assert.match(html, /aria-pressed="true" tabindex="0" title="提示词 999"/)
  assert.match(html, /aria-label="复制 提示词 999" title="复制正文" tabindex="0"/)
})

test("editing one row reuses every unrelated React element and clearing the draft restores its saved row", () => {
  const items = Array.from({ length: 1000 }, (_, i) => ({ ...sample, id: String(i), pinned: false }))
  const base = prepareRows(items, folders, "all", false)
  const before = base.project({}, "432", "432")
  const draft = { ...sample, body: "正在输入", title: "未保存" }
  const after = base.project({ 432: draft, missing: draft }, "432", "432")
  assert.equal(after.filter((row, i) => row === before[i]).length, 999)
  assert.equal(after[432].props.body, "正在输入")
  assert.equal(before[432].props.body, sample.body)
  const cleared = base.project({}, "433", "433")
  assert.equal(cleared[432].props.body, sample.body)
  assert.equal(cleared[432].props.selected, false)
  assert.equal(cleared[433].props.selected, true)
})

test("leaf labels, dates, original terms and language codes are contextual", () => {
  const html = markup()
  assert.match(html, /row-folder">规划</)
  assert.doesNotMatch(html, /常用指令|<time/)
  assert.match(html, /row-excerpt">核查 client-server 与 C# 保留原文。/)
  assert.match(html, /row-code">U3</)
  assert.match(html, /row-english" title="英文正文">EN</)
  assert.doesNotMatch(markup({ scope: "folder:leaf" }), /row-folder/)
  assert.match(markup({ scope: "folder:root" }), /row-folder">规划</)
  assert.match(markup({ scope: "recent" }), /<time dateTime="2026-12-01T12:00:00Z"/)
  assert.doesNotMatch(markup({ scope: "recent", items: [{ ...sample, updated: "?" }] }), /<time/)
  assert.doesNotMatch(markup({ scope: "unfiled", items: [{ ...sample, folder: "", tags: "" }] }), /row-meta/)
})

test("draft display and copy use the current text, with no history ID for a new draft", () => {
  const current = { title: "检查范围", body: "  保留空格\n最后一行\n", folder: "root", tags: "" }
  const html = markup({ drafts: { a: current } })
  assert.match(html, /aria-label="复制 检查范围"/)
  assert.match(html, /row-folder">常用指令</)
  assert.match(html, /draft-dot/)
  assert.doesNotMatch(html, /client-server|英文正文|Pstack/)
  assert.deepEqual(listCopyTarget([sample], { a: current }, "a"), { id: "a", body: current.body })
  assert.deepEqual(listCopyTarget([{ ...sample, title: "" }], { a: current }, "a"), { id: undefined, body: current.body })
  assert.deepEqual(listCopyTarget([sample], {}, "a"), { id: "a", body: sample.body })
  assert.equal(listCopyTarget([sample], { a: { ...current, body: "\n  " } }, "a"), undefined)
  assert.equal(listCopyTarget([], { a: current }, "a"), undefined)
})

test("empty states, clearing search and unavailable copy remain discoverable", () => {
  assert.match(markup({ items: [], scope: "drafts" }), /暂无草稿/)
  assert.match(markup({ items: [], query: "无匹配" }), /没有匹配的提示词.*清除筛选/)
  assert.match(markup({ items: [{ ...sample, body: " " }] }), /row-copy-action"[^>]+disabled/)
  assert.match(markup({ busy: true }), /row-copy-action"[^>]+disabled/)
})

test("keyboard jumps clamp at the ends and ignore unrelated commands", () => {
  assert.equal(listDestination("ArrowDown", 999, 1000, 9), 999)
  assert.equal(listDestination("ArrowUp", 0, 1000, 9), 0)
  assert.equal(listDestination("Home", 5, 1000, 9), 0)
  assert.equal(listDestination("End", 7, 1000, 9), 999)
  assert.equal(listDestination("PageDown", 7, 1000, 9), 16)
  assert.equal(listDestination("PageUp", 7, 1000, 9), 0)
  assert.equal(listDestination("ArrowDown", -1, 0, 9), null)
  assert.equal(listDestination("Enter", 3, 1000, 9), null)
})
