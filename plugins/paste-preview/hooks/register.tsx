import { atom, read, update } from 'claude-code'
import type { EngineInterface, ImageSource, Register, Timer } from 'claude-code'

import { ATTACHED, MAX_BYTES, chipAt, fitCells, hasChip, holdWhile, isIterm2, pngSize, smallerSides, sourceFor } from './preview'

import type { Size } from './preview'
import type { Preview } from '../types'

const POLL_MS = 150
const MAX_MISSES = 20
const MAX_REFUSALS = 10
const FRAME = { columns: 2, rows: 3 }
const NO_FRAME = { columns: 0, rows: 0 }
const MIN_FRAMED_ROWS = 12
const CHAT_SHARE = 0.85
const SPARE_ROWS = 2
const CHAT_PARTS = [
  'AssistantMessage',
  'UserMessage',
  'CodeBlock',
  'ToolUse',
  'ToolResult',
  'ToolGroup',
  'ToolProgress',
  'CommandOutput',
  'Spinner',
  'TurnDuration',
  'InfoNotice',
] as const
const DEFAULT_CELL = { width: 8, height: 16 }
const PIXEL = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNgAAIAAAUAAen63NgAAAAASUVORK5CYII='

type Space = { columns: number; rows: number }

const shown = atom({ plugin: 'paste-preview', key: 'shown' } as const, null)
const cellPixels = { plugin: 'engine', key: 'cellPixels' } as const

// Claude Code's own temp folder: always /tmp on macOS, the system's on Linux.
const IMAGE_ROOT = `
temp=/tmp
[ "$(uname -s)" = Darwin ] || temp=\${TMPDIR:-\${TMP:-\${TEMP:-/tmp}}}
cd "\${CLAUDE_CODE_TMPDIR:-$temp}" && echo "$(pwd -P)/claude-$(id -u)"
`

async function imageRoot($: EngineInterface): Promise<string> {
  const { stdout } = await $.process.run(['sh', '-c', IMAGE_ROOT])
  return stdout.trim()
}

async function findImage($: EngineInterface, chip: number): Promise<string | undefined> {
  root ??= await imageRoot($)
  const session = await $.session.id()
  for (const project of await $.fs.list(root)) {
    const folder = `${root}/${project.name}/${session}/images`
    const files = await $.fs.list(folder).catch(() => [])
    const file = files.find(one => one.name.startsWith(`${chip}.`))
    if (file) return `${folder}/${file.name}`
  }
  return undefined
}

const CONVERT = `
if command -v sips; then sips -s format png \${3:+-Z "$3"} "$1" --out "$2"
elif command -v magick; then magick "$1" \${3:+-resize "$3x$3"} "png:$2"
else convert "$1" \${3:+-resize "$3x$3"} "png:$2"; fi
`

async function toPng($: EngineInterface, file: string, side?: number): Promise<string> {
  const png = file.replace(/[^/]+$/, name => `preview-${name}.png`)
  await $.process.run(['sh', '-c', CONVERT, 'sh', file, png, side ? String(side) : ''])
  return png
}

async function loadBytes($: EngineInterface, file: string, size: Size): Promise<string | undefined> {
  if ((await $.fs.stat(file)).size <= MAX_BYTES) return (await $.fs.read(file, { as: 'bytes' })).base64

  for (const side of smallerSides(size)) {
    const smaller = await toPng($, file, side)
    if ((await $.fs.stat(smaller)).size <= MAX_BYTES) return (await $.fs.read(smaller, { as: 'bytes' })).base64
  }
  return undefined
}

async function load($: EngineInterface, chip: number): Promise<Preview | undefined> {
  const found = await findImage($, chip)
  if (!found) return undefined

  const file = found.endsWith('.png') ? found : await toPng($, found)
  const { base64 } = await $.fs.read(file, { as: 'bytes', length: 24 })
  const size = pngSize(base64)
  if (!size) return undefined
  if (source === 'bytes' && !pictures.some(one => one.file === file)) {
    const png = await loadBytes($, file, size)
    if (!png) return undefined
    // The card on screen still needs its own bytes until the new one replaces it.
    pictures = [{ file, png }, ...pictures].slice(0, 2)
  }
  return { chip, file, ...size }
}

let source: 'file' | 'bytes' | undefined
let session = 0
let pictures: { file: string; png: string }[] = []
let drawnIn: string | undefined
let isDrawn = false
let refusals = 0
let root: string | undefined
let timer: Timer | undefined
let isBusy = false
let open: Preview | undefined
let cursor = 0
let closedAt: number | undefined
let misses = 0
let row: string | null | undefined
let cutRow: string | undefined
let chat = { isFree: false, rows: 0, bandRows: 0, windowRows: 0 }
let placedIn = 0

async function placeRow($: EngineInterface): Promise<string | undefined> {
  if (row === undefined) {
    const id = `preview-${await $.clock.now()}`
    const { isPlaced } = await $.ui.place({ id })
    row = isPlaced ? id : null
    placedIn = chat.windowRows
  }
  return row ?? undefined
}

function imageSource({ file }: Preview): ImageSource {
  if (source === 'bytes' && !isDrawn) return { png: PIXEL }
  const held = pictures.find(one => one.file === file)
  return held ? { png: held.png } : { file, format: 'png' }
}

// Where the terminal can't draw, Claude Code shows a line of text and the card would cover the chat for nothing.
// The check uses one see-through pixel: with a large picture it sent all of it four times, and iTerm2 showed nothing.
async function checkDrawn($: EngineInterface, preview: Preview) {
  if (source !== 'bytes' || isDrawn || !drawnIn) return
  const checked = session
  const { deny, fix } = await $.ui.blit({ requestId: drawnIn, key: 'picture', source: { png: PIXEL } })
  if (checked !== session) return
  isDrawn = deny === undefined
  if (open !== preview) return
  if (isDrawn) {
    const next = { ...preview }
    open = next
    await update($, shown, () => next)
    return
  }
  if (!fix && ++refusals < MAX_REFUSALS) return

  source = undefined
  timer?.cancel()
  timer = undefined
  open = undefined
  await update($, shown, () => null)
  if (fix) $.ui.log('tmux is holding pictures back. Run `tmux set -g allow-passthrough on` and `tmux set -g focus-events on`, detach and attach tmux again, then restart Claude Code.')
}

type Site = Parameters<EngineInterface['ui']['resolve']>[0] & { requestId: string }

async function draw($: EngineInterface, e: Site, preview: Preview, space: Space) {
  const isFramed = space.rows >= MIN_FRAMED_ROWS
  const frame = isFramed ? FRAME : NO_FRAME
  const room = { columns: space.columns - frame.columns, rows: space.rows - frame.rows }
  if (room.columns < 1 || room.rows < 1) return undefined

  const { Box, Image, Text } = $.ui.resolve(e)
  const { columns, rows } = fitCells(preview, (await read($, cellPixels)) ?? DEFAULT_CELL, room)
  const label = `Image #${preview.chip}  ${preview.width}x${preview.height}`
  drawnIn = e.requestId
  const image = <Image key="picture" source={imageSource(preview)} columns={columns} rows={rows} alt={label} />
  if (!isFramed) return image

  return (
    <Box flexDirection="column" borderStyle="round" borderColor="promptBorder">
      {image}
      <Text dimColor wrap="truncate">{label}  esc closes</Text>
    </Box>
  )
}

async function follow($: EngineInterface) {
  const box = await $.prompt.read()
  if (box.cursor !== cursor) {
    cursor = box.cursor
    closedAt = undefined
    misses = 0
  }
  if (!hasChip(box.text)) {
    timer?.cancel()
    timer = undefined
  }

  const chip = closedAt === undefined ? chipAt(box.text, cursor) : undefined
  if (chip === undefined) {
    if (open) await update($, shown, () => null)
    open = undefined
    return
  }
  if (open?.chip !== chip && misses >= MAX_MISSES) return

  const preview = open?.chip === chip ? open : await load($, chip).catch(() => undefined)
  if (!preview) {
    misses += 1
    return
  }
  if (open && placedIn !== chat.windowRows) row = undefined
  const inChat = chat.isFree || open?.row ? await placeRow($) : undefined
  const placed = inChat === cutRow ? undefined : inChat
  const chatRows = open?.row && open.row === placed ? open.chatRows : chat.rows
  if (preview === open && preview.row === placed && preview.chatRows === chatRows) return checkDrawn($, preview)

  const next = { ...preview, row: placed, chatRows }
  open = next
  await update($, shown, () => next)
}

async function refresh($: EngineInterface) {
  if (isBusy) return
  isBusy = true
  await follow($).finally(() => (isBusy = false))
}

function watch($: EngineInterface) {
  timer ??= $.clock.every(POLL_MS, () => refresh($))
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await update($, shown, () => null)
    session += 1
    open = undefined
    pictures = []
    row = undefined
    isDrawn = false
    refusals = 0
    source = sourceFor({
      forced: await $.env.get('CLAUDE_CODE_FORCE_TERMINAL_IMAGES'),
      program: await $.env.get('TERM_PROGRAM'),
      term: await $.env.get('TERM'),
      lcTerminal: await $.env.get('LC_TERMINAL'),
      tmux: await $.env.get('TMUX'),
      ssh: await $.env.get('SSH_CONNECTION'),
    })
    if (source && (await $.env.get('TMUX'))) {
      const { stdout } = await $.process.run(['sh', '-c', ATTACHED]).catch(() => ({ stdout: '' }))
      if (isIterm2(stdout)) source = undefined
    }
    if (source) watch($)
    return next(e)
  })

  on('prompt.change', ($, e, next) => {
    if (source && hasChip(e.text)) watch($)
    return next(e)
  })

  on('ui.key', { component: 'Prompt', key: 'escape' }, ($, e, next) => {
    if (!open) return next(e)
    closedAt = cursor
    open = undefined
    void update($, shown, () => null)
    return {}
  })

  on('session.append', async ($, e, next) => {
    const appended = await next(e)
    if (!open?.row) row = undefined
    return appended
  })

  // While the card covers the chat, new output waits behind it: anything drawn there would push the card around.
  on('turn.step', async function* ($, e, next) {
    return yield* e.agentId === undefined ? holdWhile(next(e), () => Boolean(open?.row)) : next(e)
  })

  on('ui.render', { component: CHAT_PARTS }, async ($, e, next) => {
    const preview = await read($, shown)
    if (!preview?.row || e.surface !== 'terminal') return next(e)
    const { Box } = $.ui.resolve(e)
    return <Box />
  })

  on('ui.render', { component: 'Placed' }, async ($, e, next) => {
    const preview = await read($, shown)
    if (e.props.plugin !== 'paste-preview' || !preview || preview.row !== e.props.id) return next(e)
    if (e.surface !== 'terminal' || !e.viewport || !preview.chatRows) return next(e)

    const { onScreen } = e.props
    // The start of a reply already on screen sits below this row and pushes its top out of view. The card gets the rows left above it.
    const hidden = onScreen === null ? preview.chatRows : (onScreen?.first ?? 0)
    const free = preview.chatRows - hidden
    if (hidden > 0 && free < chat.bandRows) cutRow = preview.row

    const { Box } = $.ui.resolve(e)
    const card = await draw($, e, preview, {
      columns: e.viewport.columns - SPARE_ROWS,
      rows: Math.min(free, Math.floor(preview.chatRows * CHAT_SHARE)),
    })
    return (
      <Box width="100%" height={preview.chatRows}>
        <Box position="absolute" top={hidden} width="100%" height={free} alignItems="center" justifyContent="center">
          {card}
        </Box>
      </Box>
    )
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const { bodyColumns, maxRows, view } = e.props
    const { isFullscreen, rows = 0 } = e.viewport ?? {}
    const promptRows = Math.max(0, Math.floor(rows / 2) - maxRows)
    chat = {
      isFree: isFullscreen === true && !view.isScrolledBack,
      rows: Math.max(1, rows - promptRows - SPARE_ROWS),
      bandRows: maxRows,
      windowRows: rows,
    }

    const preview = await read($, shown)
    if (!preview || preview.row || e.surface !== 'terminal') return next(e)

    const { Box } = $.ui.resolve(e)
    const card = await draw($, e, preview, { columns: bodyColumns, rows: maxRows })
    return card ? <Box width="100%" justifyContent="center">{card}</Box> : next(e)
  })

  on('ui.render', { component: 'AbovePromptList' }, async ($, e, next) => {
    const preview = await read($, shown)
    if (!preview || preview.row) return next(e)
    const rows = e.props.rows.filter(row => row.plugin === 'paste-preview')
    return next({ ...e, props: { ...e.props, rows } })
  })
}
