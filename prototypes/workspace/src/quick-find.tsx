import { t } from "./i18n.ts"
import { useLanguage } from "./use-language.ts"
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

// Search both names so an open query still works after a language switch.
const actions = [
  { key: "new", zh: "新建提示词", en: "New Prompt", aliases: "create add", icon: Plus, keys: "⌘ N" },
  { key: "import", zh: "导入提示词", en: "Import Prompts", icon: FileInput },
  { key: "split", zh: "分栏编辑", en: "Split View", aliases: "edit editor", icon: Columns3, keys: "⌘ 1" },
  { key: "notes", zh: "连续浏览", en: "Browse", aliases: "notes", icon: Rows3, keys: "⌘ 2" },
  { key: "folders", zh: "管理分类", en: "Manage Folders", aliases: "文件夹", icon: FolderTree },
  { key: "references", zh: "资料库", en: "References", aliases: "refs", icon: Archive },
  { key: "settings", zh: "设置", en: "Settings", aliases: "preferences prefs language 语言", icon: Settings2 },
]

export function matchingActions(query: string) {
  const words = normalizeSearch(query).split(/\s+/)
  return actions.filter(action => {
    if (action.key === "references" && !isNative) return false
    const names = normalizeSearch([action.zh, action.en, action.aliases].join(" "))
    return words.every(word => names.includes(word))
  }).map(action => ({ ...action, title: t(action.zh, action.en) }))
}

export function QuickFind({library, drafts, onPrompt, onFolder, onCopy, onMore, onReference, onAction, referenceEditing}: Props) {
  const locale = useLanguage()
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
    .filter(item => displayedPrompt(item, drafts[item.id]).title.trim()), [term, library, drafts, locale])
  const choices = hits.slice(0, term ? 14 : 5)
  const folders = term ? library.folders.filter(f => test(folderPath(library.folders, f.id))).slice(0, 6) : []
  const matchedRefs = searchRefs ? refs.filter(r => test([r.title, r.summary, r.note, ...r.tags].join(" "))).slice(0, 6) : []
  const commands = matchingActions(term)
  const keys = [
    ...choices.map(item => "prompt/" + item.id),
    ...(term && hits.length > choices.length ? ["all-matches"] : []),
    ...folders.map(folder => "folder/" + folder.id),
    ...matchedRefs.map(ref => "reference/" + ref.id),
    ...commands.map(command => "action/" + command.key),
  ]
  const active = keys.includes(highlight) ? highlight : keys[0] ?? ""
  const chosen = choices.find(p => "prompt/" + p.id === active)
  return <Command label={t("快速查找", "Quick Find")} shouldFilter={false} value={active} onValueChange={setHighlight}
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
    <CommandInput aria-label={t("查找提示词、分类、资料或操作", "Find prompts, folders, references, or actions")} placeholder={t("查找提示词、分类、资料或操作", "Find prompts, folders, references, or actions")}
      data-dialog-focus="" value={query} onValueChange={term => { setHighlight(""); setQuery(term) }} autoFocus />
    <CommandList className="quick-results" label={t("查找结果", "Search results")}>
      <CommandEmpty>{t("没有匹配项", "No matches")}</CommandEmpty>
      {choices.length > 0 && <CommandGroup heading={t("提示词", "Prompts")}>
        {choices.map(item => {
          const entry = displayedPrompt(item, drafts[item.id])
          const Icon = item.pinned ? Pin : FileText
          const tags = entry.tags.split(/[,，]/).map(item => item.trim())
          const code = /^[A-Z]+[0-9]+$/i.test(tags[0]) ? tags[0] : ""
          return <CommandItem key={item.id} value={"prompt/"+item.id} onSelect={() => onPrompt(item.id)}>
            <Icon aria-hidden />
            <span className="quick-title">{entry.title}</span>
            {code && <span className="quick-code">{code}</span>}
            {tags.includes("英文") && <span className="quick-language" title={t("英文正文", "English text")}>EN</span>}
            <span className="quick-path">{folderPath(library.folders, entry.folder)}</span>
          </CommandItem>
        })}
        {term && hits.length > choices.length && <CommandItem value="all-matches" onSelect={() => onMore(query)}>
          {t(`查看全部 ${hits.length} 条匹配提示词`, `Show all ${hits.length} matching prompts`)}
        </CommandItem>}
      </CommandGroup>}
      {folders.length > 0 && <CommandGroup heading={t("分类", "Folders")}>
        {folders.map(item => <CommandItem key={item.id} value={"folder/"+item.id} onSelect={() => onFolder(item.id)}>
          <Folder /><span className="quick-title">{folderPath(library.folders, item.id)}</span>
        </CommandItem>)}
      </CommandGroup>}
      {matchedRefs.length > 0 && <CommandGroup heading={t("资料", "References")}>
        {matchedRefs.map(item => <CommandItem key={item.id} value={"reference/"+item.id} onSelect={() => onReference(item.id)}>
          <Archive /><span className="quick-title">{item.title}</span>
        </CommandItem>)}
      </CommandGroup>}
      {commands.length > 0 && <CommandGroup heading={t("操作", "Actions")}>
        {commands.map(({key, title, icon: Icon, keys}) => <CommandItem key={key} value={"action/"+key} onSelect={() => onAction(key)}>
          <Icon />{title}{keys && <kbd className="ml-auto">{keys}</kbd>}
        </CommandItem>)}
      </CommandGroup>}
    </CommandList>
    <div className="quick-footer">
      {failed && searchRefs && <span role="alert">{t("资料库读取失败", "Couldn’t load references")}</span>}
      {chosen && <button type="button" onClick={() => void onCopy(chosen)}>
        <Copy />{t("复制正文", "Copy Text")} <kbd>⌘ ↵</kbd>
      </button>}
      {active && <><kbd>↵</kbd> {chosen ? t("打开", "Open") : t("选择", "Select")}</>}
    </div>
  </Command>
}
