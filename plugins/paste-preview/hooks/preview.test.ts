import { describe, expect, test } from 'claude-code/testing'

import { canDrawFiles, chipAt, fitCells, hasChip, holdWhile, pngSize } from './preview'

test('canDrawFiles knows kitty and Ghostty, and stays off elsewhere, in tmux and over SSH', async () => {
  expect(canDrawFiles({ term: 'xterm-kitty' })).toBe(true)
  expect(canDrawFiles({ program: 'ghostty', term: 'xterm-256color' })).toBe(true)
  expect(canDrawFiles({ program: 'ghostty', tmux: '/tmp/tmux-1/default,1,0' })).toBe(false)
  expect(canDrawFiles({ program: 'iTerm.app', term: 'xterm-256color' })).toBe(false)
  expect(canDrawFiles({ program: 'other', forced: '1' })).toBe(true)
  expect(canDrawFiles({ term: 'xterm-kitty', ssh: '10.0.0.2 50000 10.0.0.3 22' })).toBe(false)
  expect(canDrawFiles({ forced: '1', tmux: '/tmp/tmux-1/default,1,0' })).toBe(false)
})

describe('chipAt', () => {
  const text = 'see [Image #1] and [Image #12]'

  test('finds the chip the cursor touches, both edges included', async () => {
    expect(chipAt(text, 4)).toBe(1)
    expect(chipAt(text, 14)).toBe(1)
    expect(chipAt(text, 19)).toBe(12)
    expect(chipAt(text, text.length)).toBe(12)
  })

  test('finds nothing away from a chip', async () => {
    expect(chipAt(text, 3)).toBe(undefined)
    expect(chipAt(text, 15)).toBe(undefined)
    expect(hasChip('no picture here')).toBe(false)
  })
})

describe('fitCells', () => {
  const cell = { width: 8, height: 16 }

  test('stays inside every room, wide, narrow or short', async () => {
    for (const image of [{ width: 2560, height: 1600 }, { width: 400, height: 3000 }, { width: 3000, height: 90 }]) {
      for (const room of [{ columns: 300, rows: 40 }, { columns: 30, rows: 40 }, { columns: 125, rows: 3 }]) {
        const fit = fitCells(image, cell, room)
        expect(fit.columns <= Math.min(room.columns, 255) && fit.rows <= room.rows).toBe(true)
      }
    }
  })

  test('shrinks a screenshot to the room and keeps its shape', async () => {
    expect(fitCells({ width: 2560, height: 1600 }, cell, { columns: 125, rows: 28 })).toEqual({
      columns: 90,
      rows: 28,
    })
  })

  test('grows a small image, up to twice its own size', async () => {
    expect(fitCells({ width: 160, height: 64 }, cell, { columns: 125, rows: 28 })).toEqual({
      columns: 40,
      rows: 8,
    })
  })
})

test('holdWhile keeps pieces back, then passes them all on in order', async () => {
  async function* pieces() {
    yield* [1, 2, 3, 4, 5]
    return 'done'
  }
  let isHeld = false
  let read = 0
  const source = pieces()
  const counted = (async function* () {
    while (true) {
      const piece = await source.next()
      if (piece.done) return piece.value
      read = piece.value
      isHeld = read === 2 || read === 3 || read === 5
      yield piece.value
    }
  })()
  const seen: [number, number][] = []
  const held = holdWhile(counted, () => isHeld)
  let piece = await held.next()
  while (!piece.done) {
    seen.push([piece.value, read])
    piece = await held.next()
  }
  expect(seen).toEqual([[1, 1], [2, 4], [3, 4], [4, 4], [5, 5]])
  expect(piece.value).toBe('done')
})

test('pngSize reads the header and refuses other files', async () => {
  const header = new Uint8Array(24)
  header.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
  new DataView(header.buffer).setUint32(16, 1200)
  new DataView(header.buffer).setUint32(20, 750)
  expect(pngSize(header.toBase64())).toEqual({ width: 1200, height: 750 })
  expect(pngSize(new Uint8Array(24).toBase64())).toBe(undefined)
})
