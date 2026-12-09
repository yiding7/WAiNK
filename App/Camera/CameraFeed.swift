import AVFoundation
import CoreImage
import QuartzCore
import SwiftUI

enum CameraProblem: Error { case unavailable, noFrame }

struct LockedFrame {
    let visible: CGImage
    let target: CGImage
}

// Configuration, frame buffers and all session mutations are confined to queue.
final class CameraFeed: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.waink.camera", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var configured = false
    private var latest: CVPixelBuffer?
    private var received: CFTimeInterval = 0

    func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if !self.configured { try self.configure() }
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning else { throw CameraProblem.unavailable }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func configure() throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraProblem.unavailable
        }
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        // Core Image consumes the native bi-planar camera format.
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.automaticallyConfiguresApplicationAudioSession = false
        session.sessionPreset = .hd1920x1080
        guard session.canAddInput(input) else { throw CameraProblem.unavailable }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw CameraProblem.unavailable
        }
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .off }
        }
        configured = true
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.latest = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard session.isRunning else { return }
        latest = CMSampleBufferGetImageBuffer(sampleBuffer)
        received = CACurrentMediaTime()
    }

    func snapshot(_ geometry: ViewfinderGeometry) async throws -> LockedFrame {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard geometry.size.width > 0, geometry.size.height > 0, let buffer = self.latest,
                      CACurrentMediaTime() - self.received < 0.5 else {
                    continuation.resume(throwing: CameraProblem.noFrame)
                    return
                }
                let input = CIImage(cvPixelBuffer: buffer)
                let rects = geometry.imageRects(in: input.extent.size)
                guard let full = self.context.createCGImage(input, from: input.extent),
                      let visible = full.cropping(to: rects.visible), let target = full.cropping(to: rects.target) else {
                    continuation.resume(throwing: CameraProblem.noFrame)
                    return
                }
                continuation.resume(returning: LockedFrame(visible: visible, target: target))
            }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    let session: AVCaptureSession
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = session
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        if let connection = view.preview.connection, connection.isVideoRotationAngleSupported(90),
           connection.videoRotationAngle != 90 { connection.videoRotationAngle = 90 }
    }
}
