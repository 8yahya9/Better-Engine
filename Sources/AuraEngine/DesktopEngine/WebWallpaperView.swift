import Foundation
import AppKit
import WebKit

/// Renders Web Wallpapers (local HTML files/folders, inline built-in web wallpapers, or live online URLs).
/// Injects a Wallpaper Engine compatibility layer (`window.wallpaperRegisterAudioListener`,
/// `window.wallpaperPropertyListener`) plus synthetic mouse/pointer event forwarding.
final class WebWallpaperView: NSView, WallpaperRendererView, WKNavigationDelegate {
    private var webView: WKWebView!
    private var item: WallpaperItem
    private var wallpaperSettings: WallpaperSettings
    private var isReady = false
    private var isPaused = false
    private var isMuted = true

    init(frame: NSRect, item: WallpaperItem) {
        self.item = item
        self.wallpaperSettings = item.settings
        self.isMuted = item.settings.isMuted
        super.init(frame: frame)
        setupWebView()
        loadContent()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        // Inject Wallpaper Engine + AuraEngine compatibility shim at document start
        let shimJS = """
        (function() {
          window.__auraAudioListeners = [];
          window.__auraPaused = false;
          window.wallpaperRegisterAudioListener = function(cb) {
            if (typeof cb === 'function') window.__auraAudioListeners.push(cb);
          };
          window.__auraDispatchAudio = function(bands64) {
            // Wallpaper Engine passes 128 floats (64 left + 64 right)
            if (window.__auraAudioListeners.length === 0) return;
            var arr128 = bands64.concat(bands64);
            for (var i = 0; i < window.__auraAudioListeners.length; i++) {
              try { window.__auraAudioListeners[i](arr128); } catch(e) {}
            }
          };
          window.__auraDispatchMouse = function(nx, ny, isDown, isClick) {
            var x = nx * window.innerWidth;
            var y = ny * window.innerHeight;
            var target = document.elementFromPoint(x, y) || document.body || window;
            try {
              var moveEvt = new MouseEvent('mousemove', { clientX: x, clientY: y, bubbles: true, cancelable: true, buttons: isDown ? 1 : 0 });
              target.dispatchEvent(moveEvt);
              window.dispatchEvent(moveEvt);
              if (isClick) {
                var downEvt = new MouseEvent('mousedown', { clientX: x, clientY: y, bubbles: true, cancelable: true, buttons: 1 });
                target.dispatchEvent(downEvt);
                var clickEvt = new MouseEvent('click', { clientX: x, clientY: y, bubbles: true, cancelable: true });
                target.dispatchEvent(clickEvt);
              }
            } catch(e) {}
          };
          window.__auraApplyFilters = function(brightness, saturation, blur, opacity) {
            if (document.documentElement) {
              document.documentElement.style.filter = 'brightness(' + brightness + ') saturate(' + saturation + ') blur(' + blur + 'px)';
              document.documentElement.style.opacity = String(opacity);
            }
          };
          window.__auraSetMediaAudio = function(muted, volume) {
            document.querySelectorAll('video, audio').forEach(function(el) {
              el.muted = muted;
              el.volume = Math.max(0, Math.min(1, volume));
            });
          };
          window.__auraSetPaused = function(paused) {
            window.__auraPaused = paused;
            if (window.wallpaperPropertyListener && typeof window.wallpaperPropertyListener.setPaused === 'function') {
              try { window.wallpaperPropertyListener.setPaused(paused); } catch(e) {}
            }
            document.querySelectorAll('video, audio').forEach(function(el) {
              if (paused) el.pause(); else el.play().catch(function(){});
            });
          };
        })();
        """

        let userScript = WKUserScript(source: shimJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        cfg.userContentController.addUserScript(userScript)

        let wv = WKWebView(frame: bounds, configuration: cfg)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        addSubview(wv)
        self.webView = wv
    }

    private func loadContent() {
        if let html = item.inlineHTML, !html.isEmpty {
            webView.loadHTMLString(html, baseURL: nil)
        } else if let path = item.filePath, !path.isEmpty {
            let fileURL = URL(fileURLWithPath: path)
            var indexURL = fileURL
            var readAccessURL = fileURL.deletingLastPathComponent()

            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                readAccessURL = fileURL
                let candidate = fileURL.appendingPathComponent("index.html")
                if FileManager.default.fileExists(atPath: candidate.path) {
                    indexURL = candidate
                }
            }
            webView.loadFileURL(indexURL, allowingReadAccessTo: readAccessURL)
        } else if let urlStr = item.remoteURL, let url = URL(string: urlStr) {
            webView.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        applyVisualAndAudioState()
        dispatchSteamUserProperties()
    }

    private func dispatchSteamUserProperties() {
        guard let propsJSON = item.webPropertiesJSON, !propsJSON.isEmpty else { return }
        let js = """
        (function(){
          try {
            var props = \(propsJSON);
            if (window.wallpaperPropertyListener && typeof window.wallpaperPropertyListener.applyUserProperties === 'function') {
              window.wallpaperPropertyListener.applyUserProperties(props);
            }
          } catch(e) {}
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func applySettings(_ settings: WallpaperSettings) {
        self.wallpaperSettings = settings
        self.isMuted = settings.isMuted
        if isReady {
            applyVisualAndAudioState()
        }
    }

    func setPaused(_ paused: Bool) {
        self.isPaused = paused
        guard isReady else { return }
        webView.evaluateJavaScript("window.__auraSetPaused && window.__auraSetPaused(\(paused ? "true" : "false"));", completionHandler: nil)
    }

    func setMuted(_ muted: Bool) {
        self.isMuted = muted
        guard isReady else { return }
        let effectiveMuted = muted || wallpaperSettings.isMuted
        let vol = effectiveMuted ? 0.0 : wallpaperSettings.volume
        webView.evaluateJavaScript("window.__auraSetMediaAudio && window.__auraSetMediaAudio(\(effectiveMuted ? "true" : "false"), \(vol));", completionHandler: nil)
    }

    func sendMouse(normX: Double, normY: Double, isDown: Bool, isClick: Bool) {
        guard isReady, !isPaused, wallpaperSettings.mouseInteractive else { return }
        let js = String(format: "window.__auraDispatchMouse && window.__auraDispatchMouse(%.4f,%.4f,%@,%@);",
                        normX, normY, isDown ? "true" : "false", isClick ? "true" : "false")
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func sendAudio(level: Float, bands: [Float]) {
        guard isReady, !isPaused, wallpaperSettings.audioReactive else { return }
        let bandStr = bands.map { String(format: "%.3f", $0) }.joined(separator: ",")
        let js = "window.__auraDispatchAudio && window.__auraDispatchAudio([\(bandStr)]);"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func teardown() {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
    }

    private func applyVisualAndAudioState() {
        let js = String(format: "window.__auraApplyFilters && window.__auraApplyFilters(%.3f,%.3f,%.2f,%.3f);",
                        wallpaperSettings.brightness, wallpaperSettings.saturation,
                        wallpaperSettings.blurRadius, wallpaperSettings.opacity)
        webView.evaluateJavaScript(js, completionHandler: nil)

        let effectiveMuted = isMuted || wallpaperSettings.isMuted
        let vol = effectiveMuted ? 0.0 : wallpaperSettings.volume
        webView.evaluateJavaScript("window.__auraSetMediaAudio && window.__auraSetMediaAudio(\(effectiveMuted ? "true" : "false"), \(vol));", completionHandler: nil)
        webView.evaluateJavaScript("window.__auraSetPaused && window.__auraSetPaused(\(isPaused ? "true" : "false"));", completionHandler: nil)
    }
}
