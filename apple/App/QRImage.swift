// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import CoreImage.CIFilterBuiltins
import Photos
import UniformTypeIdentifiers
import Vision

enum QRImage {
    private static func read(_ bitmap: CGImage) -> String? {
        // The system photo picker grants access only to the chosen image.
        // Use an on-device QR-only detector. A sheet with several codes is ambiguous.
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage:bitmap, options:[:])
        if (try? handler.perform([request])) != nil, let results = request.results, !results.isEmpty {
            guard results.count == 1 else { return nil }
            if let value = results.first?.payloadStringValue { return value }
        }
        let detector = CIDetector(ofType:CIDetectorTypeQRCode,context:CIContext(options:[.useSoftwareRenderer:true]),
                                  options:[CIDetectorAccuracy:CIDetectorAccuracyHigh])
        let found = (detector?.features(in:CIImage(cgImage:bitmap)) ?? []).compactMap { $0 as? CIQRCodeFeature }
        return found.count == 1 ? found[0].messageString : nil
    }
    static func decode(_ data: Data) -> String? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:2048,
                kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else { return nil }
        return read(image)
    }
    // Keep the detector's input bounded, including rotated high-resolution photos.
    static func decodeSelected(_ image: UIImage) -> String? {
        if image.imageOrientation == .up, let pixels = image.cgImage,
           max(pixels.width, pixels.height) <= 2048 {
            return read(pixels)
        }
        let size = image.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let factor = min(image.scale, 2048 / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * factor).rounded()),
                            height: max(1, (size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: target, format: format).image { context in
            let bounds = CGRect(origin: .zero, size: target)
            UIColor.white.setFill()
            context.fill(bounds)
            image.draw(in: bounds)
        }
        return scaled.cgImage.flatMap(read)
    }
    static func make(_ raw: String, localNode: Bool = false) -> UIImage? {
        let bytes = Data(raw.utf8)
        guard bytes.count <= 2900 else { return nil }
        if localNode {
            // Only the private nodeShare operation supplies this typed path.
            guard raw.hasPrefix("vless://"), raw.contains("@") else { return nil }
        } else if SubscriptionQR.parse(raw) != raw { return nil }
        let qr = CIFilter.qrCodeGenerator()
        qr.message = bytes
        qr.correctionLevel = bytes.count <= 1200 ? "H" : bytes.count <= 1600 ? "Q" : bytes.count <= 2200 ? "M" : "L"
        guard let output = qr.outputImage else { return nil }
        let color = CIFilter.falseColor()
        color.inputImage = output
        color.color0 = CIColor(red:20/255, green:33/255, blue:61/255)
        color.color1 = .white
        let ctx = CIContext(options:[.useSoftwareRenderer:true])
        guard let code = color.outputImage, let pixels = ctx.createCGImage(code, from:output.extent) else { return nil }
        let modules = output.extent.width
        let factor = floor(1280 / (modules + 8))
        let side = (modules + 8) * factor
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(x:0,y:0,width:side,height:side)
        let renderer = UIGraphicsImageRenderer(bounds:bounds,format:format)
        func render(_ logo: Bool) -> UIImage {
            renderer.image { context in
                UIColor.white.setFill()
                context.fill(bounds)
                context.cgContext.interpolationQuality = .none
                UIImage(cgImage:pixels).draw(in:bounds.insetBy(dx:4*factor, dy:4*factor))
                if logo { mark(in:context.cgContext, size:modules*factor*0.15, center:bounds.midX) }
            }
        }
        if modules <= 65 {
            let decorated = render(true)
            if let bitmap = decorated.cgImage, read(bitmap) == raw { return decorated }
        }
        let plain = render(false)
        guard let bitmap = plain.cgImage, read(bitmap) == raw else { return nil }
        return plain
    }
    private static func mark(in ctx: CGContext, size: CGFloat, center: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x:center-size/2, y:center-size/2)
        ctx.scaleBy(x:size/108, y:size/108)
        let box = CGRect(x:0, y:0, width:108, height:108)
        UIColor.white.setFill()
        UIBezierPath(roundedRect:box.insetBy(dx:-10, dy:-10),cornerRadius:35).fill()
        UIBezierPath(roundedRect:box,cornerRadius:28).addClip()
        let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[
            UIColor(red:56/255,green:71/255,blue:197/255,alpha:1).cgColor,
            UIColor(red:83/255,green:129/255,blue:245/255,alpha:1).cgColor] as CFArray, locations:[0,1])!
        ctx.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:108,y:108),options:[])
        func fill(_ points:[CGPoint],_ color:UIColor) {
            ctx.beginPath(); ctx.addLines(between:points); ctx.closePath()
            ctx.setFillColor(color.cgColor); ctx.fillPath()
        }
        fill([.init(x:22,y:31),.init(x:40,y:31),.init(x:52,y:55),.init(x:44,y:71)], .white)
        fill([.init(x:46,y:78),.init(x:69,y:31),.init(x:86,y:31),.init(x:63,y:78)], UIColor(red:0.48,green:1,blue:0.88,alpha:1))
    }
    static func save(_ image: UIImage) async throws {
        let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard permission == .authorized || permission == .limited else { throw Issue("qr_save_use") }
        guard let data = image.pngData() else { throw Issue("failed") }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = "VergeFlow.png"
            request.addResource(with: .photo, data: data, options: options)
        }
    }
}

struct QRActivity: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities:nil)
    }
    func updateUIViewController(_ view: UIActivityViewController, context: Context) {}
}


enum QRPhotoResult {
    case cancelled, unreadable
    case scanned(String?)
}

// Some photo providers hand back an empty file for a valid PNG. Ask the
// system picker for the selected image itself. No library enumeration is needed.
struct QRPhotoPicker: UIViewControllerRepresentable {
    let finish: (QRPhotoResult) -> Void

    @MainActor final class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var finish: ((QRPhotoResult) -> Void)?
        init(_ finish: @escaping (QRPhotoResult) -> Void) { self.finish = finish }

        func complete(_ result: QRPhotoResult) {
            let callback = finish
            finish = nil
            callback?(result)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            complete(.cancelled)
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let decode: () -> String?
            if let image = info[.originalImage] as? UIImage {
                decode = { QRImage.decodeSelected(image) }
            } else if let url = info[.imageURL] as? URL, url.isFileURL {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else {
                    complete(.unreadable)
                    return
                }
                decode = { QRImage.decode(data) }
            } else {
                complete(.unreadable)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let raw = autoreleasepool(invoking: decode)
                DispatchQueue.main.async { [weak self] in self?.complete(.scanned(raw)) }
            }
        }
    }

    func makeCoordinator() -> Delegate { Delegate(finish) }
    func makeUIViewController(context: Context) -> UIViewController {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            let delegate = context.coordinator
            DispatchQueue.main.async { delegate.complete(.unreadable) }
            return UIViewController()
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = [UTType.image.identifier]
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Delegate) {
        (controller as? UIImagePickerController)?.delegate = nil
        coordinator.finish = nil
    }
}
