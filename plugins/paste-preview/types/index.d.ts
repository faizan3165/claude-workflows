export type Preview = { chip: number; file: string; width: number; height: number; row?: string; chatRows?: number }

declare module 'claude-code' {
  interface PluginState {
    'paste-preview': { shown: Preview | null }
  }
}
