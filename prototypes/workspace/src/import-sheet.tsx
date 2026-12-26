import { t } from "./i18n.ts"
import { useMemo, useRef, useState } from "react"
import { FileText, Upload, X } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Field, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { Textarea } from "@/components/ui/textarea"
import { ImportError, folderPath, planImport, readImport, type Draft, type Library } from "./library"
import { isNative } from "./native"

interface Props {
  library: Library
  currentFolder: string
  busy: boolean
  writeError: string
  close: () => void
  confirm: (items: Draft[], folder: string, archive?: string) => void
}
type Backup = { text: string; folderIDs: string[]; ids: string[] }

function exportInfo(text: string): Backup | null {
  if (!isNative) return null
  const data = JSON.parse(text.replace(/^\uFEFF/, ""))
  if (data?.schemaVersion !== 1 || !data.exportedAt || !Array.isArray(data.folders) || !Array.isArray(data.prompts)) return null
  const ids = (list: {id:string}[]) => list.map(row => {
    if (!row?.id || typeof row.id !== "string") throw new ImportError(() => t("导出文件中有无效的记录编号。", "The export contains an invalid record ID."))
    return row.id
  })
  return { text, folderIDs:ids(data.folders), ids:ids(data.prompts) }
}

export function ImportSheet({library,currentFolder,close,confirm,busy,writeError}: Props) {
  const [mode, setMode] = useState("file")
  const [folder, setFolder] = useState(currentFolder)
  const [items, setItems] = useState<Draft[]>([])
  const [pastedTitle, setPastedTitle] = useState("")
  const [pastedBody, setPastedBody] = useState("")
  const [error, setError] = useState<Error>()
  const [fileName, setFileName] = useState("")
  const [reading, setReading] = useState(false)
  const [archive, setArchive] = useState<Backup | null>(null)
  const [preserve, setPreserve] = useState(false)
  const [include, setInclude] = useState(false)
  const [dragging, setDragging] = useState(false)
  const fileInput = useRef<HTMLInputElement>(null)
  const generation = useRef(0)
  const ready = useMemo(() => mode === "file" ? items : pastedTitle.trim() && pastedBody.trim()
    ? [{title:pastedTitle.trim(), body:pastedBody, tags:"", folder:""}] : [], [mode, items, pastedTitle, pastedBody])
  const source = mode === "file" && preserve ? archive : null
  const plan = useMemo(() => {
    if (!ready.length) return {items:[],duplicates:[],folders:0}
    if (!source) return {...planImport(ready, library.prompts, include), folders:0}
    const seen = new Set(library.prompts.map(p => p.id))
    const folders = new Set(library.folders.map(f => f.id))
    const next: Draft[] = [], duplicates: Draft[] = []
    source.ids.forEach((id,i) => {
      if (seen.has(id)) duplicates.push(ready[i])
      else { seen.add(id); next.push(ready[i]) }
    })
    return {items:next, duplicates, folders:new Set(source.folderIDs.filter(id => !folders.has(id))).size}
  },[ready, library, source, include])
  const count = plan.items.length
  const duplicates = plan.duplicates.length

  async function choose(file?: File) {
    const current = ++generation.current
    setItems([]); setError(undefined); setFileName(file?.name ?? ""); setInclude(false); setArchive(null); setPreserve(false)
    setReading(!!file)
    if (!file) return
    try {
      if (file.size > 5*1024*1024) throw new ImportError(() => t("文件超过 5 MB。", "The file exceeds 5 MB."))
      if (!/\.(json|md|txt)$/i.test(file.name)) throw new ImportError(() => t("请选择 JSON、Markdown 或纯文本文件。", "Choose a JSON, Markdown, or plain text file."))
      const text = await file.text()
      if (current !== generation.current) return
      const rows = readImport(file.name,text)
      const source = /\.json$/i.test(file.name) ? exportInfo(text) : null
      setArchive(source); setPreserve(!!source); setItems(rows)
    } catch (reason) {
      if (current === generation.current) setError(reason instanceof SyntaxError
        ? new ImportError(() => t("JSON 格式无效。", "Invalid JSON."))
        : reason instanceof Error ? reason : new ImportError(() => t("无法读取文件。", "Couldn’t read the file.")))
    } finally { if (current === generation.current) setReading(false) }
  }

  return <div className="dialog-body">
    <div className="secondary-heading"><h2>{t("导入提示词", "Import Prompts")}</h2>
      <Button variant="ghost" size="icon-sm" aria-label={t("关闭", "Close")} disabled={busy} onClick={close}><X /></Button>
    </div>
    <Tabs value={mode} onValueChange={next => {setMode(next); setInclude(false)}} className="gap-3">
      <TabsList variant="line" aria-label={t("导入来源", "Import source")}>
        <TabsTrigger value="file" disabled={busy}>{t("文件", "File")}</TabsTrigger><TabsTrigger value="paste" disabled={busy}>{t("粘贴文本", "Paste Text")}</TabsTrigger>
      </TabsList>
      <TabsContent value="file">
        <input hidden type="file" ref={fileInput} accept=".json,.md,.txt" id="prompt-file" aria-label={t("选择提示词文件", "Choose a prompt file")}
          onChange={event => { const file=event.target.files?.[0]; if (file) void choose(file); event.target.value="" }} />
        <button data-dialog-focus="" type="button" className="import-source" data-active={dragging} disabled={busy}
          onClick={() => fileInput.current?.click()}
          onDragOver={event => { event.preventDefault(); setDragging(true) }}
          onDragLeave={() => setDragging(false)}
          onDrop={event => {
            event.preventDefault(); setDragging(false)
            if (busy) return
            if (event.dataTransfer.files.length !== 1) { void choose(); setError(new ImportError(() => t("每次拖入一个文件。", "Drop one file at a time."))); return }
            void choose(event.dataTransfer.files[0])
          }}>
          {fileName ? <FileText /> : <Upload />}
          <span>{fileName || t("选择或拖入文件", "Choose or drop a file")}</span>
          <small>{fileName ? t("重新选择", "Choose Another File") : "JSON · Markdown · TXT"}</small>
        </button>
        {reading && <p role="status" className="import-result">{t("正在读取…", "Reading…")}</p>}
        {error && <p role="alert" className="form-error">{error instanceof ImportError ? error.describe() : error.message}</p>}
        {archive && <label className="import-checkbox"><input type="checkbox" disabled={busy} checked={preserve}
          onChange={e=>setPreserve(e.target.checked)} />{t("保留原分类与置顶", "Keep original folders and pins")}</label>}
      </TabsContent>
      <TabsContent value="paste">
        <FieldGroup className="dialog-fields">
          <Field><FieldLabel htmlFor="import-title">{t("名称", "Name")}</FieldLabel>
            <Input id="import-title" value={pastedTitle} disabled={busy} onChange={e=>setPastedTitle(e.target.value)} /></Field>
          <Field><FieldLabel htmlFor="import-body">{t("正文", "Text")}</FieldLabel>
            <Textarea id="import-body" rows={5} value={pastedBody} disabled={busy} onChange={e=>setPastedBody(e.target.value)} /></Field>
        </FieldGroup>
      </TabsContent>
    </Tabs>
    {!source && <Field><FieldLabel htmlFor="import-folder">{t("目标分类", "Destination")}</FieldLabel>
      <select id="import-folder" className="native-select" value={folder} disabled={busy} onChange={e=>setFolder(e.target.value)}>
        <option value="">{t("未分类", "Unfiled")}</option>
        {library.folders.map(f=><option key={f.id} value={f.id}>{folderPath(library.folders,f.id)}</option>)}
      </select>
    </Field>}
    {ready.length>0 && <div className="import-preview">
      <strong role="status">{t(`新增 ${count} 条`, `${count} new ${count === 1 ? "prompt" : "prompts"}`)}
        {source && t(` · ${plan.folders} 个新分类`, ` · ${plan.folders} new ${plan.folders === 1 ? "folder" : "folders"}`)}</strong>
      {mode === "file" && plan.items.slice(0,4).map((item,i)=><p key={i}>{item.title}</p>)}
      {mode === "file" && count>4 && <small>{t(`另有 ${count-4} 条`, `And ${count-4} more`)}</small>}
      {duplicates > 0 && (source
        ? <small>{t(`跳过 ${duplicates} 条相同编号的记录，保留本机内容。`,
          `Skipping ${duplicates} ${duplicates === 1 ? "record" : "records"} with matching IDs. Local copies will be kept.`)}</small>
        : <label className="import-checkbox"><input type="checkbox" checked={include} disabled={busy}
          onChange={e=>setInclude(e.target.checked)} />{t(`也导入 ${duplicates} 条同名同正文的重复项`,
            `Include ${duplicates} ${duplicates === 1 ? "duplicate" : "duplicates"} with identical names and text`)}</label>)}
    </div>}
    {writeError && <p role="alert" className="form-error">{writeError}</p>}
    <div className="dialog-actions">
      <Button variant="outline" disabled={busy} onClick={close}>{t("取消", "Cancel")}</Button>
      <Button disabled={busy || !(count || plan.folders) || (reading && mode==="file")} onClick={()=>confirm(plan.items,folder,source?.text)}>
        {busy ? t("正在导入…", "Importing…") : count ? t(`导入 ${count} 条`, `Import ${count}`) : plan.folders ? t("导入分类", "Import Folders") : t("导入", "Import")}
      </Button>
    </div>
  </div>
}
