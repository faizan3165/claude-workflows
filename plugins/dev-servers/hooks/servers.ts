import type { Server, Service, Task } from '../types'

const FIRST_EPHEMERAL_PORT = 49152
export const MAX_LINES = 500
const ESCAPES = /\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;:?<=>]*[ -/]*[@-~]|\x1b[ -/]*[0-~]/g
const CONTROLS = /[\x00-\x08\x0b-\x1f\x7f-\x9f]/g

export const PROBE = `
while [ $# -gt 0 ]; do
  output=$1 group=$2; shift 2
  if [ "$group" = - ]; then
    holder=$(lsof -nP -t -- "$output" 2>/dev/null | head -1)
    group=$([ -n "$holder" ] && ps -o pgid= -p "$holder" | tr -d ' ')
  fi
  [ -n "$group" ] && kill -s 0 -- "-$group" 2>/dev/null || continue
  printf 'alive\\t%s\\t%s\\n' "$output" "$group"
  out=$output
  for pid in $(pgrep -g "$group" 2>/dev/null); do
    file=$(lsof -nP -a -p "$pid" -d 1 -Fn 2>/dev/null | sed -n 's/^n//p')
    [ -f "$file" ] && out=$file
    printf 'cmd\\t%s\\t%s\\n' "$output" "$(ps -o command= -p "$pid" 2>/dev/null | tr '\\t' ' ')"
  done
  printf 'out\\t%s\\t%s\\n' "$output" "$out"
  for pid in $(lsof -nP -t -a -g "$group" -iTCP -sTCP:LISTEN 2>/dev/null); do
    folder=$(lsof -nP -a -p "$pid" -d cwd -Fn | sed -n 's/^n//p')
    log=$(lsof -nP -a -p "$pid" -d 1 -Fn | sed -n 's/^n//p')
    [ -f "$log" ] || log=$output
    for port in $(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn | sed -n 's/^n.*://p' | sort -nu); do
      printf 'listen\\t%s\\t%s\\t%s\\t%s\\n' "$output" "$port" "$folder" "$log"
    done
  done
done
`

export const SERVICE_PROBE = `
for port; do
  lsof -nP -t -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1 && printf 'up\\t%s\\n' "$port"
done
`

const MAX_LABEL = 28

function shorten(text: string): string {
  if (text.length <= MAX_LABEL) return text
  const cut = text.slice(0, MAX_LABEL)
  const end = cut.lastIndexOf(' ')
  return `${cut.slice(0, end > 0 ? end : MAX_LABEL - 1).replace(/[\s,;:.]+$/, '')}…`
}

export function labelFor(command: string, description = ''): string {
  const steps = command
    .split(/&&|\|\||;/)
    .map(step => step.trim())
    .filter(step => step && !/^(cd|export|source|\.)\s/.test(step))
  const step = (steps.at(-1) ?? '').split(/\s\d*>|\s\|/)[0] ?? ''
  const script = step.match(/\b(?:npm|pnpm|yarn|bun)\s+(?:run\s+)?([\w:.-]+)/)?.[1]
  if (!script && description.trim()) return shorten(description.trim())
  const [program, ...rest] = step.split(/\s+/).filter(word => word && !word.includes('='))
  const target = rest.find(word => !word.startsWith('-'))
  const name = script ?? [program?.split('/').pop(), target?.split('/').pop()].filter(Boolean).join(' ')
  return (name || 'task').slice(0, MAX_LABEL)
}

function labelFromProcesses(rows: readonly string[][], output: string): string {
  const commands = rows.flatMap(([kind, owner, command]) => (kind === 'cmd' && owner === output && command ? [command] : []))
  const runner = commands.find(command => /\b(?:npm|pnpm|yarn|bun)\s+(?:run\s+)?[\w:.-]+/.test(command))
  return labelFor(runner ?? commands.at(-1) ?? '')
}

export function readServices(stdout: string, services: readonly Service[]): Server[] {
  const up = new Set(stdout.split('\n').flatMap(line => (line.startsWith('up\t') ? [Number(line.slice(3))] : [])))
  return services.map(({ name, port, log }) => ({
    key: `service-${port}`,
    task: '',
    name,
    port,
    log: log ?? '',
    isService: true,
    isDown: !up.has(port),
  }))
}

export function parseServices(text: string): Service[] {
  try {
    const list: unknown = JSON.parse(text)?.services
    if (!Array.isArray(list)) return []
    return list.flatMap(item =>
      item && typeof item.name === 'string' && Number.isInteger(item.port) && item.port > 0
        ? [{ name: item.name, port: item.port, ...(typeof item.log === 'string' ? { log: item.log } : {}) }]
        : [],
    )
  } catch {
    return []
  }
}

export const quote = (text: string) => `'${text.replaceAll("'", `'\\''`)}'`

type Listener = { owner: string; name: string; port: number; log: string }

function listeners(stdout: string): Listener[] {
  const all = stdout.split('\n').flatMap(line => {
    const [kind, owner = '', port, folder = '', log = ''] = line.split('\t')
    return kind === 'listen' ? [{ owner, name: folder.split('/').pop() || 'server', port: Number(port), log }] : []
  })
  return all.filter(
    ({ owner, port }) =>
      port < FIRST_EPHEMERAL_PORT || !all.some(other => other.owner === owner && other.port < port),
  )
}

export function readProbe(stdout: string, tasks: readonly Task[], known: readonly Server[]) {
  const rows = stdout.split('\n').map(line => line.split('\t'))
  const alive = tasks.flatMap(task => {
    const row = rows.find(([kind, output]) => kind === 'alive' && output === task.output)
    return row ? [{ ...task, group: row[2] }] : []
  })

  const found = listeners(stdout)
  const servers = alive.flatMap(({ id, output, label }): Server[] => {
    const own = found.filter(({ owner }) => owner === output)
    if (own.length > 0) return own.map(({ name, port, log }) => ({ key: `${id}-${port}`, task: id, name, port, log }))
    const kept = known.filter(({ task }) => task === id)
    if (kept.some(({ port }) => port > 0)) return kept
    const log = rows.find(([kind, owner]) => kind === 'out' && owner === output)?.[2] || output
    return [{ key: `${id}-task`, task: id, name: label ?? labelFromProcesses(rows, output), port: 0, log }]
  })

  return { alive, servers }
}

export function cleanLog(raw: string): string {
  return raw
    .replace(ESCAPES, '')
    .replace(/\r+\n/g, '\n')
    .split('\n')
    .map(line => line.slice(line.lastIndexOf('\r') + 1).replace(/\t/g, '  ').replace(CONTROLS, ''))
    .slice(-MAX_LINES)
    .join('\n')
    .trimEnd()
}

export function logLines(text: string, width: number, atLeast: number): string[] {
  const lines = (text || 'No output yet')
    .split('\n')
    .flatMap(line => line.match(new RegExp(`.{1,${Math.max(1, width)}}`, 'gu')) ?? [''])
    .slice(-MAX_LINES)
  return [...lines, ...Array<string>(Math.max(0, atLeast - lines.length)).fill('')]
}

export const PILLS = [
  { fill: '#143a3c', ink: '#7ddfd3' },
  { fill: '#3f2f17', ink: '#f0c27a' },
  { fill: '#312a55', ink: '#c3b2ff' },
  { fill: '#1d3b26', ink: '#92dca0' },
  { fill: '#46253b', ink: '#ff9fcb' },
  { fill: '#173450', ink: '#8fc6ff' },
  { fill: '#482820', ink: '#ffa78f' },
  { fill: '#363a1a', ink: '#d2dc7c' },
] as const

type Pill = (typeof PILLS)[number]

export function pillsFor(servers: readonly Pick<Server, 'name' | 'port'>[]): Pill[] {
  const taken = new Set<number>()
  return servers.map(({ name, port }) => {
    const hash = [...`${name}:${port}`].reduce((sum, char) => (sum * 33 + char.charCodeAt(0)) % 65521, 5381)
    let slot = hash % PILLS.length
    while (taken.has(slot) && taken.size < PILLS.length) slot = (slot + 1) % PILLS.length
    taken.add(slot)
    return PILLS[slot] ?? PILLS[0]
  })
}

export function thumb(total: number, shown: number, back: number): { top: number; size: number } | undefined {
  if (total <= shown) return undefined
  const size = Math.max(2, Math.round((shown * shown) / total))
  return { top: Math.round((1 - back / (total - shown)) * (shown - size)), size }
}

export function neighbour(all: readonly Server[], key: string, step: number) {
  const index = all.findIndex(server => server.key === key)
  return all[Math.max(0, Math.min(all.length - 1, index + step))]?.key ?? null
}

export function afterStop(all: readonly Server[], stopped: Server) {
  const left = all.filter(server => server.task !== stopped.task)
  const index = all.findIndex(server => server.task === stopped.task)
  return left[Math.min(index, left.length - 1)]?.key ?? null
}
