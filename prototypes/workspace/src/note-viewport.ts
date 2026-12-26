import { t } from "./i18n.ts"
import type { Folder } from "./library"

type Reveal = (near: boolean) => void

// Show the first screen synchronously. Further down, the text of every
// article stays in the document, but only nearby cards need native editors.
export const initialCards = 16

export function orderChanged(previous: { id: string }[], next: { id: string }[]) {
  return previous !== next && (previous.length !== next.length || previous.some((item, i) => item.id !== next[i].id))
}

/** One observer per scroll pane, without a scroll listener or polling. */
export class NoteViewport {
  private observer?: IntersectionObserver
  private listeners = new Map<Element, Reveal>()

  watch = (card: HTMLElement, reveal: Reveal) => {
    if (!this.observer) {
      const root = card.closest(".notes-scroll")
      this.observer = new IntersectionObserver((records, observer) => {
        if (observer !== this.observer) return
        for (const entry of records) this.listeners.get(entry.target)?.(entry.isIntersecting)
      }, { root, rootMargin: "800px 0px" })
    }
    this.listeners.set(card, reveal)
    this.observer.observe(card)
    return () => {
      if (this.listeners.get(card) !== reveal) return
      this.listeners.delete(card)
      this.observer?.unobserve(card)
      if (!this.listeners.size) {
        this.observer?.disconnect()
        this.observer = undefined
      }
    }
  }
}

/** Resolve each distinct path once per folder snapshot, including malformed imports. */
export function notePaths(folders: Folder[]) {
  const byID = new Map(folders.map((f) => [f.id, f]))
  const paths = new Map<string, string>()
  return (id: string) => {
    const cached = paths.get(id)
    if (cached !== undefined) return cached || t("未分类", "Unfiled")
    const labels: string[] = []
    const visited = new Set<string>()
    let folder = byID.get(id)
    while (folder && !visited.has(folder.id)) {
      visited.add(folder.id)
      labels.push(folder.name)
      folder = folder.parent ? byID.get(folder.parent) : undefined
    }
    const value = labels.reverse().join(" / ")
    paths.set(id, value)
    return value || t("未分类", "Unfiled")
  }
}

/**
 * A scrollbar jump can put a text-only row under the pointer before its first
 * intersection notification. Recover the clicked character before mounting the
 * editor. Both the DOM range and textarea use UTF-16 offsets, including emoji.
 */
export function textOffsetAt(element: HTMLElement, x: number, y: number) {
  const doc = element.ownerDocument
  const position = doc.caretPositionFromPoint?.(x, y)
  const range = position ? undefined : doc.caretRangeFromPoint?.(x, y)
  const node = position?.offsetNode ?? range?.startContainer
  if (node !== element.firstChild || node?.nodeType !== 3) return
  const offset = position?.offset ?? range?.startOffset
  if (offset === undefined) return
  // A textarea normalizes CRLF to one LF. Static text retains the source.
  const prefix = node.nodeValue?.slice(0, offset) ?? ""
  return prefix.includes("\r\n") ? prefix.replace(/\r\n/g, "\n").length : offset
}
