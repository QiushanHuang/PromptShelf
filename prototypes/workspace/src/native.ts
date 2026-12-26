import { t } from "./i18n.ts"

type NativeHandler = { postMessage: (payload: string) => Promise<string> }
const handler = typeof window === "undefined" ? undefined : (window as Window & { webkit?: { messageHandlers?: { workspace?: NativeHandler } } })
  .webkit?.messageHandlers?.workspace
export const isNative = Boolean(handler)

export async function native<T = void>(action: string, args: Record<string, unknown> = {}): Promise<T> {
  if (!handler) throw Error(t("仅在 PromptShelf 中可用。", "This action requires the PromptShelf app."))
  return JSON.parse(await handler.postMessage(JSON.stringify({ action, ...args }))) as T
}
