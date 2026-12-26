import { useEffect, useState, type ReactNode } from "react"
import { ArrowDownToLine, ArrowUpFromLine, ArrowUpRight, HardDrive, Keyboard, Monitor, Waypoints } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Select, SelectContent, SelectGroup, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"
import { isNative, native } from "./native"
import { applyLanguage, isPreference, setLanguage, t, type LanguageState } from "./i18n.ts"
import { useLanguageState } from "./use-language.ts"
import type { Preferences } from "./writing-desk"
import "./preferences.css"

type Quick = {notch: "hover" | "click" | "off"; notchMotion: string; afterCopy: "keep" | "close"}
type Props = {
  shortcut: string
  preferences: Preferences
  update: (p: Preferences) => void
  importData: () => void
  exportData: () => void
}

function Section({title, children}: {title:string; children:ReactNode}) {
  return <section className="preference-section" aria-label={title}>
    <h2>{title}</h2>
    <div className="preference-rows">{children}</div>
  </section>
}

function Choice({label, value, options, change, disabled=false}: {
  label:string; value:string; options:string[][]; change:(value:string)=>void; disabled?:boolean
}) {
  return <div className="preference-row">
    <span>{label}</span>
    <Select value={value} onValueChange={change} disabled={disabled}>
      <SelectTrigger aria-label={label}><SelectValue /></SelectTrigger>
      <SelectContent><SelectGroup>
        {options.map(([id, title]) => <SelectItem key={id} value={id}>{title}</SelectItem>)}
      </SelectGroup></SelectContent>
    </Select>
  </div>
}

export function Settings({shortcut, preferences, update, importData, exportData}: Props) {
  const { preference, resolved } = useLanguageState()
  const [quick, setQuick] = useState<Quick | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  useEffect(() => {
    if (!isNative) return
    let active = true
    const load = () => { void native<Quick>("quickSettings").then(next => {
      if (active) setQuick(next)
    }).catch(reason => { if (active) setError(String(reason)) }) }
    load()
    window.addEventListener("focus", load)
    return () => { active = false; window.removeEventListener("focus", load) }
  }, [resolved])
  async function changeLanguage(value: string) {
    if (busy || !isPreference(value) || value === preference) return
    if (!isNative) { setLanguage(value); return }
    setBusy(true); setError("")
    try { applyLanguage(await native<LanguageState>("language", {text:value})) }
    catch { setError(t("无法切换语言，请重试。", "Couldn’t change the language. Try again.")) }
    finally { setBusy(false) }
  }
  async function changeQuick(update: {text?:string; flag?:number}) {
    if (busy) return
    setBusy(true); setError("")
    try { setQuick(await native<Quick>("quickSettings", update)) }
    catch (reason) { setError(String(reason)) }
    finally { setBusy(false) }
  }
  function show(pane: string) {
    void native("settings", { text:pane }).catch(reason => setError(String(reason)))
  }
  return <section className="secondary-pane">
    <div className="secondary-content preference-page">
      <div className="secondary-heading"><h1>{t("设置", "Settings")}</h1></div>
      {error && <p className="form-error" role="alert">{error}</p>}
      <div className="preference-rows language-row">
        <Choice label={t("界面语言", "Language")} value={preference} disabled={busy}
          options={[["system",t("跟随系统","System Default")],["zh-Hans","简体中文"],["en","English"]]}
          change={value => void changeLanguage(value)} />
      </div>
      {isNative && <Section title={t("快速调用","Quick Access")}>
        <button className="preference-row" onClick={() => show("shortcuts")} title={t("修改全局快捷键","Change global shortcut")}>
          <Keyboard /><span>{t("全局快捷键","Global Shortcut")}</span>
          <kbd>{shortcut && !["Not Set","未设置"].includes(shortcut) ? shortcut : t("未设置","Not Set")}</kbd><ArrowUpRight />
        </button>
        {quick && <>
          <Choice label={t("灵动岛","Notch")} value={quick.notch} disabled={busy}
            options={[["hover",t("悬停展开","Open on Hover")],["click",t("点击展开","Open on Click")],["off",t("关闭","Off")]]}
            change={text => void changeQuick({text})} />
          <button className="preference-row" onClick={() => show("notch")} title={t("预览和调整灵动岛动画","Preview and adjust notch motion")}>
            <span>{t("灵动岛动画","Notch Motion")}</span><kbd>{quick.notchMotion}</kbd><ArrowUpRight aria-hidden="true" />
          </button>
          <label className="preference-row"><span>{t("复制后收起快捷面板","Close Quick Panel after copying")}</span>
            <Switch checked={quick.afterCopy==="close"} disabled={busy} aria-label={t("复制后收起快捷面板","Close Quick Panel after copying")}
              onCheckedChange={value => void changeQuick({flag:Number(value)})} />
          </label>
        </>}
      </Section>}
      <Section title={t("外观与编辑","Appearance & Editing")}>
        <Choice label={t("界面主题","Appearance")} value={preferences.theme} change={theme => update({...preferences,theme})}
          options={[["system",t("跟随系统","System Default")],["light",t("浅色","Light")],["dark",t("深色","Dark")]]} />
        <Choice label={t("正文字号（分栏 / 浏览）","Text Size (Split / Browse)")} value={preferences.font} change={font => update({...preferences,font})}
          options={["14","15","17","19"].map(size => [size, size+" / "+(Number(size)-1)+" px"])} />
        <label className="preference-row"><span>{t("宽松行距","Extra Line Spacing")}</span>
          <Switch aria-label={t("宽松行距","Extra Line Spacing")} checked={preferences.spacious}
            onCheckedChange={spacious => update({...preferences,spacious})} />
        </label>
        {isNative && <button className="preference-row" onClick={() => show("general")}>
          <Monitor /><span>{t("启动与系统设置","Startup & System Settings")}</span><ArrowUpRight />
        </button>}
      </Section>
      <Section title={t("数据","Data")}>
        <div className="preference-row">
          <Waypoints /><span>{t("提示词与分类","Prompts & Folders")}</span>
          <Button variant="outline" size="sm" onClick={importData}><ArrowUpFromLine />{t("导入","Import")}</Button>
          <Button variant="outline" size="sm" onClick={exportData} title={t("导出已保存的提示词及分类，不含草稿和资料","Export saved prompts and folders. Drafts and references are excluded.")}>
            <ArrowDownToLine />{t("导出 JSON","Export JSON")}
          </Button>
        </div>
        {isNative && <button className="preference-row" onClick={() => show("data")}>
          <HardDrive /><span>{t("完整备份与恢复","Full Backup & Restore")}</span><ArrowUpRight />
        </button>}
      </Section>
    </div>
  </section>
}
