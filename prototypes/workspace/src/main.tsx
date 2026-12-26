import { StrictMode } from "react"
import { createRoot } from "react-dom/client"
import { Workspace } from "./workspace"
import { useLanguage } from "./use-language.ts"
import "./index.css"

function App() {
  useLanguage()
  return <Workspace />
}

createRoot(document.getElementById("root")!).render(<StrictMode><App /></StrictMode>)
