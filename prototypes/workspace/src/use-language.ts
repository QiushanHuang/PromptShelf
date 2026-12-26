import { useSyncExternalStore } from "react"
import { languageState, subscribeLanguage } from "./i18n.ts"

export function useLanguageState() {
  return useSyncExternalStore(subscribeLanguage, languageState, languageState)
}

export function useLanguage() {
  return useLanguageState().resolved
}
