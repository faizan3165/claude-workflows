import { describe, expect, test } from 'claude-code/testing'

import { afterStop, cleanLog, labelFor, neighbour, parseServices, pillsFor, quote, readProbe, readServices, logLines, thumb } from './servers'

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

describe('background tasks without a port', () => {
  test('show under their label with the log their output goes to', async () => {
    const labelled = [{ id: 'w', output: '/t/w', label: 'notifications:worker:loop' }]
    const { servers } = readProbe('alive\t/t/w\t7\nout\t/t/w\t/logs/worker.log\n', labelled, [])
    expect(servers).toEqual([
      { key: 'w-task', task: 'w', name: 'notifications:worker:loop', port: 0, log: '/logs/worker.log' },
    ])
  })

  test('started before labels existed, take the name of their npm script', async () => {
    const stdout = 'alive\t/t/a\t9\ncmd\t/t/a\t/bin/zsh -c npm run cron:loop > /x.log\ncmd\t/t/a\tnode --import tsx scripts/cron.ts\n'
    expect(readProbe(stdout, tasks, []).servers[0]?.name).toBe('cron:loop')
    const stale = [{ key: 'a-task', task: 'a', name: 'task', port: 0, log: '/t/a' }]
    expect(readProbe(stdout, tasks, stale).servers[0]?.name).toBe('cron:loop')
  })

  test('switch to a port pill once they listen', async () => {
    const known = [{ key: 'a-task', task: 'a', name: 'dev', port: 0, log: '/t/a' }]
    const { servers } = readProbe('alive\t/t/a\t42\nlisten\t/t/a\t3000\t/w/web\t/t/a\n', tasks, known)
    expect(servers).toEqual([{ key: 'a-3000', task: 'a', name: 'web', port: 3000, log: '/t/a' }])
  })
})

test('labelFor names a task by its npm script or its command', async () => {
  expect(labelFor('cd /w/app && npm run notifications:worker:loop > /tmp/w.log 2>&1')).toBe('notifications:worker:loop')
  expect(labelFor('pnpm dev --port 4000')).toBe('dev')
  expect(labelFor('PORT=1 node scripts/worker.js | tee out.log')).toBe('node worker.js')
  expect(labelFor('cd /w')).toBe('task')
})

test('labelFor uses what Claude says the job does, unless it runs an npm script', async () => {
  const messy = "(ssh box 'case $p in /tmp/*) rm -rf $p;; esac') &\nwait"
  expect(labelFor(messy, 'Run both suites')).toBe('Run both suites')
  expect(labelFor(messy, 'Fix the import loop, update docs and rerun')).toBe('Fix the import loop, update…')
  expect(labelFor(messy, 'x'.repeat(40))).toBe(`${'x'.repeat(27)}…`)
  expect(labelFor('cd /w && npm run dev', 'Start the dev server')).toBe('dev')
  expect(labelFor('node worker.js', '  ')).toBe('node worker.js')
})

describe('services from .claude/dev-servers.json', () => {
  test('keeps only entries with a name and a port', async () => {
    const text = JSON.stringify({ services: [{ name: 'redis', port: 6379 }, { name: 'bad' }, { name: 'pg', port: 5432, log: '/l/pg.log' }] })
    expect(parseServices(text)).toEqual([{ name: 'redis', port: 6379 }, { name: 'pg', port: 5432, log: '/l/pg.log' }])
    expect(parseServices('not json')).toEqual([])
  })

  test('marks a service down when nothing listens on its port', async () => {
    const shown = readServices('up\t6379\n', [{ name: 'redis', port: 6379 }, { name: 'pg', port: 5432 }])
    expect(shown.map(({ name, isDown }) => [name, isDown])).toEqual([['redis', false], ['pg', true]])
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
