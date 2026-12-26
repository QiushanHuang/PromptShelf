import assert from "node:assert/strict"
import { readdir, readFile } from "node:fs/promises"
import { registerHooks } from "node:module"
import test from "node:test"
import { fileURLToPath } from "node:url"
import { createElement } from "react"
import { renderToStaticMarkup } from "react-dom/server"
import { transformWithOxc } from "vite"
import { setLanguage } from "../src/i18n.ts"
import { folderPath, initialLibrary, readImport, searchPrompts } from "../src/library.ts"
import { notePaths } from "../src/note-viewport.ts"
import { fillTemplate, starters, variablesIn } from "../src/templates.ts"

// Render actual components in both languages within one module graph. That
// catches labels resolved once at import time and stale locale-dependent caches.
const root = new URL("../src/", import.meta.url)
const source = name => new URL(name, root).href
const modules = new Map()
for (const name of await readdir(root, { recursive: true })) {
  const url = new URL(name, root)
  if (name.endsWith(".css")) modules.set(url.href, "")
  if (name.endsWith(".tsx")) {
    const { code } = await transformWithOxc(await readFile(url, "utf8"), fileURLToPath(url), { jsx: { runtime: "automatic" } })
    modules.set(url.href, code)
  }
}
const hooks = registerHooks({
  resolve(specifier, context, next) {
    if (context.parentURL?.startsWith(root.href) && /^(?:@|\.)\//.test(specifier) && !/\.(ts|tsx|css)$/.test(specifier)) {
      const url = specifier.startsWith("@/") ? source(specifier.slice(2)) : new URL(specifier, context.parentURL).href
      return { shortCircuit: true, url: url + (modules.has(url + ".tsx") ? ".tsx" : ".ts") }
    }
    return next(specifier, context)
  },
  load(url, context, next) {
    if (modules.has(url)) return { format: "module", shortCircuit: true, source: modules.get(url) }
    return next(url, context)
  },
})
const [{ Workspace }, { PromptList }, { Organize }, { ImportSheet }, { QuickFind, matchingActions }, { NotesView }, { References }] =
  await Promise.all(["workspace", "prompt-list", "organize", "import-sheet", "quick-find", "notes", "references"]
    .map(name => import(source(name + ".tsx")))).finally(() => hooks.deregister())
const render = (component, props) => renderToStaticMarkup(createElement(component, props))
const raw = { id: "p", title: "名称不变", body: "正文 {{变量}}", folder: "", tags: "原标签, 英文", pinned: true, updated: "2026-12-02T12:00:00Z" }
const sample = { items: [raw], folders: [{ id: "custom", name: "未分类" }], drafts: {}, busy: false }
const han = /\p{Script=Han}/u

test("switching language updates the workbench, accessible names and standalone examples", () => {
  for (const compact of [false, true]) {
    globalThis.matchMedia = () => ({ matches: compact })
    try {
      for (const locale of ["zh-Hans", "en", "zh-Hans"]) {
        setLanguage(locale)
        const html = render(Workspace)
        if (locale === "en") {
          assert.doesNotMatch(html, han)
          assert.match(html, /aria-label="Prompt editor"/)
          assert.match(html, /aria-label="New Prompt"/)
          assert.match(html, /Read a Paper and Extract Evidence/)
          assert.match(html, /Split View/)
          assert.match(html, /Fill Variables/)
        } else {
          assert.match(html, /aria-label="提示词编辑器"/)
          assert.match(html, /论文精读与证据摘录/)
        }
      }
    } finally { delete globalThis.matchMedia }
  }
})

test("cached paths and dates follow the locale while user data and copy text stay intact", () => {
  const path = notePaths(sample.folders)
  for (const locale of ["zh-Hans", "en", "zh-Hans"]) {
    setLanguage(locale)
    const english = locale === "en"
    const unfiled = english ? "Unfiled" : "未分类"
    assert.equal(folderPath(sample.folders, ""), unfiled)
    assert.equal(folderPath(sample.folders, "custom"), "未分类")
    assert.equal(path("missing"), unfiled)
    assert.equal(path("custom"), "未分类")
    assert.deepEqual(searchPrompts([raw], {}, sample.folders, unfiled), [raw])
    const html = render(PromptList, { ...sample, scope: "recent" })
    assert.ok(html.includes(new Intl.DateTimeFormat(locale, { month: "short", day: "numeric" }).format(new Date(raw.updated))))
    assert.match(html, english ? /aria-label="Copy 名称不变"/ : /aria-label="复制 名称不变"/)
    assert.ok(html.includes(raw.body))
    const cards = render(NotesView, { ...sample, checkpoint: {}, preferences: { font: "15" } })
    assert.match(cards, english ? /Fill variables in “名称不变”/ : /填写「名称不变」的变量/)
    assert.ok(cards.includes(raw.body))
    assert.ok(cards.includes("原标签"))
  }
})

test("dialogs, Quick Find actions and reference loading state use the selected language", () => {
  for (const locale of ["en", "zh-Hans"]) {
    setLanguage(locale)
    const en = locale === "en"
    const library = { prompts: [], folders: [] }
    const organize = render(Organize, { ...sample, folders: [], drafts: { p: raw } })
    const sheet = render(ImportSheet, { library, currentFolder: "", busy: false })
    const commands = render(QuickFind, { library, drafts: {} })
    const references = render(References, { hidden: false })
    if (en) assert.doesNotMatch(organize + sheet + commands + references, han)
    assert.match(organize, en ? /1 draft excluded/ : /已排除 1 条草稿/)
    assert.match(sheet, en ? /Choose or drop a file/ : /选择或拖入文件/)
    assert.match(commands, en ? /Manage Folders/ : /管理分类/)
    assert.match(references, en ? /Loading references/ : /正在读取资料/)
  }
})

test("Quick Find accepts short commands in either language and keeps displaying the current language", () => {
  for (const locale of ["en", "zh-Hans"]) {
    setLanguage(locale)
    for (const [term, key] of [["新建", "new"], ["NEW", "new"], ["imp", "import"], ["分栏", "split"],
      ["browse", "notes"], ["分类", "folders"], ["prefs", "settings"], ["语言", "settings"]]) {
      const action = matchingActions(term).find(item => item.key === key)
      assert.ok(action, term)
      assert.equal(han.test(action.title), locale === "zh-Hans")
    }
    assert.deepEqual(matchingActions("no action with this name"), [])
  }
})

test("localized templates keep stable identities and imported text is never translated", () => {
  setLanguage("zh-Hans")
  const originals = starters()
  const chinese = initialLibrary()
  let failure
  try { readImport("invalid.json", '[{}]') } catch (error) { failure = error }
  assert.match(failure.message, /第 1 条提示词/)
  setLanguage("en")
  assert.match(failure.describe(), /Prompt 1 is missing/)
  assert.throws(() => readImport("empty.md", " "), /no content/)
  assert.throws(() => readImport("empty.json", "[]"), /at least one prompt/)
  assert.deepEqual(readImport("user.json", JSON.stringify([raw])), [{ title: raw.title, body: raw.body, folder: "", tags: raw.tags }])
  assert.deepEqual(initialLibrary().prompts.map(row => row.id), chinese.prompts.map(row => row.id))
  assert.doesNotMatch(JSON.stringify(initialLibrary()), han)
  assert.deepEqual(starters().map(item => item.id), originals.map(item => item.id))
  for (const { name, body } of starters()) {
    assert.doesNotMatch(name + body, han)
    const fields = variablesIn(body)
    assert.ok(fields.length)
    const values = Object.fromEntries(fields.map(key => [key, "保留我的内容"]))
    assert.match(fillTemplate(body, values), /保留我的内容/)
  }
  setLanguage("zh-Hans")
  assert.deepEqual(starters(), originals)
})
