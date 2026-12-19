import Foundation
import AVFoundation
import Accelerate
import Combine

/// Real-time 64-band FFT audio analyzer supporting both live macOS audio input (Mic / BlackHole loopback)
/// and a smooth ambient procedural pulse fallback so audio-reactive wallpapers always feel alive.
final class AudioAnalyzer: ObservableObject {
    static let shared = AudioAnalyzer()

    @Published private(set) var level: Float = 0.0
    @Published private(set) var bands: [Float] = Array(repeating: 0, count: 64)
    @Published private(set) var isRunningLive: Bool = false
    @Published private(set) var permissionDenied: Bool = false

    var mode: AudioInputMode = .simulated {
        didSet {
            if mode != oldValue {
                restart()
            }
        }
    }

    private var audioEngine: AVAudioEngine?
    private var simTimer: Timer?
    private var simPhase: Double = 0
    private var smoothedBands: [Float] = Array(repeating: 0, count: 64)
    private let lock = NSLock()
    private var isPaused: Bool = false

    // Callback fired on main thread at ~30fps for pushing audio frames to Scene & Web wallpapers
    var onAudioFrame: ((_ level: Float, _ bands: [Float]) -> Void)?

    private init() {}

    func start() {
        isPaused = false
        restart()
    }

    func pause() {
        isPaused = true
        stopAll()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        restart()
    }

    func restart() {
        stopAll()
        guard !isPaused else { return }

        switch mode {
        case .simulated:
            startSimulatedPulse()
        case .liveInput:
            requestAndStartLiveInput()
        }
    }

    private func stopAll() {
        simTimer?.invalidate()
        simTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        DispatchQueue.main.async {
            self.isRunningLive = false
        }
    }

    private func startSimulatedPulse() {
        simTimer?.invalidate()
        simTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tickSimulatedPulse()
        }
    }

    private func tickSimulatedPulse() {
        simPhase += 0.055
        var newBands = [Float](repeating: 0, count: 64)
        let beatSin: Double = max(0.0, sin(simPhase * 1.6))
        let beat: Float = Float(pow(beatSin, 4.0)) * 0.65
        let subSin: Double = max(0.0, sin(simPhase * 0.8 + 1.1))
        let subBeat: Float = Float(pow(subSin, 2.0)) * 0.35

        for i in 0..<64 {
            let norm: Float = Float(i) / 63.0
            let waveAngle: Double = simPhase * (2.1 + Double(i) * 0.14) + Double(i) * 0.35
            let wave: Float = Float(sin(waveAngle)) * 0.5 + 0.5
            let bassEnvelope: Float = exp(-norm * 3.2) * (0.28 + beat * 0.72)
            let midDiff: Float = norm - 0.38
            let midEnvelope: Float = exp(-(midDiff * midDiff) * 14.0) * (0.18 + wave * 0.45 + subBeat * 0.3)
            let highDiff: Float = norm - 0.78
            let highEnvelope: Float = exp(-(highDiff * highDiff) * 16.0) * (0.08 + wave * 0.25)
            let raw: Float = min(1.0, max(0.0, bassEnvelope + midEnvelope + highEnvelope))
            smoothedBands[i] = smoothedBands[i] * 0.72 + raw * 0.28
            newBands[i] = smoothedBands[i]
        }

        var bassSum: Float = 0
        for i in 0..<12 { bassSum += newBands[i] }
        let avgLevel: Float = min(1.0, (bassSum / 12.0) * 1.15)
        level = avgLevel
        bands = newBands
        onAudioFrame?(avgLevel, newBands)
    }

    private func requestAndStartLiveInput() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startLiveEngine()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if granted {
                        self.permissionDenied = false
                        self.startLiveEngine()
                    } else {
                        self.permissionDenied = true
                        self.startSimulatedPulse()
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.permissionDenied = true
                self.startSimulatedPulse()
            }
        }
    }

    private func startLiveEngine() {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            startSimulatedPulse()
            return
        }

        let fftSize = 1024
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            startSimulatedPulse()
            return
        }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        var lastDispatchTime = CFAbsoluteTimeGetCurrent()

        inputNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(fftSize), format: format) { [weak self] buffer, _ in
            guard let self = self, let channelData = buffer.floatChannelData?[0] else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastDispatchTime < 1.0 / 32.0 { return }
            lastDispatchTime = now

            let frameCount = min(Int(buffer.frameLength), fftSize)
            var samples = [Float](repeating: 0, count: fftSize)
            for i in 0..<frameCount {
                samples[i] = channelData[i] * window[i]
            }

            var realp = [Float](repeating: 0, count: fftSize / 2)
            var imagp = [Float](repeating: 0, count: fftSize / 2)
            var magnitudes = [Float](repeating: 0, count: fftSize / 2)

            realp.withUnsafeMutableBufferPointer { realBuf in
                imagp.withUnsafeMutableBufferPointer { imagBuf in
                    var splitComplex = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                    samples.withUnsafeBufferPointer { sampleBuf in
                        sampleBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complexPtr in
                            vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(fftSize / 2))
                        }
                    }
                    vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(fftSize / 2))
                }
            }

            var outBands = [Float](repeating: 0, count: 64)
            let half = fftSize / 2
            self.lock.lock()
            for b in 0..<64 {
                // Logarithmic bin mapping for musical bass/mid/treble balance
                let startF = pow(Float(b) / 64.0, 1.85) * Float(half - 1)
                let endF = pow(Float(b + 1) / 64.0, 1.85) * Float(half - 1)
                let lo = max(1, Int(startF))
                let hi = max(lo + 1, min(half, Int(endF) + 1))
                var sum: Float = 0
                for idx in lo..<hi {
                    sum += sqrt(magnitudes[idx])
                }
                let avg = sum / Float(max(1, hi - lo))
                let normalized = min(1.0, max(0.0, log10(1.0 + avg * 2.4) * 0.72))
                self.smoothedBands[b] = self.smoothedBands[b] * 0.62 + normalized * 0.38
                outBands[b] = self.smoothedBands[b]
            }
            let level = min(1.0, (outBands[0..<14].reduce(0, +) / 14.0) * 1.4)
            self.lock.unlock()

            DispatchQueue.main.async {
                self.level = level
                self.bands = outBands
                self.onAudioFrame?(level, outBands)
            }
        }

        do {
            try engine.start()
            self.audioEngine = engine
            DispatchQueue.main.async {
                self.isRunningLive = true
            }
        } catch {
            startSimulatedPulse()
        }
    }
}
