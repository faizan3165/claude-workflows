import { expect, mock, test } from 'claude-code/testing'

test('stop ends the server whose log is open and no other', async ($: any, on: any) => {
  const clock = mock.clock(on)
  const stopped: string[] = []
  const tasks = ['web', 'api']
  on('session.start', (_: any, e: any) => ({ cwd: e.cwd }))
  on('env.get', () => ({ value: undefined }))
  on('process.run', () => ({
    value: {
      exitCode: 0,
      stderr: '',
      stdout: tasks.map((id, i) => `alive\t/t/${id}\t${i + 1}\nlisten\t/t/${id}\t${3000 + i}\t/w/${id}\t/t/${id}\n`).join(''),
    },
  }))
  on('tool.call', { tool: 'Bash' }, (_: any, e: any) => ({
    result: { stdout: '', stderr: '', interrupted: false, backgroundTaskId: e.command, backgroundOutputPath: `/t/${e.command}` },
  }))
  on('tool.call', { tool: 'TaskStop' }, (_: any, e: any) => {
    stopped.push(e.task_id)
    tasks.splice(tasks.indexOf(e.task_id), 1)
    return { result: { message: '', task_id: e.task_id, task_type: 'local_bash' } }
  })

  await $.session.start({ source: 'startup', cwd: '/w' })
  for (const command of [...tasks]) await $.tool.call({ tool: 'Bash', command })
  await clock.advance(3000)
  const ui = await $.ui.mount({
    plugin: 'dev-servers',
    surface: 'terminal',
    component: 'AbovePrompt',
    props: { bodyColumns: 100, maxRows: 10, hasSurvey: false, isCollapsed: false, view: { isScrolledBack: false } },
  })

  await ui.press({ key: 'api-3001' })
  expect(stopped).toEqual([])
  await ui.press({ key: 'stop' })
  expect(stopped).toEqual(['api'])
  expect(await ui.find({ key: 'web-3000' })).toBeDefined()
  expect(await ui.find({ key: 'api-3001' })).toBeUndefined()
  await ui.unmount()
})
