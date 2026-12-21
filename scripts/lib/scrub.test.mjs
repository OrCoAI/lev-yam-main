// Pins reason()'s rule order (scripts/lib/scrub.mjs). Each case below passes only while one rule runs
// before another: swap two of them and the case that names the pair fails. Run: node --test scripts/lib/scrub.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { hide, reason } from './scrub.mjs'

const r = (text) => reason(new Error(text))

test('a URL goes whole, before the token and digit rules cut pieces of it', () => {
  assert.equal(r('Enable it at https://console.developers.google.com/apis/api/x/overview?project=123456789012 then retry'),
    'Enable it at URL then retry')
})

test('a service account is named as one, before the email rule takes it', () => {
  assert.equal(r('Permission denied for snap@lev-yam-123456.iam.gserviceaccount.com on property'),
    'Permission denied for SERVICE-ACCOUNT on property')
})

test('an email goes before `@` is stripped, which would split it', () => {
  assert.equal(r('owner is someone@example.com here'), 'owner is EMAIL here')
})

test('a token goes whole before digit runs, which would shorten it below the token length', () => {
  assert.equal(r('bad token EAAGm0PX4ZCpsBA1234567890ZZabcd refused'), 'bad token TOKEN refused')
})

test('an invisible character inside a token is deleted before the token rule, not turned into a split', () => {
  assert.equal(r('tok EAAGm0PX4ZC​psBA1234567890ZZabcd end'), 'tok TOKEN end')
})

test('a known credential is hidden by value before any shape rule', () => {
  hide('xq7-secret-VALUE-1234')
  assert.equal(r('echoed xq7-secret-VALUE-1234 back'), 'echoed TOKEN back')
})

test('what is left: snake_case names stay, digit runs, paths and mentions go', () => {
  assert.equal(r('metric pages_read_engagement_and_more_words is not valid'), 'metric pages_read_engagement_and_more_words is not valid')
  assert.equal(r('project 123456789 not found'), 'project ID not found')
  assert.equal(r('cannot read /home/runner/work/_temp/key.json ok'), 'cannot read PATHkey.json ok')
  assert.equal(r('ping @owner and #12'), 'ping owner and 12')
})

test('the clamp and the empty case', () => {
  assert.equal(reason('a '.repeat(300)).length, 200)
  assert.equal(reason(''), 'unknown error')
  assert.equal(reason(undefined), 'unknown error')
})
