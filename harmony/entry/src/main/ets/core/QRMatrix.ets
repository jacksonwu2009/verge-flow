// SPDX-License-Identifier: GPL-3.0-only
// QR Model 2, UTF-8 byte mode. The system encoder on older devices limits
// input length. Use one matrix for both the preview and the exported file.
// Standard ECC block parameters by level L/M/Q/H and version 1 through 40.
const PARITY: number[][] = [
  [7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
  [10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28],
  [13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
  [17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30]
]
const BLOCKS: number[][] = [
  [1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25],
  [1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49],
  [1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68],
  [1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81]
]

function capacity(v: number): number {
  const groups = Math.floor(v/7)+2
  const alignment = v < 2 ? 0 : (groups*groups-3)*25 - (groups-2)*10
  return Math.floor(((16*v+128)*v+64 - alignment - (v < 7 ? 0 : 36))/8)
}

function product(left: number, right: number): number {
  let sum = 0
  while (right !== 0) {
    if (right & 1) { sum ^= left }
    left <<= 1
    if (left > 255) { left ^= 0x11d }
    right >>= 1
  }
  return sum
}

function generator(count: number): Uint8Array {
  const coeffs = new Uint8Array(count+1)
  coeffs[0] = 1
  let root = 1
  for (let i = 0; i < count; i++) {
    for (let j = i+1; j > 0; j--) { coeffs[j] ^= product(coeffs[j-1],root) }
    root = product(root,2)
  }
  return coeffs
}

// Distribute data between shortened Reed-Solomon blocks. Longer blocks
// follow shorter ones. Interleave the data and check columns separately.
function interleave(payload: Uint8Array, groups: number, check: number): Uint8Array {
  const c = generator(check)
  const result = new Uint8Array(payload.length + groups*check)
  const short = Math.floor(payload.length/groups)
  const full = groups - payload.length%groups
  let p = 0
  for (let block = 0; block < groups; block++) {
    const length = short + (block < full ? 0 : 1)
    const code = new Uint8Array(length+check)
    for (let x = 0; x < length; x++) {
      const offset = x*groups + block - (x === short ? full : 0)
      code[x] = payload[p++]
      result[offset] = code[x]
    }
    for (let x = 0; x < length; x++) {
      const factor = code[x]
      for (let j = 1; j <= check; j++) { code[x+j] ^= product(c[j],factor) }
    }
    for (let j = 0; j < check; j++) { result[payload.length + groups*j + block] = code[length+j] }
  }
  return result
}

function masked(mask: number,x: number,y: number): boolean {
  const k = x*y
  switch (mask) {
    case 0: return (x+y)%2 === 0
    case 1: return y%2 === 0
    case 2: return x%3 === 0
    case 3: return (x+y)%3 === 0
    case 4: return (Math.floor(y/2)+Math.floor(x/3))%2 === 0
    case 5: return k%2 + k%3 === 0
    case 6: return (k%2 + k%3)%2 === 0
    default: return ((x+y)%2+k%3)%2 === 0
  }
}

function bch(payload: number, shift: number, divisor: number): number {
  let r = payload << shift
  for (let i = 5; i >= 0; i--) { if ((r >> (i+shift)) & 1) { r ^= divisor << i } }
  return (payload << shift) | r
}

export class QRMatrix {
  size: number = 0
  cells: Uint8Array = new Uint8Array(0)
  private reserved: Uint8Array = new Uint8Array(0)
  private level: number = 0

  constructor(bytes: Uint8Array) {
    const length = bytes.length
    if (!length || length > 2900) { throw new Error('qr_long') }
    this.level = length <= 1200 ? 3 : length <= 1600 ? 2 : length <= 2200 ? 1 : 0
    let utf8 = false
    for (let i = 0; i < length; i++) { if (bytes[i] >= 128) { utf8 = true; break } }
    let version = 1
    let usable = 0
    let groups = 0
    let check = 0
    for (; version <= 40; version++) {
      groups = BLOCKS[this.level][version-1]
      check = PARITY[this.level][version-1]
      usable = capacity(version)-groups*check
      const bits = 4+(version < 10 ? 8 : 16)+8*length+(utf8 ? 12 : 0)
      if (bits <= usable*8) { break }
    }
    if (version > 40) { throw new Error('qr_long') }
    const payload = new Uint8Array(usable)
    let bit = 0
    const put = (value: number, width: number): void => {
      for (let i = width-1; i >= 0; i--) {
        payload[bit>>3] |= ((value>>i)&1) << (7-(bit&7))
        bit++
      }
    }
    if (utf8) { put(7,4); put(26,8) }
    put(4,4)
    put(length,version < 10 ? 8 : 16)
    for (let i = 0; i < length; i++) { put(bytes[i],8) }
    const pad = Math.ceil((bit+4)/8)
    for (let i = pad; i < usable; i++) { payload[i] = (i-pad)%2 === 0 ? 0xec : 0x11 }
    this.size = 17 + 4*version
    this.cells = new Uint8Array(this.size*this.size)
    this.reserved = new Uint8Array(this.cells.length)
    this.layout(version)
    this.fill(interleave(payload, groups, check))
  }

  private mark(x: number, y: number, dark: boolean): void {
    if (x < 0 || x >= this.size || y < 0 || y >= this.size) { return }
    const i = y*this.size+x
    this.cells[i] = dark ? 1 : 0
    this.reserved[i] = 1
  }
  private target(x: number, y: number, finder: boolean): void {
    const span: number = finder ? 4 : 2
    for (let i = -span; i <= span; i++) {
      for (let j = -span; j <= span; j++) {
        const d = Math.max(Math.abs(i),Math.abs(j))
        this.mark(x+i,y+j,finder ? d === 3 || d < 2 : d !== 1)
      }
    }
  }
  private format(mask: number): void {
    const word = bch(((this.level^1)<<3) | mask,10,0x537) ^ 0x5412
    for (let i = 0; i < 15; i++) {
      const v = ((word >> i) & 1) !== 0
      if (i < 8) {
        this.mark(8,i < 6 ? i : i+1,v)
        this.mark(this.size-i-1,8,v)
      } else {
        this.mark(i === 8 ? 7 : 14-i,8,v)
        this.mark(8,this.size-15+i,v)
      }
    }
    this.mark(8,this.size-8,true)
  }
  private layout(v: number): void {
    const n = this.size
    for (let i = 0; i < n; i++) {
      this.mark(6,i,i%2===0)
      this.mark(i,6,i%2===0)
    }
    this.target(3,3,true)
    this.target(n-4,3,true)
    this.target(3,n-4,true)
    if (v > 1) {
      const count = Math.floor(v/7)+2
      const step = v === 32 ? 26 : Math.ceil((v*4+4)/(2*count-2))*2
      for (let y = 0; y < count; y++) {
        for (let x = 0; x < count; x++) {
          if ((x===0 && (y===0 || y===count-1)) || (y===0 && x===count-1)) { continue }
          this.target(x ? n-7-(count-1-x)*step : 6,y ? n-7-(count-1-y)*step : 6,false)
        }
      }
    }
    if (v >= 7) {
      const word = bch(v,12,0x1f25)
      for (let i = 0; i < 18; i++) {
        const a = n-11+i%3
        const b = Math.floor(i/3)
        this.mark(a,b,((word>>i)&1)!==0)
        this.mark(b,a,((word>>i)&1)!==0)
      }
    }
    this.format(0)
  }
  private fill(data: Uint8Array): void {
    const n = this.size
    let bit = 0
    let up = true
    for (let col = n-1; col > 0; col -= 2) {
      if (col === 6) { col-- }
      for (let row = 0; row < n; row++) {
        const last = (up ? n-1-row : row)*n+col
        for (let i = last; i >= last-1; i--) {
          if (this.reserved[i]) { continue }
          if (bit < data.length*8) { this.cells[i] = (data[bit>>3]>>(7-(bit&7)))&1 }
          bit++
        }
      }
      up = !up
    }
    if (Math.floor(bit/8) !== data.length) { throw new Error('qr_invalid') }
    const raw = this.cells.slice()
    let best = this.cells
    let minimum = Number.MAX_VALUE
    for (let m = 0; m < 8; m++) {
      this.cells = raw.slice()
      this.format(m)
      for (let i = 0; i < raw.length; i++) {
        if (!this.reserved[i] && masked(m,i%n,Math.floor(i/n))) { this.cells[i] ^= 1 }
      }
      const score = this.score()
      if (score < minimum) { best = this.cells; minimum = score }
    }
    this.cells = best
  }

  private score(): number {
    let penalty = 0
    const n = this.size
    let dark = 0
    for (let i = 0; i < this.cells.length; i++) {
      const c = this.cells[i]
      dark += c
      if (i >= n && i%n && c === this.cells[i-1] && c === this.cells[i-n] && c === this.cells[i-n-1]) { penalty += 3 }
    }
    for (let line = 0; line < 2*n; line++) {
      let last = -1
      let run = 0
      let pattern = 0
      for (let i = 0; i < n+4; i++) {
        const c = i >= n ? 0 : this.cells[line < n ? line*n+i : i*n+line-n]
        pattern = ((pattern<<1) | c) & 2047
        if (pattern === 0x5d0 || pattern === 0x05d) { penalty += 40 }
        if (i >= n) { continue }
        run = last === c ? run+1 : 1
        last = c
        if (run >= 5) { penalty += run===5 ? 3 : 1 }
      }
    }
    return penalty + 10*Math.floor(Math.abs(dark*20/(n*n)-10))
  }
}
