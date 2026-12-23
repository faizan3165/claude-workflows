import { expect, mock, test } from 'claude-code/testing'

import { isGoodbye, isSignedOff, LOG_OFF_NOTE, SIGN_OFF } from './goodbye'

test('spots a goodbye in any mood', () => {
  for (const text of ['lets log off', "Let's log off for today", 'byebye', 'byebyeeeeeeee', 'BYEEEEBYEEEE', 'byeee byeeee 👋', 'bye-bye', 'okay thnx, bye', 'goodbye', 'logging off now', 'gn', 'good night!', 'cya', 'see ya tomorrow', 'lets sign off'])
    expect([text, isGoodbye(text)]).toEqual([text, true])
})

test('leaves ordinary prompts alone', () => {
  for (const text of ['fix the login test', 'what is the logic here', 'use a byte array', 'design the page', 'show me the log of failures', 'yes add those 3 as well please', `${'word '.repeat(60)}bye`])
    expect([text, isGoodbye(text)]).toEqual([text, false])
})

test('closes only on the exact last line', () => {
  expect(isSignedOff(`All saved.\n\n${SIGN_OFF}`)).toBe(true)
  expect(isSignedOff(`**${SIGN_OFF}**\n`)).toBe(true)
  expect(isSignedOff('Not logging off yet: commit or leave it?')).toBe(false)
  expect(isSignedOff(`${SIGN_OFF}\nOne question first?`)).toBe(false)
  expect(isSignedOff('')).toBe(false)
})

type Script = { prompt: string; answer: string; draft?: string; waitMs?: number; origin?: 'composer' | 'task-notification' }

function session(run: (play: (script: Script) => Promise<void>, seen: { ran: string[]; context: string[] }) => Promise<void>) {
  return async ($: any, on: any) => {
    const clock = mock.clock(on)
    const seen = { ran: [] as string[], context: [] as string[] }
    let draft = ''
    on('prompt.submit', (_: any, e: any) => {
      seen.context.push(...(e.context ?? []))
      return { text: e.text, context: e.context }
    })
    on('turn.start', (_: any, e: any) => ({ turnId: e.turnId }))
    on('turn.complete', (_: any, e: any) => ({ text: e.answer }))
    on('ui.status', () => ({ value: undefined }))
    on('prompt.read', () => ({ value: { text: draft, cursor: draft.length } }))
    on('command.run', (_: any, e: any) => {
      seen.ran.push(e.command)
      return { text: '' }
    })

    await run(async ({ prompt, answer, draft: typed = '', waitMs = 5000, origin = 'composer' }) => {
      draft = typed
      await $.prompt.submit({ text: prompt, origin: { kind: origin } })
      await $.turn.start({ text: prompt, turnId: 't' })
      await $.turn.complete({ answer, turnId: 't', reason: 'answer', isAborted: false, durationMs: 1 })
      await clock.advance(waitMs)
    }, seen)
  }
}

test('a goodbye gets the checklist and closes after 5 seconds', session(async (play, seen) => {
  await play({ prompt: 'byebyeeeee', answer: `Saved.\n${SIGN_OFF}`, waitMs: 4900 })
  expect(seen.context).toEqual([LOG_OFF_NOTE])
  expect(seen.ran).toEqual([])
}))

test('it runs /exit once the 5 seconds are up', session(async (play, seen) => {
  await play({ prompt: 'lets log off', answer: `Saved.\n${SIGN_OFF}` })
  expect(seen.ran).toEqual(['exit'])
}))

test('a question keeps the session open, and answering it closes the session', session(async (play, seen) => {
  await play({ prompt: 'byebye', answer: 'Commit the 3 changed files first?' })
  expect(seen.ran).toEqual([])
  await play({ prompt: 'no, leave them', answer: SIGN_OFF })
  expect(seen.ran).toEqual(['exit'])
}))

test('stopping the close means a new goodbye is needed', session(async (play, seen) => {
  await play({ prompt: 'byebye', answer: SIGN_OFF, waitMs: 3000 })
  await play({ prompt: 'one more thing', answer: SIGN_OFF })
  expect(seen.ran).toEqual([])
  await play({ prompt: 'byebye', answer: SIGN_OFF })
  expect(seen.ran).toEqual(['exit'])
}))

test('typing something keeps the session open', session(async (play, seen) => {
  await play({ prompt: 'byebye', answer: SIGN_OFF, draft: 'wait' })
  expect(seen.ran).toEqual([])
}))

test('a new message before the 5 seconds are up cancels the close', session(async (play, seen) => {
  await play({ prompt: 'byebye', answer: SIGN_OFF, waitMs: 3000 })
  await play({ prompt: 'one more thing', answer: 'Sure.', waitMs: 10000 })
  expect(seen.ran).toEqual([])
}))

test('a finished background task does not forget the goodbye', session(async (play, seen) => {
  await play({ prompt: 'byebye', answer: 'Waiting for the build.' })
  await play({ prompt: 'build done', answer: SIGN_OFF, origin: 'task-notification' })
  expect(seen.ran).toEqual(['exit'])
}))

test('no goodbye, no close', session(async (play, seen) => {
  await play({ prompt: 'fix the test', answer: SIGN_OFF })
  expect(seen).toEqual({ ran: [], context: [] })
}))
