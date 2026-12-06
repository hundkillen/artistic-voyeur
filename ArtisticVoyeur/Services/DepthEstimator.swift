import Accelerate
import CoreML
import CoreVideo
import Foundation
import Observation
import Vision

/// The optional on-device depth model (Depth Anything V2 Small, Apache 2.0, from Apple's Core ML models on
/// Hugging Face). Downloaded only when you ask, compiled once, stored in Application Support.
@MainActor
@Observable
final class DepthModelStore {
    static let shared = DepthModelStore()

    enum State: Equatable {
        case missing
        case downloading(Double)
        case compiling
        case ready
        case failed(String)
    }

    private(set) var state: State = .missing
    var isReady: Bool { state == .ready }
    /// Approximate download size, shown on the button.
    nonisolated static let sizeText = "49 MB"
    nonisolated static let attribution = "Depth Anything V2 Small (Lihe Yang et al.), Core ML version by Apple. Apache License 2.0."

    private nonisolated static let repo = "https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/main/DepthAnythingV2SmallF16.mlpackage/"
    private nonisolated static let files = ["Manifest.json", "Data/com.apple.CoreML/model.mlmodel", "Data/com.apple.CoreML/weights/weight.bin"]

    nonisolated static var folder: URL { AppFiles.directory.appending(path: "DepthModel", directoryHint: .isDirectory) }
    nonisolated static var compiledURL: URL { folder.appending(path: "DepthAnythingV2SmallF16.mlmodelc", directoryHint: .isDirectory) }

    private var task: Task<Void, Never>?

    private init() {
        if FileManager.default.fileExists(atPath: Self.compiledURL.path(percentEncoded: false)) { state = .ready }
    }

    func download() {
        guard task == nil, !isReady else { return }
        state = .downloading(0)
        task = Task { [weak self] in
            do {
                try await Self.fetchAndCompile { fraction in
                    Task { @MainActor in
                        if case .downloading = self?.state { self?.state = .downloading(fraction) }
                    }
                } compiling: {
                    Task { @MainActor in self?.state = .compiling }
                }
                self?.state = .ready
            } catch is CancellationError {
                self?.state = .missing
            } catch {
                self?.state = .failed(error.localizedDescription)
            }
            self?.task = nil
        }
    }

    func cancel() { task?.cancel() }

    func remove() {
        task?.cancel()
        try? FileManager.default.removeItem(at: Self.folder)
        DepthEstimator.unload()
        state = .missing
    }

    private nonisolated static func fetchAndCompile(progress: @escaping @Sendable (Double) -> Void,
                                                    compiling: @escaping @Sendable () -> Void) async throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appending(path: "DepthModel-\(UUID().uuidString)", directoryHint: .isDirectory)
        let package = staging.appending(path: "DepthAnythingV2SmallF16.mlpackage", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: staging) }

        // Weights are the big file: count them as ~99% of the progress.
        let shares = [0.005, 0.005, 0.99]
        var done = 0.0
        for (file, share) in zip(files, shares) {
            try Task.checkCancellation()
            guard let url = URL(string: repo + file) else { throw URLError(.badURL) }
            let base = done
            let watcher = ProgressWatcher { progress(base + $0 * share) }
            let (temp, response) = try await URLSession.shared.download(from: url, delegate: watcher)
            watcher.stop()
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let destination = package.appending(path: file)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: temp, to: destination)
            done += share
            progress(done)
        }
        try Task.checkCancellation()
        compiling()
        let compiled = try await MLModel.compileModel(at: package)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if fm.fileExists(atPath: compiledURL.path(percentEncoded: false)) { try fm.removeItem(at: compiledURL) }
        try fm.moveItem(at: compiled, to: compiledURL)
        // Make sure it loads before calling it ready.
        _ = try MLModel(contentsOf: compiledURL)
    }
}

/// Polls a download task's progress (the async download API has no progress callback of its own).
private final class ProgressWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let report: @Sendable (Double) -> Void
    private var timer: Timer?
    private let lock = NSLock()

    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let progress = task.progress
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [report] _ in
                report(progress.fractionCompleted)
            }
            self.lock.withLock { self.timer = timer }
        }
    }

    func stop() {
        DispatchQueue.main.async { [weak self] in
            self?.lock.withLock { self?.timer?.invalidate(); self?.timer = nil }
        }
    }
}

enum DepthEstimatorError: LocalizedError {
    case modelMissing, failed

    var errorDescription: String? {
        switch self {
        case .modelMissing: "The depth model isn't downloaded"
        case .failed: "Couldn't make a depth map from this image"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .modelMissing: "Download it in Settings → General → Depth Maps (\(DepthModelStore.sizeText))."
        case .failed: "Try another image."
        }
    }
}

/// Makes a depth map on-device: brighter = closer, at the image's own aspect ratio.
enum DepthEstimator {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var model: MLModel?

    static func unload() { lock.withLock { model = nil } }

    private static func loadedModel() throws -> MLModel {
        try lock.withLock {
            if let model { return model }
            let url = DepthModelStore.compiledURL
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { throw DepthEstimatorError.modelMissing }
            let config = MLModelConfiguration()
            config.computeUnits = .all
            let loaded = try MLModel(contentsOf: url, configuration: config)
            model = loaded
            return loaded
        }
    }

    /// Returns an 8-bit greyscale depth map with the long side at most `maxSide`.
    static func depthMap(for image: CGImage, maxSide: Int = 1024) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            let model = try loadedModel()
            guard let constraint = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint else {
                throw DepthEstimatorError.failed
            }
            // The model takes a fixed 518×392 frame; stretch to fill (what Apple's sample does), then stretch back.
            let input = try MLFeatureValue(cgImage: image, constraint: constraint,
                                           options: [.cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue])
            let provider = try MLDictionaryFeatureProvider(dictionary: ["image": input])
            let output = try await model.prediction(from: provider)
            guard let buffer = output.featureValue(for: "depth")?.imageBufferValue else { throw DepthEstimatorError.failed }
            guard let small = grayscale(from: buffer) else { throw DepthEstimatorError.failed }
            let scale = Double(maxSide) / Double(max(image.width, image.height))
            let w = max(Int(Double(image.width) * min(scale, 1)), 1), h = max(Int(Double(image.height) * min(scale, 1)), 1)
            return resized(small, width: w, height: h) ?? small
        }.value
    }

    /// Half-float depth → 8-bit greyscale, normalized so the nearest point is white.
    private static func grayscale(from buffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent16Half,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        var source = vImage_Buffer(data: base, height: vImagePixelCount(h), width: vImagePixelCount(w),
                                   rowBytes: CVPixelBufferGetBytesPerRow(buffer))
        var floats = [Float](repeating: 0, count: w * h)
        let ok = floats.withUnsafeMutableBytes { raw -> Bool in
            var dest = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
            return vImageConvert_Planar16FtoPlanarF(&source, &dest, 0) == kvImageNoError
        }
        guard ok, let lo = floats.min(), let hi = floats.max(), hi > lo else { return nil }
        // The model's output is relative inverse depth: larger = closer.
        let bytes = floats.map { UInt8(max(0, min(255, (($0 - lo) / (hi - lo)) * 255))) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? { ReferenceVision.pngData(image) }
}
