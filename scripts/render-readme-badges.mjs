// Local SVGs keep the README independent of third-party badge services.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs"

const output = new URL("../docs/badges/", import.meta.url)
mkdirSync(output, { recursive: true })
const { version } = JSON.parse(readFileSync(new URL("../prototypes/workspace/package.json", import.meta.url)))
const icons = {
  globe: '<circle cx="10" cy="10" r="8"/><ellipse cx="10" cy="10" rx="3.5" ry="8"/><path d="M2 10h16"/>',
  download: '<path d="M10 2v11m-4.5-4.5L10 13l4.5-4.5M2.5 12v4Q2.5 18 5 18h10q2.5 0 2.5-2v-4"/>',
  mac: '<rect x="3" y="3" width="14" height="11" rx="2"/><path d="M1 17h18"/>',
  tag: '<path d="M2 3v7l8 8 8-8-8-8H3Q2 2 2 3Z"/><circle cx="6.5" cy="6.5" r="1.3"/>',
  book: '<path d="M10 5Q6 2 2 4v12q4-2 8 1 4-3 8-1V4q-4-2-8 1v12"/>',
  box: '<path d="M3 7h14v10H3zM2 3h16v4H2zM8 10h4"/>',
  check: '<path d="M10 1 3 4v5q0 6 7 10 7-4 7-10V4ZM6.6 10l2.2 2.3 4.8-5"/>',
  code: '<path d="m6 5-4.5 5L6 15m8-10 4.5 5-4.5 5m-5.6 2L11.6 3"/>',
  file: '<path d="M4 2h8l4 4v12H4zM12 2v5h4M7 10h6m-6 4h4"/>',
  layers: '<path d="m10 2 9 4.5-9 4.5-9-4.5L10 2Zm-9 9 9 4.5 9-4.5M3 15.4 10 19l7-3.6"/>',
  issues: '<path d="M5 17 2 19V5q0-2 2-2h12q2 0 2 2v9q0 2-2 2H6zM6 8h8m-8 4h5"/>',
  photo: '<rect x="2" y="3" width="16" height="14" rx="2"/><circle cx="7" cy="8" r="1.4"/><path d="m3 16 4-4 3 2 4-5 4 4"/>',
}
const colors = {
  primary: ["#12654f", "#12654f", "#fff", "#c2f9de"],
  dark: ["#173441", "#28505b", "#f7fffc", "#9de4cf"],
  light: ["#eff8f5", "#afd2c6", "#154f42", "#23745e"],
}
function badge(name, text, width, icon, style = "light") {
  const [background, border, foreground, accent] = colors[style]
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="30" viewBox="0 0 ${width} 30" role="img" aria-label="${text}">
  <title>${text}</title>
  <rect x=".5" y=".5" width="${width-1}" height="29" rx="7" fill="${background}" stroke="${border}"/>
  <g fill="none" stroke="${accent}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" transform="translate(11 7) scale(.8)">${icons[icon]}</g>
  <text x="${(width+22)/2}" y="19.6" fill="${foreground}" font-family="-apple-system,BlinkMacSystemFont,Segoe UI,PingFang SC,Arial,sans-serif" font-size="13" font-weight="600" text-anchor="middle">${text}</text>
</svg>\n`
  writeFileSync(new URL(name + ".svg", output), svg)
}
badge("english", "English", 94, "globe", "dark")
badge("zh-hans", "简体中文", 100, "globe", "dark")
badge("version", "v" + version, 95, "tag")
badge("mac", "macOS 14+ · Apple Silicon", 222, "mac")
badge("license", "MIT", 70, "file")
badge("zip", "ZIP", 69, "box")
badge("sha256", "SHA-256", 105, "check")
for (const [key, zh, en, chineseWidth, englishWidth, icon, style] of [
  ["download", "下载 DMG", "Download DMG", 116, 151, "download", "primary"],
  ["starter", "中文示例库", "English Samples", 111, 158, "layers", "light"],
  ["notes", "更新说明", "Release Notes", 100, 144, "book", "light"],
  ["build", "源码构建", "Build", 100, 80, "code", "light"],
  ["changes", "版本记录", "Changelog", 100, 119, "tag", "light"],
  ["feedback", "反馈问题", "Report an Issue", 100, 153, "issues", "light"],
  ["static", "静态图", "Still Image", 89, 120, "photo", "light"],
  ["credits", "许可与致谢", "Credits", 111, 98, "file", "light"],
]) {
  badge(key + "-en", en, englishWidth, icon, style)
  badge(key + "-zh", zh, chineseWidth, icon, style)
}
