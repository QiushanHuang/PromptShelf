import { useEffect, useMemo, useState } from "react"
import { Archive, Columns3, Copy, FileInput, FileText, Folder, FolderTree, Pin, Plus, Rows3, Settings2 } from "lucide-react"
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command"
import { displayedPrompt, folderPath, normalizeSearch, searchPrompts, type Draft, type Library, type Prompt } from "./library"
import { isNative, native } from "./native"

type LookupReference = { id: string; title: string; tags: string[]; summary: string; note: string }
type Props = {
  library: Library
  drafts: Record<string, Draft>
  onPrompt: (id: string) => void
  onFolder: (id: string) => void
  onCopy: (prompt: Prompt) => Promise<void>
  onMore: (term: string) => void
  onReference: (id: string) => void
  onAction: (key: string) => void
  referenceEditing: boolean
}

const actions = [
  {key: "new", title: "新建提示词", icon: Plus, keys: "⌘ N"},
  {key: "import", title: "导入提示词", icon: FileInput},
  {key: "split", title: "分栏编辑", icon: Columns3, keys: "⌘ 1"},
  {key: "notes", title: "连续浏览", icon: Rows3, keys: "⌘ 2"},
  {key: "folders", title: "管理分类", icon: FolderTree},
  ...(isNative ? [{key: "references", title: "资料库", icon: Archive, keys: undefined}] : []),
  {key: "settings", title: "设置", icon: Settings2},
]

export function QuickFind({library, drafts, onPrompt, onFolder, onCopy, onMore, onReference, onAction, referenceEditing}: Props) {
  const [query, setQuery] = useState("")
  const [highlight, setHighlight] = useState("")
  const [refs, setRefs] = useState<LookupReference[]>([])
  const [failed, setFailed] = useState(false)
  const term = normalizeSearch(query)
  const words = term.split(/\s+/)
  const test = (text: string) => words.every(word => normalizeSearch(text).includes(word))
  const searchRefs = isNative && !referenceEditing && !!term
  useEffect(() => {
    if (!searchRefs || refs.length) return
    let ignore = false
    native<LookupReference[]>("references").then(items => {
      if (!ignore) { setRefs(items); setFailed(false) }
    }).catch(() => { if (!ignore) setFailed(true) })
    return () => { ignore = true }
  }, [searchRefs, refs.length])

  const hits = useMemo(() => searchPrompts(library.prompts, drafts, library.folders, term)
    .filter(item => displayedPrompt(item, drafts[item.id]).title.trim()), [term, library, drafts])
  const choices = hits.slice(0, term ? 14 : 5)
  const folders = term ? library.folders.filter(f => test(folderPath(library.folders, f.id))).slice(0, 6) : []
  const matchedRefs = searchRefs ? refs.filter(r => test([r.title, r.summary, r.note, ...r.tags].join(" "))).slice(0, 6) : []
  const commands = term ? actions.filter(a => test(a.title)) : actions
  const keys = [
    ...choices.map(item => "prompt/" + item.id),
    ...(term && hits.length > choices.length ? ["all-matches"] : []),
    ...folders.map(folder => "folder/" + folder.id),
    ...matchedRefs.map(ref => "reference/" + ref.id),
    ...commands.map(command => "action/" + command.key),
  ]
  const active = keys.includes(highlight) ? highlight : keys[0] ?? ""
  const chosen = choices.find(p => "prompt/" + p.id === active)
  return <Command label="快速查找" shouldFilter={false} value={active} onValueChange={setHighlight}
    onKeyDownCapture={e => {
      if (e.nativeEvent.isComposing || e.nativeEvent.keyCode === 229) {
        e.stopPropagation()
        return
      }
      if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
        e.preventDefault()
        e.stopPropagation()
        if (chosen) void onCopy(chosen)
      }
    }}>
    <CommandInput aria-label="查找提示词、分类、资料或操作" placeholder="查找提示词、分类、资料或操作"
      data-dialog-focus="" value={query} onValueChange={term => { setHighlight(""); setQuery(term) }} autoFocus />
    <CommandList className="quick-results">
      <CommandEmpty>没有匹配项</CommandEmpty>
      {choices.length > 0 && <CommandGroup heading="提示词">
        {choices.map(item => {
          const entry = displayedPrompt(item, drafts[item.id])
          const Icon = item.pinned ? Pin : FileText
          const tags = entry.tags.split(/[,，]/).map(item => item.trim())
          const code = /^[A-Z]+[0-9]+$/i.test(tags[0]) ? tags[0] : ""
          return <CommandItem key={item.id} value={"prompt/"+item.id} onSelect={() => onPrompt(item.id)}>
            <Icon aria-hidden />
            <span className="quick-title">{entry.title}</span>
            {code && <span className="quick-code">{code}</span>}
            {tags.includes("英文") && <span className="quick-language" title="英文正文">EN</span>}
            <span className="quick-path">{folderPath(library.folders, entry.folder)}</span>
          </CommandItem>
        })}
        {term && hits.length > choices.length && <CommandItem value="all-matches" onSelect={() => onMore(query)}>
          查看全部 {hits.length} 条匹配提示词
        </CommandItem>}
      </CommandGroup>}
      {folders.length > 0 && <CommandGroup heading="分类">
        {folders.map(item => <CommandItem key={item.id} value={"folder/"+item.id} onSelect={() => onFolder(item.id)}>
          <Folder /><span className="quick-title">{folderPath(library.folders, item.id)}</span>
        </CommandItem>)}
      </CommandGroup>}
      {matchedRefs.length > 0 && <CommandGroup heading="资料">
        {matchedRefs.map(item => <CommandItem key={item.id} value={"reference/"+item.id} onSelect={() => onReference(item.id)}>
          <Archive /><span className="quick-title">{item.title}</span>
        </CommandItem>)}
      </CommandGroup>}
      {commands.length > 0 && <CommandGroup heading="操作">
        {commands.map(({key, title, icon: Icon, keys}) => <CommandItem key={key} value={"action/"+key} onSelect={() => onAction(key)}>
          <Icon />{title}{keys && <kbd className="ml-auto">{keys}</kbd>}
        </CommandItem>)}
      </CommandGroup>}
    </CommandList>
    <div className="quick-footer">
      {failed && searchRefs && <span role="alert">资料库读取失败</span>}
      {chosen && <button type="button" onClick={() => void onCopy(chosen)}>
        <Copy />复制正文 <kbd>⌘ ↵</kbd>
      </button>}
      {active && <><kbd>↵</kbd> {chosen ? "打开" : "选择"}</>}
    </div>
  </Command>
}
