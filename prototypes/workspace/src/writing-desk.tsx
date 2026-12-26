import { language, t } from "./i18n.ts"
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

const formattingMarks = () => [
  { label: t("二级标题", "Heading 2"), icon: Heading2, prefix: "## ", suffix: "", sample: t("标题", "Heading") },
  { label: t("加粗", "Bold"), icon: Bold, prefix: "**", suffix: "**", sample: t("重要内容", "Important text") },
  { label: t("列表", "List"), icon: List, prefix: "- ", suffix: "", sample: t("列表项", "List item") },
  { label: t("代码", "Code"), icon: Code2, prefix: "`", suffix: "`", sample: t("代码", "code") },
  { label: t("插入变量", "Insert Variable"), icon: Braces, prefix: "{{", suffix: "}}", sample: t("变量名", "Variable name") },
]

export function WritingDesk({ prompt, draft, folders, preferences, checkpoint, dirty, busy, focused,
  titleField, update, onComposition, onBack, onFocus, onSave, onCopy, onPin, onDelete, onDuplicate, onRevert }: DeskProps) {
  const marks = formattingMarks()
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
  const length = draft.body.length.toLocaleString(language())
  const writable = Boolean(draft.title.trim() && draft.body.trim())
  const saving = checkpoint === "pending" || checkpoint === "saving"
  const error = dirty && !saving && checkpoint !== "saved" ? checkpoint : undefined
  const recovered = dirty && checkpoint === "saved" && writable
  const state = !dirty ? t("已保存", "Saved") : error ? t("自动保存失败", "Autosave failed") : saving ? t("保存中…", "Saving…") : t("草稿已暂存", "Draft saved")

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
  return <section className="editor-pane" aria-label={t("提示词编辑器", "Prompt editor")}
    onCompositionStart={() => onComposition(prompt.id, true)}
    onCompositionEnd={() => onComposition(prompt.id, false)}
    onBlur={() => onComposition(prompt.id, false)}>
    <div className="editor-toolbar">
      <Button variant="ghost" size="icon-sm" className="mobile-back" onClick={onBack} aria-label={t("返回列表", "Back to List")}><ArrowLeft /></Button>
      <div className="document-location" role="status">{dirty ? <FilePlus2 /> : <Check />}<span>{state}</span></div>
      <div className="editor-actions">
        {!focused && <Button variant="ghost" size="icon-sm" onClick={onFocus} aria-label={t("专注写作", "Focus Mode")} title={t("专注写作", "Focus Mode")}><Maximize2 /></Button>}
        <Button variant="ghost" size="icon-sm" disabled={!prompt.title || busy} onClick={onPin}
          aria-pressed={prompt.pinned} aria-label={prompt.pinned ? t("取消置顶", "Unpin") : t("置顶", "Pin")} title={prompt.pinned ? t("取消置顶", "Unpin") : t("置顶", "Pin")}>
          {prompt.pinned ? <Pin fill="currentColor" /> : <Pin />}
        </Button>
        <DropdownMenu>
          <DropdownMenuTrigger asChild><Button variant="ghost" size="icon-sm" aria-label={t("更多操作", "More Actions")} title={t("更多操作", "More Actions")}><Ellipsis /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuGroup>
              <DropdownMenuItem onSelect={onDuplicate} disabled={!writable || busy}><Copy />{t("另存为新提示词", "Save as New Prompt")}</DropdownMenuItem>
              {dirty && prompt.title && <DropdownMenuItem onSelect={onRevert} disabled={busy}><RotateCcw />{t("丢弃本次修改…", "Discard Changes…")}</DropdownMenuItem>}
              <DropdownMenuSeparator />
              <DropdownMenuItem variant="destructive" disabled={busy} onSelect={onDelete}><Trash2 />{prompt.title ? t("删除提示词…", "Delete Prompt…") : t("丢弃草稿…", "Discard Draft…")}</DropdownMenuItem>
            </DropdownMenuGroup>
          </DropdownMenuContent>
        </DropdownMenu>
        <span className="action-divider" />
        <Button variant={recovered || error ? "outline" : "default"} size="sm" disabled={!draft.body.trim()} aria-label={t("复制正文", "Copy Text")} title={t("复制正文 ⌘↵", "Copy Text ⌘↵")}
          onClick={async () => setCopied(await onCopy(draft.body))}>{copied ? <Check /> : <Copy />}{copied ? t("已复制", "Copied") : t("复制", "Copy")}</Button>
        {(recovered || error) && <Button size="sm" title={t("保存 ⌘S", "Save ⌘S")} onClick={onSave} disabled={busy || !writable}>
          {error ? t("重试", "Retry") : t("保存草稿", "Save Draft")}
        </Button>}
      </div>
    </div>
    <div className="document">
      {error && <div className="form-error py-2" role="alert">{error}</div>}
      <div className="document-header">
        <Input className="document-title" ref={titleField} value={rawTitle?.trim() === draft.title.trim() ? rawTitle : draft.title}
          onBlur={() => setRawTitle(undefined)} readOnly={busy} aria-label={t("提示词名称", "Prompt name")}
          placeholder={t("提示词名称", "Prompt name")} onChange={(e) => { setRawTitle(e.target.value); update({ ...draft, title: e.target.value }) }}
          onKeyDown={(e) => {
            if (e.key !== "Enter" || e.nativeEvent.isComposing || e.nativeEvent.keyCode === 229) return
            setMode("edit")
            requestAnimationFrame(() => editor.current?.focus())
          }} />
        {!focused && <div className="meta-line">
          <Select value={draft.folder ? "id:" + draft.folder : "none"} disabled={busy}
            onValueChange={(id) => update({ ...draft, folder: id === "none" ? "" : id.slice(3) })}>
            <SelectTrigger className="folder-select" aria-label={t("分类", "Folder")}>
              <FolderClosed /><SelectValue placeholder={t("选择分类", "Choose a folder")} />
            </SelectTrigger>
            <SelectContent><SelectGroup>
              <SelectItem value="none">{t("未分类", "Unfiled")}</SelectItem>
              {folders.map((folder) => <SelectItem key={folder.id} value={"id:" + folder.id}>{folderPath(folders, folder.id)}</SelectItem>)}
            </SelectGroup></SelectContent>
          </Select>
          <span className="action-divider" />
          <label className="tag-input"><Tag aria-hidden /><Input value={rawTags !== undefined && tagList(rawTags) === tagList(draft.tags) ? rawTags : draft.tags}
            onBlur={() => setRawTags(undefined)} readOnly={busy} aria-label={t("标签", "Tags")}
            title={t("多个标签用逗号分隔", "Separate tags with commas")} placeholder={t("添加标签", "Add tags")} onChange={(e) => { setRawTags(e.target.value); update({ ...draft, tags: e.target.value }) }} /></label>
        </div>}
      </div>
      <Tabs value={mode} onValueChange={setMode} className="document-tabs">
        <div className="document-tabsbar">
          <TabsList variant="line" aria-label={t("正文模式", "Editor mode")}>
            <TabsTrigger value="edit">{t("编辑", "Edit")}</TabsTrigger>
            <TabsTrigger value="preview">{t("预览", "Preview")}</TabsTrigger>
          </TabsList>
          {mode === "edit" && <div className="format-tools" role="group" aria-label={t("Markdown 格式", "Markdown formatting")}>
            {marks.map((mark) => <Tooltip key={mark.prefix}>
              <TooltipTrigger asChild>
                <Button disabled={busy} variant="ghost" size="icon-sm" aria-label={mark.label}
                  onMouseDown={(event) => event.preventDefault()} onClick={() => insert(mark)}><mark.icon /></Button>
              </TooltipTrigger>
              <TooltipContent>{mark.label}</TooltipContent>
            </Tooltip>)}
          </div>}
        </div>
        <TabsContent value="edit" forceMount hidden={mode !== "edit"} className="editor-tab">
          <Textarea ref={editor} value={draft.body} readOnly={busy} aria-label={t("提示词正文", "Prompt text")} placeholder={t("写下你的提示词…", "Write your prompt…")}
            spellCheck={false} className="body-input" style={font} onChange={(e) => update({ ...draft, body: e.target.value })} />
        </TabsContent>
        <TabsContent value="preview" className="editor-tab preview-body" style={font}>
          <Markdown skipHtml disallowedElements={["img", "a"]} unwrapDisallowed>{draft.body || t("尚无正文", "No text yet")}</Markdown>
        </TabsContent>
      </Tabs>
    </div>
    <div className="editor-status">
      <span>{dirty && !writable ? (draft.title.trim() ? t("填写正文后自动保存", "Enter text to autosave") : t("填写名称后自动保存", "Enter a name to autosave")) : t(`${length} 字符`, `${length} ${draft.body.length === 1 ? "character" : "characters"}`)}</span>
      {fields.length > 0 && <Button className="fill-trigger" variant="ghost" size="sm" onClick={() => setFilling(true)}>
        <Braces />{t("填写变量", "Fill Variables")} · {fields.length}<ChevronDown />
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
  return <dialog className="native-dialog" ref={dialog} aria-label={t("填写变量", "Fill Variables")} onCancel={close}>
    <div className="dialog-body">
      <div className="secondary-heading"><h2>{t("填写变量", "Fill Variables")}</h2>
        <Button variant="ghost" size="icon-sm" aria-label={t("关闭", "Close")} onClick={close}><X /></Button></div>
      {fields.map((name, index) => <Field key={name}>
        <FieldLabel htmlFor={`variable-${index}`}>{name}</FieldLabel>
        <Textarea id={`variable-${index}`} autoFocus={index === 0} rows={2} value={Object.hasOwn(values, name) ? values[name] : ""}
          onChange={(event) => setValues({ ...values, [name]: event.target.value })} />
      </Field>)}
      {error && <p role="alert" className="form-error">{t("复制失败，请再试一次。", "Couldn’t copy. Try again.")}</p>}
      <div className="dialog-actions">
        <Button variant="outline" onClick={close}>{t("取消", "Cancel")}</Button>
        <Button disabled={fields.some((name) => !Object.hasOwn(values, name) || !values[name].trim())}
          onClick={async () => { if (await copy(fillTemplate(body, values))) close(); else setError(true) }}>
          <Copy />{t("复制填好的正文", "Copy Filled Prompt")}
        </Button>
      </div>
    </div>
  </dialog>
}
