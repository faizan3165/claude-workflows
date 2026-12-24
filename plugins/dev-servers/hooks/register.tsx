import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, Timer } from 'claude-code'

import { afterStop, cleanLog, labelFor, logLines, MAX_LINES, neighbour, parseServices, PILLS, pillsFor, PROBE, quote, readProbe, readServices, SERVICE_PROBE, thumb } from './servers'

import type { Server, Task, View } from '../types'

const PROBE_MS = 3000
const TAIL_MS = 1000
const TAIL_BYTES = 65536
const EDGE = 2
const CARD_SIDES = 2 * EDGE + 6
const PUSHED_SHARE = 0.9
const BAND_SPARE = 4
const PICKED = '#ffffff'
const DOUBLE_TAP_MS = 1000
const OVERSHOOT_MS = 500

const tasks = atom({ plugin: 'dev-servers', key: 'tasks' } as const, [])
const services = atom({ plugin: 'dev-servers', key: 'services' } as const, [])
const servers = atom({ plugin: 'dev-servers', key: 'servers' } as const, [])
const view = atom({ plugin: 'dev-servers', key: 'view' } as const, null)
const seat = atom({ plugin: 'dev-servers', key: 'seat' } as const, null)
const picked = atom({ plugin: 'dev-servers', key: 'picked' } as const, null)

let probing: Timer | undefined
let tailing: Timer | undefined
let isProbing = false
let isTailing = false
let isReading = false
let isRound = false
let isChatFree = false
let isRowShown = false
let isPicking = false
let landedAt = 0
let recalledAt = 0
const stopping = new Set<string>()
let isBehind = false
let chatRows = 0
let windowRows = 0
let shownRows = 0
let hidden = 0
let base = 0

async function probe($: EngineInterface) {
  const before = await read($, tasks)
  const args = before.flatMap(task => [task.output, task.group ?? '-'])
  const { stdout } = await $.process.run(['sh', '-c', PROBE, 'probe', ...args])
  const known = await read($, servers)
  const found = readProbe(stdout, before, known)
  const watched = await read($, services)
  const ports = watched.map(({ port }) => String(port))
  const up = ports.length > 0 ? (await $.process.run(['sh', '-c', SERVICE_PROBE, 'probe', ...ports])).stdout : ''
  const all = [...found.servers, ...readServices(up, watched)]

  const added = (list: readonly Task[]) => list.filter(task => !before.some(({ id }) => id === task.id))
  await update($, tasks, list => [...found.alive, ...added(list)])
  if (JSON.stringify(all) !== JSON.stringify(known)) {
    await update($, servers, () => all)
  }
  if ((await read($, tasks)).length === 0 && watched.length === 0) {
    probing?.cancel()
    probing = undefined
  }
}

async function refresh($: EngineInterface) {
  if (isProbing) return
  isProbing = true
  await probe($).finally(() => (isProbing = false))
}

function watch($: EngineInterface) {
  probing ??= $.clock.every(PROBE_MS, () => refresh($))
}

async function track($: EngineInterface, task: Task) {
  await update($, tasks, all => [...all.filter(({ id }) => id !== task.id), task])
  watch($)
}

async function readLog($: EngineInterface, { log }: Server) {
  if (!log) return 'No log file set for this service in .claude/dev-servers.json'
  const command = `tail -c ${TAIL_BYTES} ${quote(log)}`
  const { exitCode, stdout } = await $.process.run(['sh', '-c', command])
  return exitCode === 0 ? cleanLog(stdout) : undefined
}

async function tail($: EngineInterface) {
  const open = await read($, view)
  if (!open) return
  const { key } = open.server
  const latest = await readLog($, open.server)
  const text = isReading || latest === undefined ? open.text : latest
  const isRunning = (await read($, servers)).some(server => server.key === key && !server.isDown)
  if (text === open.text && isRunning === open.isRunning) return
  await update($, view, now => (now?.server.key === key ? { ...now, text, isRunning } : now))
}

async function placeRow($: EngineInterface) {
  isBehind = false
  hidden = 0
  base = 0
  const id = `log-${await $.clock.now()}`
  const { isPlaced } = await $.ui.place({ id })
  return isPlaced ? id : undefined
}

async function keepAtFoot($: EngineInterface) {
  const open = await read($, view)
  if (!open || !isChatFree) return
  if (open.row && !(isBehind && shownRows < chatRows * PUSHED_SHARE)) return
  const row = await placeRow($)
  await update($, view, now => now && { ...now, row })
}

async function follow($: EngineInterface) {
  if (isTailing) return
  isTailing = true
  await tail($)
    .then(() => keepAtFoot($))
    .finally(() => (isTailing = false))
}

async function show($: EngineInterface, server: Server, ink: string) {
  const text = (await readLog($, server)) ?? ''
  isReading = false
  base = hidden
  const row = (await read($, view))?.row ?? (isChatFree ? await placeRow($) : undefined)
  await update($, view, () => ({ server, ink, text, isRunning: !server.isDown, row }))
  tailing ??= $.clock.every(TAIL_MS, () => follow($))
}

async function forget($: EngineInterface) {
  tailing?.cancel()
  tailing = undefined
  isReading = false
  chatRows = 0
  await update($, view, () => null)
  await update($, seat, () => null)
}

async function pick($: EngineInterface, key: string | null) {
  isPicking = key !== null
  await update($, picked, () => key)
}

async function stop($: EngineInterface, server: Server) {
  const { task } = server
  if (server.isService || stopping.has(task)) return
  stopping.add(task)
  await end($, server).finally(() => stopping.delete(task))
}

async function end($: EngineInterface, server: Server) {
  const { task } = server
  const following = afterStop(await read($, servers), server)
  await $.tool.call({ tool: 'TaskStop', task_id: task })
  await update($, servers, all => all.filter(server => server.task !== task))
  if ((await read($, picked)) === server.key) {
    landedAt = await $.clock.now()
    await pick($, following)
  }
  if ((await read($, view))?.server.task === task) await forget($)
  await refresh($)
}

const where = (server: Server) =>
  server.port > 0 ? `http://localhost:${server.port}` : 'background task'

function title($: EngineInterface, e: Parameters<EngineInterface['ui']['resolve']>[0], { ink, isRunning, server }: View) {
  const { Box, Text } = $.ui.resolve(e)
  return (
    <Box gap={1} flexShrink={0}>
      <Text color={isRunning ? ink : 'error'}>●</Text>
      <Text bold color={ink}>{server.name}</Text>
      <Text dimColor>{where(server)}</Text>
      {!isRunning && <Text color="error">stopped</Text>}
      <Text dimColor>scroll to the end of the chat for full size</Text>
    </Box>
  )
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await forget($)
    await pick($, null)
    const config = await $.process.run(['cat', `${e.cwd}/.claude/dev-servers.json`])
    await update($, services, () => (config.exitCode === 0 ? parseServices(config.stdout) : []))
    if ((await read($, tasks)).length > 0 || (await read($, services)).length > 0) watch($)
    // The rounded ends are Nerd Font glyphs, and Rex is the terminal known to bundle one.
    // A session Claude restarts itself drops TERM_PROGRAM but keeps Rex's own variables.
    isRound = (await $.env.get('TERM_PROGRAM')) === 'rex' || Boolean(await $.env.get('REX_APP'))
    return next(e)
  })

  on('session.append', ($, e, next) => {
    if (e.agentId === undefined) isBehind = true
    return next(e)
  })

  on('ui.key', { component: 'Prompt', key: 'escape' }, async ($, e, next) => {
    if (await read($, view)) await forget($)
    else if (isPicking) await pick($, null)
    else return next(e)
    return {}
  }).catch(($, e, next) => next(e))

  on('ui.key', { component: 'Prompt', key: ['down', 'up', 'left', 'right', 'return', 'x'] }, async ($, e, next) => {
    if (e.ctrl || e.shift || e.meta || (!isPicking && e.key !== 'down')) return next(e)
    const all = await read($, servers)
    const open = await read($, view)
    const at = await read($, picked)
    const index = all.findIndex(server => server.key === at)
    const server = all[index]

    if (!server || !isRowShown) {
      if (isPicking) await pick($, null)
      if (e.key !== 'down' || !isRowShown || !all[0] || (await $.prompt.read()).text !== '') return next(e)
      const now = await $.clock.now()
      if (now - recalledAt < OVERSHOOT_MS) {
        recalledAt = now
        return next(e)
      }
      await pick($, (all.find(({ key }) => key === open?.server.key) ?? all[0]).key)
      return {}
    }
    if (e.key === 'up' || e.key === 'down') {
      await pick($, null)
      return next(e)
    }
    if (e.key === 'x') {
      if ((await $.clock.now()) - landedAt > DOUBLE_TAP_MS) void stop($, server)
    } else if (e.key !== 'return') {
      landedAt = 0
      await pick($, neighbour(all, server.key, e.key === 'left' ? -1 : 1))
    }
    else if (open?.server.key === server.key) await forget($)
    else void show($, server, (pillsFor(all)[index] ?? PILLS[0]).ink)
    return {}
  }).catch(($, e, next) => next(e))

  on('prompt.edit', async ($, e, next) => {
    if (isPicking) await pick($, null)
    return next(e)
  }).catch(($, e, next) => next(e))

  on('prompt.change', async ($, e, next) => {
    if (e.origin.kind === 'history') recalledAt = await $.clock.now()
    if (isPicking) await pick($, null)
    return next(e)
  }).catch(($, e, next) => next(e))

  on('ui.key', { component: 'Prompt', key: 'q' }, async ($, e, next) => {
    const open = await read($, view)
    if (!open || !e.ctrl) return next(e)
    if (open.isRunning && !open.server.isService) void stop($, open.server)
    return {}
  }).catch(($, e, next) => next(e))

  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const ran = await next(e)
    if (ran.deny !== undefined || ran.isError || typeof ran.result !== 'object') return ran

    const { backgroundTaskId: id, backgroundOutputPath: output, backgroundEndsWithFinalResponse } = ran.result
    if (id && output && !backgroundEndsWithFinalResponse) await track($, { id, output, label: labelFor(e.command, e.description) })
    return ran
  }).catch(($, e, next) => next(e))

  on('ui.render', { component: 'Placed' }, async ($, e, next) => {
    const open = await read($, view)
    if (e.props.plugin !== 'dev-servers' || !open?.row || open.row !== e.props.id || !e.viewport) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const { onScreen } = e.props
    const height = e.viewport.rows + 2 * MAX_LINES
    if (!onScreen) {
      shownRows = 0
      $.clock.after(0, () => update($, seat, () => null))
      return <Box height={height} />
    }

    const { first, last, of } = onScreen
    hidden = of - 1 - last
    base = Math.min(base, hidden)
    shownRows = last - first + 1
    chatRows = Math.max(windowRows === e.viewport.rows ? chatRows : 0, shownRows)
    windowRows = e.viewport.rows
    // Scrolled back, the engine may pin the last prompt over the top row, which moves every row down by one.
    const from = first + 2
    const to = hidden > 0 ? last - 2 : last - 1
    const body = Math.max(1, to - from + 1)
    const lines = logLines(open.text, e.viewport.columns - CARD_SIDES, body)
    const back = Math.min(hidden - base, lines.length - body)
    isReading = back > 0
    const now = { rows: shownRows - 1, back }
    $.clock.after(0, () => update($, seat, was => (JSON.stringify(was) === JSON.stringify(now) ? was : now)))

    const framed = Array.from({ length: height }, (_, row) => {
      const isEdge = (row >= first && row < from) || (row > to && row <= last)
      return isEdge ? '' : (lines[lines.length - 1 - back - (to - row)] ?? '')
    })
    return (
      <Box height={height} width="100%" paddingLeft={EDGE + 2} paddingRight={EDGE + 4}>
        <Text wrap="truncate">{framed.join('\n')}</Text>
      </Box>
    )
  })

  on('ui.render', { component: 'Underlay' }, async ($, e, next) => {
    const open = await read($, view)
    const at = await read($, seat)
    if (!open?.row || !at) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const { rows, back } = at
    if (rows < 3) return next(e)
    const width = e.props.columns - 2 * EDGE
    const inner = rows - 2
    const total = logLines(open.text, e.props.columns - CARD_SIDES, inner).length
    const bar = thumb(total, inner, back)
    const url = where(open.server)
    const state = open.isRunning ? (back > 0 ? 'scrolled up' : 'live') : open.server.isService ? 'down' : 'stopped'
    const line = '─'.repeat(Math.max(0, width - open.server.name.length - url.length - state.length - 13))
    return (
      <Box position="absolute" top={1} left={EDGE} width={width} height={rows} flexDirection="column">
        <Text color={open.ink} wrap="truncate">
          ╭─ <Text color={open.isRunning ? open.ink : 'error'}>●</Text> <Text bold>{open.server.name}</Text> <Text dimColor>{url}</Text> {line} <Text color={open.isRunning ? undefined : 'error'}>{state}</Text> ─╮
        </Text>
        <Box justifyContent="space-between">
          <Text color={open.ink}>{Array(inner).fill('│').join('\n')}</Text>
          <Box>
            {bar && (
              <Text color={open.ink}>
                {Array.from({ length: inner }, (_, i) => (i >= bar.top && i < bar.top + bar.size ? '█' : '░')).join('\n')}
              </Text>
            )}
            <Text color={open.ink}>{Array(inner).fill('│').join('\n')}</Text>
          </Box>
        </Box>
        <Text color={open.ink}>{`╰${'─'.repeat(width - 2)}╯`}</Text>
      </Box>
    )
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const { bodyColumns, hasSurvey, isCollapsed, maxRows, view: chat } = e.props
    isChatFree = e.viewport?.isFullscreen === true && !chat.isScrolledBack

    const open = await read($, view)
    const running = await read($, servers)
    const at = await read($, picked)
    const isPicked = running.some(server => server.key === at)
    const isServicePicked = running.some(server => server.key === at && server.isService)
    isRowShown = running.length > 0 && !hasSurvey && !isCollapsed
    if ((running.length === 0 && !open) || hasSurvey) return next(e)

    const { Box, Button, Text } = $.ui.resolve(e)
    const press = async (act: () => Promise<void>) => {
      await pick($, null)
      await act()
    }
    const pills = pillsFor(running)
    const [left, right] = isRound ? ['\ue0b6', '\ue0b4'] : ['', '']
    const row = (
      <Box columnGap={1} rowGap={1} flexWrap="wrap" flexShrink={0} marginTop={1}>
        {running.map((server, index) => {
          const isOpen = open?.server.key === server.key
          const { fill, ink } = pills[index] ?? PILLS[0]
          const isAt = server.key === at
          const [paper, words] = isAt ? [PICKED, fill] : isOpen ? [ink, fill] : [fill, ink]
          return (
            <Button key={server.key} plain onPress={() => press(() => (isOpen ? forget($) : show($, server, ink)))}>
              <Text color={paper}>{left}</Text>
              <Text backgroundColor={paper} color={words} bold={isOpen || isAt}> {server.name} {server.port > 0 && <Text dimColor={!isOpen && !isAt}>{server.port} </Text>}{server.isDown && <Text color="error">down </Text>}</Text>
              <Text color={paper}>{right}</Text>
            </Button>
          )
        })}
        {isPicked && (
          <Text key="keys">  ←→ <Text dimColor>move</Text>{open?.server.key !== at && <Text>  enter <Text dimColor>log</Text></Text>}{!isServicePicked && <Text>  <Text color="error">x</Text> <Text dimColor>stop</Text></Text>}  esc <Text dimColor>{open ? 'close log' : 'back'}</Text></Text>
        )}
        {!isPicked && !open && <Text key="select" dimColor>  ↓ to select</Text>}
        {!isPicked && open?.isRunning && !open.server.isService && (
          <Button key="stop" plain onPress={() => stop($, open.server)}>  <Text color="error">stop</Text> <Text dimColor>ctrl+q</Text></Button>
        )}
        {!isPicked && open && (
          <Button key="close" plain onPress={() => forget($)}>  close <Text dimColor>esc</Text></Button>
        )}
      </Box>
    )
    if (!open || open.row) return row

    const height = Math.max(3, maxRows - BAND_SPARE)
    const width = bodyColumns - 2 * EDGE
    return (
      <Box flexDirection="column" alignItems="center" width="100%">
        <Box flexDirection="column" flexShrink={0} width={width} height={height} borderStyle="round" borderColor={open.ink} paddingX={1}>
          {title($, e, open)}
          <Text wrap="truncate">{logLines(open.text, width - 4, height - 3).slice(3 - height).join('\n')}</Text>
        </Box>
        <Box width="100%" flexShrink={0}>{row}</Box>
      </Box>
    )
  })
}
