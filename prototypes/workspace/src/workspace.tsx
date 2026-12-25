import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react"
import { NotesView, ViewSwitcher, type LibraryMode, type NoteJump } from "./notes"
import { PromptList } from "./prompt-list"
import { Settings } from "./preferences"
import { ImportSheet } from "./import-sheet"
import { Organize } from "./organize"
import { QuickFind } from "./quick-find"
import { DraftQueue, type PendingEdit } from "./draft-queue"
import { starters } from "./templates"
import { WritingDesk, type Preferences } from "./writing-desk"
import {
  AlignLeft, ArrowLeft, ArrowUpFromLine, BookOpen, Check, ChevronDown, ChevronRight,
  Clock3, Archive, Ellipsis, FileText, FolderClosed, FolderOpen, FolderPlus, Layers2,
  PanelLeft, Pin, Plus, Search, Settings2, X, PencilLine, ArrowUpDown, ArrowUpRight,
  ArrowRight, FolderTree, FileInput, PanelLeftClose,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { DropdownMenu, DropdownMenuContent, DropdownMenuGroup, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { Empty, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"
import { Field, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { ResizableHandle, ResizablePanel, ResizablePanelGroup } from "@/components/ui/resizable"
import { Separator } from "@/components/ui/separator"
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet"
import { TooltipProvider } from "@/components/ui/tooltip"
import { isNative, native } from "./native"
import { References } from "./references"
import { initialLibrary, folderPath, folderCounts, inFolder, searchPrompts, newID, reconcileLibrary, type Draft, type Folder, type Library, type Page, type Prompt, type Scope } from "./library"

const rootViews = [
  { id: "all", label: "全部提示词", icon: BookOpen },
  { id: "pinned", label: "置顶", icon: Pin },
  { id: "recent", label: "最近编辑", icon: Clock3 },
  { id: "drafts", label: "草稿", icon: PencilLine },
  { id: "unfiled", label: "未分类", icon: AlignLeft },
] as const
const libraryKey = "promptshelf-workspace-prototype:v1"
const layoutKey = "promptshelf-library-mode:v1"
const preferenceKey = "promptshelf-workspace-preferences:v1"
const defaults = { theme: "system", font: "15", spacious: true }
type Move = { id:string; from:string; to:string }
type Dialog = { kind: "organize" } | { kind: "import" } | { kind: "discard"; prompt: Prompt } | { kind: "templates" } | { kind: "folder"; parent?: string; existing?: Folder } | { kind: "delete"; prompt: Prompt }

function fromStorage<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key)
    return raw ? JSON.parse(raw) as T : fallback
  } catch { return fallback }
}

function readLibrary(): Library {
  const raw = fromStorage(libraryKey, initialLibrary)
  return Array.isArray(raw?.prompts) && Array.isArray(raw?.folders) ? raw : initialLibrary
}

const recipeOrder = new Intl.Collator("en", { numeric: true, sensitivity: "base" })

function recentlyEdited(a: Prompt, b: Prompt) {
  // Batch imports often share one timestamp. Keep recipe codes A2, A10,
  // etc. in reading order without changing the order of uncoded notes.
  const byDate = b.updated.localeCompare(a.updated)
  if (byDate) return byDate
  const code = (item: Prompt) => item.tags.match(/^[a-z]+[0-9]+(?=,|$)/i)?.[0] ?? ""
  return recipeOrder.compare(code(a), code(b))
}

export function Workspace() {
  const [library, setLibrary] = useState<Library>(() => isNative ? { folders: [], prompts: [] } : readLibrary())
  const [ready, setReady] = useState(!isNative)
  const [working, setWorking] = useState(false)
  const [referenceEditing, setReferenceEditing] = useState(false)
  const [loadError, setLoadError] = useState("")
  const locked = useRef(false)
  const [queue] = useState(() => new DraftQueue({
    keep: async ({ original, edited }, revision) => {
      if (isNative) await native("keepDraft", { original, prompt: edited, revision })
    },
    discard: async (id, revision) => {
      if (isNative) await native("discardDraft", { id, revision })
    },
    save: async ({ original, edited }, revision) => {
      if (isNative) return native<Prompt>("savePrompt", {
        prompt: edited, original: original.title ? original : null, revision,
      })
      const current = readLibrary()
      const existing = current.prompts.find((item) => item.id === edited.id)
      const saved = { ...edited, pinned: existing?.pinned ?? false, title: edited.title.trim(), updated: new Date().toISOString() }
      const prompts = [saved, ...current.prompts.filter((item) => item.id !== edited.id)]
      localStorage.setItem(libraryKey, JSON.stringify({...current, prompts}))
      return saved
    },
    report: (id, status, saved) => {
      if (saved) {
        originalDrafts.current[id] = saved
        setLibrary((previous) => ({
          ...previous, prompts: previous.prompts.map((item) => item.id === id ? saved : item),
        }))
      }
      if (status === "committed") clearDraft(id)
      else setCheckpoint((prior) => prior[id] === status ? prior : { ...prior, [id]: status })
    },
  }))
  const [checkpoint, setCheckpoint] = useState<Record<string, string>>({})
  const [sidebarOpen, setSidebarOpen] = useState(() => fromStorage("promptshelf-sidebar:v1", true))
  const [dialogError, setDialogError] = useState("")
  const [shortcut, setShortcut] = useState("")
  const [failure, setFailure] = useState("")
  const recovering = useRef(true)
  const searchField = useRef<HTMLInputElement>(null)
  const generation = useRef(0)
  const initialLoad = useRef(0)
  const refreshing = useRef(false)
  const refreshAgain = useRef(false)
  const [referenceJump, setReferenceJump] = useState<{id: string} | null>(null)
  const [resetCount, setResetCount] = useState(0)
  const originalDrafts = useRef<Record<string, Prompt>>({})
  const [preferences, setPreferences] = useState(() => fromStorage(preferenceKey, defaults))
  const [page, setPage] = useState<Page>("library")
  const [mode, setMode] = useState<LibraryMode>(() => fromStorage<string>(layoutKey, "split") === "notes" ? "notes" : "split")
  const [jump, setJump] = useState<NoteJump | null>(null)
  const modeRef = useRef(mode)

  function chooseView(next: LibraryMode, target?: string) {
    modeRef.current = next
    setMode(next)
    setFocused(false)
    setShowEditor(true)
    if (target) setSelectedID(target)
    setJump(next === "notes" && target ? { id: target, focusTitle: false } : null)
    try { localStorage.setItem(layoutKey, JSON.stringify(next)) } catch {
      setFeedback("本次视图偏好仅在当前窗口有效。")
    }
  }
  const [scope, setScope] = useState<Scope>("all")
  const [selectedID, setSelectedID] = useState(() => library.prompts[0]?.id ?? "")
  const [drafts, setDrafts] = useState<Record<string, Draft>>({})
  const [isFocused, setFocused] = useState(false)
  const [showEditor, setShowEditor] = useState(true)
  const [compact, setCompact] = useState(() => matchMedia("(max-width: 920px)").matches)
  const [showNav, setShowNav] = useState(false)
  const [commandOpen, setCommandOpen] = useState(false)
  const [undoMoves, setUndoMoves] = useState<Move[]>([])
  const [dialog, setDialog] = useState<Dialog | null>(null)
  const [feedback, setFeedback] = useState("")
  const [query, setQuery] = useState("")
  const [sort, setSort] = useState(() => fromStorage("promptshelf-order:v1", "default"))
  const [editedMatch, setEditedMatch] = useState("")
  const titleField = useRef<HTMLInputElement>(null)

  const hasDrafts = Object.keys(drafts).length > 0
  const draftCount = Object.keys(drafts).filter((id) => !["pending", "saving"].includes(checkpoint[id])).length
  const unsafeDrafts = Object.values(checkpoint).some((value) => value !== "saved")
  const currentFolder = scope.startsWith("folder:") ? scope.slice(7) : ""
  const scopeTitle = rootViews.find((item) => item.id === scope)?.label
    ?? library.folders.find((folder) => folder.id === currentFolder)?.name ?? "分类"

  async function refreshLibrary() {
    if (!isNative) return
    if (refreshing.current || locked.current || recovering.current) {
      refreshAgain.current = true
      return
    }
    refreshing.current = true
    try {
      do {
        refreshAgain.current = false
        const request = ++generation.current
        const next = await native<Library>("library")
        if (request !== generation.current) continue
        const ids = new Set(next.prompts.map((item) => item.id))
        const originals = originalDrafts.current
        setLibrary(previous => reconcileLibrary(previous, next, originals))
        setSelectedID(id => originals[id] || ids.has(id) ? id : next.prompts[0]?.id || "")
        if (!recovering.current) await followSelection(next)
        setLoadError("")
        setReady(true)
      } while (refreshAgain.current && !locked.current && !recovering.current)
    } catch (error) {
      if (!recovering.current) setLoadError(String(error))
    } finally { refreshing.current = false }
  }

  async function followSelection(next: Library) {
    const revision = initialLoad.current
    const route = await native<{mode: "current" | "editor" | "notes"; promptID?: string} | null>("presentation")
    if (!route || revision !== initialLoad.current) return
    const id = route.promptID
    setFocused(false)
    if (route.mode !== "current") {
      chooseView(route.mode === "editor" ? "split" : "notes", id)
      openPage("library")
    }
    if (!id) { openPage("library"); return }
    if (next.prompts.some((item) => item.id === id)) {
      setQuery("")
      setScope("all")
      selectPrompt(id)
    } else setFeedback("该提示词已移除")
  }

  useEffect(() => {
    if (!isNative) return
    let disposed = false
    async function initialize() {
      const round = ++initialLoad.current
      try {
        const [revision, library, pending] = await Promise.all([
          native<number>("revision"), native<Library>("library"), native<PendingEdit[]>("drafts"),
        ])
        if (disposed || initialLoad.current !== round) return
        queue.reset(revision)
        const originals = Object.fromEntries(pending.map(({ original }) => [original.id, original]))
        const edits = Object.fromEntries(pending.map(({ edited }) => [edited.id, edited]))
        const existing = new Set(library.prompts.map((item) => item.id))
        const recovered = pending.filter(({ original }) => !existing.has(original.id)).map(({ original }) => original)
        originalDrafts.current = originals
        setDrafts(edits)
        setCheckpoint(Object.fromEntries(pending.map(({ original }) => [original.id, "saved"])))
        setLibrary({ ...library, prompts: [...recovered, ...library.prompts] })
        setSelectedID(pending[0]?.original.id || library.prompts[0]?.id || "")
        if (pending.length) setFeedback(`已恢复 ${pending.length} 条草稿`)
        setReady(true)
        recovering.current = false
        await followSelection(library)
        if (refreshAgain.current) void refreshLibrary()
      } catch (error) { if (!disposed && round === initialLoad.current) setLoadError(String(error)) }
    }
    function syncPreferences() {
      void native<string>("appearance").then((theme) => setPreferences((previous) => ({ ...previous, theme })))
        .catch(() => {})
      void native<string>("shortcut").then(setShortcut).catch(() => {})
    }
    function reset() {
      generation.current++
      recovering.current = true
      setReady(false)
      setLoadError("")
      setCommandOpen(false)
      setUndoMoves([])
      setResetCount(value => value + 1)
      setReferenceJump(null)
      setReferenceEditing(false)
      queue.reset(-1)
      originalDrafts.current = {}
      setDrafts({})
      setCheckpoint({})
      setSelectedID("")
      setLibrary({ folders: [], prompts: [] })
      setScope("all")
      setQuery("")
      setDialog(null)
      openPage("library")
      void initialize()
    }
    void initialize()
    syncPreferences()
    const update = () => { void refreshLibrary() }
    window.addEventListener("promptshelf-library-changed", update)
    window.addEventListener("promptshelf-reset", reset)
    window.addEventListener("focus", syncPreferences)
    return () => {
      disposed = true
      window.removeEventListener("promptshelf-library-changed", update)
      window.removeEventListener("promptshelf-reset", reset)
      window.removeEventListener("focus", syncPreferences)
    }
  }, [])

  useEffect(() => {
    if (isNative) void native("dirty", { flag: Number(unsafeDrafts || referenceEditing || working) }).catch(() => {})
  }, [unsafeDrafts, referenceEditing, working])

  useEffect(() => {
    if (!feedback) return
    const timeout = setTimeout(() => setFeedback(""), feedback.startsWith("已移动") ? 8000 : 1900)
    return () => clearTimeout(timeout)
  }, [feedback])

  useEffect(() => { setDialogError("") }, [dialog])

  useLayoutEffect(() => {
    if (dialog?.kind !== "discard" && dialog?.kind !== "delete") return
    const id = dialog.prompt.id
    queue.pause(id, true)
    return () => queue.pause(id, false)
  }, [dialog, queue])

  useEffect(() => {
    const media = matchMedia("(max-width: 920px)")
    const update = () => setCompact(media.matches)
    media.addEventListener("change", update)
    return () => media.removeEventListener("change", update)
  }, [])

  useEffect(() => {
    const mode = matchMedia("(prefers-color-scheme: dark)")
    const update = () => {
      document.documentElement.classList.toggle("dark", preferences.theme === "dark" || (preferences.theme === "system" && mode.matches))
    }
    update()
    mode.addEventListener("change", update)
    return () => mode.removeEventListener("change", update)
  }, [preferences.theme])

  useEffect(() => {
    if (!hasDrafts) return
    function warn(event: BeforeUnloadEvent) {
      event.preventDefault()
      event.returnValue = ""
    }
    window.addEventListener("beforeunload", warn)
    return () => window.removeEventListener("beforeunload", warn)
  }, [hasDrafts])

  // Do not move a card to the top while its author is typing. Re-sort on
  // navigation or an explicit sort, and always honour changes to pinning.
  const [sortPass, setSortPass] = useState(0)
  const listKey = JSON.stringify([page, mode, scope, query, sort, sortPass])
  const order = useRef({ key: "", ranks: new Map<string, number>(), pins: new Set<string>() })
  const draftFilter = query.trim() || currentFolder || scope === "unfiled" || scope === "drafts" ? drafts : null
  const held = draftFilter ? editedMatch : ""
  const results = useMemo(() => {
    if (page !== "library") return []
    const filtered = library.prompts.filter((item) => {
      if (item.id === held) return true
      const edit = draftFilter?.[item.id]
      if (scope === "drafts") return Boolean(edit)
      if (scope === "pinned") return item.pinned
      const folder = edit?.folder ?? item.folder
      if (scope === "unfiled") return !folder
      return !currentFolder || inFolder(library.folders, folder, currentFolder)
    })
    const ranked = searchPrompts(filtered, draftFilter ?? {}, library.folders, query)
    if (held && !ranked.some(item => item.id === held)) {
      const active = filtered.find(item => item.id === held)
      if (active) ranked.unshift(active)
    }
    const { key, ranks, pins } = order.current
    if (mode === "notes" && key === listKey && ranked.every((p) => ranks.has(p.id) && pins.has(p.id) === p.pinned)) {
      return ranked.sort((a, b) => ranks.get(a.id)! - ranks.get(b.id)!)
    }
    if (query.trim()) return ranked
    return ranked.sort((a, b) => {
      if (sort === "title") return a.title.localeCompare(b.title, "zh-CN")
      if (sort === "recent" || scope === "recent") return recentlyEdited(a, b)
      return Number(b.pinned) - Number(a.pinned) || (a.pinned && b.pinned ? 0 : recentlyEdited(a, b))
    })
  }, [library, query, scope, currentFolder, sort, draftFilter, held, mode, listKey, page])

  useLayoutEffect(() => {
    order.current = {
      key: listKey,
      ranks: new Map(results.map((item, index) => [item.id, index])),
      pins: new Set(results.filter((item) => item.pinned).map((item) => item.id)),
    }
  }, [results, listKey])

  function sortList(next: string) {
    setSort(next)
    try { localStorage.setItem("promptshelf-order:v1", JSON.stringify(next)) } catch { /* session only */ }
    setSortPass((value) => value + 1)
  }

  useEffect(() => { setEditedMatch("") }, [query, scope])

  const prompt = results.find((item) => item.id === selectedID) ?? results[0]
  const draft = prompt ? drafts[prompt.id] ?? prompt : null
  const blank = ready && !loadError && library.prompts.length === 0 && scope === "all" && !query
  const selection = prompt?.id
  function toggleSidebar() {
    setSidebarOpen(!sidebarOpen)
    try { localStorage.setItem("promptshelf-sidebar:v1", JSON.stringify(!sidebarOpen)) } catch { /* session only */ }
  }

  useEffect(() => {
    function onKey(event: KeyboardEvent) {
      if (event.isComposing || event.keyCode === 229 || event.repeat || event.defaultPrevented || working) return
      if (dialog || commandOpen || document.querySelector("dialog[open], [role=menu], [role=listbox]")) return
      if (event.key === "Escape" && isFocused) {
        event.preventDefault()
        setFocused(false)
        return
      }
      if (!(event.metaKey || event.ctrlKey)) return
      switch (event.key.toLowerCase()) {
        case "k": event.preventDefault(); setCommandOpen(true); break
        case "enter":
          if (page === "library" && prompt && draft) {
            event.preventDefault()
            void copyPrompt(draft.body, prompt.title ? prompt.id : undefined)
          }
          break
        case "1":
        case "2":
          if (page === "library") {
            event.preventDefault()
            chooseView(event.key === "1" ? "split" : "notes", selection)
          }
          break
        case "n": event.preventDefault(); createPrompt(); break
        case "s":
          if (page === "library") { event.preventDefault(); if (prompt) savePrompt(prompt) }
          break
        case "f":
          if (page === "library" && !isFocused && searchField.current) {
            event.preventDefault()
            searchField.current.focus()
            searchField.current.select()
          }
          break
      }
    }
    window.addEventListener("keydown", onKey)
    return () => window.removeEventListener("keydown", onKey)
  })

  function onComposition(id: string, active: boolean) {
    queue.composition(id, active)
  }

  function persist(next: Library) {
    const saved = { ...next, prompts: next.prompts.filter((item) => item.title.trim() && item.body.trim()) }
    try {
      localStorage.setItem(libraryKey, JSON.stringify(saved))
      setLibrary(next)
      return true
    } catch {
      setFeedback("浏览器存储不可用，无法保存本次更改。")
      return false
    }
  }

  function changePreferences(next: Preferences) {
    if (isNative && preferences.theme !== next.theme) {
      void native("appearance", { text: next.theme }).catch((error) => setFeedback(String(error)))
    }
    setPreferences(next)
    try { localStorage.setItem(preferenceKey, JSON.stringify(next)) }
    catch { setFeedback("浏览器存储不可用，设置仅在当前页面生效。") }
  }

  function openPage(next: Page) {
    setPage(next)
    setShowNav(false)
    if (next !== "library") setFocused(false)
  }

  function openScope(next: Scope) {
    setEditedMatch("")
    setSortPass((value) => value + 1)
    setJump(null)
    setScope(next)
    setQuery("")
    setFocused(false)
    setShowEditor(false)
    openPage("library")
  }

  function selectPrompt(id: string, focusTitle = false) {
    if (modeRef.current === "notes") setJump({ id, focusTitle })
    setEditedMatch("")
    setSelectedID(id)
    setShowEditor(true)
    setCommandOpen(false)
    openPage("library")
  }

  function updateDraft(prompt: Prompt, next: Draft) {
    if (locked.current) return
    setSelectedID(prompt.id)
    if (query || currentFolder || scope === "drafts" || scope === "unfiled") setEditedMatch(prompt.id)
    originalDrafts.current[prompt.id] ??= prompt
    setDrafts((previous) => ({ ...previous, [prompt.id]: next }))
    queue.schedule(originalDrafts.current[prompt.id], next)
  }

  async function withWrite(action: () => Promise<void>) {
    if (locked.current) return
    locked.current = true
    generation.current++
    setWorking(true)
    setFailure("")
    setDialogError("")
    try { await action() }
    catch (error) {
      const message = error instanceof Error ? error.message : String(error)
      if (dialog) setDialogError(message)
      else setFailure(message)
      if ((dialog?.kind === "delete" || dialog?.kind === "discard") && drafts[dialog.prompt.id]) {
        setCheckpoint((prior) => ({ ...prior, [dialog.prompt.id]: message }))
      }
    }
    finally {
      locked.current = false
      setWorking(false)
      if (isNative) void refreshLibrary()
    }
  }

  function clearDraft(id: string) {
    delete originalDrafts.current[id]
    setCheckpoint((previous) => { const next = { ...previous }; delete next[id]; return next })
    setDrafts((previous) => { const next = { ...previous }; delete next[id]; return next })
  }

  function savePrompt(prompt: Prompt) {
    const draft = drafts[prompt.id]
    if (!draft) return
    if (!draft.title.trim() || !draft.body.trim()) {
      setFeedback("填写名称和正文后再保存。")
      return
    }
    setEditedMatch(prompt.id)
    queue.schedule(originalDrafts.current[prompt.id] ?? prompt, draft, true)
  }

  function preparePrompt(title: string, body: string, source?: Draft) {
    if (!ready || locked.current) return
    const id = newID()
    const folder = source?.folder ?? currentFolder
    if (!currentFolder || currentFolder !== folder) setScope("all")
    setQuery("")
    const item = { id, title: "", body: "", folder, tags: "", pinned: false, updated: new Date().toISOString() }
    setLibrary((previous) => ({ ...previous, prompts: [item, ...previous.prompts] }))
    originalDrafts.current[id] = item
    const edit = { title, body, folder, tags: source?.tags ?? "" }
    setDrafts((previous) => ({ ...previous, [id]: edit }))
    queue.schedule(item, edit)
    selectPrompt(id, true)
    if (modeRef.current === "split") requestAnimationFrame(() => titleField.current?.focus())
  }

  function createPrompt() { preparePrompt("", "") }

  function togglePin(item: Prompt) {
    if (!item.title) return
    void withWrite(async () => {
      if (isNative) await native("togglePin", { id: item.id, revision: queue.currentRevision })
      else if (!persist({ ...library, prompts: library.prompts.map((p) => p.id === item.id ? { ...p, pinned: !p.pinned } : p) })) return
      setFeedback(item.pinned ? "已取消置顶" : "已置顶")
    })
  }

  function discardPrompt(item: Prompt) {
    void withWrite(async () => {
      await queue.beforeWrite(item.id)
      if (isNative) await native("discardDraft", { id: item.id, revision: queue.currentRevision })
      clearDraft(item.id)
      if (!item.title) setLibrary((previous) => ({ ...previous, prompts: previous.prompts.filter((p) => p.id !== item.id) }))
      setDialog(null)
      setFeedback("已丢弃草稿")
    })
  }

  function deletePrompt(item: Prompt) {
    void withWrite(async () => {
      const next = { ...library, prompts: library.prompts.filter((p) => p.id !== item.id) }
      await queue.beforeWrite(item.id)
      if (isNative) {
        if (item.title) await native("deletePrompt", { original: item, revision: queue.currentRevision })
        else await native("discardDraft", { id: item.id, revision: queue.currentRevision })
        setLibrary(next)
      } else if (!persist(next)) return
      clearDraft(item.id)
      if (selectedID === item.id) setSelectedID(next.prompts[0]?.id ?? "")
      setDialog(null)
      setFeedback("已删除提示词")
    })
  }

  function movePrompts(moves: Move[], undo = false) {
    if (!moves.length || locked.current) return
    void withWrite(async () => {
      const edits = new Map(moves.map(edit => [edit.id, edit]))
      for (const change of moves) {
        if (drafts[change.id]) throw Error("有未保存的草稿。请先完成编辑。")
      }
      if (isNative) {
        await native("movePrompts", { moves, revision: queue.currentRevision })
      } else if (moves.some(change => library.prompts.find(p => p.id === change.id)?.folder !== change.from
        || (change.to && !library.folders.some(f => f.id === change.to)))) {
        throw Error("分类已变化，请重新选择。")
      }
      const move = (prev: Library) => ({ ...prev, prompts: prev.prompts.map(item => {
        const edit = edits.get(item.id)
        return edit ? {...item, folder: edit.to} : item
      }) })
      if (isNative) setLibrary(move)
      else if (!persist(move(library))) return
      setEditedMatch("")
      setDialog(null)
      setFeedback(undo ? "已撤销归类" : `已移动 ${moves.length} 条提示词`)
      setUndoMoves(undo ? [] : moves.map(({id, from, to}) => ({id, from:to, to:from})))
    })
  }

  async function copyPrompt(body: string, id?: string, quiet = false) {
    if (!body.trim()) return false
    try {
      if (isNative) await native("copy", { text: body, id })
      else await navigator.clipboard.writeText(body)
      if (!quiet) setFeedback("已复制正文")
      return true
    } catch { setFailure("无法访问剪贴板，请选中文字后手动复制。"); return false }
  }

  function downloadJSON() {
    if (isNative) {
      void native<boolean>("export").then((saved) => { if (saved) setFeedback("已导出提示词和分类") })
        .catch((error) => setFailure(String(error)))
      return
    }
    const data = {
      format: "promptshelf-workspace-prototype", exportedAt: new Date().toISOString(),
      folders: library.folders,
      prompts: library.prompts.filter((item) => item.title.trim() && item.body.trim()),
    }
    const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: "application/json" }))
    const link = document.createElement("a")
    link.href = url
    link.download = "promptshelf-workspace.json"
    link.click()
    setTimeout(() => URL.revokeObjectURL(url), 0)
    setFeedback("已导出已保存的提示词")
  }

  const fullSidebar = !isFocused && !compact && sidebarOpen
  const showFinder = () => { setShowNav(false); setCommandOpen(true) }
  const navigation = (
    <Navigation onFind={showFinder} count={draftCount} library={library} page={page} scope={scope} openScope={openScope} openPage={openPage}
      onCreate={(parent) => setDialog({ kind: "folder", parent })} />
  )

  const listControls = (
    <div className="toolbar-filter">
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button variant="ghost" size="icon-sm" aria-label="排序" title={query.trim() ? "搜索结果按相关性排列" : "排序"}
              disabled={!!query.trim()}><ArrowUpDown /></Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuGroup>
              <DropdownMenuItem onSelect={() => sortList("default")}>置顶优先 {sort === "default" && <Check />}</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => sortList("recent")}>最近编辑 {sort === "recent" && <Check />}</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => sortList("title")}>按名称 {sort === "title" && <Check />}</DropdownMenuItem>
            </DropdownMenuGroup>
          </DropdownMenuContent>
        </DropdownMenu>
      <div className="list-search">
        <Search aria-hidden />
        <Input ref={searchField} aria-label="筛选当前列表" placeholder={currentFolder ? "筛选此分类" : "筛选提示词"} value={query} title="筛选当前列表 ⌘F"
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229) return
            if (event.key === "Escape") { setEditedMatch(""); setQuery("") }
            if (event.key === "Enter" && prompt && !event.metaKey && !event.ctrlKey) {
              selectPrompt(prompt.id, true)
              if (mode === "split") requestAnimationFrame(() => titleField.current?.focus())
            }
            if (event.key === "ArrowDown" || event.key === "ArrowUp") {
              event.preventDefault()
              const current = results.findIndex((p) => p.id === selection)
              const index = current + (event.key === "ArrowDown" ? 1 : -1)
              if (results[index]) selectPrompt(results[index].id)
            }
          }}
          onChange={(e) => { setEditedMatch(""); setQuery(e.target.value); setSelectedID("") }} />
        {!query && <kbd aria-hidden>⌘ F</kbd>}
        {query && <Button size="icon-xs" variant="ghost" aria-label="清除筛选" onClick={() => setQuery("")}><X /></Button>}
      </div>
    </div>
  )

  const list = <section className="list-pane" aria-label="提示词列表">
    <PromptList items={results} folders={library.folders} drafts={drafts} selection={selection}
      select={selectPrompt} scope={scope} query={query} clear={() => setQuery("")} busy={working} copy={copyPrompt} />
  </section>

  function startTemplate(name: string, body: string) {
    setDialog(null)
    preparePrompt(name, body)
  }

  const editor = prompt && draft ? (
    <WritingDesk key={prompt.id} prompt={prompt} draft={draft} folders={library.folders} preferences={preferences}
      dirty={Boolean(drafts[prompt.id])} checkpoint={checkpoint[prompt.id]} busy={working} focused={isFocused}
      onComposition={onComposition} titleField={titleField} update={(next) => updateDraft(prompt, next)} onBack={() => { setFocused(false); setShowEditor(false) }}
      onFocus={() => setFocused(!isFocused)} onSave={() => savePrompt(prompt)} onCopy={(body) => copyPrompt(body, prompt.title ? prompt.id : undefined, body === draft.body)}
      onPin={() => togglePin(prompt)} onDelete={() => setDialog({ kind: prompt.title ? "delete" : "discard", prompt })}
      onRevert={() => setDialog({ kind: "discard", prompt })}
      onDuplicate={() => preparePrompt(draft.title + " 副本", draft.body, draft)} />
  ) : <Empty className="h-full">
    <EmptyHeader><EmptyMedia variant="icon"><FileText /></EmptyMedia>
      <EmptyTitle>{query ? "未找到匹配结果" : scope === "pinned" ? "暂无置顶提示词" : scope === "drafts" ? "暂无草稿" : "这里还没有提示词"}</EmptyTitle>
    </EmptyHeader>
    {query ? <Button variant="outline" onClick={() => openScope("all")}>查看全部提示词</Button>
      : <Button onClick={createPrompt}><Plus />新建提示词</Button>}
  </Empty>

  const notes = <NotesView currentFolder={currentFolder} items={results} folders={library.folders} drafts={drafts} selection={selection}
    checkpoint={checkpoint} preferences={preferences} busy={working} header={null} empty={results.length ? null : editor}
    jump={jump} filterKey={listKey}
    select={(item) => setSelectedID(item.id)} onComposition={onComposition}
    edit={updateDraft} save={savePrompt} copy={(body,id) => copyPrompt(body,id,true)} pin={togglePin}
    open={(item) => chooseView("split", item.id)} />

  const firstUse = <section className="welcome" aria-label="开始使用">
    <div className="welcome-inner">
      <div className="welcome-icon"><Layers2 /></div>
      <h1>创建第一条提示词</h1>
      <div className="welcome-actions">
        <Button onClick={createPrompt}><Plus />新建提示词</Button>
        <Button variant="outline" onClick={() => setDialog({ kind: "import" })}><FileInput />导入</Button>
      </div>
      <StarterList start={startTemplate} />
    </div>
  </section>

  return (
    <TooltipProvider>
      <div className="workspace" data-focus={isFocused} data-mobile-editor={showEditor} data-page={page} data-rail={fullSidebar}>
        {fullSidebar && <aside className="workspace-nav">
          <div className="brand">
            <span className="brand-mark"><Layers2 aria-hidden /></span>
            <span>PromptShelf</span>
            <Button size="icon-sm" variant="ghost" title="收起侧栏" aria-label="收起侧栏" onClick={toggleSidebar}><PanelLeftClose /></Button>
          </div>
          {navigation}
        </aside>}
        <div className="workspace-body">
        {(page === "library" || !fullSidebar) && <header className="topbar">
          {!fullSidebar && !isFocused && <Button size="icon-sm" variant="ghost" title="展开侧栏"
            aria-label={compact ? "打开导航" : "展开侧栏"} onClick={() => compact ? setShowNav(true) : toggleSidebar()}><PanelLeft /></Button>}
          {!fullSidebar && <Button variant="ghost" size="icon-sm" onClick={showFinder} aria-label="搜索提示词和操作" title="快速查找 ⌘K">
            <Search />
          </Button>}
          {page === "library" && !isFocused && <>
            <div className="scope-title">
              <h1 title={currentFolder ? folderPath(library.folders, currentFolder) : scopeTitle}>{scopeTitle}</h1>
              <span className="list-count">{results.length}</span>
            </div>
            {!blank && listControls}
          </>}
          {isFocused && <span className="focus-title">{draft?.title || "未命名提示词"}</span>}
          <div className="top-actions">
            {page === "library" && !isFocused &&
              <ViewSwitcher mode={mode} change={(next) => chooseView(next, selection)} />}
            {isFocused ? <Button variant="outline" onClick={() => setFocused(false)}>退出专注 <kbd>Esc</kbd></Button>
            : page === "library" && !blank && <>
              <Button size="icon-sm" variant="ghost" aria-label="批量归类" title="批量归类"
                disabled={!results.length || working} onClick={() => setDialog({kind: "organize"})}><FolderTree /></Button>
              <Button variant="ghost" disabled={!ready || working} aria-label="导入提示词" title="导入提示词"
                onClick={() => setDialog({ kind: "import" })}>
                <ArrowUpFromLine /><span className="wide-label">导入</span><span className="sr-only compact-label">导入提示词</span>
              </Button>
              <div className="new-actions">
                <Button disabled={!ready || working} onClick={createPrompt} title="新建提示词 ⌘N"><Plus /><span>新建<span className="wide-label">提示词</span></span></Button>
                <Button aria-label="从模板新建" disabled={!ready || working} onClick={() => setDialog({ kind: "templates" })} title="从模板新建"><ChevronDown /></Button>
              </div>
            </>}
            {page !== "library" && <Button variant="outline" onClick={() => { openPage("library"); setShowEditor(true) }}><ArrowLeft />返回编辑</Button>}
          </div>
        </header>}
        <main id="workspace-main" className="work-area">
          {page === "library" && (
            !ready ? <Empty><EmptyHeader><EmptyTitle>{loadError || "正在打开提示词库…"}</EmptyTitle></EmptyHeader>
              {loadError && <Button onClick={() => location.reload()}>重新加载</Button>}</Empty>
            : blank ? firstUse
            : mode === "notes" ? notes
            : isFocused ? <div className="focus-area">{editor}</div>
              : compact ? <div className="compact-pane">{showEditor && prompt ? editor : list}</div>
              : <ResizablePanelGroup orientation="horizontal" className="desktop-panes">
                <ResizablePanel id="prompt-list" defaultSize="288px" minSize="232px" maxSize="400px" className="panel-list">{list}</ResizablePanel>
                <ResizableHandle className="work-divider" aria-label="调整列表和编辑区宽度" />
                <ResizablePanel id="prompt-editor" minSize="440px" className="panel-editor">{editor}</ResizablePanel>
              </ResizablePanelGroup>
          )}
          {page === "folders" && <Categories library={library} drafts={drafts} openScope={openScope}
            undo={undoMoves.length ? () => movePrompts(undoMoves, true) : undefined}
            edit={(existing) => setDialog({ kind: "folder", existing })}
            create={(parent) => setDialog({ kind: "folder", parent })} />}
          {isNative && <References key={resetCount} jump={referenceJump} hidden={page !== "references"} feedback={setFeedback}
            addPrompt={preparePrompt} onEditing={setReferenceEditing} />}
          {page === "settings" && <Settings shortcut={shortcut} preferences={preferences} update={changePreferences}
            importData={() => setDialog({ kind: "import" })} exportData={downloadJSON} />}
        </main>
        </div>
        {feedback && !dialog && !failure && <div className="workspace-toast" role="status">{feedback}
          {undoMoves.length > 0 && feedback.startsWith("已移动") && <button disabled={working} onClick={() => movePrompts(undoMoves, true)}>撤销</button>}
        </div>}
        {(failure || (ready && loadError)) && !dialog && <div role="alert" className="workspace-error">
          <span>{failure || loadError}</span>
          {loadError && <Button size="sm" variant="outline" onClick={() => void refreshLibrary()}>重试</Button>}
          <Button size="icon-sm" aria-label="关闭错误" variant="ghost" onClick={() => { setFailure(""); setLoadError("") }}><X /></Button>
        </div>}
      </div>
      {dialog?.kind === "templates" && <NativeDialog title="从模板新建" close={() => setDialog(null)}>
        <div className="dialog-body"><StarterList start={startTemplate} />
          <div className="dialog-actions"><Button variant="outline" onClick={() => setDialog(null)}>取消</Button></div>
        </div>
      </NativeDialog>}
      <Sheet open={showNav} onOpenChange={setShowNav}>
        <SheetContent side="left" className="mobile-sheet">
          <SheetTitle className="px-4 pt-4">PromptShelf</SheetTitle>{navigation}
        </SheetContent>
      </Sheet>
      {commandOpen && <NativeDialog title="快速查找" close={() => setCommandOpen(false)} className="search-dialog">
        <QuickFind library={library} drafts={drafts} referenceEditing={referenceEditing}
          onPrompt={id => {
            if (!results.some(x => x.id === id)) { setScope("all"); setQuery("") }
            selectPrompt(id)
          }}
          onMore={term => { setCommandOpen(false); openScope("all"); setQuery(term) }}
          onFolder={id => { setCommandOpen(false); openScope(`folder:${id}`) }}
          onCopy={async item => {
            if (await copyPrompt((drafts[item.id] ?? item).body, item.title ? item.id : undefined)) setCommandOpen(false)
          }}
          onReference={id => { setCommandOpen(false); setReferenceJump({id}); openPage("references") }}
          onAction={key => {
            setCommandOpen(false)
            if (key === "new") createPrompt()
            else if (key === "import") setDialog({kind:"import"})
            else if (key === "split" || key === "notes") { openPage("library"); chooseView(key, selection ?? selectedID) }
            else openPage(key as Page)
          }} />
      </NativeDialog>}
      {dialog?.kind === "organize" && <NativeDialog className="organize-dialog" title="批量归类" close={() => { if (!working) setDialog(null) }}>
        <Organize items={results} folders={library.folders} drafts={drafts} busy={working} error={dialogError}
          close={() => setDialog(null)} move={moves => movePrompts(moves)} />
      </NativeDialog>}
      {dialog?.kind === "import" && <NativeDialog title="导入提示词" className="import-dialog" close={() => { if (!working) setDialog(null) }}>
        <ImportSheet busy={working} writeError={dialogError} library={library} currentFolder={currentFolder}
          close={() => setDialog(null)} confirm={(items, folder, archive) => {
          if (archive) {
            void withWrite(async () => {
              const count = await native<{prompts:number; folders:number}>("importArchive", {
                text: archive, revision: queue.currentRevision,
              })
              setFeedback(`已导入 ${count.prompts} 条提示词、${count.folders} 个分类`)
              setDialog(null)
              openScope("all")
            })
            return
          }
          const now = new Date().toISOString()
          const imported = items.map((item) => ({ ...item, id: newID(), folder, pinned: false, updated: now }))
          void withWrite(async () => {
            const saved = isNative ? await native<Prompt[]>("importPrompts", { prompts: imported, revision: queue.currentRevision }) : imported
            const next = { ...library, prompts: [...saved, ...library.prompts] }
            if (isNative) setLibrary(next)
            else if (!persist(next)) return
            setFeedback(`已导入 ${saved.length} 条提示词`)
            setDialog(null)
            setScope(folder ? `folder:${folder}` : "all")
            setQuery("")
            selectPrompt(saved[0].id)
          })
        }} />
      </NativeDialog>}
      {dialog?.kind === "folder" && <FolderDialog busy={working} writeError={dialogError} folders={library.folders} parent={dialog.parent} existing={dialog.existing}
        close={() => setDialog(null)} save={(folder) => {
          void withWrite(async () => {
            const saved = isNative ? await native<Folder>("saveFolder", {
              id: dialog.existing?.id, text: folder.name, parent: folder.parent, revision: queue.currentRevision,
            }) : folder
            const folders = library.folders.some((item) => item.id === saved.id)
              ? library.folders.map((item) => item.id === saved.id ? saved : item) : [...library.folders, saved]
            if (isNative) setLibrary({ ...library, folders })
            else if (!persist({ ...library, folders })) return
            setFeedback("已保存分类")
            setDialog(null)
          })
        }} />}
      {dialog?.kind === "discard" && <NativeDialog title="丢弃草稿？" close={() => { if (!working) setDialog(null) }}>
        <div className="dialog-body"><h2>丢弃草稿？</h2>
          <p>{dialog.prompt.title ? "将恢复上次保存的内容，本次改动无法找回。" : "这条草稿及其正文将永久删除，无法撤销。"}</p>
          {dialogError && <p role="alert" className="form-error">{dialogError}</p>}
          <div className="dialog-actions">
            <Button autoFocus variant="outline" onClick={() => setDialog(null)} disabled={working}>继续编辑</Button>
            <Button variant="destructive" onClick={() => discardPrompt(dialog.prompt)} disabled={working}>丢弃草稿</Button>
          </div>
        </div>
      </NativeDialog>}
      {dialog?.kind === "delete" && <NativeDialog title="删除提示词？" close={() => { if (!working) setDialog(null) }}>
        <div className="dialog-body">
          <h2 id="native-dialog-title">删除提示词？</h2>
          <p>“{dialog.prompt.title || "未命名提示词"}”及其草稿将永久删除，无法撤销。</p>
          {dialogError && <p role="alert" className="form-error">{dialogError}</p>}
          <div className="dialog-actions">
            <Button variant="outline" autoFocus disabled={working} onClick={() => setDialog(null)}>取消</Button>
            <Button variant="destructive" disabled={working} onClick={() => deletePrompt(dialog.prompt)}>删除</Button>
          </div>
        </div>
      </NativeDialog>}
    </TooltipProvider>
  )
}

function Navigation({ library, page, scope, openScope, openPage, onCreate, onFind, count }: {
  onFind: () => void; count: number; library: Library; page: Page; scope: Scope
  openScope: (scope: Scope) => void; openPage: (page: Page) => void
  onCreate: (parent?: string) => void
}) {
  const [collapsed, setCollapsed] = useState<Set<string>>(new Set())
  function folderRows(parent?: string, depth = 0): ReactNode {
    return library.folders.filter((folder) => folder.parent === parent).map((folder) => {
      const children = library.folders.some((item) => item.parent === folder.id)
      const open = !collapsed.has(folder.id)
      const key: Scope = `folder:${folder.id}`
      return <div key={folder.id}>
        <div className="folder-nav-row" style={{ paddingInlineStart: Math.min(depth, 6) * 12 }}>
          {children ? <Button variant="ghost" size="icon-xs" aria-label={`${open ? "折叠" : "展开"}${folder.name}`}
            aria-expanded={open} onClick={() => setCollapsed((previous) => {
              const next = new Set(previous)
              if (open) next.add(folder.id); else next.delete(folder.id)
              return next
            })}>{open ? <ChevronDown /> : <ChevronRight />}</Button> : <span className="folder-indent" />}
          <Button variant="ghost" className="nav-button" aria-current={page === "library" && scope === key ? "page" : undefined}
            onClick={() => openScope(key)}>
            {children && open ? <FolderOpen data-icon="inline-start" /> : <FolderClosed data-icon="inline-start" />}
            <span className="truncate">{folder.name}</span>
          </Button>
        </div>
        {children && open && folderRows(folder.id, depth + 1)}
      </div>
    })
  }
  return <nav className="nav-content" aria-label="工作台导航">
    <div className="nav-scroll">
      <Button variant="ghost" className="global-search" onClick={onFind} aria-label="搜索提示词和操作">
        <Search /><span>快速查找</span><kbd>⌘ K</kbd>
      </Button>
      {rootViews.map(({ id, label, icon: Icon }) => <Button key={id} variant="ghost" className="nav-button"
        aria-current={page === "library" && scope === id ? "page" : undefined} onClick={() => openScope(id)}>
        <Icon data-icon="inline-start" />{label}
        {id === "drafts" && count > 0 && <span className="nav-count">{count}</span>}
      </Button>)}
      {isNative && <Button variant="ghost" className="nav-button" aria-current={page === "references" ? "page" : undefined}
        onClick={() => openPage("references")}><Archive data-icon="inline-start" />资料库</Button>}
      <Separator className="nav-rule" />
      <div className="folder-label">
        <span>分类</span><Button variant="ghost" size="icon-xs" aria-label="新建分类" title="新建分类" onClick={() => onCreate()}><FolderPlus /></Button>
      </div>
      {folderRows()}
    </div>
    <div className="nav-bottom">
      <Button variant="ghost" className="nav-button" aria-current={page === "folders" ? "page" : undefined}
        onClick={() => openPage("folders")}><FolderClosed data-icon="inline-start" />管理分类</Button>
      <Button variant="ghost" className="nav-button" aria-current={page === "settings" ? "page" : undefined}
        onClick={() => openPage("settings")}><Settings2 data-icon="inline-start" />设置</Button>
    </div>
  </nav>
}

function StarterList({ start }: { start: (name: string, body: string) => void }) {
  return <div className="starter-list">
    <h2>从模板开始</h2>
    {starters.map(({ name, icon: Icon, body }) => <button key={name} onClick={() => start(name, body)}>
      <Icon /><span>{name}</span><ArrowRight />
    </button>)}
  </div>
}

function Categories({ library, drafts, openScope, edit, create, undo }: {
  undo?: () => void
  drafts: Record<string, Draft>; library: Library; openScope: (scope: Scope) => void; edit: (folder: Folder) => void; create: (parent?: string) => void
}) {
  const counts = useMemo(() => folderCounts(library.folders, library.prompts, drafts), [library, drafts])
  function rows(parent?: string, depth = 0): ReactNode {
    return library.folders.filter((folder) => folder.parent === parent).map((folder) => {
      const count = counts.get(folder.id) ?? 0
      return <div key={folder.id}>
        <div className="category-row" style={{ paddingInlineStart: 12 + Math.min(depth, 6) * 20 }}>
          <Button variant="ghost" className="justify-start min-w-0" onClick={() => openScope(`folder:${folder.id}`)}>
            <FolderClosed data-icon="inline-start" /><span className="truncate">{folder.name}</span>
          </Button>
          <span className="category-count">{count} 条</span>
          <DropdownMenu>
            <DropdownMenuTrigger asChild><Button variant="ghost" size="icon-sm" aria-label={`${folder.name}的操作`}><Ellipsis /></Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end"><DropdownMenuGroup>
              <DropdownMenuItem onSelect={() => edit(folder)}>编辑名称和上级…</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => create(folder.id)}>新建子分类…</DropdownMenuItem>
            </DropdownMenuGroup></DropdownMenuContent>
          </DropdownMenu>
        </div>
        {rows(folder.id, depth + 1)}
      </div>
    })
  }
  return <section className="secondary-pane">
    <div className="secondary-content">
      <div className="secondary-heading"><h1>管理分类</h1>
        <div className="flex items-center gap-2">
          {undo && <Button variant="outline" onClick={undo}>撤销上次归类</Button>}
          <Button onClick={() => create()}><FolderPlus data-icon="inline-start" />新建分类</Button>
        </div>
      </div>
      {library.folders.length > 0 ?
        <div className="category-list">{rows()}</div> :
        <Empty><EmptyHeader><EmptyMedia variant="icon"><FolderTree /></EmptyMedia><EmptyTitle>暂无分类</EmptyTitle></EmptyHeader></Empty>}
      {isNative && <Button variant="ghost" className="mt-4" onClick={() => void native("manageFolders")}>
        排序与删除分类 <ArrowUpRight />
      </Button>}
    </div>
  </section>
}

function NativeDialog({ children, title, close, className = "" }: {
  children: ReactNode; title: string; close: () => void; className?: string
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const element = ref.current
    element?.showModal()
    element?.querySelector<HTMLInputElement>("[data-dialog-focus]")?.focus()
    return () => { if (element?.open) element.close() }
  }, [])
  return <dialog ref={ref} aria-label={title} className={`native-dialog ${className}`}
    onCancel={(event) => { event.preventDefault(); close() }}>
    {children}
  </dialog>
}

function NativeFolderSelect({ folders, value, change, id, none }: {
  folders: Folder[]; value: string; change: (id: string) => void; id: string; none: string
}) {
  return <select id={id} className="native-select" value={value} onChange={(event) => change(event.target.value)}>
    <option value="">{none}</option>
    {folders.map((folder) => <option key={folder.id} value={folder.id}>{folderPath(folders, folder.id)}</option>)}
  </select>
}

function FolderDialog({ folders, parent, existing, close, save, busy, writeError }: {
  busy: boolean; writeError: string;
  folders: Folder[]; parent?: string; existing?: Folder; close: () => void; save: (folder: Folder) => void
}) {
  const [name, setName] = useState(existing?.name ?? "")
  const [parentID, setParentID] = useState(existing?.parent ?? parent ?? "")
  const [error, setError] = useState("")
  const available = existing ? folders.filter((folder) => !inFolder(folders, folder.id, existing.id)) : folders
  const title = existing ? "编辑分类" : parent ? "新建子分类" : "新建分类"

  function submit() {
    const normalized = name.trim()
    if (!normalized) return
    if (folders.some((folder) => folder.id !== existing?.id && folder.name === normalized && (folder.parent ?? "") === parentID)) {
      setError("这个上级分类下已有同名分类。")
      return
    }
    save({ id: existing?.id ?? newID(), name: normalized, parent: parentID || undefined })
  }

  return <NativeDialog title={title} close={() => { if (!busy) close() }}>
    <div className="dialog-body">
      <h2>{title}</h2>
      <FieldGroup className="dialog-fields">
        <Field data-invalid={Boolean(error)}><FieldLabel htmlFor="folder-name">名称</FieldLabel>
          <Input id="folder-name" autoFocus value={name} aria-invalid={Boolean(error)} aria-describedby={error ? "folder-error" : undefined}
            onChange={(event) => { setName(event.target.value); setError("") }} />
        </Field>
        <Field><FieldLabel htmlFor="parent-folder">上级分类</FieldLabel>
          <NativeFolderSelect id="parent-folder" none="顶层" folders={available} value={parentID}
            change={(id) => { setParentID(id); setError("") }} />
        </Field>
      </FieldGroup>
      {error && <div id="folder-error" role="alert" className="form-error">{error}</div>}
      {writeError && <div role="alert" className="form-error">{writeError}</div>}
      <div className="dialog-actions">
        <Button variant="outline" disabled={busy} onClick={close}>取消</Button>
        <Button onClick={submit} disabled={busy || !name.trim()}>{existing ? "保存" : "创建"}</Button>
      </div>
    </div>
  </NativeDialog>
}
