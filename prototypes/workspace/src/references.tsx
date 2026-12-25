import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from "react"
import {
  ArrowLeft, ArrowUpRight, BookOpen, Bookmark, Check, Copy, FilePlus2, FileText, Globe,
  Link2, ListChecks, NotebookText, Pencil, Plus, Puzzle, Search, SearchX, Share2, Wrench, X,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { Empty, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"
import { Field, FieldError, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Select, SelectContent, SelectGroup, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Textarea } from "@/components/ui/textarea"
import { native } from "./native"
import { newID } from "./library"
import "./references.css"

type Reference = {
  id: string; title: string; kind: string; summary: string; tags: string[]; note: string
  prompt: string; links: string[][]; steps: string[]; source: string; sourceAnchor: string
}

const types = {
  skill: { label: "技能", icon: Puzzle },
  tool: { label: "工具", icon: Wrench },
  prompt: { label: "提示词", icon: FileText },
  web: { label: "网页", icon: Globe },
  share: { label: "分享", icon: Share2 },
  tech: { label: "技术指南", icon: BookOpen },
  guide: { label: "流程", icon: ListChecks },
  source: { label: "原文", icon: NotebookText },
}

function typeInfo(kind: string) {
  return types[kind as keyof typeof types] ?? { label: kind, icon: Bookmark }
}

function webAddress(value: string) {
  if (!/^https?:\/\/[^/\s]+/i.test(value) || /\s/.test(value)) return
  try {
    const url = new URL(value)
    return ["https:", "http:"].includes(url.protocol) && !url.username && !url.password ? url : undefined
  } catch { return undefined }
}

function emptyReference(kind: string): Reference {
  return {
    id: newID(), title: "", kind: kind === "all" ? "skill" : kind,
    summary: "", tags: [], note: "", prompt: "", links: [], steps: [], source: "手动收录", sourceAnchor: "",
  }
}

function searchText(item: Reference) {
  return [item.title, item.summary, ...item.tags, item.note, item.prompt, ...item.steps,
    item.source, ...item.links.flat()].join(" ").toLocaleLowerCase()
}

type ReferenceProps = {
  jump?: { id:string } | null
  feedback: (message: string) => void
  addPrompt: (title: string, body: string) => void
  hidden: boolean
  onEditing: (dirty: boolean) => void
}

export function References({ feedback, addPrompt, hidden, onEditing, jump }: ReferenceProps) {
  const [loaded, setLoaded] = useState(false)
  const [entries, setEntries] = useState<Reference[]>([])
  const lastJump = useRef<{id: string} | null>(null)
  const [query, setQuery] = useState("")
  const [kind, setKind] = useState("all")
  const [selected, setSelected] = useState("")
  const [editing, setEditing] = useState<Reference | null>(null)
  const [mode, setMode] = useState<"list" | "detail">("list")
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState("")
  const [retry, setRetry] = useState(0)
  const resultsRef = useRef<HTMLDivElement>(null)
  const searchRef = useRef<HTMLInputElement>(null)
  const detailsRef = useRef<HTMLElement>(null)

  useEffect(() => {
    if (hidden || loaded) return
    let active = true
    setLoading(true)
    setLoadError("")
    native<Reference[]>("references").then((records) => {
      if (!active) return
      setEntries(records)
      setLoaded(true)
    }).catch((error) => {
      if (active) setLoadError(String(error))
    }).finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [hidden, retry, loaded])

  const index = useMemo(() => entries.map((item) => ({ item, text: searchText(item) })), [entries])
  const words = useMemo(() => query.trim().toLocaleLowerCase().split(/\s+/).filter(Boolean), [query])
  const matches = useMemo(() => index.filter(({ text }) =>
    words.every((word) => text.includes(word))).map(({ item }) => item), [index, words])
  const results = useMemo(() => kind === "all" ? matches : matches.filter((item) => item.kind === kind), [matches, kind])
  const counts = useMemo(() => {
    const totals = new Map<string, number>()
    for (const item of matches) totals.set(item.kind, (totals.get(item.kind) ?? 0) + 1)
    return totals
  }, [matches])
  const current = results.find((item) => item.id === selected) ?? results[0]

  useEffect(() => {
    if (hidden || editing) return
    resultsRef.current?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: "nearest" })
  }, [hidden, editing, current?.id, query, kind])

  useEffect(() => {
    if (hidden || !loaded || !jump || lastJump.current === jump || editing) return
    lastJump.current = jump
    setKind("all")
    setQuery("")
    setSelected(jump.id)
    setMode("detail")
  }, [hidden, loaded, jump, editing])

  function select(id: string) {
    setSelected(id)
    setMode("detail")
    requestAnimationFrame(() => {
      if (!resultsRef.current?.getClientRects().length) detailsRef.current?.focus({ preventScroll: true })
    })
  }

  function moveThroughResults(event: KeyboardEvent<HTMLDivElement>) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.nativeEvent.isComposing) return
    const position = results.findIndex((entry) => entry.id === current?.id)
    if (position < 0) return
    let target: number
    switch (event.key) {
      case "ArrowDown": target = Math.min(results.length - 1, position + 1); break
      case "ArrowUp": target = Math.max(0, position - 1); break
      case "Home": target = 0; break
      case "End": target = results.length - 1; break
      default: return
    }
    event.preventDefault()
    setSelected(results[target].id)
    resultsRef.current?.querySelectorAll("button")[target]?.focus()
  }

  function showList() {
    setMode("list")
    requestAnimationFrame(() => resultsRef.current?.querySelector<HTMLButtonElement>('[aria-current="true"]')?.focus())
  }

  function searchTag(tag: string) {
    setKind("all")
    setQuery(tag)
    setMode("list")
    requestAnimationFrame(() => searchRef.current?.focus())
  }

  function editorClosed(record?: Reference) {
    setEditing(null)
    onEditing(false)
    if (record) {
      setEntries((previous) => previous.some((item) => item.id === record.id)
        ? previous.map((item) => item.id === record.id ? record : item)
        : [record, ...previous])
      if (kind !== "all" && record.kind !== kind) setKind("all")
      const savedText = searchText(record)
      if (!words.every((word) => savedText.includes(word))) setQuery("")
      setSelected(record.id)
      setMode("detail")
      feedback("已保存到资料库")
    }
  }

  if (hidden && !editing) return null
  return <section className="references-pane" hidden={hidden} aria-label="资料库" data-view={editing ? "edit" : mode}>
    <header className="ref-header">
      <div className="ref-header-title">
        <h1>资料库</h1>
        {loaded && <span aria-label={`${entries.length} 条资料`}>{entries.length}</span>}
      </div>
      <div className="ref-header-actions">
        <Button size="sm" disabled={Boolean(editing) || !loaded} onClick={() => setEditing(emptyReference(kind))}>
          <Plus data-icon="inline-start" />新增资料
        </Button>
      </div>
    </header>
    {loading ? <div role="status" className="ref-loading">正在读取资料…</div> :
      loadError ? <Empty role="alert">
        <EmptyHeader><EmptyTitle>无法读取资料库</EmptyTitle></EmptyHeader>
        <p>{loadError}</p>
        <Button variant="outline" onClick={() => setRetry((value) => value + 1)}>重新读取</Button>
      </Empty> :
      loaded && !entries.length && !editing ? <Empty>
        <EmptyHeader><EmptyTitle>还没有收录资料</EmptyTitle></EmptyHeader>
        <Button onClick={() => setEditing(emptyReference("skill"))}><Plus />记录第一项技能</Button>
      </Empty> : <div className="ref-split">
        <aside className="ref-index" aria-label="查找资料">
          <div className="ref-filters">
            <div className="ref-query">
              <Search aria-hidden />
              <Input placeholder="搜索资料" aria-label="搜索资料" ref={searchRef} value={query}
                disabled={Boolean(editing)} onChange={(e) => setQuery(e.target.value)}
                onKeyDown={(e) => {
                  if (e.nativeEvent.isComposing || e.nativeEvent.keyCode === 229) return
                  if (e.key === "Escape") setQuery("")
                  if (e.key === "ArrowDown" && current) {
                    e.preventDefault()
                    resultsRef.current?.querySelector<HTMLButtonElement>('[aria-current="true"]')?.focus()
                  }
                }} />
              {query && <Button size="icon-xs" variant="ghost" aria-label="清除搜索" disabled={Boolean(editing)}
                onClick={() => { setQuery(""); searchRef.current?.focus() }}><X /></Button>}
            </div>
            <div className="ref-filter-row">
              <Select value={kind} onValueChange={setKind} disabled={Boolean(editing)}>
                <SelectTrigger size="sm" aria-label="资料类型">
                  <SelectValue>{kind === "all" ? "全部类型" : typeInfo(kind).label}</SelectValue>
                </SelectTrigger>
                <SelectContent><SelectGroup>
                  <SelectItem value="all">全部类型 · {matches.length}</SelectItem>
                  {Object.entries(types).map(([key, { label }]) =>
                    <SelectItem key={key} value={key}>{label} · {counts.get(key) ?? 0}</SelectItem>)}
                </SelectGroup></SelectContent>
              </Select>
              <span role="status" aria-live="polite">{results.length} 条</span>
            </div>
          </div>
          <div className="ref-results" ref={resultsRef} onKeyDown={moveThroughResults}>
            {results.map((item) => {
              const { icon: Icon, label } = typeInfo(item.kind)
              const active = current?.id === item.id
              return <button key={item.id} className="ref-row" type="button" tabIndex={active ? 0 : -1}
                title={item.title} aria-current={active ? "true" : undefined} disabled={Boolean(editing)}
                onClick={() => select(item.id)}>
                <Icon aria-hidden />
                <span className="ref-row-copy"><strong>{item.title}</strong>
                  <span>{label}{item.source ? ` · ${item.source}` : ""}</span>
                </span>
              </button>
            })}
            {!results.length && <Empty className="ref-no-matches">
              <EmptyHeader><EmptyMedia variant="icon"><SearchX /></EmptyMedia>
                <EmptyTitle>{entries.length ? "没有匹配的资料" : "资料库为空"}</EmptyTitle>
              </EmptyHeader>
              {entries.length > 0 && <Button variant="outline" size="sm" disabled={Boolean(editing)}
                onClick={() => searchTag("")}>清除筛选</Button>}
            </Empty>}
          </div>
        </aside>
        {editing ? <ReferenceEditor original={editing} existing={entries.some((item) => item.id === editing.id)}
          hidden={hidden} onEditing={onEditing} close={editorClosed} /> :
          current ? <article key={current.id} aria-label={current.title} tabIndex={-1} ref={detailsRef} className="ref-detail">
            <ReferenceDetail entry={current} edit={() => setEditing(current)} feedback={feedback}
              addPrompt={addPrompt} onBack={showList} onTag={searchTag} />
          </article> : <div className="ref-empty-detail" aria-hidden />}
      </div>}
  </section>
}

function ReferenceDetail({ entry, edit, feedback, addPrompt, onBack, onTag }: {
  entry: Reference; edit: () => void; feedback: ReferenceProps["feedback"]
  addPrompt: ReferenceProps["addPrompt"]; onBack: () => void; onTag: (tag: string) => void
}) {
  const [copied, setCopied] = useState(false)
  const firstSource = entry.links.find(([, url]) => webAddress(url))
  const { icon: Icon, label } = typeInfo(entry.kind)

  useEffect(() => {
    if (!copied) return
    const timer = window.setTimeout(() => setCopied(false), 1600)
    return () => window.clearTimeout(timer)
  }, [copied])

  async function copy() {
    try {
      await native("copy", { text: entry.prompt })
      setCopied(true)
      feedback("已复制提示词")
    } catch (error) { feedback(String(error)) }
  }

  async function open(url: string) {
    if (!webAddress(url)) { feedback("来源网址无效，请编辑后重试。"); return }
    try { await native("openURL", { text: url }) }
    catch (error) { feedback(String(error)) }
  }

  return <>
    <div className="ref-detail-bar">
      <Button className="ref-back" variant="ghost" size="sm" onClick={onBack}>
        <ArrowLeft data-icon="inline-start" />资料列表
      </Button>
      <div className="ref-record-kind"><Icon aria-hidden />{label}</div>
      <div className="ref-detail-actions">
        <Button size="sm" variant="ghost" onClick={edit}><Pencil data-icon="inline-start" />编辑</Button>
        {entry.prompt ? <>
          <Button size="sm" variant="outline" onClick={() => addPrompt(entry.title, entry.prompt)}>
            <FilePlus2 data-icon="inline-start" />收录为提示词
          </Button>
          <Button size="sm" onClick={() => void copy()}>
            {copied ? <Check data-icon="inline-start" /> : <Copy data-icon="inline-start" />}{copied ? "已复制" : "复制"}
          </Button>
        </> : firstSource && <Button size="sm" variant="outline" title={firstSource[1]}
          onClick={() => void open(firstSource[1])}>
          <ArrowUpRight data-icon="inline-start" />打开来源
        </Button>}
      </div>
    </div>
    <div className="ref-reader">
      <div className="ref-reading-column">
        <div className="ref-intro">
          <h2>{entry.title}</h2>
          {entry.summary && <p>{entry.summary}</p>}
          {entry.tags.length > 0 && <div className="ref-tags">
            {entry.tags.map((tag, index) => <button key={index} type="button" onClick={() => onTag(tag)}
              aria-label={`筛选标签“${tag}”`}>{tag}</button>)}
          </div>}
        </div>
        {entry.prompt && <section className="ref-text-section">
          <h3>提示词</h3>
          <pre>{entry.prompt}</pre>
        </section>}
        {entry.note && <section className="ref-text-section">
          <h3>记录</h3>
          <div className="ref-notes">{entry.note}</div>
        </section>}
        {entry.steps.length > 0 && <section className="ref-text-section">
          <h3>使用步骤</h3>
          <ol>{entry.steps.map((step, i) => <li key={i}>{step}</li>)}</ol>
        </section>}
        {entry.links.length > 0 && <section className="ref-text-section">
          <h3>来源链接</h3>
          <div className="ref-sources">
            {entry.links.map(([title, url, note], i) => <button key={i} type="button" className="ref-source"
              onClick={() => void open(url)} title={url}>
              <Link2 aria-hidden />
              <span><strong>{title || webAddress(url)?.hostname || url}</strong>
                <span>{[webAddress(url)?.hostname, note].filter(Boolean).join(" · ")}</span>
              </span>
              <ArrowUpRight aria-hidden />
            </button>)}
          </div>
        </section>}
      </div>
    </div>
  </>
}

function draftFor(reference: Reference) {
  return {
    title: reference.title,
    kind: reference.kind,
    url: reference.links[0]?.[1] ?? "",
    tags: reference.tags.join(", "),
    summary: reference.summary,
    note: reference.note,
    prompt: reference.prompt,
    steps: reference.steps.join("\n"),
  }
}

function ReferenceEditor({ original, existing, hidden, onEditing, close }: {
  original: Reference; existing: boolean; hidden: boolean
  onEditing: ReferenceProps["onEditing"]; close: (record?: Reference) => void
}) {
  const initial = useMemo(() => draftFor(original), [original])
  const [fields, setFields] = useState(initial)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState("")
  const [invalidLink, setInvalidLink] = useState(false)
  const [confirmDiscard, setConfirmDiscard] = useState(false)
  const savingNow = useRef(false)
  const linkField = useRef<HTMLInputElement>(null)
  const dirty = (Object.keys(initial) as (keyof typeof initial)[]).some((key) => fields[key] !== initial[key])

  useEffect(() => { onEditing(dirty) }, [dirty, onEditing])

  function change(key: keyof typeof fields, value: string) {
    setFields((previous) => ({ ...previous, [key]: value }))
    setError("")
    if (key === "url") setInvalidLink(false)
  }

  function cancel() {
    if (dirty) setConfirmDiscard(true)
    else close()
  }

  async function save() {
    if (!dirty || !fields.title.trim() || savingNow.current) return
    const address = fields.url.trim()
    if ((address && !webAddress(address)) || (!address && initial.url)) {
      setInvalidLink(true)
      linkField.current?.focus()
      return
    }

    const links = [...original.links]
    if (address !== initial.url) {
      const [label, , note] = links[0] ?? []
      links[0] = [label || "来源", address, note ?? ""]
    }
    const entry: Reference = {
      ...original,
      title: fields.title.trim(),
      kind: fields.kind,
      summary: fields.summary,
      note: fields.note,
      prompt: fields.prompt,
      tags: fields.tags === initial.tags ? original.tags : [...new Set(fields.tags.split(/[,，]/).map((tag) => tag.trim()).filter(Boolean))],
      steps: fields.steps === initial.steps ? original.steps : fields.steps.split("\n").map((step) => step.trim()).filter(Boolean),
      links,
    }
    savingNow.current = true
    setSaving(true)
    try {
      await native("saveReference", { reference: entry })
      close(entry)
    } catch (error) {
      setError(String(error))
    } finally {
      savingNow.current = false
      setSaving(false)
    }
  }

  function keyDown(event: KeyboardEvent<HTMLElement>) {
    if (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229 || event.repeat || confirmDiscard || saving) return
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "s") {
      event.preventDefault()
      void save()
    }
  }

  return <section className="ref-detail" aria-label={existing ? "编辑资料" : "新增资料"} onKeyDown={keyDown}>
    <header className="ref-detail-bar">
      <h2>{existing ? "编辑资料" : "新增资料"}</h2>
      <div className="ref-detail-actions">
        <Button variant="ghost" size="sm" disabled={saving} onClick={cancel}>取消</Button>
        <Button size="sm" title="保存资料 (⌘S)" disabled={saving || !dirty || !fields.title.trim()} onClick={() => void save()}>
          {saving ? "正在保存…" : "保存资料"}
        </Button>
      </div>
      {error && <div className="ref-message" role="alert">{error}</div>}
    </header>
    <div className="ref-reader">
      <div className="ref-reading-column ref-form">
        <FieldGroup>
          <div className="ref-field-pair">
            <Field><FieldLabel htmlFor="ref-title">名称</FieldLabel>
              <Input id="ref-title" value={fields.title} disabled={saving} autoFocus aria-required="true"
                onChange={(event) => change("title", event.target.value)} />
            </Field>
            <Field><FieldLabel htmlFor="ref-type">类型</FieldLabel>
              <Select value={fields.kind} onValueChange={(value) => change("kind", value)} disabled={saving}>
                <SelectTrigger id="ref-type" className="w-full"><SelectValue /></SelectTrigger>
                <SelectContent><SelectGroup>
                  {Object.entries(types).map(([key, { label }]) => <SelectItem key={key} value={key}>{label}</SelectItem>)}
                </SelectGroup></SelectContent>
              </Select>
            </Field>
          </div>
          <Field data-invalid={invalidLink}>
            <FieldLabel htmlFor="ref-url">主要来源</FieldLabel>
            <Input id="ref-url" type="url" value={fields.url} disabled={saving} ref={linkField} placeholder="https://"
              aria-invalid={invalidLink} aria-describedby={invalidLink ? "ref-url-error" : undefined}
              onChange={(event) => change("url", event.target.value)} />
            {invalidLink && <FieldError id="ref-url-error">请输入有效的 http 或 https 网址。</FieldError>}
          </Field>
          <Field><FieldLabel htmlFor="ref-tags">标签</FieldLabel>
            <Input id="ref-tags" value={fields.tags} disabled={saving} placeholder="用逗号分隔"
              onChange={(event) => change("tags", event.target.value)} />
          </Field>
          <Field><FieldLabel htmlFor="ref-summary">摘要</FieldLabel>
            <Input id="ref-summary" value={fields.summary} disabled={saving}
              onChange={(event) => change("summary", event.target.value)} />
          </Field>
          <Field><FieldLabel htmlFor="ref-note">记录</FieldLabel>
            <Textarea id="ref-note" rows={6} value={fields.note} disabled={saving}
              onChange={(event) => change("note", event.target.value)} />
          </Field>
          <details open={Boolean(original.prompt || original.steps.length || fields.kind === "prompt" || fields.kind === "guide")}>
            <summary>提示词与使用步骤</summary>
            <FieldGroup>
              <Field><FieldLabel htmlFor="ref-prompt">提示词</FieldLabel>
                <Textarea id="ref-prompt" rows={6} value={fields.prompt} disabled={saving}
                  onChange={(event) => change("prompt", event.target.value)} />
              </Field>
              <Field><FieldLabel htmlFor="ref-steps">使用步骤</FieldLabel>
                <Textarea id="ref-steps" rows={4} value={fields.steps} disabled={saving} placeholder="每行一步"
                  onChange={(event) => change("steps", event.target.value)} />
              </Field>
            </FieldGroup>
          </details>
        </FieldGroup>
      </div>
    </div>
    {confirmDiscard && !hidden && <DiscardReferenceDialog cancel={() => setConfirmDiscard(false)} discard={() => close()} />}
  </section>
}

function DiscardReferenceDialog({ cancel, discard }: { cancel: () => void; discard: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => { element?.close() }
  }, [])
  return <dialog ref={dialog} className="native-dialog ref-discard" aria-labelledby="ref-discard-title"
    aria-describedby="ref-discard-effect" onCancel={(event) => { event.preventDefault(); cancel() }}>
    <div className="dialog-body">
      <h2 id="ref-discard-title">放弃未保存的修改？</h2>
      <p id="ref-discard-effect">当前资料的改动会丢失，无法撤销。</p>
      <div className="dialog-actions">
        <Button autoFocus variant="outline" onClick={cancel}>继续编辑</Button>
        <Button variant="destructive" onClick={discard}>放弃修改</Button>
      </div>
    </div>
  </dialog>
}
