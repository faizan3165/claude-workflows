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

test('services from the project file show beside tasks and x never stops them', async ($: any, on: any) => {
  const clock = mock.clock(on)
  const stopped: string[] = []
  on('session.start', (_: any, e: any) => ({ cwd: e.cwd }))
  on('env.get', () => ({ value: undefined }))
  on('process.run', (_: any, e: any) => {
    const [first] = e.argv
    const stdout =
      first === 'cat'
        ? JSON.stringify({ services: [{ name: 'redis', port: 6379 }, { name: 'postgres', port: 5432 }] })
        : e.argv.includes('6379')
          ? 'up\t6379\n'
          : 'alive\t/t/worker\t9\nout\t/t/worker\t/logs/worker.log\n'
    return { value: { exitCode: 0, stderr: '', stdout } }
  })
  on('tool.call', { tool: 'Bash' }, (_: any, e: any) => ({
    result: { stdout: '', stderr: '', interrupted: false, backgroundTaskId: 'worker', backgroundOutputPath: '/t/worker' },
  }))
  on('tool.call', { tool: 'TaskStop' }, (_: any, e: any) => {
    stopped.push(e.task_id)
    return { result: { message: '', task_id: e.task_id, task_type: 'local_bash' } }
  })

  await $.session.start({ source: 'startup', cwd: '/w' })
  await $.tool.call({ tool: 'Bash', command: 'npm run notifications:worker:loop > /logs/worker.log 2>&1' })
  await clock.advance(3000)
  const ui = await $.ui.mount({
    plugin: 'dev-servers',
    surface: 'terminal',
    component: 'AbovePrompt',
    props: { bodyColumns: 100, maxRows: 10, hasSurvey: false, isCollapsed: false, view: { isScrolledBack: false } },
  })

  expect(await ui.find({ key: 'worker-task' })).toBeDefined()
  expect(await ui.find({ key: 'service-6379' })).toBeDefined()
  expect(await ui.find({ key: 'service-5432' })).toBeDefined()
  await ui.press({ key: 'service-6379' })
  expect(await ui.find({ key: 'stop' })).toBeUndefined()
  expect(stopped).toEqual([])
  await ui.unmount()
})
