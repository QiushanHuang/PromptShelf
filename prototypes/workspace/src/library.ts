import { language, t } from "./i18n.ts"

export type Folder = { id: string; name: string; parent?: string }
export type Prompt = {
  id: string
  title: string
  body: string
  folder: string
  tags: string
  pinned: boolean
  updated: string
}
export type Library = { folders: Folder[]; prompts: Prompt[] }
export type Draft = Pick<Prompt, "title" | "body" | "folder" | "tags">
export type Scope = "all" | "pinned" | "recent" | "drafts" | "unfiled" | `folder:${string}`
export type Page = "library" | "folders" | "settings" | "references"

const researchBody = `## 角色
你是我的科研阅读助手。帮助我读懂论文的研究问题、证据链和适用边界。以原文为依据，区分作者的结论、你的推断和文中未报告的信息。

## 输入
- 论文：{{论文全文或节选}}
- 我的关注点：{{希望验证的问题}}

## 阅读顺序

### 1. 研究问题与设计
用一段话说明作者试图解决什么问题。指出关键的假设，以及实验或模拟如何区分不同的解释。

### 2. 整理证据
逐项记录支持主要结论的结果。标出图表、页码或章节。保留样本量、条件和对照等会改变判断的信息。

### 3. 判断结论的边界
说明这些结果支持什么、哪些判断依赖额外假设，以及哪些信息缺失。用一个后续实验或分析建议，明确怎样区分最有竞争力的解释。

## 输出格式
按「问题 → 证据 → 边界 → 下一步」组织。术语首次出现时给出英文原词。原文没有报告的信息标记为「未报告」。`

function sample(id: string, title: string, body: string, folder: string, tags: string, pinned = false): Prompt {
  return { id, title, body, folder, tags, pinned, updated: "2026-12-03T02:20:00.000Z" }
}

const chineseSamples: Library = {
  folders: [
    { id: "research", name: "科研" },
    { id: "papers", name: "文献阅读", parent: "research" },
    { id: "experiments", name: "实验与分析", parent: "research" },
    { id: "writing", name: "写作" },
    { id: "dev", name: "开发" },
    { id: "daily", name: "日常" },
  ],
  prompts: [
    sample("paper-reading", "论文精读与证据摘录", researchBody, "papers", "论文阅读, 证据链", true),
    sample("translation", "学术中文润色", "## 目标\n在不改变科学含义的前提下润色这段中文。保留术语与数据，并指出含义不明确的句子。\n\n## 正文\n{{待润色内容}}", "writing", "润色, 论文", true),
    sample("review", "实验方案复核", "## 检查项\n从可检验假设、对照设计、重复性和结果解释四方面检查方案。\n\n## 实验方案\n{{实验方案}}", "experiments", "实验"),
    sample("literature", "文献比较矩阵", "比较各篇论文的研究问题、指标定义、样本和适用条件。列出证据冲突，并解释可能原因。\n\n{{文献与摘录}}", "papers", "综述"),
    sample("pr-review", "代码变更审查", "指出会影响现有调用方的行为变化，按影响排序。为每一项给出可重现的验证方法。\n\n{{变更内容}}", "dev", "代码审查"),
    sample("meeting", "会议记录转行动清单", "提取已明确的事项、负责人和期限。未确定的信息留空，标出需要确认的决策。\n\n{{会议记录}}", "daily", "会议"),
    sample("data", "数据质量检查", "检查缺失、重复、单位和分组一致性，列出异常及其可能影响。\n\n{{数据概况}}", "experiments", "验证"),
    sample("shorten", "段落压缩", "将下文压缩至 {{字数}} 字，优先保留主张、关键条件和证据。\n\n{{段落}}", "writing", "编辑"),
    sample("draft", "尚待整理的想法", "把想到的零散问题整理成可验证的假设，按证据可获得性排序。", "", ""),
  ],
}

const readingSample = `## Role
Help me understand a paper’s research question, evidence, and limitations. Use the paper as your source. Distinguish the authors’ conclusions from your own inferences and flag missing information.

## Input
- Paper: {{Full paper or excerpt}}
- Focus: {{Question to investigate}}

## Reading guide

### 1. Question and study design
In one paragraph, describe the problem the authors set out to solve. Identify the key assumptions and explain how the experiment or simulation distinguishes competing explanations.

### 2. Evidence
List the results supporting each main conclusion. Cite figures, pages, or sections. Include sample sizes, conditions, and controls that affect interpretation.

### 3. Limitations
Explain what the results support, what requires additional assumptions, and what is missing. Suggest a follow-up experiment or analysis that could distinguish the most plausible explanations.

## Output
Organize your answer by question, evidence, limitations, and next step. Define technical terms on first use. Mark missing information as “Not reported”.`

const englishSamples: Library = {
  folders: [
    { id: "research", name: "Research" },
    { id: "papers", name: "Reading Papers", parent: "research" },
    { id: "experiments", name: "Experiments and Analysis", parent: "research" },
    { id: "writing", name: "Writing" },
    { id: "dev", name: "Development" },
    { id: "daily", name: "Everyday Tasks" },
  ],
  prompts: [
    sample("paper-reading", "Read a Paper and Extract Evidence", readingSample, "papers", "Papers, Evidence", true),
    sample("translation", "Polish Academic Writing", "## Goal\nPolish this passage while preserving its scientific meaning, terminology, and data. Flag ambiguous sentences.\n\n## Text\n{{Passage}}", "writing", "Editing, Papers", true),
    sample("review", "Review an Experiment", "## Checklist\nCheck for a testable hypothesis, suitable controls, reproducibility, and sound interpretation.\n\n## Experiment\n{{Experimental design}}", "experiments", "Experiments"),
    sample("literature", "Compare Papers", "Compare the research questions, metric definitions, samples, and scope of each paper. Identify conflicting evidence and suggest possible causes.\n\n{{Papers and excerpts}}", "papers", "Literature review"),
    sample("pr-review", "Review Code Changes", "Rank behavior changes that affect existing callers by impact. Include a reproducible check for each.\n\n{{Changes}}", "dev", "Code review"),
    sample("meeting", "Turn Meeting Notes into Tasks", "Extract agreed actions, owners, and deadlines. Leave unknown fields blank and flag decisions that need confirmation.\n\n{{Meeting notes}}", "daily", "Meetings"),
    sample("data", "Check Data Quality", "Check for missing values, duplicates, and inconsistent units or groups. List anomalies and explain their likely effects.\n\n{{Data summary}}", "experiments", "Validation"),
    sample("shorten", "Shorten a Paragraph", "Shorten this paragraph to {{Word count}} words. Preserve the main claim, key conditions, and evidence.\n\n{{Paragraph}}", "writing", "Editing"),
    sample("draft", "Ideas to Organize", "Turn these loose questions into testable hypotheses. Rank them by how easy it would be to gather evidence.", "", ""),
  ],
}

// Pick the standalone preview’s examples once. Saved text belongs to the user.
export function initialLibrary(): Library {
  return language() === "en" ? englishSamples : chineseSamples
}

export function newID() {
  return globalThis.crypto?.randomUUID?.() ?? `${Date.now()}-${Math.random().toString(36).slice(2)}`
}

// The bridge replaces the array when the folder tree changes. A weak cache
// avoids walking that tree again for each row, key press, and command match.
type FolderIndex = {
  byID: Map<string, Folder>
  paths: Map<string, string>
  ancestors: Map<string, Set<string>>
}
const folderIndexes = new WeakMap<Folder[], FolderIndex>()
function folderIndex(folders: Folder[]) {
  let index = folderIndexes.get(folders)
  if (!index) {
    index = { byID: new Map(folders.map(f => [f.id, f])), paths: new Map(), ancestors: new Map() }
    folderIndexes.set(folders, index)
  }
  return index
}

export function folderPath(folders: Folder[], id: string) {
  const index = folderIndex(folders)
  const cached = index.paths.get(id)
  if (cached !== undefined) return cached || t("未分类", "Unfiled")
  const names: string[] = []
  const seen = new Set<string>()
  let current = index.byID.get(id)
  while (current && !seen.has(current.id)) {
    seen.add(current.id)
    names.unshift(current.name)
    current = current.parent ? index.byID.get(current.parent) : undefined
  }
  const path = names.join(" / ")
  index.ancestors.set(id, seen)
  index.paths.set(id, path)
  return path || t("未分类", "Unfiled")
}

export function inFolder(folders: Folder[], folderID: string, target: string) {
  const { ancestors } = folderIndex(folders)
  if (!ancestors.has(folderID)) folderPath(folders, folderID)
  return folderID === target || ancestors.get(folderID)?.has(target) === true
}

export function folderCounts(folders: Folder[], prompts: Prompt[], drafts: Record<string,Draft>) {
  const counts = new Map<string, number>()
  const { ancestors } = folderIndex(folders)
  for (const p of prompts) {
    const folder = drafts[p.id]?.folder ?? p.folder
    if (!ancestors.has(folder)) folderPath(folders, folder)
    for (const id of ancestors.get(folder) ?? []) counts.set(id, (counts.get(id) ?? 0) + 1)
  }
  return counts
}

// GRDB returns fresh JSON objects. Keep object identity for unchanged rows
// so a save in one card does not remount the whole reading surface.
export function reconcileLibrary(previous: Library, incoming: Library, originals: Record<string,Prompt>): Library {
  const stableTree = previous.folders.length === incoming.folders.length && previous.folders.every((f, i) => {
    const other = incoming.folders[i]
    return f.id === other.id && f.name === other.name && f.parent === other.parent
  })
  const lookup = new Map(previous.prompts.map(item => [item.id, item]))
  const next = incoming.prompts.map(row => {
    const old = lookup.get(row.id)
    lookup.delete(row.id)
    return old && old.title === row.title && old.body === row.body && old.tags === row.tags
      && old.pinned === row.pinned && old.updated === row.updated && old.folder === row.folder ? old : row
  })
  const unsaved = [...lookup.values()].filter(item => Object.hasOwn(originals, item.id))
  const prompts = unsaved.length ? [...unsaved, ...next] : next
  if (stableTree && prompts.length === previous.prompts.length && prompts.every((row, i) => row === previous.prompts[i])) return previous
  return { folders: stableTree ? previous.folders : incoming.folders, prompts }
}

// Keep the saved object separate for conflict checks, deletion and pinning.
// Drafts carry their own destination even before the first commit.
export function displayedPrompt(prompt: Prompt, draft?: Draft): Prompt {
  if (!draft) return prompt
  const { title, body, tags, folder } = draft
  return { ...prompt, title, body, tags, folder }
}

export function normalizeSearch(text: string) {
  return text.normalize("NFKC").trim().toLocaleLowerCase()
}

type IndexedPrompt = { title: string; tags: string[]; body: string }
const indexed = new WeakMap<Prompt, IndexedPrompt>()

function fields(prompt: Prompt) {
  let row = indexed.get(prompt)
  if (!row) {
    row = {
      title: normalizeSearch(prompt.title),
      tags: prompt.tags.split(/[,，]/).map(normalizeSearch),
      body: normalizeSearch(prompt.body),
    }
    indexed.set(prompt, row)
  }
  return row
}

// Preserve incoming order on ties (including manual pin order). A short
// recipe code is more specific than incidental mentions inside a long body.
export function searchPrompts(items: Prompt[], drafts: Record<string,Draft>, folders: Folder[], query: string) {
  const term = normalizeSearch(query)
  if (!term) return items
  const words = term.split(/\s+/)
  const paths = new Map<string,string>()
  const groups: Prompt[][] = [[], [], [], []]
  for (const item of items) {
    const visible = displayedPrompt(item, drafts[item.id])
    const {title, tags, body} = fields(visible)
    if (title === term || tags.includes(term)) { groups[0].push(item); continue }
    if (words.every(word => title.includes(word))) { groups[1].push(item); continue }
    let path = paths.get(visible.folder)
    if (!path) { path = normalizeSearch(folderPath(folders, visible.folder)); paths.set(visible.folder, path) }
    const forMeta = (word: string) => title.includes(word) || tags.some(tag => tag.includes(word)) || path.includes(word)
    if (words.every(forMeta)) groups[2].push(item)
    else if (words.every(word => forMeta(word) || body.includes(word))) groups[3].push(item)
  }
  return groups.flat()
}

export function matches(prompt: Prompt, query: string, folders: Folder[]) {
  return searchPrompts([prompt], {}, folders, query).length > 0
}

export function planImport(items: Draft[], library: Prompt[], includeDuplicates: boolean) {
  // Exact title + body, including whitespace inside the prompt. A shared title
  // by itself must never silently suppress a newer or translated version.
  const key = (p: Draft) => JSON.stringify([p.title.trim(), p.body.replace(/\r\n?/g, "\n")])
  const known = new Set(library.filter(p => p.title).map(key))
  const unique: Draft[] = []
  const duplicates: Draft[] = []
  for (const item of items) {
    const id = key(item)
    if (known.has(id)) duplicates.push(item)
    else { known.add(id); unique.push(item) }
  }
  return { items: includeDuplicates ? items : unique, duplicates }
}

// Keep a localized error readable if the language changes while the sheet is open.
export class ImportError extends Error {
  describe: () => string
  constructor(describe: () => string) {
    super(describe())
    this.describe = describe
  }
}

export function readImport(name: string, text: string): Draft[] {
  const clean = text.replace(/^\uFEFF/, "")
  if (!clean.trim()) throw new ImportError(() => t("文件中没有可导入的内容。", "The file has no content to import."))
  if (name.toLowerCase().endsWith(".json")) {
    const parsed = JSON.parse(clean) as unknown
    const list = Array.isArray(parsed) ? parsed : (parsed as { prompts?: unknown } | null)?.prompts
    if (!Array.isArray(list) || list.length === 0) throw new ImportError(() => t("JSON 需要包含非空的提示词列表。", "The JSON must contain at least one prompt."))
    return list.map((item: Record<string, unknown> | null, index) => {
      const title = item?.name ?? item?.title
      const body = item?.content ?? item?.body
      if (typeof title !== "string" || !title.trim() || typeof body !== "string" || !body.trim()) {
        throw new ImportError(() => t(`第 ${index + 1} 条提示词缺少名称或正文。`, `Prompt ${index + 1} is missing a name or text.`))
      }
      let tags: unknown = item?.tags
      if (!tags && typeof item?.tagsJSON === "string") {
        try { tags = JSON.parse(item.tagsJSON) } catch { /* optional metadata */ }
      }
      return { title: title.trim(), body, folder: "", tags: Array.isArray(tags) ? tags.join(", ") : String(tags ?? "") }
    })
  }
  return [{ title: name.replace(/\.(md|txt)$/i, "").trim() || t("导入的提示词", "Imported Prompt"), body: clean, tags: "", folder: "" }]
}
