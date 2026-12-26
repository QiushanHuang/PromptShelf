import { useEffect, useState, type ReactNode } from "react"
import { ArrowDownToLine, ArrowUpFromLine, ArrowUpRight, HardDrive, Keyboard, Monitor, Waypoints } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Select, SelectContent, SelectGroup, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"
import { isNative, native } from "./native"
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
  }, [])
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
      <div className="secondary-heading"><h1>设置</h1></div>
      {error && <p className="form-error" role="alert">{error}</p>}
      {isNative && <Section title="快速调用">
        <button className="preference-row" onClick={() => show("shortcuts")} title="修改全局快捷键">
          <Keyboard /><span>全局快捷键</span>
          <kbd>{shortcut && shortcut!=="Not Set" ? shortcut : "未设置"}</kbd><ArrowUpRight />
        </button>
        {quick && <>
          <Choice label="灵动岛" value={quick.notch} disabled={busy}
            options={[["hover","悬停展开"],["click","点击展开"],["off","关闭"]]}
            change={text => void changeQuick({text})} />
          <button className="preference-row" onClick={() => show("notch")} title="预览和调整灵动岛动画">
            <span>灵动岛动画</span><kbd>{quick.notchMotion}</kbd><ArrowUpRight aria-hidden="true" />
          </button>
          <label className="preference-row"><span>复制后收起快捷面板</span>
            <Switch checked={quick.afterCopy==="close"} disabled={busy} aria-label="复制后收起快捷面板"
              onCheckedChange={value => void changeQuick({flag:Number(value)})} />
          </label>
        </>}
      </Section>}
      <Section title="外观与编辑">
        <Choice label="界面主题" value={preferences.theme} change={theme => update({...preferences,theme})}
          options={[["system","跟随系统"],["light","浅色"],["dark","深色"]]} />
        <Choice label="正文字号（分栏 / 浏览）" value={preferences.font} change={font => update({...preferences,font})}
          options={["14","15","17","19"].map(size => [size, size+" / "+(Number(size)-1)+" px"])} />
        <label className="preference-row"><span>宽松行距</span>
          <Switch aria-label="宽松行距" checked={preferences.spacious}
            onCheckedChange={spacious => update({...preferences,spacious})} />
        </label>
        {isNative && <button className="preference-row" onClick={() => show("general")}>
          <Monitor /><span>启动与系统设置</span><ArrowUpRight />
        </button>}
      </Section>
      <Section title="数据">
        <div className="preference-row">
          <Waypoints /><span>提示词与分类</span>
          <Button variant="outline" size="sm" onClick={importData}><ArrowUpFromLine />导入</Button>
          <Button variant="outline" size="sm" onClick={exportData} title="导出已保存的提示词及分类，不含草稿和资料">
            <ArrowDownToLine />导出 JSON
          </Button>
        </div>
        {isNative && <button className="preference-row" onClick={() => show("data")}>
          <HardDrive /><span>完整备份与恢复</span><ArrowUpRight />
        </button>}
      </Section>
    </div>
  </section>
}
