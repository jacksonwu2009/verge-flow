// SPDX-License-Identifier: GPL-3.0-only
const { QRMatrix } = require('./QRMatrix.ts')
const seen = new Set()
let list = []
const prefix = "https://sub.example/qr?token=demo+q%2Fa%3D&check=42&x="
for (let i=prefix.length;i<=2900;i+=13)list.push(prefix.padEnd(i,"4xVjtr3"))
for (const len of [1200,1201,1600,1601,2200,2201,2900])list.push(prefix.padEnd(len,"A"))
list.push("https://x/", "https://sub.example/パス?name=😀","http://127.0.0.1:18080/sub-ark?token=demo+q%2Fa%3D&check=45")
list.push("https://sub.example/订阅?名称=测试&key=ab+cd%2F%3D", "https://sub.example/رمز?key=توكن", "https://sub.example/подписка?имя=проверка")
// Synthetic Android exports for the two nodes in native/node_share_test.go.
list.push("vless://00000000-0000-4000-8000-000000000001@192.0.2.18:443?encryption=none&flow=xtls-rprx-vision&fp=chrome&pbk=hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo&security=reality&sid=00001234&sni=edge.example&type=tcp#%E6%B5%8B%E8%AF%95%E4%B8%AD%E7%BB%A7%20%2B%20%2F%20%231")
list.push("vless://00000000-0000-4000-8000-000000000002@[2001:db8::7]:8443?alpn=h2%2Chttp%2F1.1&encryption=none&fp=firefox&security=tls&sni=relay.example&type=tcp#Relay%20%E2%80%A2%20IPv6")
for(const value of list) {
 const data=Buffer.from(value)
 const code=new QRMatrix(data)
 seen.add(code.size)
 console.log(data.toString('base64'),Buffer.from(code.cells).toString('base64'))
}
console.error("Matrices",list.length,"distinct dimensions",seen.size)
