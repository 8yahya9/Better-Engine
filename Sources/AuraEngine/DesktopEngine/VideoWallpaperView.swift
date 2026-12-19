import Foundation
import AppKit
import AVFoundation
import WebKit
import CoreImage

/// Renders Video wallpapers with hardware-accelerated decoding:
/// - MP4 / MOV / M4V: Native `AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer` for seamless zero-gap looping,
///   with automatic KVO fallback to WebKit `<video>` if AVFoundation cannot decode the container/codec (e.g., VP9/AV1 in MP4).
/// - WebM / Animated GIF / WebP: Hardware-accelerated `WKWebView` loaded via `loadFileURL` (proper WebKit sandbox read access)
///   with full escaping for filenames containing apostrophes, spaces, `#`, `?`, or Unicode.
final class VideoWallpaperView: NSView, WallpaperRendererView, WKNavigationDelegate {
    private let videoURL: URL
    private var wallpaperSettings: WallpaperSettings
    private var isPaused = false
    private var globalMuted = false

    // Native AVFoundation pipeline
    private var queuePlayer: AVQueuePlayer?
    private var playerLooper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var itemStatusObservation: NSKeyValueObservation?
    private var currentItemObservation: NSKeyValueObservation?
    private var looperStatusObservation: NSKeyValueObservation?

    // WebKit fallback for WebM / GIF / WebP / non-AVFoundation MP4 codecs
    private var webView: WKWebView?
    private var wrapperHTMLURL: URL?
    private var isWebFallback: Bool = false
    private var isWebReady: Bool = false

    init(frame: NSRect, filePath: String, settings: WallpaperSettings) {
        self.videoURL = URL(fileURLWithPath: filePath)
        self.wallpaperSettings = settings
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            showMissingFileNotice()
            return
        }

        let ext = videoURL.pathExtension.lowercased()
        if ext == "webm" || ext == "gif" || ext == "webp" {
            isWebFallback = true
            setupWebFallback(ext: ext)
        } else {
            setupNativeAVPlayer()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }

    private func showMissingFileNotice() {
        let lbl = NSTextField(labelWithString: "Video file not found:\n\(videoURL.lastPathComponent)")
        lbl.textColor = NSColor.white.withAlphaComponent(0.75)
        lbl.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        lbl.alignment = .center
        lbl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.centerXAnchor.constraint(equalTo: centerXAnchor),
            lbl.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    private func setupNativeAVPlayer() {
        let asset = AVURLAsset(url: videoURL)
        let item = AVPlayerItem(asset: asset)
        let player = AVQueuePlayer()
        player.automaticallyWaitsToMinimizeStalling = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        let looper = AVPlayerLooper(player: player, templateItem: item)

        let pLayer = AVPlayerLayer(player: player)
        pLayer.frame = bounds
        pLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        pLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(pLayer)

        self.queuePlayer = player
        self.playerLooper = looper
        self.playerLayer = pLayer

        // Monitor for codec/decode failure (e.g. VP9/AV1 MP4) and seamlessly fall back to WebKit
        looperStatusObservation = looper.observe(\.status, options: [.new]) { [weak self] lp, _ in
            if lp.status == .failed {
                DispatchQueue.main.async { self?.switchToWebFallback() }
            }
        }
        currentItemObservation = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] pl, _ in
            guard let self = self, let cur = pl.currentItem else { return }
            self.itemStatusObservation = cur.observe(\.status, options: [.initial, .new]) { [weak self] it, _ in
                if it.status == .failed {
                    DispatchQueue.main.async { self?.switchToWebFallback() }
                }
            }
        }

        applySettings(wallpaperSettings)
        if !isPaused {
            player.playImmediately(atRate: Float(wallpaperSettings.playbackRate))
        }
    }

    private func switchToWebFallback() {
        guard !isWebFallback else { return }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        currentItemObservation?.invalidate()
        currentItemObservation = nil
        looperStatusObservation?.invalidate()
        looperStatusObservation = nil
        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        playerLooper?.disableLooping()
        playerLooper = nil
        queuePlayer = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil

        isWebFallback = true
        setupWebFallback(ext: videoURL.pathExtension.lowercased())
    }

    private func setupWebFallback(ext: String) {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let wv = WKWebView(frame: bounds, configuration: cfg)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        addSubview(wv)
        self.webView = wv

        let mediaDir = videoURL.deletingLastPathComponent()
        // Properly encode the filename as a relative URL path component (escapes ', ", #, ?, %, spaces, etc.)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "'\"#?%&+")
        let encodedFilename = videoURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: allowed) ?? videoURL.lastPathComponent
        let srcJSONData = try? JSONSerialization.data(withJSONObject: [encodedFilename])
        let srcArrayJS = srcJSONData.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\(encodedFilename)\"]"

        let isImage = (ext == "gif" || ext == "webp")
        let mediaElement = isImage
            ? "<img id=\"media\" alt=\"\" />"
            : "<video id=\"media\" autoplay loop playsinline muted preload=\"auto\"></video>"

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8" />
        <style>
          html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #000; }
          #media { width: 100vw; height: 100vh; object-fit: cover; display: block; }
        </style>
        </head>
        <body>
        \(mediaElement)
        <script>
          (function() {
            var m = document.getElementById('media');
            var src = (\(srcArrayJS))[0];
            m.src = src;
            if (m.tagName === 'VIDEO') {
              m.play().catch(function(){});
            }
            window.applyVideoState = function(fit, rate, muted, vol, br, sat, blur, op, paused) {
              if (!m) return;
              m.style.objectFit = fit;
              m.style.filter = 'brightness(' + br + ') saturate(' + sat + ') blur(' + blur + 'px)';
              m.style.opacity = String(op);
              if (m.tagName === 'VIDEO') {
                m.playbackRate = rate;
                m.muted = muted;
                m.volume = Math.max(0, Math.min(1, vol));
                if (paused) { m.pause(); } else { m.play().catch(function(){}); }
              }
            };
          })();
        </script>
        </body>
        </html>
        """

        // Write wrapper HTML into the media directory and load via loadFileURL so WebKit grants
        // full sandbox read access to the local video/GIF file!
        let wrapperURL = mediaDir.appendingPathComponent(".aura_player_\(UUID().uuidString).html")
        do {
            try html.write(to: wrapperURL, atomically: true, encoding: .utf8)
            self.wrapperHTMLURL = wrapperURL
            wv.loadFileURL(wrapperURL, allowingReadAccessTo: mediaDir)
        } catch {
            // Fallback to temporary directory if mediaDir is read-only
            let tmpWrapper = FileManager.default.temporaryDirectory.appendingPathComponent(".aura_player_\(UUID().uuidString).html")
            let absSrc = videoURL.absoluteString
            let absHTML = html.replacingOccurrences(of: "(\(srcArrayJS))[0]", with: "\"\(absSrc)\"")
            if (try? absHTML.write(to: tmpWrapper, atomically: true, encoding: .utf8)) != nil {
                self.wrapperHTMLURL = tmpWrapper
                wv.loadFileURL(tmpWrapper, allowingReadAccessTo: URL(fileURLWithPath: "/"))
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isWebReady = true
        applySettings(wallpaperSettings)
    }

    func applySettings(_ settings: WallpaperSettings) {
        self.wallpaperSettings = settings

        if isWebFallback {
            guard isWebReady, let wv = webView else { return }
            let fit: String
            switch settings.scaling {
            case .fill: fit = "cover"
            case .fit: fit = "contain"
            case .stretch: fit = "fill"
            }
            let muted = globalMuted || settings.isMuted
            let js = String(format: "window.applyVideoState && window.applyVideoState('%@',%.2f,%@,%.2f,%.2f,%.2f,%.2f,%.2f,%@);",
                            fit, settings.playbackRate, muted ? "true" : "false", settings.volume,
                            settings.brightness, settings.saturation, settings.blurRadius, settings.opacity,
                            isPaused ? "true" : "false")
            wv.evaluateJavaScript(js, completionHandler: nil)
            return
        }

        // Native AVPlayerLayer settings
        guard let player = queuePlayer, let pLayer = playerLayer else { return }
        switch settings.scaling {
        case .fill: pLayer.videoGravity = .resizeAspectFill
        case .fit: pLayer.videoGravity = .resizeAspect
        case .stretch: pLayer.videoGravity = .resize
        }

        let muted = globalMuted || settings.isMuted
        player.isMuted = muted
        player.volume = muted ? 0.0 : Float(settings.volume)
        pLayer.opacity = Float(settings.opacity)

        // Apply CoreImage color / blur filters directly on layer when adjusted
        var filters: [CIFilter] = []
        if abs(settings.brightness - 1.0) > 0.01 || abs(settings.saturation - 1.0) > 0.01 {
            if let colorFilter = CIFilter(name: "CIColorControls") {
                colorFilter.setValue(settings.brightness - 1.0, forKey: kCIInputBrightnessKey)
                colorFilter.setValue(settings.saturation, forKey: kCIInputSaturationKey)
                filters.append(colorFilter)
            }
        }
        if settings.blurRadius > 0.2 {
            if let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(settings.blurRadius, forKey: kCIInputRadiusKey)
                filters.append(blur)
            }
        }
        pLayer.filters = filters.isEmpty ? nil : filters

        if !isPaused {
            player.rate = Float(settings.playbackRate)
        }
    }

    func setPaused(_ paused: Bool) {
        self.isPaused = paused
        if isWebFallback {
            applySettings(wallpaperSettings)
            return
        }
        guard let player = queuePlayer else { return }
        if paused {
            player.pause()
        } else {
            player.playImmediately(atRate: Float(wallpaperSettings.playbackRate))
        }
    }

    func setMuted(_ muted: Bool) {
        self.globalMuted = muted
        applySettings(wallpaperSettings)
    }

    func sendMouse(normX: Double, normY: Double, isDown: Bool, isClick: Bool) {}
    func sendAudio(level: Float, bands: [Float]) {}

    func teardown() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        currentItemObservation?.invalidate()
        currentItemObservation = nil
        looperStatusObservation?.invalidate()
        looperStatusObservation = nil

        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        playerLooper?.disableLooping()
        playerLooper = nil
        queuePlayer = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil

        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
            webView = nil
        }

        if let tmp = wrapperHTMLURL {
            try? FileManager.default.removeItem(at: tmp)
            wrapperHTMLURL = nil
        }
    }
}
