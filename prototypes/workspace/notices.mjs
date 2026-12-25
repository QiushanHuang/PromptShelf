import { readFileSync, writeFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

const { packages } = JSON.parse(readFileSync('package-lock.json', 'utf8'))
const credits = new Map()
for (const [folder, metadata] of Object.entries(packages)) {
  if (!folder || metadata.dev || metadata.optional) continue
  const name = folder.split('node_modules/').at(-1)
  const license = readdirSync(folder).find((file) => /^(license|copying)([.-]|$)/i.test(file))
  if (!license && name === 'react-remove-scroll-bar') continue // Upstream notice included in NOTICE.txt.
  if (!license) throw Error('Missing notice for ' + name)
  const content = readFileSync(join(folder, license), 'utf8').trim()
    .split('\n').map((line) => line.trimEnd()).join('\n')
  if (!credits.has(content)) credits.set(content, [])
  credits.get(content).push(name + ' ' + metadata.version)
}
const text = [readFileSync('NOTICE.txt', 'utf8').trim(), ...[...credits.entries()].map(
  ([license, names]) => names.join(', ') + '\n\n' + license
)].join('\n\n---------------------------\n\n')
writeFileSync('../../Promptly/Resources/WORKSPACE_NOTICES.txt', text + '\n')
