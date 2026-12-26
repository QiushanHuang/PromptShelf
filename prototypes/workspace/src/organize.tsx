import { t } from "./i18n.ts"
import { useLanguage } from "./use-language.ts"
import { memo, useCallback, useId, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent } from "react"
import { Search, X } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { folderPath, searchPrompts, type Draft, type Folder, type Prompt } from "./library"
import "./organize.css"

type Move = { id: string; from: string; to: string }
type Selection = Map<string, string>
interface OrganizeProps {
  items: Prompt[]
  folders: Folder[]
  drafts: Record<string, Draft>
  busy: boolean
  error: string
  close: () => void
  move: (edits: Move[]) => void
}

export function organizeCandidates(items: Prompt[], drafts: Record<string, Draft>) {
  const rows = items.filter(item => item.title.trim() && !Object.hasOwn(drafts, item.id))
  return { rows, excluded: items.length - rows.length, byID: new Map(rows.map(item => [item.id, item])) }
}

// A selection records the folder that the user saw when checking the row.
// Selecting a second search result set must not overwrite an earlier snapshot.
export function checkPrompts(previous: Selection, items: Prompt[], checked: boolean) {
  const next = new Map(previous)
  for (const item of items) {
    if (!checked) next.delete(item.id)
    else if (!next.has(item.id)) next.set(item.id, item.folder)
  }
  return next
}

export function planMoves(selected: Selection, byID: Map<string, Prompt>, folders: Folder[], target: string | null) {
  // null means no choice. The empty ID is a deliberate move to 未分类.
  const missingTarget = target !== null && target !== "" && !folders.some(folder => folder.id === target)
  const conflicts = new Set<string>()
  const edits: Move[] = []
  let unchanged = 0
  for (const [id, from] of selected) {
    if (byID.get(id)?.folder !== from) conflicts.add(id)
    else if (target !== null && !missingTarget) {
      if (from === target) unchanged++
      else edits.push({ id, from, to: target })
    }
  }
  return { edits, conflicts, unchanged, missingTarget }
}

const OrganizeRow = memo(function OrganizeRow({ item, path, checked, conflict, tabStop, check, focus }: {
  item: Prompt; path: string; checked: boolean; conflict: boolean; tabStop: boolean
  check: (item: Prompt, checked: boolean) => void; focus: (id: string) => void
}) {
  useLanguage()
  return <label className="organize-row" data-conflict={conflict || undefined}>
    <input type="checkbox" checked={checked} tabIndex={tabStop ? 0 : -1}
      aria-label={item.title} aria-description={t(`当前分类 ${path}`, `Current folder ${path}`)}
      onChange={event => check(item, event.currentTarget.checked)} onFocus={() => focus(item.id)} />
    <span title={item.title}>{item.title}</span>
    <span title={path}>{path}</span>
  </label>
})

export function Organize({ items, folders, drafts, busy, error, close, move }: OrganizeProps) {
  const [query, setQuery] = useState("")
  const [selected, setSelected] = useState<Selection>(() => new Map())
  const [target, setTarget] = useState<string | null>(null)
  const [cursor, setCursor] = useState("")
  const targetID = useId()
  const all = useRef<HTMLInputElement>(null)
  const search = useRef<HTMLInputElement>(null)
  const list = useRef<HTMLDivElement>(null)
  const locale = useLanguage()
  const candidates = useMemo(() => organizeCandidates(items, drafts), [items, drafts])
  const matches = useMemo(() => searchPrompts(candidates.rows, {}, folders, query), [candidates, folders, query, locale])
  const plan = useMemo(() => planMoves(selected, candidates.byID, folders, target), [selected, candidates, folders, target])
  const count = matches.reduce((sum, item) => sum + Number(selected.has(item.id)), 0)
  const tabStop = cursor && matches.some(item => item.id === cursor) ? cursor : matches[0]?.id
  const partial = count > 0 && count < matches.length
  const blocked = busy || !plan.edits.length || plan.conflicts.size > 0
  const check = useCallback((item: Prompt, checked: boolean) => {
    setSelected(previous => checkPrompts(previous, [item], checked))
  }, [])

  useLayoutEffect(() => { if (all.current) all.current.indeterminate = partial }, [partial])
  useLayoutEffect(() => { if (list.current) list.current.scrollTop = 0 }, [query])

  function filter(text: string) {
    setQuery(text)
    setCursor("")
  }

  function navigate(event: KeyboardEvent) {
    if (busy || event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229 ||
        event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return
    const row = (event.target as HTMLElement).closest(".organize-row")
    const box = list.current
    if (!box) return
    let next: Element | null
    if (event.key === "ArrowDown") next = row ? row.nextElementSibling : box.firstElementChild
    else if (event.key === "ArrowUp") next = row ? row.previousElementSibling : box.lastElementChild
    else if (row && event.key === "Home") next = box.firstElementChild
    else if (row && event.key === "End") next = box.lastElementChild
    else return
    event.preventDefault()
    if (!next && row && event.key === "ArrowUp") search.current?.focus()
    next?.querySelector<HTMLInputElement>("input")?.focus()
  }

  function clearConflicts() {
    setSelected(previous => {
      const next = new Map(previous)
      for (const id of plan.conflicts) next.delete(id)
      return next
    })
  }

  return <div className="dialog-body" aria-busy={busy}>
    <header className="organize-heading">
      <h2>{t("批量归类", "Move Prompts")}</h2>
      {candidates.excluded > 0 && <span>{t(`已排除 ${candidates.excluded} 条草稿`, `${candidates.excluded} ${candidates.excluded === 1 ? "draft" : "drafts"} excluded`)}</span>}
    </header>
    <div className="organize-filter">
      <Search aria-hidden />
      <Input ref={search} data-dialog-focus aria-label={t("筛选可移动的提示词", "Filter prompts available to move")} placeholder={t("搜索名称、正文、标签或分类", "Search names, text, tags, or folders")}
        value={query} disabled={busy} onChange={event => filter(event.currentTarget.value)} onKeyDown={navigate} />
      {query && <Button type="button" variant="ghost" size="icon-xs" aria-label={t("清除筛选", "Clear Filter")} disabled={busy}
        onClick={() => { filter(""); search.current?.focus() }}><X /></Button>}
    </div>
    <fieldset className="organize-choices" disabled={busy} aria-label={t("选择要移动的提示词", "Select prompts to move")}>
      <div className="organize-bar">
        <label><input ref={all} type="checkbox" disabled={!matches.length}
          checked={!!matches.length && count === matches.length}
          onChange={event => {
            const checked = event.currentTarget.checked
            setSelected(previous => checkPrompts(previous, matches, checked))
          }} />
          {query.trim()
            ? t(`全选匹配的 ${matches.length} 条`, `Select Matches (${matches.length})`)
            : t(`全选 ${matches.length} 条`, `Select All (${matches.length})`)}
        </label>
        {query.trim() && count < selected.size && <span>{t(`筛选外已选 ${selected.size - count} 条`, `${selected.size - count} selected outside filter`)}</span>}
        <Button type="button" size="sm" variant="ghost" disabled={!selected.size} onClick={() => setSelected(new Map())}>
          {t("清空选择", "Deselect All")}
        </Button>
      </div>
      <div ref={list} className="organize-list" onKeyDown={navigate}
        style={{ blockSize: `${Math.min(8, Math.max(3, candidates.rows.length)) * 2.5}rem` }}>
        {matches.length === 0 && <div role="status" className="organize-empty">
          {candidates.rows.length ? t("没有匹配的提示词", "No matching prompts") : t("当前没有可移动的提示词", "No prompts available to move")}
        </div>}
        {matches.map(item => <OrganizeRow key={item.id} item={item} path={folderPath(folders, item.folder)}
          conflict={plan.conflicts.has(item.id)} checked={selected.has(item.id)} tabStop={tabStop === item.id}
          check={check} focus={setCursor} />)}
      </div>
    </fieldset>
    <div className="organize-target">
      <label htmlFor={targetID}>{t("目标分类", "Destination")}</label>
      <select id={targetID} className="native-select" value={target === null || plan.missingTarget ? "" : "id:" + target}
        disabled={busy || !candidates.rows.length} aria-invalid={plan.missingTarget}
        onChange={event => {
          const value = event.currentTarget.value
          setTarget(value.startsWith("id:") ? value.slice(3) : null)
        }}>
        <option value="" disabled>{t("选择分类", "Choose a folder")}</option>
        <option value="id:">{t("未分类", "Unfiled")}</option>
        {folders.map(folder => <option key={folder.id} value={"id:" + folder.id}>{folderPath(folders, folder.id)}</option>)}
      </select>
    </div>
    {plan.missingTarget && <div className="form-error" role="alert">{t("目标分类已移除，请重新选择。", "The destination folder was removed. Choose another folder.")}</div>}
    {plan.conflicts.size > 0 && <div className="organize-conflict form-error" role="alert">
      <span>{t(`${plan.conflicts.size} 条已更改分类或不可用。`, `${plan.conflicts.size} ${plan.conflicts.size === 1 ? "prompt has" : "prompts have"} moved or become unavailable.`)}</span>
      <Button type="button" size="sm" variant="outline" disabled={busy} onClick={clearConflicts}>{t("取消勾选这些条目", "Deselect These Prompts")}</Button>
    </div>}
    {error && <div className="form-error" role="alert">{error}</div>}
    <div className="dialog-actions">
      <span role="status" aria-atomic="true">{t(`已选 ${selected.size} 条`, `${selected.size} selected`)}
        {plan.unchanged > 0 && t(`，${plan.unchanged} 条已在目标分类`, `, ${plan.unchanged} already there`)}</span>
      <Button type="button" variant="outline" onClick={close} disabled={busy}>{t("取消", "Cancel")}</Button>
      <Button type="button" disabled={blocked} onClick={() => { if (!blocked) move(plan.edits) }}>
        {busy ? t("移动中…", "Moving…") : plan.edits.length ? t(`移动 ${plan.edits.length} 条`, `Move ${plan.edits.length}`) : t("移动", "Move")}
      </Button>
    </div>
  </div>
}
