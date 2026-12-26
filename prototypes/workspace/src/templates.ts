import { t } from "./i18n.ts"
import { BookOpenText, Languages, SquareCode, type LucideIcon } from "lucide-react"

type Starter = { id: string; name: string; icon: LucideIcon; body: string }

export const starters = (): Starter[] => [
  {
    id: "reading", name: t("阅读与摘录", "Read and Extract Evidence"), icon: BookOpenText,
    body: t(`## 阅读目标

围绕「{{关注的问题}}」阅读以下材料。

## 材料

{{原文}}

## 输出

1. 用一句话概括核心发现。
2. 列出关键证据，每条附原文位置。
3. 区分作者结论和你的推断，标明材料未覆盖的部分。`, `## Reading goal

Read the material below with this question in mind: {{Question}}.

## Material

{{Source text}}

## Output

1. Summarize the main finding in one sentence.
2. List the key evidence and where it appears in the source.
3. Separate the author’s conclusions from your inferences. Flag anything the material doesn’t cover.`),
  },
  {
    id: "editing", name: t("中文润色", "Polish Chinese Writing"), icon: Languages,
    body: t(`请为{{目标读者}}润色下面这段文字。保留原意、数据和专有名词，删去重复表达，调整句子之间的衔接。

{{待润色的文字}}

先给出修改稿，再用三条以内的要点说明改动。`, `Polish the following Chinese text for {{Audience}}. Preserve the meaning, data, and proper names. Remove repetition and improve the transitions between sentences.

{{Text to edit}}

Give the revised text first. Then explain the changes in up to three bullet points.`),
  },
  {
    id: "code", name: t("代码复查", "Review Code"), icon: SquareCode,
    body: t(`请审查以下变更，优先检查行为回归和数据一致性。

## 预期行为
{{预期行为}}

## 变更
{{代码或差异}}

按影响排序，每项给出触发条件、具体位置与验证方法。`, `Review the following changes for behavior regressions and data consistency issues.

## Expected behavior
{{Expected behavior}}

## Changes
{{Code or diff}}

Rank findings by impact. For each one, explain when it occurs, where it occurs, and how to verify it.`),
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
