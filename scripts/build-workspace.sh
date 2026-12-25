#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo/prototypes/workspace"
npm run build
node notices.mjs
node --input-type=module - "$repo" <<'JS'
import fs from 'node:fs'
import path from 'node:path'
const repo = process.argv[2]
const html = fs.readFileSync('dist/index.html', 'utf8')
const policy = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'"
const secured = html.replace('<head>', `<head><meta http-equiv="Content-Security-Policy" content="${policy}">`)
if (secured === html) throw Error('Missing workspace head')
fs.writeFileSync(path.join(repo, 'Promptly/Resources/PromptShelf-Workspace.html'), secured)
JS
