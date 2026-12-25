import { useMemo, useRef, useState } from "react"
import { FileText, Upload, X } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Field, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { Textarea } from "@/components/ui/textarea"
import { folderPath, planImport, readImport, type Draft, type Library } from "./library"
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
    if (!row?.id || typeof row.id !== "string") throw Error("导出文件中有无效的记录编号。")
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
  const [error, setError] = useState("")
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

  async function choose(file?: File) {
    const current = ++generation.current
    setItems([]); setError(""); setFileName(file?.name ?? ""); setInclude(false); setArchive(null); setPreserve(false)
    setReading(!!file)
    if (!file) return
    try {
      if (file.size > 5*1024*1024) throw Error("文件超过 5 MB。")
      if (!/\.(json|md|txt)$/i.test(file.name)) throw Error("请选择 JSON、Markdown 或纯文本文件。")
      const text = await file.text()
      if (current !== generation.current) return
      const rows = readImport(file.name,text)
      const source = /\.json$/i.test(file.name) ? exportInfo(text) : null
      setArchive(source); setPreserve(!!source); setItems(rows)
    } catch (reason) {
      if (current === generation.current) setError(reason instanceof SyntaxError ? "JSON 格式无效。"
        : reason instanceof Error ? reason.message : "无法读取文件。")
    } finally { if (current === generation.current) setReading(false) }
  }

  return <div className="dialog-body">
    <div className="secondary-heading"><h2>导入提示词</h2>
      <Button variant="ghost" size="icon-sm" aria-label="关闭" disabled={busy} onClick={close}><X /></Button>
    </div>
    <Tabs value={mode} onValueChange={next => {setMode(next); setInclude(false)}} className="gap-3">
      <TabsList variant="line" aria-label="导入来源">
        <TabsTrigger value="file" disabled={busy}>文件</TabsTrigger><TabsTrigger value="paste" disabled={busy}>粘贴文本</TabsTrigger>
      </TabsList>
      <TabsContent value="file">
        <input hidden type="file" ref={fileInput} accept=".json,.md,.txt" id="prompt-file" aria-label="选择提示词文件"
          onChange={event => { const file=event.target.files?.[0]; if (file) void choose(file); event.target.value="" }} />
        <button data-dialog-focus="" type="button" className="import-source" data-active={dragging} disabled={busy}
          onClick={() => fileInput.current?.click()}
          onDragOver={event => { event.preventDefault(); setDragging(true) }}
          onDragLeave={() => setDragging(false)}
          onDrop={event => {
            event.preventDefault(); setDragging(false)
            if (busy) return
            if (event.dataTransfer.files.length !== 1) { void choose(); setError("每次拖入一个文件。"); return }
            void choose(event.dataTransfer.files[0])
          }}>
          {fileName ? <FileText /> : <Upload />}
          <span>{fileName || "选择或拖入文件"}</span>
          <small>{fileName ? "重新选择" : "JSON · Markdown · TXT"}</small>
        </button>
        {reading && <p role="status" className="import-result">正在读取…</p>}
        {error && <p role="alert" className="form-error">{error}</p>}
        {archive && <label className="import-checkbox"><input type="checkbox" disabled={busy} checked={preserve}
          onChange={e=>setPreserve(e.target.checked)} />保留原分类与置顶</label>}
      </TabsContent>
      <TabsContent value="paste">
        <FieldGroup className="dialog-fields">
          <Field><FieldLabel htmlFor="import-title">名称</FieldLabel>
            <Input id="import-title" value={pastedTitle} disabled={busy} onChange={e=>setPastedTitle(e.target.value)} /></Field>
          <Field><FieldLabel htmlFor="import-body">正文</FieldLabel>
            <Textarea id="import-body" rows={5} value={pastedBody} disabled={busy} onChange={e=>setPastedBody(e.target.value)} /></Field>
        </FieldGroup>
      </TabsContent>
    </Tabs>
    {!source && <Field><FieldLabel htmlFor="import-folder">目标分类</FieldLabel>
      <select id="import-folder" className="native-select" value={folder} disabled={busy} onChange={e=>setFolder(e.target.value)}>
        <option value="">未分类</option>
        {library.folders.map(f=><option key={f.id} value={f.id}>{folderPath(library.folders,f.id)}</option>)}
      </select>
    </Field>}
    {ready.length>0 && <div className="import-preview">
      <strong role="status">新增 {count} 条{source ? ` · ${plan.folders} 个新分类` : ""}</strong>
      {mode === "file" && plan.items.slice(0,4).map((item,i)=><p key={i}>{item.title}</p>)}
      {mode === "file" && count>4 && <small>另有 {count-4} 条</small>}
      {plan.duplicates.length > 0 && (source
        ? <small>跳过 {plan.duplicates.length} 条相同编号的记录，保留本机内容。</small>
        : <label className="import-checkbox"><input type="checkbox" checked={include} disabled={busy}
          onChange={e=>setInclude(e.target.checked)} />也导入 {plan.duplicates.length} 条同名同正文的重复项</label>)}
    </div>}
    {writeError && <p role="alert" className="form-error">{writeError}</p>}
    <div className="dialog-actions">
      <Button variant="outline" disabled={busy} onClick={close}>取消</Button>
      <Button disabled={busy || !(count || plan.folders) || (reading && mode==="file")} onClick={()=>confirm(plan.items,folder,source?.text)}>
        {busy ? "正在导入…" : count ? `导入 ${count} 条` : plan.folders ? "导入分类" : "导入"}
      </Button>
    </div>
  </div>
}
