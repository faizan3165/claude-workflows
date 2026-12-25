const CHIP = /\[Image #(\d+)\]/g
const MAX_ZOOM = 2

export type Size = { width: number; height: number }

export const hasChip = (text: string) => text.search(CHIP) !== -1

type Terminal = { forced?: string; program?: string; term?: string; lcTerminal?: string; tmux?: string; ssh?: string }

// kitty and Ghostty open the image file themselves, which has no size limit. iTerm2, tmux and SSH only take its bytes.
// 'bytes' is a maybe: only Claude Code knows whether the terminal around tmux or SSH can draw.
export function sourceFor({ forced, program, term, lcTerminal, tmux, ssh }: Terminal): 'file' | 'bytes' | undefined {
  const isKitty = forced === '1' || program === 'ghostty' || term === 'xterm-kitty' || term === 'xterm-ghostty'
  if (isKitty && !tmux && !ssh) return 'file'
  const isIterm = program === 'iTerm.app' || lcTerminal === 'iTerm2'
  // Through tmux, iTerm2 opens a dialog for every picture and blocks the tab until it's answered.
  if (tmux) return isIterm ? undefined : 'bytes'
  return isKitty || isIterm ? 'bytes' : undefined
}

// A tmux session keeps the variables of the terminal that started it, so follow the attached client back to its app instead.
export const ATTACHED = `
pid=$(tmux display-message -p '#{client_pid}' 2>/dev/null)
while [ -n "$pid" ] && [ "$pid" != 1 ]; do
  ps -o comm= -p "$pid" || break
  pid=$(ps -o ppid= -p "$pid" | tr -d ' ')
done
`

export const isIterm2 = (apps: string) => /iTerm/i.test(apps)

export const MAX_BYTES = 2 * 1024 * 1024
const MAX_SIDE = 2000
const MIN_SIDE = 400

// The longest sides to try, largest first, for an image over MAX_BYTES.
export function smallerSides({ width, height }: Size): number[] {
  const sides = []
  for (let side = Math.min(MAX_SIDE, Math.max(width, height) * 0.8); side >= MIN_SIDE; side *= 0.7) sides.push(Math.round(side))
  return sides
}

export function chipAt(text: string, cursor: number): number | undefined {
  for (const match of text.matchAll(CHIP)) {
    if (cursor >= match.index && cursor <= match.index + match[0].length) {
      return Number(match[1])
    }
  }
  return undefined
}

export function pngSize(header: string): Size | undefined {
  const bytes = Uint8Array.fromBase64(header)
  if (bytes.length < 24 || bytes[1] !== 0x50 || bytes[2] !== 0x4e || bytes[3] !== 0x47) {
    return undefined
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset)
  return { width: view.getUint32(16), height: view.getUint32(20) }
}

export function fitCells(image: Size, cell: Size, room: { columns: number; rows: number }) {
  const columns = image.width / cell.width
  const rows = image.height / cell.height
  const scale = Math.min(MAX_ZOOM, Math.min(room.columns, 255) / columns, room.rows / rows)
  return {
    columns: Math.max(1, Math.round(columns * scale)),
    rows: Math.max(1, Math.round(rows * scale)),
  }
}

// Passes a stream on unchanged and in order, keeping pieces back while isHeld and letting them go when it isn't, or at the end.
export async function* holdWhile<Piece, Result>(stream: AsyncGenerator<Piece, Result>, isHeld: () => boolean): AsyncGenerator<Piece, Result> {
  const held: Piece[] = []
  while (true) {
    const piece = await stream.next()
    if (!piece.done) held.push(piece.value)
    if (piece.done || !isHeld()) yield* held.splice(0)
    if (piece.done) return piece.value
  }
}
