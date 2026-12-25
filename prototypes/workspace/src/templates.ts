import { BookOpenText, Languages, SquareCode, type LucideIcon } from "lucide-react"

type Starter = { name: string; icon: LucideIcon; body: string }

export const starters: Starter[] = [
  {
    name: "阅读与摘录", icon: BookOpenText,
    body: `## 阅读目标

围绕「{{关注的问题}}」阅读以下材料。

## 材料

{{原文}}

## 输出

1. 用一句话概括核心发现。
2. 列出关键证据，每条附原文位置。
3. 区分作者结论和你的推断，标明材料未覆盖的部分。`,
  },
  {
    name: "中文润色", icon: Languages,
    body: `请为{{目标读者}}润色下面这段文字。保留原意、数据和专有名词，删去重复表达，调整句子之间的衔接。

{{待润色的文字}}

先给出修改稿，再用三条以内的要点说明改动。`,
  },
  {
    name: "代码复查", icon: SquareCode,
    body: `请审查以下变更，优先检查行为回归和数据一致性。

## 预期行为
{{预期行为}}

## 变更
{{代码或差异}}

按影响排序，每项给出触发条件、具体位置与验证方法。`,
  },
]

export function variablesIn(body: string) {
  return [...new Set(Array.from(body.matchAll(/\{\{([^{}\r\n]{1,80})\}\}/g), match => match[1].trim()).filter(Boolean))]
}

export function fillTemplate(body: string, values: Record<string, string>) {
  return body.replace(/\{\{([^{}\r\n]{1,80})\}\}/g, (match, name: string) => {
    const key = name.trim()
    return Object.hasOwn(values, key) && values[key].trim() ? values[key] : match
  })
}
