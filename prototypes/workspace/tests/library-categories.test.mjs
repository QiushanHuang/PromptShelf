import assert from "node:assert/strict"
import test from "node:test"
import { displayedPrompt, inFolder, matches } from "../src/library.ts"

const folders = [{id: "common", name: "常用指令"}, {id: "methods", name: "方法与协作", parent: "common"}]
const source = { id: "row", folder: "", title: "", body: "", tags: "", updated: "v1", pinned: false }
const draft = { title: "先解释过程，再找原因", body: "Start with the expected behavior.", folder: "methods",
  tags: "U6, 英文, Pstack, Explain how﹐ then why" }

test("recovered draft uses its destination and translated title without changing its saved baseline", () => {
  const displayed = displayedPrompt(source, { ...draft, id: "other", pinned: true })
  assert.ok(inFolder(folders, displayed.folder, "common"))
  assert.equal(displayed.title, draft.title)
  assert.equal(displayed.body, draft.body)
  assert.equal(displayed.id, source.id)
  assert.equal(displayed.pinned, false)
  assert.equal(source.folder, "")
  assert.equal(displayedPrompt(source), source)
})

test("Chinese title, English alias, recipe ID and parent category all find the same draft", () => {
  const displayed = displayedPrompt(source, draft)
  for (const term of ["解释过程", "Explain how, then why", "u6", "常用指令", "Pstack"]) {
    assert.ok(matches(displayed, term, folders), term)
  }
  assert.equal(matches(displayed, "未分类", folders), false)
})
