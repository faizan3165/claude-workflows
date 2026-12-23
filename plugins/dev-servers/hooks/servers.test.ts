import { describe, expect, test } from 'claude-code/testing'

import { afterStop, cleanLog, neighbour, pillsFor, quote, readProbe, logLines, thumb } from './servers'

const tasks = [
  { id: 'a', output: '/t/a' },
  { id: 'b', output: '/t/b' },
]

describe('readProbe', () => {
  test('names a server by its folder and forgets dead tasks', async () => {
    const { alive, servers } = readProbe(
      'alive\t/t/a\t42\nlisten\t/t/a\t3000\t/w/frontend\t/t/a\nlisten\t/t/a\t51000\t/w/frontend\t/t/a\n',
      tasks,
      [],
    )
    expect(alive).toEqual([{ id: 'a', output: '/t/a', group: '42' }])
    expect(servers).toEqual([{ key: 'a-3000', task: 'a', name: 'frontend', port: 3000, log: '/t/a' }])
  })

  test('keeps a server listed while it restarts', async () => {
    const known = [{ key: 'a-3000', task: 'a', name: 'frontend', port: 3000, log: '/t/a' }]
    expect(readProbe('alive\t/t/a\t42\n', tasks, known).servers).toEqual(known)
    expect(readProbe('', tasks, known).servers).toEqual([])
  })
})

test('cleanLog drops colours and keeps the last state of a progress line', async () => {
  expect(cleanLog('\x1b[32mready\x1b[0m\r\n10%\r50%\rdone\n\ta\x07\n')).toBe('ready\ndone\n  a')
})

test('logLines keeps every character of a long line and fills a short log', async () => {
  expect(logLines('abcdef\n\ngh', 4, 6)).toEqual(['abcd', 'ef', '', 'gh', '', ''])
})

test('quote survives a quote in a path', async () => {
  expect(quote("/t/it's.log")).toBe(`'/t/it'\\''s.log'`)
})

describe('pillsFor', () => {
  const stack = ['web', 'api', 'admin', 'jobs', 'docs', 'mail', 'auth', 'cdn'].map((name, i) => ({ name, port: 3000 + i }))

  test('gives every server of a full stack its own colour', async () => {
    expect(new Set(pillsFor(stack).map(({ ink }) => ink)).size).toBe(8)
    expect(pillsFor([...stack, { name: 'ninth', port: 1 }]).length).toBe(9)
  })

  test('keeps a server\'s colour from one session to the next', async () => {
    expect(pillsFor(stack.slice(0, 1))).toEqual(pillsFor(stack.slice(0, 1)))
    expect(pillsFor(stack)[0]).toEqual(pillsFor(stack.slice(0, 1))[0])
  })
})

test('thumb sits at the top, the end, and is absent when everything fits', async () => {
  expect(thumb(100, 20, 80)).toEqual({ top: 0, size: 4 })
  expect(thumb(100, 20, 0)).toEqual({ top: 16, size: 4 })
  expect(thumb(20, 20, 0)).toEqual(undefined)
})

describe('picking with the keyboard', () => {
  const at = { name: 'app', log: '/l' }
  const all = [
    { ...at, key: 'a-1', port: 1, task: 'a' },
    { ...at, key: 'b-2', port: 2, task: 'b' },
    { ...at, key: 'b-3', port: 3, task: 'b' },
    { ...at, key: 'c-4', port: 4, task: 'c' },
  ]

  test('moves one pill at a time and stays at either end', async () => {
    expect(neighbour(all, 'a-1', 1)).toBe('b-2')
    expect(neighbour(all, 'a-1', -1)).toBe('a-1')
    expect(neighbour(all, 'c-4', 1)).toBe('c-4')
  })

  test('after a stop, lands on the next server that is still running', async () => {
    expect(afterStop(all, all[2]!)).toBe('c-4')
    expect(afterStop(all, all[3]!)).toBe('b-3')
    expect(afterStop(all.slice(0, 1), all[0]!)).toBe(null)
  })
})
