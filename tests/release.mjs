import assert from 'node:assert/strict'
import { readFileSync, readdirSync, existsSync, statSync } from 'node:fs'
import { basename, dirname, join, resolve } from 'node:path'

const text = file => readFileSync(file, 'utf8')
const json = file => JSON.parse(text(file))
const guides = locale => readdirSync('docs/' + locale).filter(name => name.endsWith('.md')).sort()
const pages = guides('en')
assert.equal(pages.length, 12)
assert.deepEqual(guides('zh-CN'), pages)
const schema = json('docs/examples/intents.schema.json').properties
const fields = schema.intents.items
const version = text('VERSION').trim()
assert.match(version, /^\d+\.\d+\.\d+$/)
const releases = 'https://github.com/RJ2045-PRC/Huh/releases'
const tag = 'v' + version
assert(text('CHANGELOG.md').includes(releases + '/tag/' + tag + ')'), 'Missing release in CHANGELOG')
if (process.env.GITHUB_REF_TYPE === 'tag') assert.equal(process.env.GITHUB_REF_NAME, tag)
const documents = [
  'AGENTS.md', 'CHANGELOG.md', '.github/CONTRIBUTING.md', '.github/SECURITY.md', 'examples/README.md',
  ...readdirSync('docs').filter(name => name.endsWith('.md')).map(name => join('docs', name))
]
if (existsSync('CLAUDE.md')) documents.push('CLAUDE.md')
if (existsSync('docs/history')) {
  for (const file of readdirSync('docs/history', { recursive: true })) {
    if (file.endsWith('.md')) documents.push(join('docs/history', file))
  }
}
for (const locale of ['en', 'zh-CN']) {
  const home = locale === 'en' ? 'README.md' : 'README.zh-CN.md'
  documents.push(home, ...pages.map(page => join('docs', locale, page)))
  const overview = text(home)
  assert(overview.includes('(https://github.com/RJ2045-PRC/homebrew-tap)'), home + ' missing tap link')
  for (const file of [home, join('docs', locale, '01-start.md')]) {
    const guide = text(file)
    assert(guide.includes('brew install --cask RJ2045-PRC/tap/huh'), file + ' missing Homebrew install')
    for (const ext of ['zip', 'dmg']) {
      const url = releases + '/download/' + tag + '/Huh-' + version + '-macOS-arm64.' + ext
      assert(guide.includes(url), file + ' missing ' + url)
    }
  }
  for (const component of ['hero.gif', 'flowchart LR', '03-review.png', '07-intent-import.png', 'huh-demo.mp4']) {
    assert(overview.includes(component), home + ' missing ' + component)
  }
  for (const name of ['everyday', 'ui-design', 'coding', 'research', 'writing']) {
    const path = join('examples/intents', locale, name + '.json')
    const sample = json(path)
    assert.equal(sample.format, schema.format.const)
    assert.equal(sample.version, schema.version.const)
    assert(sample.intents.length && statSync(path).size <= 1048576)
    for (const item of sample.intents) {
      assert.deepEqual(Object.keys(item).sort(), [...fields.required].sort())
      assert(item.name.trim() && typeof item.instruction === 'string')
      for (const key of ['role', 'image']) assert(fields.properties[key].enum.includes(item[key]), path)
      for (const key of ['link', 'surrounding']) assert.equal(typeof item[key], 'boolean')
    }
  }
  for (const demo of ['huh-demo', 'huh-intent-demo']) {
    const base = join('docs/media', locale, demo)
    assert(statSync(base + '.mp4').size > 0)
    assert(text(base + '.srt').includes(' --> '))
  }
}

let links = 0
for (const file of documents) {
  const content = text(file)
  for (const match of content.matchAll(/\]\(([^)]+)\)|(?:src|href)="([^"]+)"/g)) {
    const link = match[1] ?? match[2]
    if (/^https?:\/\//.test(link)) continue
    const [relative, fragment] = link.split('#')
    const path = relative ? resolve(dirname(file), decodeURIComponent(relative.split('?')[0])) : file
    assert(existsSync(path), file + ' → ' + link)
    if (fragment) {
      const headings = [...text(path).matchAll(/^#+ (.+)$/gm)]
      assert(headings.some(h => h[1].toLowerCase().replace(/[^\p{L}\p{N}_ -]/gu, '').replaceAll(' ', '-') === fragment), link)
    }
    links++
  }
}
// Swift compiles each tree as a single module. Temporary builds also flatten basenames.
const filenames = new Set()
for (const root of ['mac/global', 'tests/global']) {
  const files = readdirSync(root, { recursive: true }).filter(file => file.endsWith('.swift'))
  assert(files.includes('main.swift') && files.length > 1, root + ' missing Swift sources')
  for (const file of files) {
    const source = join(root, file)
    const name = basename(file).toLowerCase()
    if (file !== 'main.swift') {
      assert(name !== 'main.swift' && !filenames.has(name), 'Duplicate Swift filename ' + source)
      filenames.add(name)
    }
    if (root === 'mac/global') {
      assert(!/\b(?:Text|Button|Label|TextField|Picker|Toggle)\("[\p{Script=Han}]/u.test(text(source)),
        'Check untranslated control in ' + source)
    }
  }
}
console.log(documents.length, 'documents,', links, 'local links, 10 intent packs and both demo pairs verified')
