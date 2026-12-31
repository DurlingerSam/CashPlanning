// Bedragen in hele centen: inkomsten positief, uitgaven negatief
export function berekenSaldo(bedragen: number[]): number {
  return bedragen.reduce((totaal, bedrag) => totaal + bedrag, 0)
}