const CHIP = /\[Image #(\d+)\]/g
const MAX_ZOOM = 2

export type Size = { width: number; height: number }

export const hasChip = (text: string) => text.search(CHIP) !== -1

type Terminal = { forced?: string; program?: string; term?: string; tmux?: string; ssh?: string }

// The terminal opens the image file itself, so it can't over SSH; iTerm2 and tmux only take the bytes.
export const canDrawFiles = ({ forced, program, term, tmux, ssh }: Terminal) =>
  !tmux && !ssh && (forced === '1' || program === 'ghostty' || term === 'xterm-kitty' || term === 'xterm-ghostty')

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
