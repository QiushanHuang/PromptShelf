import { t } from "./i18n.ts"
import { useLanguage } from "./use-language.ts"
import { memo, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type MouseEvent } from "react"
import { Pin } from "lucide-react"
import type { Draft, Folder, Prompt, Scope } from "./library"
import "./prompt-list.css"

interface PromptListProps {
  items: Prompt[]
  drafts: Record<string, Draft>
  folders: Folder[]
  selection?: string
  select: (id: string) => void
  copy: (body: string, id?: string) => Promise<boolean>
  scope: Scope
  query: string
  clear: () => void
  busy: boolean
}

const dateFormatters = new Map<string, Intl.DateTimeFormat>()
function editedDate(value: string, locale: string) {
  const date = new Date(value)
  if (!Number.isFinite(date.valueOf())) return ""
  let formatter = dateFormatters.get(locale)
  if (!formatter) {
    formatter = new Intl.DateTimeFormat(locale, { month: "short", day: "numeric" })
    dateFormatters.set(locale, formatter)
  }
  return formatter.format(date)
}

type RowProps = {
  id: string
  title: string
  body: string
  tags: string
  folder: string
  updated?: string
  pinned: boolean
  draft: boolean
  selected: boolean
  tabStop: boolean
  busy: boolean
}

// Rows take scalar display values, never the whole draft map or fresh event
// closures. A native snapshot with the same data can reuse all unchanged rows.
const PromptRow = memo(function PromptRow({ id, title, body, tags, folder, updated,
  pinned, draft, selected, tabStop, busy }: RowProps) {
  const locale = useLanguage()
  const name = title.trim() || t("未命名提示词", "Untitled Prompt")
  // Strip Markdown list/heading prefixes without damaging e.g. "client-server" or "C#".
  const excerpt = body.slice(0, 180).replace(/[\uD800-\uDBFF]$/, "")
    .replace(/^[ \t]*(?:#{1,6}|[-*+>])[ \t]+/gm, "").replace(/\s+/g, " ").trim() || t("尚无正文", "No text yet")
  const code = tags.match(/^\s*([a-z]+\d+)\s*(?=[,，]|$)/i)?.[1]?.toUpperCase()
  const english = /(?:^|[,，])\s*(?:英文|English)\s*(?=[,，]|$)/.test(tags)
  const date = updated && editedDate(updated, locale)
  const description = [pinned && t("已置顶", "Pinned"), draft && t("草稿", "Draft"), excerpt, folder, code, english && t("英文正文", "English text"), date]
    .filter(Boolean).join(t("，", ", "))
  return <div role="listitem" className="row-wrap" data-prompt-id={id}>
    <button type="button" className="prompt-row" aria-pressed={selected} tabIndex={tabStop ? 0 : -1}
      title={name} aria-label={name} aria-description={description} disabled={busy}>
      <span className="row-top">
        <span className="row-title">{name}</span>
        {pinned && <Pin className="pin-mark" aria-label={t("已置顶", "Pinned")} />}
        {draft && <span className="draft-dot" aria-label={t("草稿", "Draft")} />}
      </span>
      <span className="row-excerpt">{excerpt}</span>
      {(folder || code || english || date) && <span className="row-meta">
        {folder && <span className="row-folder">{folder}</span>}
        {code && <span className="row-code">{code}</span>}
        {english && <span className="row-english" title={t("英文正文", "English text")}>EN</span>}
        {date && <time dateTime={updated}>{date}</time>}
      </span>}
    </button>
    <button type="button" className="row-copy-action" aria-label={t(`复制 ${title || "草稿"}`, `Copy ${title || "draft"}`)}
      title={t("复制正文", "Copy Text")} tabIndex={tabStop ? 0 : -1} disabled={busy || !body.trim()} />
  </div>
})

export function listDestination(key: string, index: number, count: number, page: number) {
  if (index < 0 || index >= count) return null
  switch (key) {
    case "ArrowDown": return Math.min(count - 1, index + 1)
    case "ArrowUp": return Math.max(0, index - 1)
    case "Home": return 0
    case "End": return count - 1
    case "PageDown": return Math.min(count - 1, index + page)
    case "PageUp": return Math.max(0, index - page)
    default: return null
  }
}

// Resolve the exact current draft at activation time. Newly created drafts
// have no saved row to include in usage statistics.
export function listCopyTarget(items: Prompt[], drafts: Record<string, Draft>, id: string) {
  const item = items.find((entry) => entry.id === id)
  if (!item) return
  const body = drafts[id]?.body ?? item.body
  if (body.trim()) return { body, id: item.title ? id : undefined }
}

// Keep the immutable rows for a result set. While editing, only the active
// draft(s) and selection need new React elements, even for a thousand records.
export function prepareRows(items: Prompt[], folders: Folder[], scope: Scope, busy: boolean) {
  const labels = new Map(folders.map((f) => [f.id, f.name]))
  const currentFolder = scope.startsWith("folder:") ? scope.slice(7) : ""
  const indexes = new Map<string, number>()
  function render(item: Prompt, draft?: Draft, selected = false, tabStop = false) {
    const entry = draft ?? item
    const sameFolder = (currentFolder !== "" && entry.folder === currentFolder) || (!entry.folder && scope === "unfiled")
    const folder = sameFolder ? "" : labels.get(entry.folder) ?? t("未分类", "Unfiled")
    return <PromptRow key={item.id} id={item.id} pinned={item.pinned} draft={!!draft}
      title={entry.title} body={entry.body} tags={entry.tags} folder={folder}
      updated={scope === "recent" ? item.updated : undefined} busy={busy}
      selected={selected} tabStop={tabStop} />
  }
  const rows = items.map((item, i) => {
    indexes.set(item.id, i)
    return render(item)
  })
  function project(drafts: Record<string, Draft>, active?: string, tabStop?: string) {
    const changed = new Set(Object.keys(drafts))
    if (active) changed.add(active)
    if (tabStop) changed.add(tabStop)
    const result = rows.slice()
    for (const id of changed) {
      const position = indexes.get(id)
      if (position === undefined) continue
      result[position] = render(items[position], drafts[id], id === active, id === tabStop)
    }
    return result
  }
  return { indexes, project }
}

export function PromptList({ items, drafts, folders, selection, select, copy, scope, query, clear, busy }: PromptListProps) {
  const content = useRef<HTMLDivElement>(null)
  const locale = useLanguage()
  const base = useMemo(() => prepareRows(items, folders, scope, busy), [items, folders, scope, busy, locale])
  const index = selection ? base.indexes.get(selection) ?? 0 : 0
  const active = items[index]?.id
  // Narrow layouts replace the list with the editor when a row is activated.
  // Let keyboard users move focus there before opening with Enter or Space.
  const [cursor, setCursor] = useState<string>()
  const tabStop = cursor && base.indexes.has(cursor) ? cursor : active
  const rows = useMemo(() => base.project(drafts, active, tabStop), [base, drafts, active, tabStop])

  useLayoutEffect(() => {
    const row = content.current?.children[index]
    if (active && row) row.scrollIntoView({ block: "nearest", behavior: "instant" })
  }, [active, index, scope, query])

  function activate(event: MouseEvent<HTMLDivElement>) {
    const button = (event.target as Element).closest("button")
    if (!button || button.disabled || busy) return
    const id = button.closest<HTMLElement>(".row-wrap")?.dataset.promptId
    if (!id) return
    if (button.classList.contains("row-copy-action")) {
      const target = listCopyTarget(items, drafts, id)
      if (target) void copy(target.body, target.id)
    } else select(id)
  }

  function navigate(event: KeyboardEvent<HTMLDivElement>) {
    if (busy || event.defaultPrevented || event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229 ||
        event.ctrlKey || event.altKey || event.shiftKey) return
    let key = event.key
    if (event.metaKey) {
      if (key === "ArrowUp") key = "Home"
      else if (key === "ArrowDown") key = "End"
      else return
    }
    const list = event.currentTarget
    const row = (event.target as Element).closest<HTMLElement>(".row-wrap")
    if (!row) return
    const origin = base.indexes.get(row.dataset.promptId ?? "") ?? -1
    const page = key.startsWith("Page") ? Math.max(1, Math.floor(list.clientHeight / Math.max(row.offsetHeight, 1))) : 1
    const next = listDestination(key, origin, items.length, page)
    if (next === null) return
    event.preventDefault()
    if (next === origin || !items[next]) return
    const target = list.children[next]?.querySelector<HTMLButtonElement>(".prompt-row")
    if (!target) return
    target.focus({ preventScroll: true })
    if (list.closest(".compact-pane")) {
      setCursor(items[next].id)
      target.scrollIntoView({ block: "nearest", behavior: "instant" })
    } else select(items[next].id)
  }

  if (!items.length) return <div className="list-content" ref={content}>
    <div className="list-empty">
      <span role="status">{query ? t("没有匹配的提示词", "No matching prompts") : scope === "drafts" ? t("暂无草稿", "No drafts yet") : t("暂无提示词", "No prompts yet")}</span>
      {query && <button type="button" onClick={clear}>{t("清除筛选", "Clear Filter")}</button>}
    </div>
  </div>

  return <div className="list-content" role="list" aria-label={t("提示词", "Prompts")} ref={content}
    onClick={activate} onKeyDown={navigate}
    onBlur={(event) => { if (cursor && !event.currentTarget.contains(event.relatedTarget)) setCursor(undefined) }}>
    {rows}
  </div>
}
