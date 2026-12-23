const GOODBYE =
  /\b(?:(?:good)?(?:b+y+e+[\s-]*)+|log(?:ging)?[\s-]*(?:off|out)|sign(?:ing)?[\s-]*off|good\s*ni+ght+|gn+|see\s+(?:ya+|you|u)|cya+|ttyl)\b/i
const MAX_WORDS = 40

export const SIGN_OFF = '👋 Logging off'

export const LOG_OFF_NOTE = `The person seems to be ending the session. If their message is about something else (a log-off button, a goodbye email), ignore this note.

Before you go:
1. Stop what you started and they didn't ask to keep: background tasks, dev servers, test sessions.
2. Do the log-off steps their instructions ask for, such as updating session notes and memory.
3. Check the repos you changed for uncommitted or unpushed work. Don't commit or push unless they already said yes. Mention it in one line and put it in the session notes.

Then say goodbye in 3 short lines at most, because the session closes 5 seconds later. The last line must be exactly:
${SIGN_OFF}

Leave that line out if you need an answer from them, or if closing now would lose work. The session then stays open. Once they answer, finish up and end that reply with the line.`

export function isGoodbye(prompt: string): boolean {
  return prompt.trim().split(/\s+/).length <= MAX_WORDS && GOODBYE.test(prompt)
}

export function isSignedOff(answer: string): boolean {
  const lastLine = answer.trim().split('\n').at(-1) ?? ''
  return lastLine.replace(/[^a-z ]/gi, '').trim().toLowerCase() === 'logging off'
}
