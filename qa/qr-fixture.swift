// SPDX-License-Identifier: GPL-3.0-only
// Local emulator-only fixtures. No personal subscriptions or online QR services.
import Foundation
import CoreImage

let ctx = CIContext(options: [.useSoftwareRenderer: true])
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func fixture(_ path: String, _ raw: String, camera: Bool = false) throws {
    let generator = CIFilter(name: "CIQRCodeGenerator", parameters: [
        "inputMessage": Data(raw.utf8), "inputCorrectionLevel": "H"
    ])!
    let qr = generator.outputImage!
    let canvas = CGRect(x: 0, y: 0, width: camera ? 1600 : 1024, height: camera ? 1200 : 1024)
    let scale = floor(canvas.height * (camera ? 0.36 : 0.80) / qr.extent.width)
    let img = qr.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    // Compensate for the virtual back camera crop of the Android 16 test AVD.
    let x = (canvas.width - img.extent.width) / 2 - (camera ? 350 : 0)
    let y = (canvas.height - img.extent.height) / 2
    let placed = img.transformed(by: CGAffineTransform(translationX: x, y: y))
    let out = placed.composited(over: CIImage(color: .white)).cropped(to: canvas)
    try ctx.writePNGRepresentation(of: out, to: folder.appendingPathComponent(path),
                                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
}
try fixture("camera.png", "http://10.0.2.2:18080/sub-camera?token=demo+q%2Fa%3D&check=42", camera: true)
try fixture("album.png", "http://10.0.2.2:18080/sub-album?token=demo+q%2Fa%3D&check=43")
try fixture("invalid.png", "file:///invalid-qr-fixture")
try fixture("ios.png", "http://127.0.0.1:18080/sub-ios?token=demo+q%2Fa%3D&check=44")
try fixture("harmony.png", "http://127.0.0.1:18080/sub-ark?token=demo+q%2Fa%3D&check=45")
// Synthetic export matching nodeSample in native/node_share_test.go.
let nodeFixture = "vless://00000000-0000-4000-8000-000000000001@192.0.2.18:443?encryption=none&flow=xtls-rprx-vision&fp=chrome&pbk=hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo&security=reality&sid=00001234&sni=edge.example&type=tcp#%E6%B5%8B%E8%AF%95%E4%B8%AD%E7%BB%A7%20%2B%20%2F%20%231"
try fixture("node.png", nodeFixture)
try fixture("node-camera.png", nodeFixture, camera: true)
