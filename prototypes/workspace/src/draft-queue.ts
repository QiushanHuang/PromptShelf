import { t } from "./i18n.ts"
import type { Draft, Prompt } from "./library"

export type PendingEdit = { edited: Prompt; original: Prompt }

type Storage = {
  keep: (edit: PendingEdit, revision: number) => Promise<void>
  save: (edit: PendingEdit, revision: number) => Promise<Prompt>
  discard: (id: string, revision: number) => Promise<void>
  report: (id: string, status: string, saved?: Prompt) => void
}
type Entry = { original: Prompt; draft: Draft; timer?: ReturnType<typeof setTimeout> }

// Each card owns its debounce interval. Serialize the actual writes so the
// baseline for a second edit is always the first write's acknowledged version.
export class DraftQueue {
  private entries = new Map<string, Entry>()
  private composing = new Set<string>()
  private paused = new Set<string>()
  private tail = Promise.resolve()
  private revision = 0
  private storage: Storage
  private delay: number

  constructor(storage: Storage, delay = 650) {
    this.storage = storage
    this.delay = delay
  }

  get currentRevision() { return this.revision }

  reset(revision: number) {
    for (const entry of this.entries.values()) clearTimeout(entry.timer)
    this.entries.clear()
    this.composing.clear()
    this.paused.clear()
    this.revision = revision
  }

  schedule(original: Prompt, draft: Draft, immediate = false) {
    const id = original.id
    const previous = this.entries.get(id)
    clearTimeout(previous?.timer)
    const entry = { original: previous?.original ?? original, draft }
    this.entries.set(id, entry)
    this.storage.report(id, "pending")
    this.arm(id, entry, immediate)
  }

  composition(id: string, active: boolean) {
    this.suspend(this.composing, id, active)
  }

  pause(id: string, active: boolean) {
    this.suspend(this.paused, id, active)
  }

  private suspend(group: Set<string>, id: string, active: boolean) {
    if (active === group.has(id)) return
    if (active) group.add(id)
    else group.delete(id)
    const entry = this.entries.get(id)
    if (!entry) return
    clearTimeout(entry.timer)
    if (!active) this.arm(id, entry)
  }

  async beforeWrite(id: string) {
    clearTimeout(this.entries.get(id)?.timer)
    this.entries.delete(id)
    this.composing.delete(id)
    await this.tail
  }

  private ready(id: string, entry: Entry) {
    return this.entries.get(id) === entry && !this.composing.has(id) && !this.paused.has(id)
  }

  private arm(id: string, entry: Entry, immediate = false) {
    if (!this.ready(id, entry)) return
    const run = () => { this.tail = this.tail.then(() => this.write(id, entry)) }
    if (immediate) run()
    else entry.timer = setTimeout(run, this.delay)
  }

  private async write(id: string, entry: Entry) {
    if (!this.ready(id, entry)) return
    const revision = this.revision
    const { original, draft: { title, body, folder, tags } } = entry
    const edited = { ...original, title, body, folder, tags }
    const changed = !original.title || title !== original.title || body !== original.body
      || folder !== original.folder || tags !== original.tags
    try {
      this.storage.report(id, "saving")
      let saved: Prompt | undefined
      if (!changed) {
        await this.storage.discard(id, revision)
      } else {
        // A failed conflict check or incomplete input must leave a recoverable draft.
        await this.storage.keep({ original, edited }, revision)
        if (!this.ready(id, entry)) return
        if (!title.trim() || !body.trim()) {
          this.entries.delete(id)
          this.storage.report(id, "saved")
          return
        }
        saved = await this.storage.save({ original, edited }, revision)
      }
      const current = this.entries.get(id)
      if (!current || revision !== this.revision) return
      if (current !== entry) {
        if (saved) {
          current.original = saved
          this.storage.report(id, "pending", saved)
        }
        return
      }
      this.entries.delete(id)
      this.storage.report(id, "committed", saved)
    } catch (error) {
      if (this.entries.get(id) !== entry) return
      this.entries.delete(id)
      this.storage.report(id, (error instanceof Error ? error.message : String(error)) || t("写入失败", "Couldn’t save changes"))
    }
  }
}
