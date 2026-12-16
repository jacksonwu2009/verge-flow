// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation

// The preview owns one session. Starting, stopping, changing the torch and
// delivering metadata all run on the same queue, never on the rendering thread.
struct QRScanner: UIViewRepresentable {
    var torch: Bool
    let available: (Bool) -> Void
    let failed: () -> Void
    let found: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var cameraLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
        func attach(_ device: AVCaptureDevice) {
            let coordinator = AVCaptureDevice.RotationCoordinator(device:device, previewLayer:cameraLayer)
            rotation = coordinator
            observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,options:[.initial,.new]) { [weak self] coordinator,_ in
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async {
                    guard let connection = self?.cameraLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                    connection.videoRotationAngle = angle
                }
            }
        }
    }
    final class Session: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let capture = AVCaptureSession()
        private let queue = DispatchQueue(label:"app.vergeflow.mobile.qr.camera", qos:.userInitiated)
        private let callbacks: QRScanner
        private var device: AVCaptureDevice?
        private var delivered = false
        // This flag is read and written on main. A delayed frame cannot
        // overwrite a selection from Photos after the preview is dismantled.
        private var attached = true
        private var failureToken: NSObjectProtocol?
        init(_ callbacks: QRScanner) { self.callbacks = callbacks }
        private func fail() {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.attached else { return }
                self.callbacks.failed()
            }
        }
        func start(_ preview: Preview) {
            failureToken = NotificationCenter.default.addObserver(forName:.AVCaptureSessionRuntimeError,
                object:capture,queue:.main) { [weak self] _ in self?.fail() }
            queue.async { [self,weak preview] in
                guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for:.video, position:.back)
                        ?? AVCaptureDevice.default(for:.video),
                      let input = try? AVCaptureDeviceInput(device:camera) else { fail(); return }
                let output = AVCaptureMetadataOutput()
                capture.beginConfiguration()
                if capture.canSetSessionPreset(.high) { capture.sessionPreset = .high }
                guard capture.canAddInput(input) else { capture.commitConfiguration(); fail(); return }
                capture.addInput(input)
                guard capture.canAddOutput(output) else { capture.commitConfiguration(); fail(); return }
                capture.addOutput(output)
                guard output.availableMetadataObjectTypes.contains(.qr) else { capture.commitConfiguration(); fail(); return }
                output.setMetadataObjectsDelegate(self, queue:queue)
                output.metadataObjectTypes = [.qr]
                capture.commitConfiguration()
                device = camera
                capture.startRunning()
                DispatchQueue.main.async { [weak self,weak preview] in
                    guard let self, self.attached else { return }
                    preview?.attach(camera)
                    self.callbacks.available(camera.hasTorch)
                }
            }
        }
        private func switchLight(_ enabled: Bool) {
            guard let device, device.hasTorch, device.isTorchModeSupported(enabled ? .on : .off),
                  (device.torchMode == .on) != enabled else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.torchMode = enabled ? .on : .off
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.attached else { return }
                    self.callbacks.available(false)
                }
            }
        }
        func light(_ enabled: Bool) {
            queue.async { [self] in if !delivered { switchLight(enabled) } }
        }
        func stop() {
            attached = false
            if let failureToken { NotificationCenter.default.removeObserver(failureToken) }
            queue.async { [self] in
                delivered = true
                switchLight(false)
                if capture.isRunning { capture.stopRunning() }
            }
        }
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard !delivered else { return }
            let codes = objects.compactMap { $0 as? AVMetadataMachineReadableCodeObject }
                .filter { $0.type == .qr && abs($0.bounds.midX-0.5) < 0.32 && abs($0.bounds.midY-0.5) < 0.4 }
            guard codes.count == 1, let raw = codes[0].stringValue else { return }
            delivered = true
            switchLight(false)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.attached else { return }
                self.callbacks.found(raw)
            }
        }
    }
    func makeCoordinator() -> Session { Session(self) }
    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.cameraLayer.session = context.coordinator.capture
        view.cameraLayer.videoGravity = .resizeAspectFill
        context.coordinator.start(view)
        return view
    }
    func updateUIView(_ view: Preview, context: Context) { context.coordinator.light(torch) }
    static func dismantleUIView(_ view: Preview, coordinator: Session) {
        coordinator.stop()
        view.observation = nil
        view.rotation = nil
    }
}
