import UIKit
import AVFoundation
import CoreImage
import MetalKit
import VideoToolbox

final class IvideonVideoToolboxDecoder {
    private var session: VTDecompressionSession?
    private let onFrame: (CVPixelBuffer, CMTime) -> Void

    init(formatDescription: CMVideoFormatDescription,
         onFrame: @escaping (CVPixelBuffer, CMTime) -> Void) throws {
        self.onFrame = onFrame
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { refCon, _, status, _, imageBuffer, presentationTimeStamp, _ in
                guard status == noErr, let refCon = refCon, let imageBuffer = imageBuffer else { return }
                let decoder = Unmanaged<IvideonVideoToolboxDecoder>.fromOpaque(refCon).takeUnretainedValue()
                decoder.onFrame(imageBuffer, presentationTimeStamp)
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: 1920,
            kCVPixelBufferHeightKey as String: 1080,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDescription,
            decoderSpecification: nil,
            imageBufferAttributes: attributes as CFDictionary,
            outputCallback: &callback,
            decompressionSessionOut: &session
        )
        guard status == noErr, session != nil else {
            throw NSError(domain: "IvideonVideoToolbox", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось создать VideoToolbox decoder: \(status)"])
        }
    }

    func decode(_ sampleBuffer: CMSampleBuffer) {
        guard let session = session else { return }
        var flags = VTDecodeInfoFlags()
        let status = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [. _EnableAsynchronousDecompression],
            frameRefcon: nil,
            infoFlagsOut: &flags
        )
        if status != noErr {
            print("Ivideon VideoToolbox decode error: \(status)")
        }
    }

    func finish() {
        guard let session = session else { return }
        VTDecompressionSessionFinishDelayedFrames(session)
        VTDecompressionSessionWaitForAsynchronousFrames(session)
    }

    deinit {
        if let session = session {
            VTDecompressionSessionInvalidate(session)
        }
    }
}

final class IvideonMetalRenderer: UIView {
    private let metalView: MTKView
    private let commandQueue: MTLCommandQueue
    private let ciContext: CIContext
    private let lock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    private var mainUpdateScheduled = false
    private let latestOnly: Bool

    init(frame: CGRect, latestOnly: Bool) throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw NSError(domain: "IvideonMetalRenderer", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Metal не поддерживается этим устройством"])
        }
        self.latestOnly = latestOnly
        self.commandQueue = queue
        self.ciContext = CIContext(mtlDevice: device)
        self.metalView = MTKView(frame: frame, device: device)
        super.init(frame: frame)
        metalView.framebufferOnly = false
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = false
        metalView.autoResizeDrawable = true
        metalView.backgroundColor = .black
        metalView.clearColor = MTLClearColorMake(0, 0, 0, 1)
        addSubview(metalView)
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        metalView.frame = bounds
    }

    func display(_ pixelBuffer: CVPixelBuffer) {
        if latestOnly {
            lock.lock()
            latestPixelBuffer = pixelBuffer
            let shouldSchedule = !mainUpdateScheduled
            if shouldSchedule { mainUpdateScheduled = true }
            lock.unlock()
            if shouldSchedule {
                DispatchQueue.main.async { [weak self] in self?.drawLatestFrame() }
            }
        } else {
            DispatchQueue.main.async { [weak self] in self?.draw(pixelBuffer) }
        }
    }

    private func drawLatestFrame() {
        lock.lock()
        let pixelBuffer = latestPixelBuffer
        latestPixelBuffer = nil
        mainUpdateScheduled = false
        lock.unlock()
        if let pixelBuffer = pixelBuffer { draw(pixelBuffer) }
    }

    private func draw(_ pixelBuffer: CVPixelBuffer) {
        guard let drawable = metalView.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let target = CGRect(x: 0, y: 0,
                            width: drawable.texture.width,
                            height: drawable.texture.height)
        let source = image.extent
        guard source.width > 0, source.height > 0 else { return }
        let scale = min(target.width / source.width, target.height / source.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let centered = scaled.transformed(by: CGAffineTransform(
            translationX: (target.width - scaled.extent.width) / 2 - scaled.extent.minX,
            y: (target.height - scaled.extent.height) / 2 - scaled.extent.minY
        ))
        ciContext.render(centered, to: drawable.texture, commandBuffer: commandBuffer,
                         bounds: target, colorSpace: CGColorSpaceCreateDeviceRGB())
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
