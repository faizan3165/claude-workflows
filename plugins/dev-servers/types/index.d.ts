export type Task = { id: string; output: string; group?: string }
export type Server = { key: string; task: string; name: string; port: number; log: string }
export type View = { server: Server; ink: string; text: string; isRunning: boolean; row?: string }
export type Seat = { rows: number; back: number }

declare module 'claude-code' {
  interface PluginState {
    'dev-servers': { tasks: Task[]; servers: Server[]; view: View | null; seat: Seat | null; picked: string | null }
  }
}
