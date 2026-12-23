import type { Register, Timer } from 'claude-code'

import { isGoodbye, isSignedOff, LOG_OFF_NOTE } from './goodbye'

const CLOSE_AFTER_MS = 5000

export const register: Register = on => {
  let isLeaving = false
  let closing: Timer | undefined

  on('prompt.submit', ($, e, next) => {
    const isPerson = !e.origin || e.origin.kind === 'composer' || e.origin.kind === 'bridge'
    if (!isPerson || e.command || !isGoodbye(e.text)) return next(e)

    isLeaving = true
    return next({ ...e, context: [...(e.context ?? []), LOG_OFF_NOTE] })
  })

  on('turn.start', ($, e, next) => {
    if (!e.agentId && closing) {
      closing.cancel()
      closing = undefined
      $.ui.status(undefined)
    }
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId || !isLeaving || e.reason !== 'answer' || !isSignedOff(e.answer)) return result

    isLeaving = false
    $.ui.status('Closing in 5 seconds. Type anything to stay.')
    closing = $.clock.after(CLOSE_AFTER_MS, async () => {
      closing = undefined
      $.ui.status(undefined)
      const draft = await $.prompt.read()
      if (draft.text === '') await $.command.run({ command: 'exit' })
    })
    return result
  })
}
