import { useEffect, useRef, useState, type RefObject } from "react"
import Markdown from "react-markdown"
import {
  ArrowLeft, Bold, Braces, Check, ChevronDown, Code2, Copy, Ellipsis, FilePlus2, FolderClosed,
  Heading2, List, Maximize2, Pin, RotateCcw, Tag, Trash2, X,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { DropdownMenu, DropdownMenuContent, DropdownMenuGroup, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { Select, SelectContent, SelectGroup, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Tooltip, TooltipContent, TooltipTrigger } from "@/components/ui/tooltip"
import { Field, FieldLabel } from "@/components/ui/field"
import { folderPath, type Prompt, type Draft, type Folder } from "./library"
import { fillTemplate, variablesIn } from "./templates"

export type Preferences = { theme: string; font: string; spacious: boolean }
type DeskProps = {
  prompt: Prompt
  draft: Draft
  folders: Folder[]
  preferences: Preferences
  checkpoint?: string
  dirty: boolean
  busy: boolean
  focused: boolean
  titleField: RefObject<HTMLInputElement | null>
  update: (draft: Draft) => void
  onComposition: (id: string, active: boolean) => void
  onBack: () => void
  onFocus: () => void
  onSave: () => void
  onCopy: (body: string) => Promise<boolean>
  onPin: () => void
  onDelete: () => void
  onDuplicate: () => void
  onRevert: () => void
}

const marks = [
  { label: "二级标题", icon: Heading2, prefix: "## ", suffix: "", sample: "标题" },
  { label: "加粗", icon: Bold, prefix: "**", suffix: "**", sample: "重要内容" },
  { label: "列表", icon: List, prefix: "- ", suffix: "", sample: "列表项" },
  { label: "代码", icon: Code2, prefix: "`", suffix: "`", sample: "代码" },
  { label: "插入变量", icon: Braces, prefix: "{{", suffix: "}}", sample: "变量名" },
]

export function WritingDesk({ prompt, draft, folders, preferences, checkpoint, dirty, busy, focused,
  titleField, update, onComposition, onBack, onFocus, onSave, onCopy, onPin, onDelete, onDuplicate, onRevert }: DeskProps) {
  const [mode, setMode] = useState("edit")
  const [copied, setCopied] = useState(false)
  const [filling, setFilling] = useState(false)
  const editor = useRef<HTMLTextAreaElement>(null)
  // Keep the caret and incomplete separators intact while native saves
  // normalize the stored title and comma-separated tags.
  const [rawTitle, setRawTitle] = useState<string>()
  const [rawTags, setRawTags] = useState<string>()
  const tagList = (value: string) => value.split(/[,，]/).map((s) => s.trim()).filter(Boolean).join(", ")
  const fields = variablesIn(draft.body)
  const writable = Boolean(draft.title.trim() && draft.body.trim())
  const saving = checkpoint === "pending" || checkpoint === "saving"
  const error = dirty && !saving && checkpoint !== "saved" ? checkpoint : undefined
  const recovered = dirty && checkpoint === "saved" && writable
  const state = !dirty ? "已保存" : error ? "自动保存失败" : saving ? "保存中…" : "草稿已暂存"

  useEffect(() => () => onComposition(prompt.id, false), [prompt.id])

  useEffect(() => {
    if (!copied) return
    const timer = window.setTimeout(() => setCopied(false), 1600)
    return () => clearTimeout(timer)
  }, [copied])

  function insert(mark: typeof marks[number]) {
    const input = editor.current
    if (!input || busy) return
    const start = input.selectionStart
    const end = input.selectionEnd
    const content = draft.body.slice(start, end) || mark.sample
    const prefix = !mark.suffix && start && draft.body[start - 1] !== "\n" ? "\n" + mark.prefix : mark.prefix
    const replacement = prefix + content + mark.suffix
    input.focus()
    // Native text insertion participates in the platform undo stack.
    if (!document.execCommand("insertText", false, replacement)) {
      update({ ...draft, body: draft.body.slice(0, start) + replacement + draft.body.slice(end) })
    }
    requestAnimationFrame(() => input.setSelectionRange(start + prefix.length, start + prefix.length + content.length))
  }

  const font = { fontSize: `${Number(preferences.font) / 16}rem`, lineHeight: preferences.spacious ? 1.85 : 1.55 }
  return <section className="editor-pane" aria-label="提示词编辑器"
    onCompositionStart={() => onComposition(prompt.id, true)}
    onCompositionEnd={() => onComposition(prompt.id, false)}
    onBlur={() => onComposition(prompt.id, false)}>
    <div className="editor-toolbar">
      <Button variant="ghost" size="icon-sm" className="mobile-back" onClick={onBack} aria-label="返回列表"><ArrowLeft /></Button>
      <div className="document-location" role="status">{dirty ? <FilePlus2 /> : <Check />}<span>{state}</span></div>
      <div className="editor-actions">
        {!focused && <Button variant="ghost" size="icon-sm" onClick={onFocus} aria-label="专注写作" title="专注写作"><Maximize2 /></Button>}
        <Button variant="ghost" size="icon-sm" disabled={!prompt.title || busy} onClick={onPin}
          aria-pressed={prompt.pinned} aria-label={prompt.pinned ? "取消置顶" : "置顶"} title={prompt.pinned ? "取消置顶" : "置顶"}>
          {prompt.pinned ? <Pin fill="currentColor" /> : <Pin />}
        </Button>
        <DropdownMenu>
          <DropdownMenuTrigger asChild><Button variant="ghost" size="icon-sm" aria-label="更多操作" title="更多操作"><Ellipsis /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuGroup>
              <DropdownMenuItem onSelect={onDuplicate} disabled={!writable || busy}><Copy />另存为新提示词</DropdownMenuItem>
              {dirty && prompt.title && <DropdownMenuItem onSelect={onRevert} disabled={busy}><RotateCcw />丢弃本次修改…</DropdownMenuItem>}
              <DropdownMenuSeparator />
              <DropdownMenuItem variant="destructive" disabled={busy} onSelect={onDelete}><Trash2 />{prompt.title ? "删除提示词…" : "丢弃草稿…"}</DropdownMenuItem>
            </DropdownMenuGroup>
          </DropdownMenuContent>
        </DropdownMenu>
        <span className="action-divider" />
        <Button variant={recovered || error ? "outline" : "default"} size="sm" disabled={!draft.body.trim()} aria-label="复制正文" title="复制正文 ⌘↵"
          onClick={async () => setCopied(await onCopy(draft.body))}>{copied ? <Check /> : <Copy />}{copied ? "已复制" : "复制"}</Button>
        {(recovered || error) && <Button size="sm" title="保存 ⌘S" onClick={onSave} disabled={busy || !writable}>
          {error ? "重试" : "保存草稿"}
        </Button>}
      </div>
    </div>
    <div className="document">
      {error && <div className="form-error py-2" role="alert">{error}</div>}
      <div className="document-header">
        <Input className="document-title" ref={titleField} value={rawTitle?.trim() === draft.title.trim() ? rawTitle : draft.title}
          onBlur={() => setRawTitle(undefined)} readOnly={busy} aria-label="提示词名称"
          placeholder="提示词名称" onChange={(e) => { setRawTitle(e.target.value); update({ ...draft, title: e.target.value }) }}
          onKeyDown={(e) => {
            if (e.key !== "Enter" || e.nativeEvent.isComposing || e.nativeEvent.keyCode === 229) return
            setMode("edit")
            requestAnimationFrame(() => editor.current?.focus())
          }} />
        {!focused && <div className="meta-line">
          <Select value={draft.folder ? "id:" + draft.folder : "none"} disabled={busy}
            onValueChange={(id) => update({ ...draft, folder: id === "none" ? "" : id.slice(3) })}>
            <SelectTrigger className="folder-select" aria-label="分类">
              <FolderClosed /><SelectValue placeholder="选择分类" />
            </SelectTrigger>
            <SelectContent><SelectGroup>
              <SelectItem value="none">未分类</SelectItem>
              {folders.map((folder) => <SelectItem key={folder.id} value={"id:" + folder.id}>{folderPath(folders, folder.id)}</SelectItem>)}
            </SelectGroup></SelectContent>
          </Select>
          <span className="action-divider" />
          <label className="tag-input"><Tag aria-hidden /><Input value={rawTags !== undefined && tagList(rawTags) === tagList(draft.tags) ? rawTags : draft.tags}
            onBlur={() => setRawTags(undefined)} readOnly={busy} aria-label="标签"
            title="多个标签用逗号分隔" placeholder="添加标签" onChange={(e) => { setRawTags(e.target.value); update({ ...draft, tags: e.target.value }) }} /></label>
        </div>}
      </div>
      <Tabs value={mode} onValueChange={setMode} className="document-tabs">
        <div className="document-tabsbar">
          <TabsList variant="line" aria-label="正文模式">
            <TabsTrigger value="edit">编辑</TabsTrigger>
            <TabsTrigger value="preview">预览</TabsTrigger>
          </TabsList>
          {mode === "edit" && <div className="format-tools" role="group" aria-label="Markdown 格式">
            {marks.map((mark) => <Tooltip key={mark.label}>
              <TooltipTrigger asChild>
                <Button disabled={busy} variant="ghost" size="icon-sm" aria-label={mark.label}
                  onMouseDown={(event) => event.preventDefault()} onClick={() => insert(mark)}><mark.icon /></Button>
              </TooltipTrigger>
              <TooltipContent>{mark.label}</TooltipContent>
            </Tooltip>)}
          </div>}
        </div>
        <TabsContent value="edit" forceMount hidden={mode !== "edit"} className="editor-tab">
          <Textarea ref={editor} value={draft.body} readOnly={busy} aria-label="提示词正文" placeholder="写下你的提示词…"
            spellCheck={false} className="body-input" style={font} onChange={(e) => update({ ...draft, body: e.target.value })} />
        </TabsContent>
        <TabsContent value="preview" className="editor-tab preview-body" style={font}>
          <Markdown skipHtml disallowedElements={["img", "a"]} unwrapDisallowed>{draft.body || "尚无正文"}</Markdown>
        </TabsContent>
      </Tabs>
    </div>
    <div className="editor-status">
      <span>{dirty && !writable ? (draft.title.trim() ? "填写正文后自动保存" : "填写名称后自动保存") : `${draft.body.length.toLocaleString("zh-CN")} 字符`}</span>
      {fields.length > 0 && <Button className="fill-trigger" variant="ghost" size="sm" onClick={() => setFilling(true)}>
        <Braces />填写变量 · {fields.length}<ChevronDown />
      </Button>}
    </div>
    {filling && <FillDialog fields={fields} body={draft.body} copy={onCopy} close={() => setFilling(false)} />}
  </section>
}

export function FillDialog({ fields, body, copy, close }: {
  fields: string[]; body: string; copy: DeskProps["onCopy"]; close: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [values, setValues] = useState<Record<string, string>>({})
  const [error, setError] = useState(false)
  useEffect(() => {
    const modal = dialog.current
    modal?.showModal()
    modal?.querySelector("textarea")?.focus()
    return () => modal?.close()
  }, [])
  return <dialog className="native-dialog" ref={dialog} aria-label="填写变量" onCancel={close}>
    <div className="dialog-body">
      <div className="secondary-heading"><h2>填写变量</h2>
        <Button variant="ghost" size="icon-sm" aria-label="关闭" onClick={close}><X /></Button></div>
      {fields.map((name, index) => <Field key={name}>
        <FieldLabel htmlFor={`variable-${index}`}>{name}</FieldLabel>
        <Textarea id={`variable-${index}`} autoFocus={index === 0} rows={2} value={Object.hasOwn(values, name) ? values[name] : ""}
          onChange={(event) => setValues({ ...values, [name]: event.target.value })} />
      </Field>)}
      {error && <p role="alert" className="form-error">复制失败，请再试一次。</p>}
      <div className="dialog-actions">
        <Button variant="outline" onClick={close}>取消</Button>
        <Button disabled={fields.some((name) => !Object.hasOwn(values, name) || !values[name].trim())}
          onClick={async () => { if (await copy(fillTemplate(body, values))) close(); else setError(true) }}>
          <Copy />复制填好的正文
        </Button>
      </div>
    </div>
  </dialog>
}
