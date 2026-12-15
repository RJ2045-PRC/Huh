import assert from 'node:assert/strict'
import { createCipheriv, createHash, randomBytes, randomUUID } from 'node:crypto'
import { spawn, execFileSync } from 'node:child_process'
import { readFileSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { once } from 'node:events'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { createInterface } from 'node:readline'

if (!process.argv[2]) throw Error('Usage: node tests/codex-plugin.mjs <Huh executable>')
const executable = realpathSync(process.argv[2])
mkdirSync('.test/Testing', { recursive: true })
const root = mkdtempSync(realpathSync('.test/Testing') + '/codex-plugin-')
const home = join(root, 'home'), profile = join(root, 'codex'), workspace = join(root, 'workspace')
const output = join(root, 'export'), temp = join(root, 'tmp')
const pluginId = 'huh@huh-local'
const env = {
  PATH: process.env.PATH, LANG: 'en_US.UTF-8', HOME: home, CODEX_HOME: profile,
  TMPDIR: temp, HUH_TEST_DATA: join(root, 'huh'), GIT_CONFIG_NOSYSTEM: '1',
}
// The app server, installed plugin and all descendants inherit the kernel network restriction.
const quote = JSON.stringify
const policy = `(version 1)(allow default)
(deny network-outbound (remote ip "*:*"))
(deny file-write* (subpath ${quote(homedir())}))
(allow file-write* (subpath ${quote(root)}))
(deny file-read* (subpath ${quote(join(homedir(), '.codex'))})
                 (subpath ${quote(join(homedir(), 'Library/Application Support/Huh Global'))}))`
const options = { cwd: workspace, env }
const prefix = ['-p', policy]
function run(command, ...args) {
  return execFileSync('/usr/bin/sandbox-exec', [...prefix, command, ...args],
                      { ...options, timeout: 30000, encoding: 'utf8', stdio: ['ignore','pipe','pipe'] })
}

async function verifyHost() {
  const child = spawn('/usr/bin/sandbox-exec', [...prefix, 'codex','app-server','--stdio'], options)
  const closed = once(child, 'close')
  let stderr = '', id = 0
  const pending = new Map()
  child.stderr.on('data', chunk => { stderr = (stderr + chunk).slice(-2000) })
  function send(message) { child.stdin.write(JSON.stringify(message) + '\n') }
  const lines = createInterface({ input: child.stdout })
  lines.on('line', line => {
    const msg = JSON.parse(line)
    if (msg.method) {
      if (msg.id != null) send({id: msg.id, error: {code: -32601, message: 'No test UI'}})
    } else {
      const handle = pending.get(msg.id)
      if (handle) handle(msg)
    }
  })
  child.once('close', () => {
    for (const handle of pending.values()) handle({error: {message: 'App server exited: ' + stderr}})
  })
  function call(method, params) {
    return new Promise((resolve, reject) => {
      const requestId = ++id
      const timeout = setTimeout(() => {
        pending.delete(requestId)
        reject(Error(method + ' timed out: ' + stderr))
      }, 20000)
      pending.set(requestId, msg => {
        clearTimeout(timeout)
        pending.delete(requestId)
        if (msg.error) reject(Error(method + ': ' + msg.error.message))
        else resolve(msg.result)
      })
      send({id: requestId, method, params})
    })
  }
  try {
    const host = await call('initialize', {clientInfo: {name:'huh_fixture',version:'1'},capabilities:{experimentalApi:true}})
    send({method:'initialized'})
    const {thread} = await call('thread/start', {cwd:workspace,ephemeral:true,sandbox:'read-only',approvalPolicy:'never'})
    let huh
    const deadline = Date.now() + 5000
    do {
      const {data} = await call('mcpServerStatus/list', {threadId:thread.id,serverName:'huh'})
      huh = data.find(item => item.name === 'huh')
      if (huh?.runtimeStatus === 'connected') break
      await delay(100)
    } while (Date.now() < deadline)
    assert.equal(huh?.pluginId, pluginId, 'Installed plugin missing from Codex MCP status')
    assert.equal(huh.runtimeStatus, 'connected')
    const tools = Object.values(huh.tools)
    assert.deepEqual(tools.map(tool => tool.name), ['read_huh'])
    assert.equal(tools[0].annotations?.readOnlyHint, true)
    assert.deepEqual(tools[0].inputSchema.required, ['code'])
    const result = await call('mcpServer/tool/call', {threadId:thread.id,server:'huh',tool:'read_huh',
                              arguments:{code:'00000000-0000-4000-8000-000000000000'}})
    assert.equal(result.isError, true)
    assert.equal(result.content.length, 1)
    assert.match(result.content[0].text, /^(引用无效|This reference is invalid, revoked or expired)/)
    // A synthetic encrypted snapshot. The Swift tests separately exercise the production writer.
    const code = randomUUID(), nonce = randomBytes(12)
    const cipher = createCipheriv('aes-256-gcm',createHash('sha256').update(code).digest(),nonce)
    const image = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
    const data = {text:'Fixture 3.8%',images:[image],expires:Date.now()/1000 - 978307200 + 120}
    mkdirSync(env.HUH_TEST_DATA,{recursive:true})
    writeFileSync(join(env.HUH_TEST_DATA,'.codex-share'),Buffer.concat([
      nonce,cipher.update(JSON.stringify(data)),cipher.final(),cipher.getAuthTag()
    ]))
    const read = await call('mcpServer/tool/call',{threadId:thread.id,server:'huh',tool:'read_huh',arguments:{code}})
    assert.equal(read.content.length,2,JSON.stringify(read.content.map(item=>item.text || item.type)))
    assert.equal(read.content[0].text,data.text)
    assert.equal(read.content[1].data,image)
    console.log(host.userAgent, pluginId, 'connected; read_huh discovered; unknown reference rejected; exact text and PNG received.')
  } finally {
    child.stdin.end()
    const stop = setTimeout(() => child.kill('SIGKILL'), 2000)
    await closed
    clearTimeout(stop)
    lines.close()
  }
}

try {
  for (const dir of [home, profile, workspace, output, temp]) mkdirSync(dir)
  writeFileSync(join(profile,'config.toml'), `model_provider="offline"
model="gpt-5.4"
[model_providers.offline]
name="No network"
base_url="http://127.0.0.1:1/v1"
wire_api="responses"
requires_openai_auth=false
[analytics]
enabled=false
`)
  run('git', 'init', '--quiet', workspace)
  run(executable, '--export-codex-plugin', output)
  const plugin = join(output, 'Huh-Codex/plugins/huh')
  const json = path => JSON.parse(readFileSync(join(plugin,path), 'utf8'))
  assert.equal(json('.codex-plugin/plugin.json').mcpServers, './.mcp.json')
  const server = json('.mcp.json').mcpServers.huh
  assert.equal(realpathSync(server.command), executable)
  assert.deepEqual(server.args, ['--mcp'])
  // Codex filters the environment inherited by stdio children. Point only this
  // disposable install to the synthetic share, never the application support folder.
  server.env={HUH_TEST_DATA:env.HUH_TEST_DATA}
  writeFileSync(join(plugin,'.mcp.json'),JSON.stringify({mcpServers:{huh:server}}))
  run('codex', 'plugin','marketplace','add',join(output,'Huh-Codex'),'--json')
  const installed = JSON.parse(run('codex', 'plugin','add',pluginId,'--json'))
  assert.equal(installed.pluginId, pluginId)
  await verifyHost()
} finally {
  rmSync(root, {recursive:true, force:true})
}
