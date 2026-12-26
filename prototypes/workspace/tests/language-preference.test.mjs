import assert from "node:assert/strict"
import test from "node:test"
import {
  applyLanguage, isPreference, language, languageState, resolveLanguage, setLanguage, subscribeLanguage, t
} from "../src/i18n.ts"

test("system language follows the first supported regional variant", () => {
  assert.equal(resolveLanguage("system", ["de", "zh-TW", "en-US"]), "zh-Hans")
  assert.equal(resolveLanguage("system", ["en_GB", "zh-Hans"]), "en")
  assert.equal(resolveLanguage("system", ["ko-KR"]), "en")
  assert.equal(resolveLanguage("zh-Hans", ["en"]), "zh-Hans")
  assert.equal(resolveLanguage("en", ["zh-Hans"]), "en")
  assert.equal(isPreference("unsupported"), false)
})

test("delayed replies and invalid payloads cannot undo a switch", () => {
  const changes = []
  const stop = subscribeLanguage(() => changes.push(languageState()))
  const start = languageState().revision
  applyLanguage({ preference: "en", resolved: "en", revision: start + 2 })
  applyLanguage({ preference: "zh-Hans", resolved: "zh-Hans", revision: start + 1 })
  applyLanguage({ preference: "en", resolved: "zh-Hans", revision: start + 3 })
  applyLanguage({ preference: "invalid", resolved: "en", revision: start + 3 })
  applyLanguage({ preference: "system", resolved: "xx", revision: start + 3 })
  assert.equal(changes.length, 1)
  assert.equal(t("语言", "Language"), "Language")
  assert.equal(language(), "en")
  stop()
  setLanguage("zh-Hans")
  assert.equal(t("语言", "Language"), "语言")
  assert.equal(changes.length, 1)
})
