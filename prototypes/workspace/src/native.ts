type NativeHandler = { postMessage: (payload: string) => Promise<string> }
const handler = (window as Window & { webkit?: { messageHandlers?: { workspace?: NativeHandler } } })
  .webkit?.messageHandlers?.workspace
export const isNative = Boolean(handler)

export async function native<T = void>(action: string, args: Record<string, unknown> = {}): Promise<T> {
  if (!handler) throw Error("仅在 PromptShelf 中可用。")
  return JSON.parse(await handler.postMessage(JSON.stringify({ action, ...args }))) as T
}
