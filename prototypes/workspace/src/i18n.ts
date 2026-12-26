export type Language = "zh-Hans" | "en"
export type LanguagePreference = "system" | Language
export type LanguageState = { preference: LanguagePreference; resolved: Language; revision: number }

declare global {
  interface Window {
    promptShelfLanguage?: LanguageState
  }
}

const storageKey = "promptshelf-language:v1"
const listeners = new Set<() => void>()
const hasPage = typeof window !== "undefined" && typeof document !== "undefined"
const nativePage = hasPage && !!window.promptShelfLanguage

export function isPreference(value: unknown): value is LanguagePreference {
  return value === "en" || value === "zh-Hans" || value === "system"
}

export function resolveLanguage(preference: LanguagePreference, preferred: readonly string[]): Language {
  if (preference !== "system") return preference
  for (const identifier of preferred) {
    const code = identifier.toLowerCase().split(/[-_]/)[0]
    if (code === "zh") return "zh-Hans"
    if (code === "en") return "en"
  }
  return "en"
}

function browserState(): LanguageState {
  let preference: LanguagePreference = "system"
  if (hasPage && !nativePage) {
    try {
      const value = localStorage.getItem(storageKey)
      if (isPreference(value)) preference = value
    } catch { /* The standalone preview can run without persistent storage. */ }
  }
  return { preference, resolved: resolveLanguage(preference, hasPage ? navigator.languages : ["zh"]), revision: 0 }
}

// Native documents receive the resolved language before the first React render.
let state: LanguageState = nativePage ? window.promptShelfLanguage! : browserState()
export const languageState = () => state
export const language = (): Language => state.resolved
export const t = (zh: string, en: string): string => language() === "en" ? en : zh

export function subscribeLanguage(callback: () => void) {
  listeners.add(callback)
  return () => { listeners.delete(callback) }
}

function updateDocument() {
  if (!hasPage) return
  document.documentElement.lang = state.resolved
  document.title = t("PromptShelf · 工作台", "PromptShelf · Workbench")
}

export function applyLanguage(next: LanguageState) {
  if (!next || !isPreference(next.preference) || !["zh-Hans", "en"].includes(next.resolved)
      || !Number.isSafeInteger(next.revision) || next.revision < state.revision
      || (next.preference !== "system" && next.preference !== next.resolved)) return
  if (state.preference === next.preference && state.resolved === next.resolved && state.revision === next.revision) return
  state = { preference: next.preference, resolved: next.resolved, revision: next.revision }
  updateDocument()
  listeners.forEach(listener => listener())
}

// In the app a preference change is committed by the native settings owner.
// Standalone previews and server-rendered component tests use this local path.
export function setLanguage(preference: LanguagePreference) {
  if (!isPreference(preference) || nativePage) return
  if (hasPage) {
    try { localStorage.setItem(storageKey, preference) } catch { /* Session only. */ }
  }
  applyLanguage({
    preference,
    resolved: resolveLanguage(preference, hasPage ? navigator.languages : ["zh"]),
    revision: state.revision + 1,
  })
}

if (hasPage) {
  updateDocument()
  if (nativePage) {
    window.addEventListener("promptshelf-language", event => {
      applyLanguage((event as CustomEvent<LanguageState>).detail)
    })
  } else {
    window.addEventListener("languagechange", () => {
      if (state.preference === "system") setLanguage("system")
    })
  }
}
