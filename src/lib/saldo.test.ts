import { expect, test } from 'vitest'
import { berekenSaldo } from './saldo'

test('telt inkomsten en uitgaven op', () => {
  expect(berekenSaldo([250000, -90000, -1250])).toBe(158750)
})

test('geeft 0 zonder transacties', () => {
  expect(berekenSaldo([])).toBe(0)
})
