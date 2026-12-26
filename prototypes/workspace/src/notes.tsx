import { t } from "./i18n.ts"
import { useLanguage } from "./use-language.ts"
import { Component, memo, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode, type RefObject } from "react"
import { Braces, Check, Columns3, Copy, FolderClosed, PanelRightOpen, Pin, Rows3, Save } from "lucide-react"
import { Button } from "@/components/ui/button"
import type { Draft, Folder, Prompt } from "./library"
import { initialCards, notePaths, NoteViewport, orderChanged, textOffsetAt } from "./note-viewport"
import { FillDialog, type Preferences } from "./writing-desk"
import { variablesIn } from "./templates"
import "./notes.css"
import "./notes-render.css"

const growsNatively = typeof CSS !== "undefined" && CSS.supports("field-sizing", "content")

export type LibraryMode = "split" | "notes"
export type NoteJump = { id: string; focusTitle: boolean }

export function ViewSwitcher({ mode, change }: { mode: LibraryMode; change: (mode: LibraryMode) => void }) {
  return <div className="library-switch" role="group" aria-label={t("提示词展示方式", "Prompt view")}>
    <Button variant="ghost" size="sm" aria-pressed={mode === "split"} aria-label={t("分栏编辑", "Split View")}
      title={t("分栏编辑", "Split View")} onClick={() => change("split")}><Columns3 /><span>{t("分栏", "Split")}</span></Button>
    <Button variant="ghost" size="sm" aria-pressed={mode === "notes"} aria-label={t("连续浏览", "Browse")}
      title={t("连续浏览", "Browse")} onClick={() => change("notes")}><Rows3 /><span>{t("浏览", "Browse")}</span></Button>
  </div>
}

interface Actions {
  select: (item: Prompt) => void
  edit: (item: Prompt, draft: Draft) => void
  onComposition: (id: string, active: boolean) => void
  save: (item: Prompt) => void
  copy: (body: string, id?: string) => Promise<boolean>
  pin: (item: Prompt) => void
  open: (item: Prompt) => void
}

interface NotesProps extends Actions {
  currentFolder: string
  items: Prompt[]
  folders: Folder[]
  drafts: Record<string, Draft>
  checkpoint: Record<string, string>
  selection?: string
  busy: boolean
  preferences: Preferences
  jump: NoteJump | null
  filterKey: string
  header: ReactNode
  empty: ReactNode
}

export function NotesView({ items, folders, currentFolder, drafts, checkpoint, selection, busy, preferences, jump, filterKey,
  header, empty, ...actions }: NotesProps) {
  const scroll = useRef<HTMLDivElement>(null)
  const [viewport] = useState(() => typeof IntersectionObserver === "function" ? new NoteViewport() : null)
  const pathFor = useMemo(() => notePaths(folders), [folders])
  const folderNames = useMemo(() => new Map(folders.map(row => [row.id, row.name])), [folders])
  // Each keystroke should only render its own note, even with a full library.
  const current = useRef(actions)
  useLayoutEffect(() => { current.current = actions })
  const handlers = useMemo<Actions>(() => ({
    select: (item) => current.current.select(item),
    edit: (item, draft) => current.current.edit(item, draft),
    onComposition: (id, active) => current.current.onComposition(id, active),
    save: (item) => current.current.save(item),
    copy: (body, id) => current.current.copy(body, id),
    pin: (item) => current.current.pin(item),
    open: (item) => current.current.open(item),
  }), [])
  return <section className="notes-pane" aria-label={t("连续浏览提示词", "Browse prompts")}>
    {header && <div className="notes-toolbar">{header}</div>}
    <div className="notes-scroll" ref={scroll} tabIndex={0} aria-label={t("提示词全文", "Full prompt text")}>
      {items.length === 0 ? empty : <div className="notes-stack" style={{
        "--note-size": `${(Number(preferences.font) - 1) / 16}rem`,
        "--note-leading": preferences.spacious ? 1.55 : 1.4,
      } as React.CSSProperties}>
        {items.map((item, index) => {
          const folder = drafts[item.id]?.folder ?? item.folder
          return <Note key={item.id} item={item} draft={drafts[item.id]}
            selected={selection === item.id} status={checkpoint[item.id]} busy={busy}
            watch={index < initialCards || jump?.id === item.id ? undefined : viewport?.watch}
            path={currentFolder && currentFolder === folder ? "" : pathFor(folder)}
            leaf={folderNames.get(folder)} {...handlers} />
        })}
      </div>}
    </div>
    <ReadingPosition scroll={scroll} items={items} selection={selection} filterKey={filterKey} jump={jump} />
  </section>
}

type PositionProps = Pick<NotesProps, "items" | "selection" | "filterKey" | "jump"> & {
  scroll: RefObject<HTMLDivElement | null>
}
type Anchor = { id: string; offset: number } | null

// A layout effect's cleanup may already see reordered DOM. React's pre-commit
// snapshot reads the old position while it is still valid, only for real moves.
class ReadingPosition extends Component<PositionProps, object, Anchor> {
  private delivered: NoteJump | null = null

  getSnapshotBeforeUpdate(previous: PositionProps): Anchor {
    const { filterKey, jump, items, scroll } = this.props
    const list = scroll.current
    if (!list || !previous.selection || filterKey !== previous.filterKey || jump !== previous.jump
      || !orderChanged(previous.items, items)) return null
    const active = list.ownerDocument.getElementById("note-" + previous.selection)
    if (!active) return null
    const { top, bottom } = active.getBoundingClientRect()
    const bounds = list.getBoundingClientRect()
    return bottom > bounds.top && top < bounds.bottom ? { id: active.id, offset: top } : null
  }

  componentDidMount() { this.restore(null) }

  componentDidUpdate(previous: PositionProps, _state: object, anchor?: Anchor) {
    const list = this.props.scroll.current
    if (list && previous.filterKey !== this.props.filterKey) list.scrollTop = 0
    this.restore(anchor ?? null)
  }

  private restore(anchor: Anchor) {
    const { jump, scroll } = this.props
    const list = scroll.current
    if (!list) return
    if (jump && jump !== this.delivered) {
      const card = list.ownerDocument.getElementById("note-" + jump.id)
      if (!card) return
      this.delivered = jump
      // A tall result approached from below must reveal its beginning.
      const tall = card.offsetHeight > list.clientHeight
      card.scrollIntoView({ block: tall || jump.focusTitle ? "start" : "nearest", behavior: "instant" })
      if (jump.focusTitle) card.querySelector<HTMLTextAreaElement>(".note-title textarea")?.focus({ preventScroll: true })
    } else if (anchor) {
      const card = list.ownerDocument.getElementById(anchor.id)
      if (card) list.scrollTop += card.getBoundingClientRect().top - anchor.offset
    }
  }

  render() { return null }
}

type NoteProps = Actions & {
  item: Prompt; draft?: Draft; path: string; leaf?: string; selected: boolean; status?: string; busy: boolean
  watch?: NoteViewport["watch"]
}

const Note = memo(function Note({ item, draft, path, leaf, selected, status, busy, select, edit, onComposition,
  save, copy, pin, open, watch }: NoteProps) {
  const locale = useLanguage()
  const entry = draft ?? item
  const title = entry.title.trim() || t("未命名提示词", "Untitled Prompt")
  const bodyRef = useRef<HTMLTextAreaElement>(null)
  const titleRef = useRef<HTMLTextAreaElement>(null)
  const [near, setNear] = useState(false)
  const [filling, setFilling] = useState(false)
  const [focused, setFocused] = useState(false)
  const live = !watch || near || focused || selected || !!draft || filling
  const fields = useMemo(() => entry.body.includes("{{") ? variablesIn(entry.body) : [], [entry.body])
  const observe = useCallback((node: HTMLElement | null) => {
    if (node) return watch?.(node, setNear)
  }, [watch])
  const requested = useRef<{ title: boolean; offset?: number } | null>(null)
  const activatedByPointer = useRef(false)
  useLayoutEffect(() => {
    const request = requested.current
    if (!live || !request) return
    requested.current = null
    const field = request.title ? titleRef.current : bodyRef.current
    field?.focus({ preventScroll: true })
    if (request.offset !== undefined) field?.setSelectionRange(request.offset, request.offset)
  }, [live])
  const [copied, setCopied] = useState(false)
  const saving = status === "pending" || status === "saving"
  const error = draft && !saving && status !== "saved" ? status : undefined
  const recovered = Boolean(draft && status === "saved" && entry.title.trim() && entry.body.trim())
  const tags = entry.tags.split(/[,，]/).map((part) => part.trim()).filter(Boolean)
  const code = /^[a-z]+[0-9]+$/i.test(tags[0]) ? tags[0] : ""
  const label = tags.some(tag => tag === "英文" || tag === "English") ? [code, t("英文", "English")].filter(Boolean).join(" · ")
    : tags.slice(0, code ? 2 : 1).join(" · ")
  // Both fields share one composition session. WebKit may omit compositionend
  // when the user changes views or removes the focused note from the results.
  const finishComposition = useRef<(() => void) | null>(null)
  function endComposition() {
    finishComposition.current?.()
    finishComposition.current = null
  }
  useLayoutEffect(() => endComposition, [])
  useEffect(() => {
    if (!copied) return
    const timer = setTimeout(() => setCopied(false), 1500)
    return () => clearTimeout(timer)
  }, [copied])
  return <article id={"note-" + item.id} className="note" data-selected={selected} aria-label={title}
    ref={observe} tabIndex={live ? undefined : 0}
    onPointerDown={(event) => {
      activatedByPointer.current = false
      if (live || event.pointerType !== "mouse" || event.button !== 0) return
      // Scrolling by a large distance and clicking in the same frame must
      // still place the caret on the requested character with the first click.
      const text = (event.target as Element).closest<HTMLElement>(".note-static")
      requested.current = {
        title: !!text?.classList.contains("note-title"),
        offset: text ? textOffsetAt(text, event.clientX, event.clientY) : undefined,
      }
      event.preventDefault()
      activatedByPointer.current = true
      setFocused(true)
    }}
    onFocusCapture={() => {
      if (!live) requested.current = { title: true }
      setFocused(true)
      select(item)
    }}
    onCompositionStart={() => {
      onComposition(item.id, true)
      finishComposition.current = () => onComposition(item.id, false)
    }}
    onCompositionEnd={endComposition} onBlur={(event) => {
      endComposition()
      if (!event.currentTarget.contains(event.relatedTarget)) setFocused(false)
    }}
    onClick={(event) => {
      if ((event.target as Element).closest("dialog")) return
      if (activatedByPointer.current && event.detail) return
      if ((event.target as Element).closest("button,textarea")) return
      if (window.getSelection()?.toString()) return
      if (!live) {
        requested.current = { title: !!(event.target as Element).closest(".note-title") }
        setFocused(true)
        return
      }
      select(item)
      bodyRef.current?.focus({ preventScroll: true })
    }}>
    <div className="note-header">
      {live ? <GrowingText title value={entry.title} inputRef={titleRef} label={t(`标题 · ${title}`, `Name · ${title}`)} readOnly={busy}
        change={(value) => edit(item, { ...entry, title: value })} enter={() => bodyRef.current?.focus()} />
        : <h2 className="note-title note-static">{title}</h2>}
      {(path || label) && <div className="note-meta">
        {path && <span className="note-folder" data-static={live ? undefined : true} title={path}>
          {live && <FolderClosed aria-hidden />}<span>{locale === "en" && leaf ? leaf : path}</span>
        </span>}
        {label && <span className="note-tags" title={tags.join(t("、", ", "))}>{label}</span>}
      </div>}
      {!live ? <div aria-hidden="true" className="note-actions note-reserved">
        <span className="note-status" />{fields.length>0 && <span className="w-8" />}<span className="note-copy" />
      </div> : <div className="note-actions">
        <span className="note-status" role={selected && !recovered ? "status" : undefined}>
          {recovered ? <Button size="icon-sm" variant="ghost" disabled={busy} title={t("保存草稿到提示词库", "Save Draft to Library")}
            aria-label={t(`保存草稿「${title}」到提示词库`, `Save the draft of “${title}” to the library`)} onClick={() => save(item)}><Save /></Button>
            : draft && !error && (saving ? t("保存中", "Saving") : <span title={t("补全标题和正文后自动保存", "Add a name and text to save automatically")}>{t("草稿", "Draft")}</span>)}
        </span>
        {fields.length > 0 && <Button size="icon-sm" variant="ghost" title={t("填写变量", "Fill Variables")}
          aria-label={t(`填写「${title}」的变量`, `Fill variables in “${title}”`)} onClick={() => { select(item); setFilling(true) }}><Braces /></Button>}
        {item.title && <Button size="icon-sm" variant="ghost" aria-label={item.pinned ? t(`取消置顶「${title}」`, `Unpin “${title}”`) : t(`置顶「${title}」`, `Pin “${title}”`)}
          title={item.pinned ? t("取消置顶", "Unpin") : t("置顶", "Pin")} aria-pressed={item.pinned}
          disabled={busy} onClick={() => { select(item); pin(item) }}><Pin fill={item.pinned ? "currentColor" : "none"} /></Button>}
        <Button size="icon-sm" variant="ghost" title={t("在分栏中编辑", "Edit in Split View")} aria-label={t(`在分栏中编辑「${title}」`, `Edit “${title}” in Split View`)}
          onClick={() => open(item)}><PanelRightOpen /></Button>
        <Button className="note-copy" size="sm" variant="outline" disabled={!entry.body.trim()} title={t("复制正文 ⌘↵", "Copy Text ⌘↵")}
          aria-label={t(`复制「${title}」的全文`, `Copy full text of “${title}”`)} onClick={async () => {
            select(item)
            setCopied(await copy(entry.body, item.title ? item.id : undefined))
          }}>{copied ? <Check /> : <Copy />}<span>{copied ? t("已复制", "Copied") : t("复制", "Copy")}</span></Button>
      </div>}
    </div>
    {error && <div className="note-error" role="alert">
      <span>{t("自动保存失败", "Autosave failed")} · {error}</span>
      <Button size="sm" variant="outline" disabled={busy}
        aria-label={t(`重试保存「${title}」`, `Retry saving “${title}”`)} onClick={() => save(item)}>{t("重试", "Retry")}</Button>
    </div>}
    {live ? <GrowingText value={entry.body} label={t(`正文 · ${title}`, `Text · ${title}`)} readOnly={busy} inputRef={bodyRef}
      change={(value) => edit(item, { ...entry, body: value })} />
      : <p className="note-body note-static">{entry.body}</p>}
    {filling && <FillDialog fields={fields} body={entry.body} close={() => setFilling(false)}
      copy={async text => {
        const ok = await copy(text, item.title ? item.id : undefined)
        setCopied(ok)
        return ok
      }} />}
  </article>
})

// Older WebKit uses the original wrapping mirror. Modern engines can size
// the native textarea directly, with no duplicated body or per-key measuring.
function GrowingText({ title, inputRef, value, label, readOnly, change, enter }: {
  title?: boolean; inputRef?: RefObject<HTMLTextAreaElement | null>; value: string; label: string
  readOnly: boolean; change: (value: string) => void; enter?: () => void
}) {
  // The database trims titles. A pause between English words must not
  // remove the trailing space from the field that still has focus.
  const [rawTitle, setRawTitle] = useState<string>()
  const displayed = title && rawTitle?.trim() === value.trim() ? rawTitle : value
  return <div className={title ? "note-field note-title" : "note-field note-body"}>
    {!growsNatively && <div aria-hidden="true">{displayed + "\u200b"}</div>}
    <textarea rows={1} aria-label={label} spellCheck={false} readOnly={readOnly} ref={inputRef}
      placeholder={title ? t("提示词名称", "Prompt name") : t("写下你的提示词…", "Write your prompt…")} value={displayed} onBlur={() => setRawTitle(undefined)}
      onKeyDown={(event) => {
        if (event.key === "Enter" && enter && !event.nativeEvent.isComposing && event.nativeEvent.keyCode !== 229) {
          event.preventDefault()
          enter()
        }
      }}
      onChange={(event) => {
        const next = title ? event.target.value.replace(/[\r\n]+/g, " ") : event.target.value
        if (title) setRawTitle(next)
        change(next)
      }} />
  </div>
}
