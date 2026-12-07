/**
 * Host half of the Jade tips bundle.
 *
 * Starts and supervises `assets/jade-bar.ps1`, the Windows process that draws
 * the floating hover card. The card itself never talks to DSH: it reads the
 * desktop icon list through MSAA hit-testing and paints a WPF window.
 */
import { spawn, spawnSync } from 'node:child_process'
import { appendFileSync, closeSync, existsSync, mkdirSync, openSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

/** Cordis plugin name. */
export const name = 'jade-tips'

const here = dirname(fileURLToPath(import.meta.url))
const SCRIPT = join(here, 'assets', 'jade-bar.ps1')
const LOG = join(tmpdir(), 'jade-tips.log')
const THEMES = new Set(['dark', 'light', 'auto'])
const DATA_DIR = join(process.env.LOCALAPPDATA || tmpdir(), 'dsh-jade-tips')
const QUEUE_FILE = join(DATA_DIR, 'queue.txt')
const DESC_FILE = join(DATA_DIR, 'descriptions.json')
const DESC_TTL_MS = 7 * 24 * 3600 * 1000
const TICK_MS = 4000
const BATCH = 3
const LOOKUP_TIMEOUT_MS = 25000
const TOAST_MIN_MS = 600
const TOAST_FILE = join(DATA_DIR, 'toast.json')

function withTimeout(promise, ms, label) {
  return Promise.race([
    promise,
    new Promise((_, reject) => setTimeout(() => reject(new Error(label + ' timed out')), ms)),
  ])
}

/**
 * Start the floating card. The row config is read defensively: this bundle is
 * installed from a local directory, so it cannot import the Schemastery schema
 * module that a shipped bundle resolves from the dsh installation.
 */
export function apply(ctx, config) {
  if (process.platform !== 'win32') {
    warn('jade-tips: the hover card is Windows-only; nothing started')
    return () => {}
  }

  const options = config ?? {}
  if (options.enabled === false) return () => {}

  const theme = THEMES.has(options.theme) ? options.theme : 'dark'
  const dwellRaw = Number(options.dwellMs)
  const dwellMs = Number.isFinite(dwellRaw) && dwellRaw >= 0 ? dwellRaw : 500
  const coordMode = options.coordMode === 'scaled' ? 'scaled' : 'raw'
  const acrylic = options.backdrop === 'acrylic'
  const overflow = options.overflow === 'marquee' ? 'marquee' : (options.overflow === 'elide' ? 'elide' : 'fit')
  const fadeRaw = Number(options.fadeMs)
  const fadeMs = Number.isFinite(fadeRaw) && fadeRaw >= 0 ? fadeRaw : 3000
  const toastRaw = Number(options.toastMs)
  const toastMs = Number.isFinite(toastRaw) ? Math.max(TOAST_MIN_MS, toastRaw) : 4000

  const args = [
    '-STA',
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-WindowStyle',
    'Hidden',
    '-File',
    SCRIPT,
    '-Theme',
    theme,
    '-DwellMs',
    String(dwellMs),
    '-FadeMs',
    String(fadeMs),
    '-CoordMode',
    coordMode,
    '-Overflow',
    overflow,
    ...(acrylic ? ['-Acrylic'] : []),
    '-ParentPid',
    String(process.pid),
    '-ToastFile',
    TOAST_FILE,
    '-ToastMs',
    String(toastMs),
    ...(options.toastSound === false ? ['-NoSound'] : []),
    ...(options.toastFlash === false ? ['-NoFlash'] : []),
    '-Log',
    LOG,
  ]

  let child = null
  let restartTimer = null
  let attempts = 0
  let disposed = false

  const launch = () => {
    if (disposed || child !== null) return
    attempts += 1
    try {
      child = spawn('powershell.exe', args, { windowsHide: true, stdio: 'ignore' })
    } catch (error) {
      warn('jade-tips: spawn failed: ' + String(error))
      return
    }
    child.on('error', (error) => {
      warn('jade-tips: helper error: ' + String(error))
      child = null
    })
    child.on('exit', (code) => {
      child = null
      if (disposed) return
      if (attempts >= 5) {
        warn('jade-tips: helper exited (code ' + String(code) + ') and gave up after 5 attempts')
        return
      }
      restartTimer = setTimeout(launch, 5000)
    })
  }

  const stop = () => {
    disposed = true
    if (restartTimer !== null) {
      clearTimeout(restartTimer)
      restartTimer = null
    }
    if (child?.pid) {
      try {
        spawnSync('taskkill', ['/PID', String(child.pid), '/T', '/F'], {
          windowsHide: true,
          stdio: 'ignore',
        })
      } catch {}
      child = null
    }
  }

  launch()
  const stopLookup = options.aiLookup === false ? () => {} : startLookup(ctx, options)
  const stopNotify = options.notifyOnDone === false ? () => {} : startNotify(ctx, options)
  ctx.effect(() => stop)
  ctx.effect(() => stopLookup)
  ctx.effect(() => stopNotify)
  return stop
}

/**
 * Show a card when a DSH turn finishes while the DSH window is not in front.
 * Subscribes to `agent/status` (running -> idle) and writes a command file that
 * the resident card process polls; that process re-checks the foreground window
 * and paints the card in its own window.
 */
function startNotify(ctx, options) {
  const toastMs = Number.isFinite(Number(options.toastMs)) ? Math.max(TOAST_MIN_MS, Number(options.toastMs)) : 4000
  const runningSince = new Map()
  const THROTTLE_MS = 2500
  let lastToastAt = 0
  let off = null

  const showToast = (title, body) => {
    try {
      mkdirSync(DATA_DIR, { recursive: true })
      const payload = JSON.stringify({ title, body, ts: Date.now(), toastMs })
      const tmp = TOAST_FILE + '.tmp'
      writeFileSync(tmp, payload, 'utf8')
      renameSync(tmp, TOAST_FILE)
    } catch (error) {
      warn('jade-tips: toast write failed: ' + String(error))
    }
  }

  try {
    off = ctx.on('agent/status', (payload) => {
      try {
        const status = String(payload?.status ?? '')
        const agent = payload?.agent
        const key = String(agent?.id ?? agent?.session?.id ?? 'default')
        if (status === 'running') {
          runningSince.set(key, Date.now())
          return
        }
        if (status !== 'idle') return
        const started = runningSince.get(key)
        runningSince.delete(key)
        if (!started) return
        const now = Date.now()
        if (now - lastToastAt < THROTTLE_MS) return
        lastToastAt = now
        const seconds = Math.max(1, Math.round((Date.now() - started) / 1000))
        const mins = Math.floor(seconds / 60)
        const rest = seconds % 60
        const dur = mins > 0 ? (mins + ' 分 ' + rest + ' 秒') : (seconds + ' 秒')
        showToast('DSH · 任务完成', '本轮已结束 · 用时 ' + dur)
      } catch (error) {
        warn('jade-tips: notify handler failed: ' + String(error))
      }
    })
  } catch (error) {
    warn('jade-tips: agent/status subscription failed: ' + String(error))
  }

  return () => {
    try {
      if (typeof off === 'function') off()
    } catch {}
  }
}

function warn(message) {
  try {
    console.warn(message)
  } catch {}
}


function readJson(file, fallback) {
  try {
    return JSON.parse(readFileSync(file, 'utf8'))
  } catch {
    return fallback
  }
}

function writeJson(file, value) {
  try {
    mkdirSync(dirname(file), { recursive: true })
    writeFileSync(file, JSON.stringify(value, null, 1), 'utf8')
  } catch {}
}

function fresh(entry) {
  if (!entry || typeof entry.desc !== 'string') return false
  const at = Number(entry.at) || 0
  if (entry.desc === '未知') return Date.now() - at < DESC_TTL_MS
  return true
}

/**
 * Drains `queue.txt`, written by the card helper whenever it shows an executable
 * it has no cached description for. Each entry becomes one web search plus one
 * model condensation, cached in `descriptions.json` for offline reuse.
 */
function startLookup(ctx, options) {
  const web = ctx.get('web')
  const llm = ctx.get('llm')
  const defaultModel = ctx.get('agentDefaultModel')
  if (!web || !llm || !defaultModel) {
    warn('jade-tips: web/llm services unavailable; AI lookups disabled')
    return () => {}
  }
  let busy = false
  let stopped = false

  const condense = async (name, snippets) => {
    const selection = defaultModel.currentSelection()
    if (!selection || !selection.provider || !selection.model) return ''
    const stream = llm.stream({
      provider: selection.provider,
      model: selection.model,
      system:
        '你是软件识别助手。只根据用户提供的网页摘要，用一句中文说明这个软件是做什么的。' +
        '摘要与该软件无关或信息不足时，只输出：未知',
      messages: [
        {
          role: 'user',
          content: [{ type: 'text', text: '软件名：' + name + '\n网页摘要：\n' + snippets }],
        },
      ],
      maxTokens: 200,
    })
    let text = ''
    for await (const chunk of stream) {
      if (chunk.type === 'text-delta') text += chunk.text
    }
    return text.trim().replace(/^[「"'《]+|[」"'》]+$/g, '').trim()
  }

  const lookupOne = async (path, name) => {
    const result = await withTimeout(web.search({ query: name + ' 是什么软件', maxResults: 3 }), LOOKUP_TIMEOUT_MS, 'search')
    const parts = []
    for (const source of result.sources.slice(0, 3)) {
      const title = (source.title || '').replace(/\s+/g, ' ').trim()
      const snippet = (source.snippet || source.summary || '').replace(/\s+/g, ' ').trim()
      if (snippet) parts.push('【' + title + '】' + snippet.slice(0, 500))
    }
    if (parts.length === 0) return { desc: '未知', via: 'no-results' }
    const text = await withTimeout(condense(name, parts.join('\n')), LOOKUP_TIMEOUT_MS, 'condense')
    if (!text) return { desc: '未知', via: 'empty' }
    const desc = text.length > 90 ? text.slice(0, 90) + '…' : text
    return { desc, via: 'web+ai' }
  }

  const drain = async () => {
    if (!existsSync(QUEUE_FILE)) return
    const raw = readFileSync(QUEUE_FILE, 'utf8').replace(/^\uFEFF/, '')
    const lines = raw.split(/\r?\n/).filter((line) => line.trim() !== '')
    if (lines.length === 0) return
    const cache = readJson(DESC_FILE, {})
    const pending = []
    for (const line of lines) {
      const tab = line.indexOf('\t')
      if (tab <= 0) continue
      const path = line.slice(0, tab).replace(/^\uFEFF/, '').trim()
      const name = line.slice(tab + 1).replace(/^\uFEFF/, '').trim() || path
      const key = path.toLowerCase()
      if (fresh(cache[key])) continue
      if (pending.length >= BATCH) break
      pending.push({ key, path, name })
    }
    if (pending.length === 0) {
      writeFileSync(QUEUE_FILE, lines.join('\n') + (lines.length ? '\n' : ''), 'utf8')
      return
    }
    for (const item of pending) {
      if (stopped) return
      try {
        const outcome = await lookupOne(item.path, item.name)
        cache[item.key] = { name: item.name, desc: outcome.desc, via: outcome.via, at: Date.now() }
        writeJson(DESC_FILE, cache)
        warn('jade-tips: described ' + item.name + ' -> ' + outcome.desc)
      } catch (error) {
        cache[item.key] = { name: item.name, desc: '未知', via: 'error', at: Date.now() }
        writeJson(DESC_FILE, cache)
        warn('jade-tips: lookup failed for ' + item.name + ': ' + String(error))
      }
    }
    // keep any entry that arrived while we were working
    const done = new Set(pending.map((item) => item.key))
    const remaining = readFileSync(QUEUE_FILE, 'utf8')
      .replace(/^\uFEFF/, '')
      .split(/\r?\n/)
      .filter((line) => {
        if (line.trim() === '') return false
        const tab = line.indexOf('\t')
        const p = (tab > 0 ? line.slice(0, tab) : line).toLowerCase()
        return !done.has(p) && !fresh(cache[p])
      })
    writeFileSync(QUEUE_FILE, remaining.join('\n') + (remaining.length ? '\n' : ''), 'utf8')
  }

  const tick = async () => {
    if (busy || stopped) return
    busy = true
    try {
      await drain()
    } catch (error) {
      warn('jade-tips: lookup tick failed: ' + String(error))
    } finally {
      busy = false
    }
  }

  const timer = setInterval(() => void tick(), TICK_MS)
  void tick()
  return () => {
    stopped = true
    clearInterval(timer)
  }
}
