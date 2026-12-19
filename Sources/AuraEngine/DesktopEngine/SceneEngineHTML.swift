import Foundation

/// Full GPU-accelerated 2D & 3D Scene Engine runtime rendered via WebGL2 / Canvas2D.
/// Supports layered images, parallax, water ripples, 5 distinct 3D WebGL/3D-projected modes,
/// 7 physics-driven particle systems, volumetric lighting + cursor glow, 64-band audio visualizers,
/// optional clock widget, and user-authored custom JavaScript frame scripts.
enum SceneEngineHTML {
    static let runtimeHTML: String = #"""
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  html, body {
    width: 100%; height: 100%; overflow: hidden;
    background: #070a14;
    user-select: none; -webkit-user-select: none;
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif;
  }
  #stage {
    position: fixed; inset: 0; width: 100vw; height: 100vh; overflow: hidden;
    will-change: filter, opacity;
  }
  #bg-gradient {
    position: absolute; inset: -4%; width: 108%; height: 108%;
    transition: background 0.35s ease;
  }
  #bg-image-wrap {
    position: absolute; inset: -3%; width: 106%; height: 106%;
    background-size: cover; background-position: center;
    image-rendering: -webkit-optimize-contrast;
    opacity: 0; transition: opacity 0.4s ease;
    will-change: transform;
  }
  #scene-layers {
    position: absolute;
    left: 50%; top: 50%;
    transform: translate(-50%, -50%);
    pointer-events: none;
    overflow: hidden;
    display: none;
  }
  .scene-layer {
    position: absolute;
    background-size: 100% 100%;
    background-position: center;
    background-repeat: no-repeat;
    transform-origin: center center;
    will-change: transform, background-position;
  }
  .scene-layer.scrolling {
    background-repeat: repeat;
  }
  .scene-layer.pixelated {
    image-rendering: pixelated;
    image-rendering: crisp-edges;
  }
  canvas {
    position: absolute; inset: 0; width: 100%; height: 100%;
    pointer-events: none;
  }
  #vignette {
    position: absolute; inset: 0; pointer-events: none;
  }
  #clock-widget {
    position: absolute; left: 50%; top: 50%; transform: translate(-50%, -50%);
    text-align: center; color: rgba(255,255,255,0.92);
    text-shadow: 0 8px 34px rgba(0,0,0,0.55);
    pointer-events: none; display: none;
  }
  #clock-time {
    font-size: clamp(44px, 7.5vw, 128px);
    font-weight: 700; letter-spacing: -0.03em; line-height: 1.0;
  }
  #clock-date {
    margin-top: 10px;
    font-size: clamp(14px, 1.8vw, 26px);
    font-weight: 400; letter-spacing: 0.14em; text-transform: uppercase;
    opacity: 0.78;
  }
</style>
</head>
<body>
<div id="stage">
  <div id="bg-gradient"></div>
  <div id="bg-image-wrap"></div>
  <div id="scene-layers"></div>
  <canvas id="gl-canvas"></canvas>
  <canvas id="fx-canvas"></canvas>
  <div id="vignette"></div>
  <div id="clock-widget">
    <div id="clock-time">00:00</div>
    <div id="clock-date">FRIDAY, DECEMBER 18</div>
  </div>
</div>

<script>
(() => {
  const stage = document.getElementById('stage');
  const bgGrad = document.getElementById('bg-gradient');
  const bgImg = document.getElementById('bg-image-wrap');
  const sceneLayersEl = document.getElementById('scene-layers');
  const glCanvas = document.getElementById('gl-canvas');
  const fxCanvas = document.getElementById('fx-canvas');
  const vignetteEl = document.getElementById('vignette');
  const clockEl = document.getElementById('clock-widget');
  const clockTimeEl = document.getElementById('clock-time');
  const clockDateEl = document.getElementById('clock-date');

  const fxCtx = fxCanvas.getContext('2d');
  let gl = glCanvas.getContext('webgl', { alpha: true, antialias: true, premultipliedAlpha: true });

  let W = window.innerWidth, H = window.innerHeight, DPR = Math.min(window.devicePixelRatio || 1, 3);
  let paused = false;
  let fpsLimit = 60;
  let lastFrameMs = 0;
  let time = 0;

  const mouse = { x: 0.5, y: 0.5, tx: 0.5, ty: 0.5, down: false };
  let audioLevel = 0;
  let audioBands = new Array(64).fill(0);

  let config = {
    backgroundImageDataURL: null,
    layers: null,
    sceneAspectWidth: null,
    sceneAspectHeight: null,
    clearColor: null,
    gradientColorA: '#090d1f',
    gradientColorB: '#1a1142',
    gradientColorC: '#0b2a3c',
    gradientAngle: 135,
    imageParallax: 24,
    imageBreathing: 0.03,
    waterRipples: false,
    mode3D: 'aurora',
    primaryColor: '#7c5cff',
    secondaryColor: '#00e5ff',
    accentColor: '#ff4fd8',
    speed3D: 1.0,
    cameraParallax: 0.65,
    particlePreset: 'bokeh',
    particleCount: 90,
    particleSpeed: 1.0,
    particleSize: 1.0,
    particleColor: '#a8e6ff',
    particleMouseForce: 0.7,
    lightingEnabled: true,
    lightOrbCount: 3,
    lightIntensity: 0.65,
    cursorGlowEnabled: true,
    cursorGlowColor: '#5ce1e6',
    cursorGlowRadius: 260,
    vignetteStrength: 0.45,
    audioReactive: true,
    audioSensitivity: 1.2,
    visualizerStyle: 'ambientGlow',
    showClockWidget: false,
    customScriptEnabled: false,
    customScript: '',
    brightness: 1.0,
    saturation: 1.0,
    blurRadius: 0.0,
    opacity: 1.0,
    mouseInteractive: true
  };

  let customFn = null;
  let ripples = [];
  let particles = [];
  let lastParticlePreset = '';
  let stars3D = [];
  let crystals = [];
  let layerNodes = [];
  let layersSignature = '';
  let steamParticleSystems = [];
  let steamParticlesSignature = '';
  let sceneBoxW = 1920, sceneBoxH = 1080;

  // =========================================================================
  // Unified Single-Canvas WebGL Scene Compositor (60 FPS, Zero Readbacks!)
  // Renders all Steam Scene layers + masked effects directly in one WebGL pass
  // with zero per-frame canvas resizes, zero drawImage GPU->CPU syncs, and
  // fixed reusable FBOs for multi-effect layers.
  // =========================================================================
  const SteamFXGL = (() => {
    const canvas = document.createElement('canvas');
    canvas.className = 'scene-layer';
    canvas.style.left = '0';
    canvas.style.top = '0';
    canvas.style.width = '100%';
    canvas.style.height = '100%';
    canvas.width = 1280;
    canvas.height = 720;
    const g = canvas.getContext('webgl', {
      alpha: false,
      premultipliedAlpha: true,
      antialias: false,
      depth: false,
      stencil: false,
      preserveDrawingBuffer: false,
      powerPreference: 'high-performance'
    });
    if (!g) return null;

    const vsSrc = `
      attribute vec2 aPos;
      varying vec2 vUv;
      uniform float uUseTransform;
      uniform vec2 uCenterPx;
      uniform vec2 uHalfSizePx;
      uniform float uRot;
      uniform vec2 uSceneSize;
      void main() {
        vUv = aPos * 0.5 + 0.5;
        if (uUseTransform < 0.5) {
          gl_Position = vec4(aPos, 0.0, 1.0);
        } else {
          vec2 local = vec2(aPos.x * uHalfSizePx.x, -aPos.y * uHalfSizePx.y);
          float c = cos(uRot), s = sin(uRot);
          vec2 rot = vec2(local.x * c - local.y * s, local.x * s + local.y * c);
          vec2 world = uCenterPx + rot;
          vec2 clip = vec2((world.x / uSceneSize.x) * 2.0 - 1.0, 1.0 - (world.y / uSceneSize.y) * 2.0);
          gl_Position = vec4(clip, 0.0, 1.0);
        }
      }
    `;

    const fsSrc = `
      precision highp float;
      varying vec2 vUv;
      uniform sampler2D uTex;
      uniform sampler2D uMask;
      uniform sampler2D uFlow;
      uniform float uHasMask;
      uniform float uHasFlow;
      uniform int uKind;
      uniform float uTime;
      uniform float uSpeed;
      uniform float uStrength;
      uniform float uScale;
      uniform vec2 uScroll;
      uniform vec2 uBounds;
      uniform float uDir;
      uniform vec2 uCenter;
      uniform vec3 uColor;
      uniform float uTimeOff;
      uniform float uNoiseSpeed;
      uniform vec2 uTexel;
      uniform float uAlpha;
      uniform vec3 uTint;
      uniform float uPremultiply;

      float readMask(vec2 uv) {
        if (uHasMask < 0.5) return 1.0;
        vec4 m = texture2D(uMask, uv);
        // Matches Wallpaper Engine HLSL texSample2D(g_Texture1, uv).r (opaque masks have a=1.0)
        return clamp(m.r, 0.0, 1.0);
      }

      vec2 readFlow(vec2 uv) {
        vec4 fm = texture2D(uFlow, uv);
        return (fm.rg - 0.5) * 2.0;
      }

      vec4 finalizeOut(vec4 col) {
        if (uPremultiply > 0.5) {
          col.rgb *= uTint;
          col.a *= uAlpha;
          col.rgb *= col.a;
        }
        return col;
      }

      void main() {
        vec2 uv = vUv;
        vec4 outCol;

        if (uKind < 0) {
          gl_FragColor = finalizeOut(texture2D(uTex, uv));
          return;
        }

        float mask = readMask(uv);
        // Smooth S-curve mask falloff so static face/body edges blend seamlessly into moving hair/cloth
        float smask = mask * mask * (3.0 - 2.0 * mask);
        float t = uTime * clamp(uSpeed, 0.1, 4.0) + uTimeOff;

        // 0: SHAKE (organic low-frequency coherent hair/cloth sway — no jelly ripples!)
        if (uKind == 0) {
          if (smask < 0.002) {
            outCol = texture2D(uTex, uv);
          } else {
            vec2 dir = uHasFlow > 0.5 ? readFlow(uv) : vec2(cos(uDir), sin(uDir));
            // Respect unpainted flow-map pixels as stationary when a flow map is present
            if (uHasFlow < 0.5 && length(dir) < 0.001) dir = vec2(0.85, 0.35);
            vec2 perp = vec2(-dir.y, dir.x);
            float w1 = sin(t * 1.15 + uv.y * 2.2 + uv.x * 1.1);
            float w2 = sin(t * 0.72 * clamp(uNoiseSpeed, 0.3, 2.5) + uv.x * 1.7 - uv.y * 1.4);
            float wave = w1 * 0.75 + w2 * 0.25;
            float amp = min(0.015, clamp(uStrength, 0.01, 1.0) * 0.022) * smask;
            vec2 disp = (dir * wave + perp * (w2 * 0.22)) * amp;
            outCol = texture2D(uTex, clamp(uv + disp, 0.001, 0.999));
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 1: FOLIAGE SWAY (gentle long-wavelength organic breeze)
        if (uKind == 1) {
          if (smask < 0.002) {
            outCol = texture2D(uTex, uv);
          } else {
            float freq = clamp(uScale, 0.4, 2.5);
            float s1 = sin(t * 1.05 + uv.x * 2.2 * freq + uv.y * 1.5 * freq);
            float s2 = cos(t * 0.68 + uv.y * 1.8 * freq - uv.x * 1.2);
            float amp = min(0.013, clamp(uStrength, 0.01, 1.0) * 0.02) * smask;
            vec2 disp = vec2(s1 * cos(uDir) - s2 * sin(uDir) * 0.3, s1 * sin(uDir) + s2 * cos(uDir) * 0.25) * amp;
            outCol = texture2D(uTex, clamp(uv + disp, 0.001, 0.999));
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 2: WATER WAVES
        if (uKind == 2) {
          if (smask < 0.002) {
            outCol = texture2D(uTex, uv);
          } else {
            float sc = clamp(uScale, 4.0, 45.0);
            vec2 d = vec2(cos(uDir), sin(uDir));
            vec2 p = vec2(-d.y, d.x);
            float proj = dot(uv, d) * sc;
            float orth = dot(uv, p) * sc * 0.4;
            float w = sin(proj + t * 1.45 + sin(orth * 0.5 + t * 0.7) * 0.8);
            float w2 = cos(proj * 1.4 - t * 1.15 + orth * 0.6);
            float amp = min(0.010, clamp(uStrength, 0.01, 1.0) * 0.022) * smask;
            vec2 disp = (d * w + p * w2 * 0.35) * amp;
            outCol = texture2D(uTex, clamp(uv + disp, 0.001, 0.999));
            outCol.rgb += vec3(0.03) * max(0.0, w * w2) * smask * clamp(uStrength * 6.0, 0.0, 1.0);
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 3: WATER RIPPLE
        if (uKind == 3) {
          if (smask < 0.002) {
            outCol = texture2D(uTex, uv);
          } else {
            float sc = clamp(uScale, 4.0, 38.0);
            vec2 rUv = uv + vec2(uScroll.x * uTime * 0.12, 0.0);
            float rx = sin(rUv.x * sc * 1.5 + t * 1.35) * cos(rUv.y * sc * 1.2 - t * 1.05);
            float ry = cos(rUv.x * sc * 1.1 - t * 1.2) * sin(rUv.y * sc * 1.6 + t * 1.45);
            float amp = min(0.009, clamp(uStrength, 0.01, 1.0) * 0.02) * smask;
            outCol = texture2D(uTex, clamp(uv + vec2(rx, ry) * amp, 0.001, 0.999));
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 4: WATER FLOW
        if (uKind == 4) {
          if (smask < 0.002) {
            outCol = texture2D(uTex, uv);
          } else {
            vec2 flow = uHasFlow > 0.5 ? readFlow(uv) : vec2(0.4, 0.0);
            float amp = min(0.03, clamp(uStrength, 0.02, 1.5) * 0.035) * smask;
            float phase0 = fract(uTime * uSpeed * 0.22);
            float phase1 = fract(uTime * uSpeed * 0.22 + 0.5);
            float blend = abs(2.0 * phase0 - 1.0);
            vec4 c0 = texture2D(uTex, clamp(uv - flow * phase0 * amp, 0.001, 0.999));
            vec4 c1 = texture2D(uTex, clamp(uv - flow * phase1 * amp, 0.001, 0.999));
            outCol = mix(c0, c1, blend);
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 5: SCROLL (seamless wrap!)
        if (uKind == 5) {
          vec2 sUv = fract(uv - uScroll * uTime);
          vec4 scrolled = texture2D(uTex, sUv);
          if (uHasMask > 0.5) {
            outCol = mix(texture2D(uTex, uv), scrolled, smask);
          } else {
            outCol = scrolled;
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 6: PULSE / TWINKLE (luminance-aware so pure black ink never washes out to gray!)
        if (uKind == 6) {
          outCol = texture2D(uTex, uv);
          if (smask >= 0.002) {
            float p = 0.5 + 0.5 * sin(t * 1.4);
            float amt = clamp(uStrength, 0.05, 1.5) * smask;
            float lum = dot(outCol.rgb, vec3(0.299, 0.587, 0.114));
            float hi = smoothstep(0.08, 0.65, lum);
            outCol.rgb = outCol.rgb * (1.0 + (p - 0.35) * amt * 0.55 * hi) + uColor * (p * amt * 0.18 * hi * outCol.a);
          }
          gl_FragColor = finalizeOut(outCol);
          return;
        }

        // 8: SPIN
        if (uKind == 8) {
          float ang = uTime * uSpeed * mask;
          float ca = cos(ang), sa = sin(ang);
          vec2 d = uv - uCenter;
          vec2 rUv = uCenter + vec2(d.x * ca - d.y * sa, d.x * sa + d.y * ca);
          gl_FragColor = finalizeOut(texture2D(uTex, clamp(rUv, 0.001, 0.999)));
          return;
        }

        gl_FragColor = finalizeOut(texture2D(uTex, uv));
      }
    `;

    function mkShader(type, src) {
      const s = g.createShader(type);
      g.shaderSource(s, src);
      g.compileShader(s);
      if (!g.getShaderParameter(s, g.COMPILE_STATUS)) {
        console.error('SteamFXGL shader err:', g.getShaderInfoLog(s));
        return null;
      }
      return s;
    }
    const vs = mkShader(g.VERTEX_SHADER, vsSrc);
    const fs = mkShader(g.FRAGMENT_SHADER, fsSrc);
    if (!vs || !fs) return null;
    const prog = g.createProgram();
    g.attachShader(prog, vs);
    g.attachShader(prog, fs);
    g.linkProgram(prog);
    if (!g.getProgramParameter(prog, g.LINK_STATUS)) return null;

    const quad = g.createBuffer();
    g.bindBuffer(g.ARRAY_BUFFER, quad);
    g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, -1,1, 1,-1, 1,1]), g.STATIC_DRAW);

    const loc = {
      aPos: g.getAttribLocation(prog, 'aPos'),
      uUseTransform: g.getUniformLocation(prog, 'uUseTransform'),
      uCenterPx: g.getUniformLocation(prog, 'uCenterPx'),
      uHalfSizePx: g.getUniformLocation(prog, 'uHalfSizePx'),
      uRot: g.getUniformLocation(prog, 'uRot'),
      uSceneSize: g.getUniformLocation(prog, 'uSceneSize'),
      uTex: g.getUniformLocation(prog, 'uTex'),
      uMask: g.getUniformLocation(prog, 'uMask'),
      uFlow: g.getUniformLocation(prog, 'uFlow'),
      uHasMask: g.getUniformLocation(prog, 'uHasMask'),
      uHasFlow: g.getUniformLocation(prog, 'uHasFlow'),
      uKind: g.getUniformLocation(prog, 'uKind'),
      uTime: g.getUniformLocation(prog, 'uTime'),
      uSpeed: g.getUniformLocation(prog, 'uSpeed'),
      uStrength: g.getUniformLocation(prog, 'uStrength'),
      uScale: g.getUniformLocation(prog, 'uScale'),
      uScroll: g.getUniformLocation(prog, 'uScroll'),
      uBounds: g.getUniformLocation(prog, 'uBounds'),
      uDir: g.getUniformLocation(prog, 'uDir'),
      uCenter: g.getUniformLocation(prog, 'uCenter'),
      uColor: g.getUniformLocation(prog, 'uColor'),
      uTimeOff: g.getUniformLocation(prog, 'uTimeOff'),
      uNoiseSpeed: g.getUniformLocation(prog, 'uNoiseSpeed'),
      uTexel: g.getUniformLocation(prog, 'uTexel'),
      uAlpha: g.getUniformLocation(prog, 'uAlpha'),
      uTint: g.getUniformLocation(prog, 'uTint'),
      uPremultiply: g.getUniformLocation(prog, 'uPremultiply')
    };

    const KIND_MAP = {
      shake: 0, foliagesway: 1, waterwaves: 2, waterripple: 3,
      waterflow: 4, scroll: 5, pulse: 6, godrays: 7,
      spin: 8, chromakey: 9, tint: 10, blur: 11
    };

    const dummyTex = g.createTexture();
    g.bindTexture(g.TEXTURE_2D, dummyTex);
    g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, 1, 1, 0, g.RGBA, g.UNSIGNED_BYTE, new Uint8Array([255, 255, 255, 255]));
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR);
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE);
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);

    // Fixed persistent ping-pong FBOs (allocated ONCE, never deleted/recreated during animation!)
    const FBO_W = 1024, FBO_H = 1024;
    let fbosReady = false;
    const fbos = [null, null];
    const fboTexs = [null, null];

    function ensureFBOs() {
      if (fbosReady) return;
      fbosReady = true;
      for (let i = 0; i < 2; i++) {
        const tex = g.createTexture();
        g.bindTexture(g.TEXTURE_2D, tex);
        g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, FBO_W, FBO_H, 0, g.RGBA, g.UNSIGNED_BYTE, null);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
        const fb = g.createFramebuffer();
        g.bindFramebuffer(g.FRAMEBUFFER, fb);
        g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, tex, 0);
        fboTexs[i] = tex;
        fbos[i] = fb;
      }
      g.bindFramebuffer(g.FRAMEBUFFER, null);
    }

    function resize(boxW, boxH) {
      const scale = Math.min(DPR, 1.25);
      let cw = Math.max(64, Math.round(boxW * scale));
      let ch = Math.max(64, Math.round(boxH * scale));
      if (cw > 2048) {
        const r = 2048 / cw;
        cw = 2048;
        ch = Math.max(64, Math.round(ch * r));
      }
      if (canvas.width !== cw || canvas.height !== ch) {
        canvas.width = cw;
        canvas.height = ch;
      }
    }

    function shrinkToIdle() {
      if (canvas.width !== 1 || canvas.height !== 1) {
        canvas.width = 1;
        canvas.height = 1;
      }
    }

    function disposeAll() {
      for (let i = 0; i < 2; i++) {
        if (fboTexs[i]) { g.deleteTexture(fboTexs[i]); fboTexs[i] = null; }
        if (fbos[i]) { g.deleteFramebuffer(fbos[i]); fbos[i] = null; }
      }
      fbosReady = false;
      shrinkToIdle();
      const ext = g.getExtension('WEBGL_lose_context');
      if (ext) ext.loseContext();
    }

    function createTexFromSource(source, pixelated) {
      const tex = g.createTexture();
      g.bindTexture(g.TEXTURE_2D, tex);
      g.pixelStorei(g.UNPACK_FLIP_Y_WEBGL, true);
      g.pixelStorei(g.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
      const filt = pixelated ? g.NEAREST : g.LINEAR;
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, filt);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, filt);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
      g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, source);
      return tex;
    }

    function updateTexFromVideo(tex, videoEl) {
      g.bindTexture(g.TEXTURE_2D, tex);
      g.pixelStorei(g.UNPACK_FLIP_Y_WEBGL, true);
      g.pixelStorei(g.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
      g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, videoEl);
    }

    function deleteTex(tex) {
      if (tex) g.deleteTexture(tex);
    }

    function beginFrame(clearRGB) {
      g.bindFramebuffer(g.FRAMEBUFFER, null);
      g.viewport(0, 0, canvas.width, canvas.height);
      g.disable(g.BLEND);
      g.clearColor(clearRGB[0], clearRGB[1], clearRGB[2], 1.0);
      g.clear(g.COLOR_BUFFER_BIT);
      g.useProgram(prog);
      g.bindBuffer(g.ARRAY_BUFFER, quad);
      g.enableVertexAttribArray(loc.aPos);
      g.vertexAttribPointer(loc.aPos, 2, g.FLOAT, false, 0, 0);
    }

    function setBlendMode(mode) {
      g.enable(g.BLEND);
      if (mode === 'lighter') {
        g.blendFunc(g.ONE, g.ONE);
      } else if (mode === 'screen') {
        g.blendFunc(g.ONE, g.ONE_MINUS_SRC_COLOR);
      } else if (mode === 'multiply') {
        g.blendFunc(g.DST_COLOR, g.ONE_MINUS_SRC_ALPHA);
      } else {
        g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
      }
    }

    function bindFXUniforms(fx, tSec, speedMul, texW, texH) {
      g.activeTexture(g.TEXTURE1);
      g.bindTexture(g.TEXTURE_2D, (fx && fx.maskTex) ? fx.maskTex : dummyTex);
      g.uniform1i(loc.uMask, 1);

      g.activeTexture(g.TEXTURE2);
      g.bindTexture(g.TEXTURE_2D, (fx && fx.flowTex) ? fx.flowTex : dummyTex);
      g.uniform1i(loc.uFlow, 2);

      if (!fx) {
        g.uniform1i(loc.uKind, -1);
        g.uniform1f(loc.uHasMask, 0.0);
        g.uniform1f(loc.uHasFlow, 0.0);
        return;
      }
      g.uniform1i(loc.uKind, KIND_MAP[fx.kind] ?? -1);
      g.uniform1f(loc.uHasMask, fx.maskTex ? 1.0 : 0.0);
      g.uniform1f(loc.uHasFlow, fx.flowTex ? 1.0 : 0.0);
      g.uniform1f(loc.uTime, tSec * speedMul);
      g.uniform1f(loc.uSpeed, fx.speed ?? 1.0);
      g.uniform1f(loc.uStrength, fx.strength ?? 0.5);
      g.uniform1f(loc.uScale, fx.scale ?? 1.0);
      g.uniform2f(loc.uScroll, fx.scrollX ?? 0.0, -(fx.scrollY ?? 0.0));
      g.uniform2f(loc.uBounds, fx.boundsMin ?? 0.0, fx.boundsMax ?? 1.0);
      g.uniform1f(loc.uDir, fx.direction ?? 0.0);
      g.uniform2f(loc.uCenter, fx.centerX ?? 0.5, 1.0 - (fx.centerY ?? 0.5));
      const rgb = fx.colorRGB || [1, 1, 1];
      g.uniform3f(loc.uColor, rgb[0], rgb[1], rgb[2]);
      g.uniform1f(loc.uTimeOff, fx.timeOffset ?? 0.0);
      g.uniform1f(loc.uNoiseSpeed, fx.noiseSpeed ?? 1.0);
      g.uniform2f(loc.uTexel, 1.0 / texW, 1.0 / texH);
    }

    function drawLayer(baseTex, effectPasses, cx, cy, hw, hh, rot, alpha, blendMode, tintRGB, tSec, speedMul) {
      if (!baseTex) return;
      const passes = (effectPasses || []).filter(fx => (!fx.expectsMask || !!fx.maskTex) && (!fx.expectsFlow || !!fx.flowTex));
      let inputTex = baseTex;

      // Multi-effect chaining (passes 0 .. N-2) into persistent reusable FBO
      if (passes.length > 1) {
        ensureFBOs();
        g.disable(g.BLEND);
        g.viewport(0, 0, FBO_W, FBO_H);
        g.uniform1f(loc.uUseTransform, 0.0);
        g.uniform1f(loc.uPremultiply, 0.0);
        g.uniform1f(loc.uAlpha, 1.0);
        g.uniform3f(loc.uTint, 1.0, 1.0, 1.0);

        for (let i = 0; i < passes.length - 1; i++) {
          g.bindFramebuffer(g.FRAMEBUFFER, fbos[i % 2]);
          g.clearColor(0, 0, 0, 0);
          g.clear(g.COLOR_BUFFER_BIT);
          g.activeTexture(g.TEXTURE0);
          g.bindTexture(g.TEXTURE_2D, inputTex);
          g.uniform1i(loc.uTex, 0);
          bindFXUniforms(passes[i], tSec, speedMul, FBO_W, FBO_H);
          g.drawArrays(g.TRIANGLES, 0, 6);
          inputTex = fboTexs[i % 2];
        }
        g.bindFramebuffer(g.FRAMEBUFFER, null);
        g.viewport(0, 0, canvas.width, canvas.height);
      }

      // Final composite pass directly onto screen canvas (zero readback!)
      const finalFX = passes.length > 0 ? passes[passes.length - 1] : null;
      setBlendMode(blendMode);
      g.uniform1f(loc.uUseTransform, 1.0);
      g.uniform2f(loc.uCenterPx, cx, cy);
      g.uniform2f(loc.uHalfSizePx, hw, hh);
      g.uniform1f(loc.uRot, rot);
      g.uniform2f(loc.uSceneSize, sceneBoxW, sceneBoxH);
      g.uniform1f(loc.uPremultiply, 1.0);
      g.uniform1f(loc.uAlpha, alpha);
      const tRGB = tintRGB || [1, 1, 1];
      g.uniform3f(loc.uTint, tRGB[0], tRGB[1], tRGB[2]);

      g.activeTexture(g.TEXTURE0);
      g.bindTexture(g.TEXTURE_2D, inputTex);
      g.uniform1i(loc.uTex, 0);
      bindFXUniforms(finalFX, tSec, speedMul, canvas.width, canvas.height);
      g.drawArrays(g.TRIANGLES, 0, 6);
    }

    return { canvas, resize, shrinkToIdle, disposeAll, createTexFromSource, updateTexFromVideo, deleteTex, beginFrame, drawLayer };
  })();

  function layoutSceneLayersContainer() {
    if (!config.layers || config.layers.length === 0) {
      sceneLayersEl.style.display = 'none';
      return;
    }
    sceneLayersEl.style.display = 'block';
    const aspectW = config.sceneAspectWidth || 1920;
    const aspectH = config.sceneAspectHeight || 1080;
    const sceneRatio = aspectW / Math.max(1, aspectH);
    const viewRatio = W / Math.max(1, H);

    // Cover framing preserving original scene aspect ratio + tiny overscan for parallax
    const overscan = 1.03;
    let boxW, boxH;
    if (viewRatio > sceneRatio) {
      boxW = W * overscan;
      boxH = boxW / sceneRatio;
    } else {
      boxH = H * overscan;
      boxW = boxH * sceneRatio;
    }
    sceneBoxW = boxW;
    sceneBoxH = boxH;
    sceneLayersEl.style.width = `${boxW.toFixed(1)}px`;
    sceneLayersEl.style.height = `${boxH.toFixed(1)}px`;

    if (SteamFXGL) {
      SteamFXGL.resize(boxW, boxH);
    }

    // Resize steam particle canvases (1.0x scale is crisp and ultra-fast for soft particles)
    for (const sys of steamParticleSystems) {
      const cw = Math.max(64, Math.round(boxW));
      const ch = Math.max(64, Math.round(boxH));
      if (sys.canvas.width !== cw || sys.canvas.height !== ch) {
        sys.canvas.width = cw;
        sys.canvas.height = ch;
        sys.ctx.setTransform(1, 0, 0, 1, 0, 0);
      }
    }
  }

  // Reusable tiny canvas to cap 4K/ultrawide textures to <=2048px (masks <=1024px)
  // and immediately free CPU image backing stores after WebGL upload!
  const texResizeCanvas = document.createElement('canvas');
  const texResizeCtx = texResizeCanvas.getContext('2d');

  function loadGLTexAsync(url, pixelated, cb, maxDim = 2048) {
    const img = new Image();
    img.onload = () => {
      if (!SteamFXGL) { cb(null); img.src = ''; return; }
      try {
        let src = img;
        const nw = img.naturalWidth || 0, nh = img.naturalHeight || 0;
        if (!pixelated && maxDim > 0 && Math.max(nw, nh) > maxDim) {
          const r = maxDim / Math.max(nw, nh);
          texResizeCanvas.width = Math.max(16, Math.round(nw * r));
          texResizeCanvas.height = Math.max(16, Math.round(nh * r));
          texResizeCtx.clearRect(0, 0, texResizeCanvas.width, texResizeCanvas.height);
          texResizeCtx.drawImage(img, 0, 0, texResizeCanvas.width, texResizeCanvas.height);
          src = texResizeCanvas;
        }
        const tex = SteamFXGL.createTexFromSource(src, pixelated);
        if (src === texResizeCanvas) {
          texResizeCanvas.width = 1;
          texResizeCanvas.height = 1;
        }
        img.src = '';
        cb(tex);
      } catch (e) {
        img.src = '';
        cb(null);
      }
    };
    img.onerror = () => cb(null);
    img.src = url;
  }

  function createSteamParticleSystem(em) {
    const canvas = document.createElement('canvas');
    canvas.className = 'scene-layer';
    canvas.style.left = '0';
    canvas.style.top = '0';
    canvas.style.width = '100%';
    canvas.style.height = '100%';
    canvas.style.pointerEvents = 'none';
    const ctx = canvas.getContext('2d');

    const sys = {
      em,
      canvas,
      ctx,
      particles: [],
      spawnAccum: 0,
      spriteImg: null,
      tintedSprite: null,
      cMin: hexToRgb(em.colorMinHex || '#ffffff'),
      cMax: hexToRgb(em.colorMaxHex || '#ffffff')
    };

    if (em.spriteUrl) {
      const img = new Image();
      img.onload = () => {
        sys.spriteImg = img;
        // Pre-tint sprite if average color is noticeably non-white
        const avgR = (sys.cMin[0] + sys.cMax[0]) * 0.5;
        const avgG = (sys.cMin[1] + sys.cMax[1]) * 0.5;
        const avgB = (sys.cMin[2] + sys.cMax[2]) * 0.5;
        if (avgR < 0.96 || avgG < 0.96 || avgB < 0.96) {
          const tc = document.createElement('canvas');
          tc.width = Math.min(256, img.naturalWidth || 64);
          tc.height = Math.min(256, img.naturalHeight || 64);
          const tctx = tc.getContext('2d');
          tctx.drawImage(img, 0, 0, tc.width, tc.height);
          tctx.globalCompositeOperation = 'multiply';
          tctx.fillStyle = `rgb(${Math.round(avgR*255)},${Math.round(avgG*255)},${Math.round(avgB*255)})`;
          tctx.fillRect(0, 0, tc.width, tc.height);
          tctx.globalCompositeOperation = 'destination-in';
          tctx.drawImage(img, 0, 0, tc.width, tc.height);
          sys.tintedSprite = tc;
        }
      };
      img.src = em.spriteUrl;
    }

    // Pre-warm emitter by em.startTime so particles are already visible immediately
    const prewarm = Math.min(12.0, Math.max(0.0, em.startTime || 3.0));
    const stepDt = 0.1;
    for (let pt = 0; pt < prewarm; pt += stepDt) {
      stepSteamParticleSystem(sys, stepDt, pt, 1.0);
    }
    return sys;
  }

  function spawnOneSteamParticle(sys) {
    const em = sys.em;
    const orthoW = config.sceneAspectWidth || 1920;
    const orthoH = config.sceneAspectHeight || 1080;

    let offX = 0, offY = 0;
    if (em.isSphereEmitter) {
      const ang = Math.random() * Math.PI * 2;
      const rNorm = Math.random();
      const rx = em.spawnMinX + rNorm * Math.max(0, em.spawnMaxX - em.spawnMinX);
      const ry = em.spawnMinY + rNorm * Math.max(0, em.spawnMaxY - em.spawnMinY);
      offX = Math.cos(ang) * rx;
      offY = Math.sin(ang) * ry;
    } else {
      const sx = em.spawnMinX + Math.random() * Math.max(0, em.spawnMaxX - em.spawnMinX);
      const sy = em.spawnMinY + Math.random() * Math.max(0, em.spawnMaxY - em.spawnMinY);
      offX = (Math.random() < 0.5 ? -1 : 1) * sx;
      offY = (Math.random() < 0.5 ? -1 : 1) * sy;
    }

    const life = em.lifeMin + Math.random() * Math.max(0.01, em.lifeMax - em.lifeMin);
    const colMix = Math.random();
    const r = Math.round((sys.cMin[0] + (sys.cMax[0] - sys.cMin[0]) * colMix) * 255);
    const g = Math.round((sys.cMin[1] + (sys.cMax[1] - sys.cMin[1]) * colMix) * 255);
    const b = Math.round((sys.cMin[2] + (sys.cMax[2] - sys.cMin[2]) * colMix) * 255);

    sys.particles.push({
      x: (em.originX + offX) * orthoW,
      y: (em.originY + offY) * orthoH,
      vx: em.velMinX + Math.random() * (em.velMaxX - em.velMinX),
      vy: em.velMinY + Math.random() * (em.velMaxY - em.velMinY),
      age: 0,
      life,
      size: em.sizeMin + Math.random() * (em.sizeMax - em.sizeMin),
      alpha: em.alphaMin + Math.random() * (em.alphaMax - em.alphaMin),
      rot: em.rotMin + Math.random() * (em.rotMax - em.rotMin),
      angVel: em.angVelMin + Math.random() * (em.angVelMax - em.angVelMin),
      phase: Math.random() * Math.PI * 2,
      rgb: `${r},${g},${b}`
    });
  }

  function stepSteamParticleSystem(sys, dt, tSec, speedMul) {
    const em = sys.em;
    const sdt = dt * speedMul;
    sys.spawnAccum += (em.rate || 10) * sdt;
    let toSpawn = Math.floor(sys.spawnAccum);
    if (toSpawn > 0) {
      sys.spawnAccum -= toSpawn;
      const room = Math.max(0, (em.maxCount || 100) - sys.particles.length);
      const n = Math.min(toSpawn, room, 16);
      for (let i = 0; i < n; i++) spawnOneSteamParticle(sys);
    }

    const dragFactor = em.drag > 0.001 ? Math.exp(-em.drag * sdt) : 1.0;
    const hasTurb = (em.turbulenceStrength || 0) > 0.01;
    const tSc = em.turbulenceScale || 0.008;
    const tSpd = em.turbulenceSpeed || 1.0;
    const tStr = em.turbulenceStrength || 0.0;
    const hasOsc = (em.oscillateScale || 0) > 0.01 && (em.oscillateFreq || 0) > 0.01;

    for (let i = sys.particles.length - 1; i >= 0; i--) {
      const p = sys.particles[i];
      p.age += sdt;
      if (p.age >= p.life) {
        sys.particles.splice(i, 1);
        continue;
      }
      p.vx = (p.vx + (em.gravityX || 0) * sdt) * dragFactor;
      p.vy = (p.vy + (em.gravityY || 0) * sdt) * dragFactor;

      if (hasTurb) {
        const ang = Math.sin(p.x * tSc + tSec * tSpd) * 2.1 + Math.cos(p.y * tSc - tSec * tSpd * 0.8) * 2.1;
        p.vx += Math.cos(ang) * tStr * sdt;
        p.vy += Math.sin(ang) * tStr * sdt;
      }

      p.x += p.vx * sdt;
      p.y += p.vy * sdt;
      if (hasOsc) {
        p.x += Math.cos(p.age * em.oscillateFreq * 2.0 + p.phase) * em.oscillateScale * sdt;
      }
      p.rot += p.angVel * sdt;
    }
  }

  function renderSteamParticleSystem(sys, mxOff, myOff, pStrength) {
    const em = sys.em;
    const ctx = sys.ctx;
    const w = sceneBoxW, h = sceneBoxH;
    const orthoW = config.sceneAspectWidth || 1920;
    const orthoH = config.sceneAspectHeight || 1080;
    const sx = w / orthoW;
    const sy = h / orthoH;
    const pxOff = -mxOff * pStrength * (em.parallaxX || 0);
    const pyOff = -myOff * pStrength * (em.parallaxY || 0);

    ctx.clearRect(0, 0, w, h);
    if (sys.particles.length === 0) return;

    ctx.save();
    if (em.blendMode === 'lighter') ctx.globalCompositeOperation = 'lighter';
    else if (em.blendMode === 'screen') ctx.globalCompositeOperation = 'screen';
    else ctx.globalCompositeOperation = 'source-over';

    const drawImg = sys.tintedSprite || sys.spriteImg;
    const fadeIn = Math.max(0.001, em.fadeInTime ?? 0.15);
    const fadeOut = Math.min(0.999, em.fadeOutTime ?? 0.85);
    const endSc = em.sizeEndScale ?? 1.0;

    for (let i = 0; i < sys.particles.length; i++) {
      const p = sys.particles[i];
      const frac = p.age / p.life;
      let a = p.alpha;
      if (frac < fadeIn) a *= frac / fadeIn;
      else if (frac > fadeOut) a *= Math.max(0, (1.0 - frac) / (1.0 - fadeOut));
      if (a <= 0.008) continue;

      const x = p.x * sx + pxOff;
      const y = p.y * sy + pyOff;
      const sz = p.size * (1.0 + (endSc - 1.0) * frac) * sy;
      if (x < -sz * 2 || x > w + sz * 2 || y < -sz * 2 || y > h + sz * 2) continue;

      if (drawImg) {
        ctx.save();
        ctx.globalAlpha = a;
        ctx.translate(x, y);
        if (Math.abs(p.rot) > 0.001) ctx.rotate(p.rot);
        ctx.drawImage(drawImg, -sz * 0.5, -sz * 0.5, sz, sz);
        ctx.restore();
      } else if (em.spriteShape === 'streak') {
        const vx = p.vx * sx, vy = p.vy * sy;
        const mag = Math.max(1, Math.hypot(vx, vy));
        ctx.strokeStyle = `rgba(${p.rgb},${a.toFixed(3)})`;
        ctx.lineWidth = Math.max(1, sz * 0.08);
        ctx.beginPath();
        ctx.moveTo(x, y);
        ctx.lineTo(x - (vx / mag) * sz, y - (vy / mag) * sz);
        ctx.stroke();
      } else if (em.spriteShape === 'petal') {
        ctx.save();
        ctx.translate(x, y);
        ctx.rotate(p.rot);
        ctx.fillStyle = `rgba(${p.rgb},${a.toFixed(3)})`;
        ctx.beginPath();
        ctx.ellipse(0, 0, sz * 0.52, sz * 0.28, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      } else {
        const rad = Math.max(1.2, sz * 0.55);
        const grad = ctx.createRadialGradient(x, y, 0, x, y, rad);
        if (em.spriteShape === 'spark') {
          grad.addColorStop(0, `rgba(255,255,255,${a.toFixed(3)})`);
          grad.addColorStop(0.35, `rgba(${p.rgb},${(a * 0.85).toFixed(3)})`);
          grad.addColorStop(1, `rgba(${p.rgb},0)`);
        } else {
          grad.addColorStop(0, `rgba(${p.rgb},${a.toFixed(3)})`);
          grad.addColorStop(0.55, `rgba(${p.rgb},${(a * 0.55).toFixed(3)})`);
          grad.addColorStop(1, `rgba(${p.rgb},0)`);
        }
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.arc(x, y, rad, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    ctx.restore();
  }

  function rebuildLayerDOM() {
    const layers = Array.isArray(config.layers) ? config.layers : [];
    const emitters = Array.isArray(config.steamParticles) ? config.steamParticles : [];
    const sig = JSON.stringify({
      layers: layers.map(l => [l.url, l.centerX, l.centerY, l.widthRatio, l.heightRatio, l.alpha, l.blendMode, l.pixelated, l.tintColor, l.effects]),
      emitters: emitters.map(e => [e.id, e.spriteUrl, e.zOrder, e.maxCount, e.rate])
    });
    if (sig === layersSignature) {
      layoutSceneLayersContainer();
      return;
    }
    layersSignature = sig;

    // Clean up any previous detached video elements & WebGL textures
    for (const n of layerNodes) {
      if (n.videoEl) {
        try { n.videoEl.pause(); n.videoEl.src = ''; n.videoEl.remove(); } catch(e) {}
      }
      if (SteamFXGL) {
        if (n.glBaseTex) SteamFXGL.deleteTex(n.glBaseTex);
        if (n.glEffects) {
          for (const fx of n.glEffects) {
            if (fx.maskTex) SteamFXGL.deleteTex(fx.maskTex);
            if (fx.flowTex) SteamFXGL.deleteTex(fx.flowTex);
          }
        }
      }
    }
    sceneLayersEl.innerHTML = '';
    layerNodes = [];
    steamParticleSystems = [];

    if (SteamFXGL) {
      // Single GPU WebGL canvas renders ALL layers & masked effects with zero readbacks!
      sceneLayersEl.appendChild(SteamFXGL.canvas);

      for (let i = 0; i < layers.length; i++) {
        const l = layers[i];
        const node = {
          el: null,
          videoEl: null,
          glBaseTex: null,
          glEffects: null,
          tintRGB: l.tintColor ? hexToRgb(l.tintColor) : null,
          data: l
        };

        if (l.isVideo) {
          const videoEl = document.createElement('video');
          videoEl.src = l.url;
          videoEl.autoplay = true;
          videoEl.loop = true;
          videoEl.muted = true;
          videoEl.playsInline = true;
          videoEl.preload = 'auto';
          videoEl.style.display = 'none';
          document.body.appendChild(videoEl);
          videoEl.play().catch(() => {});
          node.videoEl = videoEl;
        } else {
          loadGLTexAsync(l.url, l.pixelated, (tex) => {
            if (tex) node.glBaseTex = tex;
          });
        }

        if (Array.isArray(l.effects) && l.effects.length > 0) {
          node.glEffects = l.effects.map(fx => {
            const entry = {
              kind: fx.kind,
              speed: fx.speed ?? 1.0,
              strength: fx.strength ?? 0.5,
              scale: fx.scale ?? 1.0,
              scrollX: fx.scrollX ?? 0.0,
              scrollY: fx.scrollY ?? 0.0,
              boundsMin: fx.boundsMin ?? 0.0,
              boundsMax: fx.boundsMax ?? 1.0,
              direction: fx.direction ?? 0.0,
              centerX: fx.centerX ?? 0.5,
              centerY: fx.centerY ?? 0.5,
              colorRGB: fx.colorHex ? hexToRgb(fx.colorHex) : [1, 1, 1],
              timeOffset: fx.timeOffset ?? 0.0,
              noiseSpeed: fx.noiseSpeed ?? 1.0,
              maskTex: null,
              flowTex: null,
              expectsMask: !!fx.maskUrl,
              expectsFlow: !!fx.flowUrl
            };
            if (fx.maskUrl) {
              loadGLTexAsync(fx.maskUrl, false, (tex) => { entry.maskTex = tex; }, 1024);
            }
            if (fx.flowUrl) {
              loadGLTexAsync(fx.flowUrl, false, (tex) => { entry.flowTex = tex; }, 1024);
            }
            return entry;
          });
        }

        layerNodes.push(node);
      }

      for (const em of emitters) {
        const sys = createSteamParticleSystem(em);
        sceneLayersEl.appendChild(sys.canvas);
        steamParticleSystems.push(sys);
      }
      layoutSceneLayersContainer();
      return;
    }

    // Fallback DOM path only if WebGL is unavailable
    for (let i = 0; i < layers.length; i++) {
      const l = layers[i];
      const el = document.createElement('div');
      el.style.backgroundImage = `url("${l.url}")`;
      el.className = 'scene-layer' + (l.pixelated ? ' pixelated' : '');
      const wPct = (l.widthRatio || 1) * 100;
      const hPct = (l.heightRatio || 1) * 100;
      el.style.left = `${((l.centerX || 0.5) * 100 - wPct / 2).toFixed(3)}%`;
      el.style.top = `${((l.centerY || 0.5) * 100 - hPct / 2).toFixed(3)}%`;
      el.style.width = `${wPct.toFixed(3)}%`;
      el.style.height = `${hPct.toFixed(3)}%`;
      el.style.opacity = String(l.alpha ?? 1);
      sceneLayersEl.appendChild(el);
      layerNodes.push({ el, videoEl: null, glBaseTex: null, glEffects: null, tintRGB: null, data: l });
    }
    layoutSceneLayersContainer();
  }

  function hexToRgb(hex) {
    const clean = (hex || '#7c5cff').replace('#', '');
    const full = clean.length === 3 ? clean.split('').map(c => c + c).join('') : clean.padEnd(6, '0');
    const n = parseInt(full.slice(0, 6), 16);
    return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
  }

  function hexToRgbaStr(hex, alpha) {
    const [r, g, b] = hexToRgb(hex);
    return `rgba(${Math.round(r*255)},${Math.round(g*255)},${Math.round(b*255)},${alpha})`;
  }

  function needsGL3DCanvas() {
    return config.mode3D === 'aurora' || config.mode3D === 'liquidMesh';
  }

  function needsFX2DCanvas() {
    return config.mode3D === 'starfield' || config.mode3D === 'neonGrid' || config.mode3D === 'crystals' ||
      !!config.lightingEnabled || !!config.cursorGlowEnabled || !!config.waterRipples ||
      (config.particlePreset && config.particlePreset !== 'none') ||
      (config.audioReactive && config.visualizerStyle && config.visualizerStyle !== 'none' && config.visualizerStyle !== 'ambientGlow') ||
      !!customFn;
  }

  function syncOptionalCanvasSizes() {
    const effDpr = Math.min(DPR, 1.5);
    if (needsGL3DCanvas()) {
      glCanvas.style.display = 'block';
      const gw = Math.max(1, Math.floor(W * effDpr));
      const gh = Math.max(1, Math.floor(H * effDpr));
      if (glCanvas.width !== gw || glCanvas.height !== gh) {
        glCanvas.width = gw;
        glCanvas.height = gh;
      }
      if (gl) gl.viewport(0, 0, glCanvas.width, glCanvas.height);
    } else {
      glCanvas.style.display = 'none';
      if (glCanvas.width !== 1 || glCanvas.height !== 1) {
        glCanvas.width = 1;
        glCanvas.height = 1;
      }
    }

    if (needsFX2DCanvas()) {
      fxCanvas.style.display = 'block';
      const fw = Math.max(1, Math.floor(W * effDpr));
      const fh = Math.max(1, Math.floor(H * effDpr));
      if (fxCanvas.width !== fw || fxCanvas.height !== fh) {
        fxCanvas.width = fw;
        fxCanvas.height = fh;
      }
      fxCtx.setTransform(effDpr, 0, 0, effDpr, 0, 0);
    } else {
      fxCanvas.style.display = 'none';
      if (fxCanvas.width !== 1 || fxCanvas.height !== 1) {
        fxCanvas.width = 1;
        fxCanvas.height = 1;
      }
    }
  }

  function resize() {
    W = Math.max(1, window.innerWidth);
    H = Math.max(1, window.innerHeight);
    DPR = Math.min(window.devicePixelRatio || 1, 2);
    syncOptionalCanvasSizes();
    layoutSceneLayersContainer();
  }
  window.addEventListener('resize', resize);
  resize();

  // --- WebGL Shader Pipeline (Volumetric Aurora & Liquid Nebula) ---
  let glProgAurora = null, glProgLiquid = null, quadBuf = null;
  function compileShader(type, src) {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) {
      console.error(gl.getShaderInfoLog(s));
      return null;
    }
    return s;
  }
  function createProgram(vsSrc, fsSrc) {
    if (!gl) return null;
    const vs = compileShader(gl.VERTEX_SHADER, vsSrc);
    const fs = compileShader(gl.FRAGMENT_SHADER, fsSrc);
    if (!vs || !fs) return null;
    const p = gl.createProgram();
    gl.attachShader(p, vs);
    gl.attachShader(p, fs);
    gl.linkProgram(p);
    return gl.getProgramParameter(p, gl.LINK_STATUS) ? p : null;
  }

  const VS_QUAD = `
    attribute vec2 aPos;
    varying vec2 vUv;
    void main() {
      vUv = aPos * 0.5 + 0.5;
      gl_Position = vec4(aPos, 0.0, 1.0);
    }
  `;

  const FS_AURORA = `
    precision highp float;
    varying vec2 vUv;
    uniform float uTime;
    uniform vec2 uRes;
    uniform vec2 uMouse;
    uniform float uAudio;
    uniform vec3 uCol1;
    uniform vec3 uCol2;
    uniform vec3 uCol3;

    float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }
    float noise(vec2 p) {
      vec2 i = floor(p); vec2 f = fract(p);
      vec2 u = f * f * (3.0 - 2.0 * f);
      return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
                 mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
    }
    float fbm(vec2 p) {
      float v = 0.0, a = 0.5;
      mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
      for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = rot * p * 2.02 + vec2(1.7, 9.2);
        a *= 0.5;
      }
      return v;
    }

    void main() {
      vec2 uv = (gl_FragCoord.xy - 0.5 * uRes) / min(uRes.x, uRes.y);
      vec2 m = (uMouse - 0.5) * 0.6;
      uv += m * 0.25;

      float t = uTime * 0.28;
      vec2 q = vec2(fbm(uv * 2.2 + vec2(t, -t * 0.5)), fbm(uv * 2.2 + vec2(-t * 0.6, t)));
      float f = fbm(uv * 2.4 + 1.8 * q + vec2(0.0, t * 0.4));

      // Volumetric ribbons
      float ribbon1 = exp(-abs(uv.y - (f - 0.5) * 0.85 - sin(uv.x * 2.4 + t * 2.0) * 0.18) * 5.2);
      float ribbon2 = exp(-abs(uv.y + 0.12 - (q.x - 0.45) * 0.75 + cos(uv.x * 1.9 - t * 1.5) * 0.2) * 4.5);

      vec3 col = vec3(0.0);
      col += uCol1 * ribbon1 * (0.85 + uAudio * 0.9);
      col += uCol2 * ribbon2 * (0.75 + uAudio * 0.75);
      col += uCol3 * pow(f, 2.3) * (0.45 + uAudio * 0.6);

      float alpha = clamp((ribbon1 + ribbon2) * 0.65 + pow(f, 2.5) * 0.35, 0.0, 0.88);
      gl_FragColor = vec4(col, alpha);
    }
  `;

  const FS_LIQUID = `
    precision highp float;
    varying vec2 vUv;
    uniform float uTime;
    uniform vec2 uRes;
    uniform vec2 uMouse;
    uniform float uAudio;
    uniform vec3 uCol1;
    uniform vec3 uCol2;
    uniform vec3 uCol3;

    void main() {
      vec2 p = (gl_FragCoord.xy - 0.5 * uRes) / min(uRes.x, uRes.y);
      vec2 m = (uMouse - 0.5) * 1.2;
      float t = uTime * 0.45;
      p -= m * 0.25;

      for (int i = 1; i <= 5; i++) {
        float fi = float(i);
        p.x += (0.35 / fi) * sin(fi * 3.0 * p.y + t + 0.3 * fi) + m.x * 0.04;
        p.y += (0.35 / fi) * cos(fi * 3.0 * p.x + t * 1.1 + 0.2 * fi) - m.y * 0.04;
      }

      float w1 = 0.5 + 0.5 * sin(p.x * 2.8 + p.y * 2.1);
      float w2 = 0.5 + 0.5 * cos(p.x * 2.2 - p.y * 3.1 + t);
      vec3 col = mix(uCol1, uCol2, w1);
      col = mix(col, uCol3, pow(w2, 2.0) * (0.55 + uAudio * 0.5));
      float glow = smoothstep(0.15, 0.95, w1 * 0.6 + w2 * 0.4);
      gl_FragColor = vec4(col * (0.7 + uAudio * 0.45), glow * 0.78);
    }
  `;

  if (gl) {
    quadBuf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, 1,1]), gl.STATIC_DRAW);
    glProgAurora = createProgram(VS_QUAD, FS_AURORA);
    glProgLiquid = createProgram(VS_QUAD, FS_LIQUID);
  }

  // --- 3D Starfield & Crystal Geometry Init ---
  function init3DObjects() {
    stars3D = [];
    for (let i = 0; i < 320; i++) {
      stars3D.push({
        x: (Math.random() - 0.5) * 2400,
        y: (Math.random() - 0.5) * 1600,
        z: Math.random() * 1400 + 20,
        hue: Math.random()
      });
    }
    crystals = [];
    for (let i = 0; i < 7; i++) {
      const angle = (i / 7) * Math.PI * 2;
      crystals.push({
        orbitR: i === 0 ? 0 : 190 + (i % 3) * 85,
        angle,
        yOff: i === 0 ? 0 : (Math.random() - 0.5) * 180,
        size: i === 0 ? 115 : 36 + Math.random() * 34,
        rotX: Math.random() * Math.PI,
        rotY: Math.random() * Math.PI,
        speed: (i === 0 ? 0.35 : 0.4 + Math.random() * 0.5) * (i % 2 === 0 ? 1 : -1)
      });
    }
  }
  init3DObjects();

  // --- Particle System ---
  function initParticles() {
    particles = [];
    const count = Math.max(0, Math.min(350, config.particleCount || 0));
    for (let i = 0; i < count; i++) {
      particles.push(makeParticle(true));
    }
  }

  function makeParticle(randomY) {
    const p = config.particlePreset;
    const base = {
      x: Math.random() * W,
      y: randomY ? Math.random() * H : (p === 'embers' || p === 'fireflies' ? H + 20 : -20),
      vx: (Math.random() - 0.5) * 35,
      vy: 20 + Math.random() * 60,
      size: 2 + Math.random() * 4,
      alpha: 0.25 + Math.random() * 0.7,
      phase: Math.random() * Math.PI * 2,
      rot: Math.random() * Math.PI * 2,
      vrot: (Math.random() - 0.5) * 2.5,
      char: String.fromCharCode(0x30A0 + Math.floor(Math.random() * 96))
    };
    if (p === 'rain') {
      base.vx = -95; base.vy = 520 + Math.random() * 420; base.size = 1.2 + Math.random() * 1.4; base.alpha = 0.2 + Math.random() * 0.5;
    } else if (p === 'embers') {
      base.vx = (Math.random() - 0.5) * 40; base.vy = -(35 + Math.random() * 95); base.size = 1.8 + Math.random() * 3.8;
    } else if (p === 'snow') {
      base.vx = (Math.random() - 0.5) * 25; base.vy = 25 + Math.random() * 55; base.size = 1.8 + Math.random() * 4.2;
    } else if (p === 'sakura') {
      base.vx = 25 + Math.random() * 40; base.vy = 35 + Math.random() * 55; base.size = 6 + Math.random() * 7;
    } else if (p === 'bokeh') {
      base.vx = (Math.random() - 0.5) * 18; base.vy = (Math.random() - 0.5) * 18; base.size = 14 + Math.random() * 36; base.alpha = 0.06 + Math.random() * 0.16;
    } else if (p === 'fireflies') {
      base.vx = (Math.random() - 0.5) * 30; base.vy = (Math.random() - 0.5) * 30; base.size = 2.5 + Math.random() * 3.5;
    } else if (p === 'matrix') {
      base.vx = 0; base.vy = 110 + Math.random() * 190; base.size = 12 + Math.random() * 6;
    }
    return base;
  }

  function applyStaticConfig() {
    const hasMultiLayers = Array.isArray(config.layers) && config.layers.length > 0;
    const hasBackdropImg = hasMultiLayers || !!config.backgroundImageDataURL;
    glCanvas.style.mixBlendMode = hasBackdropImg ? 'screen' : 'normal';

    if (hasMultiLayers) {
      bgGrad.style.background = config.clearColor || '#000000';
      bgImg.style.opacity = '0';
      rebuildLayerDOM();
    } else {
      sceneLayersEl.style.display = 'none';
      if (SteamFXGL) SteamFXGL.shrinkToIdle();
      layerNodes = [];
      layersSignature = '';
      bgGrad.style.background = `linear-gradient(${config.gradientAngle}deg, ${config.gradientColorA}, ${config.gradientColorB}, ${config.gradientColorC})`;
      if (config.backgroundImageDataURL) {
        bgImg.style.backgroundImage = `url("${config.backgroundImageDataURL}")`;
        bgImg.style.opacity = '1';
      } else {
        bgImg.style.backgroundImage = 'none';
        bgImg.style.opacity = '0';
      }
    }
    const v = Math.max(0, Math.min(1, config.vignetteStrength || 0));
    vignetteEl.style.background = v > 0.01
      ? `radial-gradient(circle at center, rgba(0,0,0,0) 42%, rgba(0,0,0,${(v * 0.92).toFixed(2)}) 100%)`
      : 'none';
    clockEl.style.display = config.showClockWidget ? 'block' : 'none';
    stage.style.filter = `brightness(${config.brightness}) saturate(${config.saturation}) blur(${config.blurRadius}px)`;
    stage.style.opacity = `${config.opacity}`;

    // Compile custom JS script safely
    customFn = null;
    if (config.customScriptEnabled && config.customScript && config.customScript.trim().length > 0) {
      try {
        customFn = new Function('ctx', 'state', config.customScript);
      } catch (e) {
        console.warn('Custom scene script error:', e);
      }
    }

    // Re-initialize particles whenever preset OR count changes!
    if (config.particlePreset !== lastParticlePreset || particles.length !== config.particleCount) {
      lastParticlePreset = config.particlePreset;
      initParticles();
    }

    // Free unused 3D/2D Retina canvas buffers immediately (cuts ~200MB RAM on Steam Scenes!)
    syncOptionalCanvasSizes();
  }

  function updateClock() {
    if (!config.showClockWidget) return;
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, '0');
    const mm = String(now.getMinutes()).padStart(2, '0');
    clockTimeEl.textContent = `${hh}:${mm}`;
    clockDateEl.textContent = now.toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' }).toUpperCase();
  }
  setInterval(updateClock, 1000);

  // --- 3D Canvas Renderers (Starfield, Synthwave Terrain, Orbiting Octahedron Crystals) ---
  function renderWebGLShader(prog) {
    if (!gl || !prog) return;
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.useProgram(prog);
    gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
    const loc = gl.getAttribLocation(prog, 'aPos');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

    gl.uniform1f(gl.getUniformLocation(prog, 'uTime'), time * (config.speed3D || 1));
    gl.uniform2f(gl.getUniformLocation(prog, 'uRes'), glCanvas.width, glCanvas.height);
    gl.uniform2f(gl.getUniformLocation(prog, 'uMouse'), mouse.x, 1.0 - mouse.y);
    const aVal = config.audioReactive ? audioLevel * (config.audioSensitivity || 1) : 0;
    gl.uniform1f(gl.getUniformLocation(prog, 'uAudio'), aVal);
    gl.uniform3fv(gl.getUniformLocation(prog, 'uCol1'), hexToRgb(config.primaryColor));
    gl.uniform3fv(gl.getUniformLocation(prog, 'uCol2'), hexToRgb(config.secondaryColor));
    gl.uniform3fv(gl.getUniformLocation(prog, 'uCol3'), hexToRgb(config.accentColor));
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  }

  function render3DStarfield(dt, aPulse) {
    const cx = W * 0.5 + (mouse.x - 0.5) * W * 0.24 * config.cameraParallax;
    const cy = H * 0.5 + (mouse.y - 0.5) * H * 0.24 * config.cameraParallax;
    const spd = (180 + aPulse * 280) * (config.speed3D || 1);
    const fov = 360;

    fxCtx.save();
    fxCtx.globalCompositeOperation = 'lighter';
    for (let s of stars3D) {
      const prevZ = s.z;
      s.z -= spd * dt;
      if (s.z <= 8) {
        s.x = (Math.random() - 0.5) * 2400;
        s.y = (Math.random() - 0.5) * 1600;
        s.z = 1400;
        continue;
      }
      const px = cx + (s.x / s.z) * fov;
      const py = cy + (s.y / s.z) * fov;
      const ox = cx + (s.x / prevZ) * fov;
      const oy = cy + (s.y / prevZ) * fov;
      const depth = 1 - s.z / 1400;
      const col = s.hue < 0.33 ? config.primaryColor : (s.hue < 0.66 ? config.secondaryColor : config.accentColor);
      fxCtx.strokeStyle = hexToRgbaStr(col, Math.min(1, depth * 1.1));
      fxCtx.lineWidth = Math.max(0.8, depth * 3.2);
      fxCtx.beginPath();
      fxCtx.moveTo(ox, oy);
      fxCtx.lineTo(px, py);
      fxCtx.stroke();
    }
    fxCtx.restore();
  }

  function render3DNeonGrid(aPulse) {
    const horizon = H * (0.46 + (mouse.y - 0.5) * 0.1 * config.cameraParallax);
    const vanishX = W * (0.5 + (mouse.x - 0.5) * 0.25 * config.cameraParallax);
    const t = time * 1.6 * (config.speed3D || 1);

    fxCtx.save();
    // Glowing synth sun
    const sunR = Math.min(W, H) * (0.17 + aPulse * 0.04);
    const sunGrad = fxCtx.createLinearGradient(vanishX, horizon - sunR * 1.6, vanishX, horizon + sunR * 0.2);
    sunGrad.addColorStop(0, config.accentColor);
    sunGrad.addColorStop(0.55, config.primaryColor);
    sunGrad.addColorStop(1, 'rgba(0,0,0,0)');
    fxCtx.fillStyle = sunGrad;
    fxCtx.beginPath();
    fxCtx.arc(vanishX, horizon - sunR * 0.45, sunR, 0, Math.PI * 2);
    fxCtx.fill();

    // Perspective horizontal grid lines
    fxCtx.strokeStyle = hexToRgbaStr(config.secondaryColor, 0.55 + aPulse * 0.35);
    fxCtx.lineWidth = 1.3;
    const rows = 20;
    for (let i = 0; i < rows; i++) {
      const z = ((i - (t % 1)) / rows);
      if (z <= 0.01) continue;
      const y = horizon + Math.pow(z, 2.2) * (H - horizon);
      fxCtx.globalAlpha = Math.min(1, z * 1.3);
      fxCtx.beginPath();
      fxCtx.moveTo(0, y);
      fxCtx.lineTo(W, y);
      fxCtx.stroke();
    }

    // Perspective vertical meridians
    const cols = 18;
    for (let i = -cols; i <= cols; i++) {
      const spread = (i / cols) * W * 1.8;
      fxCtx.globalAlpha = 0.48;
      fxCtx.beginPath();
      fxCtx.moveTo(vanishX + spread * 0.06, horizon);
      fxCtx.lineTo(vanishX + spread, H + 10);
      fxCtx.stroke();
    }

    // Horizon glow beam
    const hg = fxCtx.createLinearGradient(0, horizon - 40, 0, horizon + 55);
    hg.addColorStop(0, 'rgba(0,0,0,0)');
    hg.addColorStop(0.5, hexToRgbaStr(config.accentColor, 0.45 + aPulse * 0.35));
    hg.addColorStop(1, 'rgba(0,0,0,0)');
    fxCtx.globalAlpha = 1;
    fxCtx.fillStyle = hg;
    fxCtx.fillRect(0, horizon - 40, W, 95);
    fxCtx.restore();
  }

  function render3DCrystals(dt, aPulse) {
    const cx = W * 0.5 + (mouse.x - 0.5) * 140 * config.cameraParallax;
    const cy = H * 0.5 + (mouse.y - 0.5) * 110 * config.cameraParallax;
    const spd = config.speed3D || 1;
    const verts = [[0,1,0],[0,-1,0],[1,0,0],[-1,0,0],[0,0,1],[0,0,-1]];
    const edges = [[0,2],[0,3],[0,4],[0,5],[1,2],[1,3],[1,4],[1,5],[2,4],[4,3],[3,5],[5,2]];

    fxCtx.save();
    fxCtx.globalCompositeOperation = 'lighter';
    for (let idx = 0; idx < crystals.length; idx++) {
      const c = crystals[idx];
      c.angle += dt * c.speed * 0.45 * spd;
      c.rotX += dt * 0.55 * spd;
      c.rotY += dt * 0.72 * spd;

      const ox = Math.cos(c.angle) * c.orbitR;
      const oz = Math.sin(c.angle) * c.orbitR;
      const scale = (c.size * (1 + aPulse * 0.25)) * (620 / (620 + oz + 220));
      const sx = cx + ox * (620 / (620 + oz + 220));
      const sy = cy + (c.yOff + Math.sin(time * 1.1 + idx) * 24) * (620 / (620 + oz + 220));

      const cosX = Math.cos(c.rotX), sinX = Math.sin(c.rotX);
      const cosY = Math.cos(c.rotY), sinY = Math.sin(c.rotY);

      const proj = verts.map(([vx, vy, vz]) => {
        let x1 = vx * cosY - vz * sinY;
        let z1 = vx * sinY + vz * cosY;
        let y2 = vy * cosX - z1 * sinX;
        let z2 = vy * sinX + z1 * cosX;
        const p = 3.2 / (3.2 + z2 * 0.55);
        return [sx + x1 * scale * p, sy + y2 * scale * p];
      });

      const col = idx === 0 ? config.primaryColor : (idx % 2 === 0 ? config.secondaryColor : config.accentColor);
      const glow = fxCtx.createRadialGradient(sx, sy, 0, sx, sy, scale * 1.8);
      glow.addColorStop(0, hexToRgbaStr(col, 0.28 + aPulse * 0.2));
      glow.addColorStop(1, 'rgba(0,0,0,0)');
      fxCtx.fillStyle = glow;
      fxCtx.beginPath();
      fxCtx.arc(sx, sy, scale * 1.8, 0, Math.PI * 2);
      fxCtx.fill();

      fxCtx.strokeStyle = hexToRgbaStr(col, 0.85);
      fxCtx.lineWidth = idx === 0 ? 2.2 : 1.4;
      fxCtx.beginPath();
      for (const [a, b] of edges) {
        fxCtx.moveTo(proj[a][0], proj[a][1]);
        fxCtx.lineTo(proj[b][0], proj[b][1]);
      }
      fxCtx.stroke();
    }
    fxCtx.restore();
  }

  function renderLighting(aPulse) {
    if (!config.lightingEnabled) return;
    fxCtx.save();
    fxCtx.globalCompositeOperation = 'screen';
    const count = Math.max(0, Math.min(6, config.lightOrbCount || 0));
    const cols = [config.primaryColor, config.secondaryColor, config.accentColor];
    for (let i = 0; i < count; i++) {
      const ang = time * (0.22 + i * 0.09) + i * 2.1;
      const lx = W * (0.5 + Math.cos(ang) * 0.34);
      const ly = H * (0.5 + Math.sin(ang * 0.85) * 0.28);
      const r = Math.min(W, H) * (0.28 + 0.08 * Math.sin(time + i) + aPulse * 0.14);
      const g = fxCtx.createRadialGradient(lx, ly, 0, lx, ly, r);
      const intensity = Math.min(0.95, config.lightIntensity * (0.45 + aPulse * 0.45));
      g.addColorStop(0, hexToRgbaStr(cols[i % cols.length], intensity));
      g.addColorStop(1, 'rgba(0,0,0,0)');
      fxCtx.fillStyle = g;
      fxCtx.beginPath();
      fxCtx.arc(lx, ly, r, 0, Math.PI * 2);
      fxCtx.fill();
    }

    if (config.cursorGlowEnabled && config.mouseInteractive) {
      const mx = mouse.x * W, my = mouse.y * H;
      const r = (config.cursorGlowRadius || 260) * (1 + aPulse * 0.25);
      const cg = fxCtx.createRadialGradient(mx, my, 0, mx, my, r);
      cg.addColorStop(0, hexToRgbaStr(config.cursorGlowColor, 0.34 * config.lightIntensity));
      cg.addColorStop(1, 'rgba(0,0,0,0)');
      fxCtx.fillStyle = cg;
      fxCtx.beginPath();
      fxCtx.arc(mx, my, r, 0, Math.PI * 2);
      fxCtx.fill();
    }
    fxCtx.restore();
  }

  function renderParticles(dt, aPulse) {
    const preset = config.particlePreset;
    if (!preset || preset === 'none') return;
    const spd = (config.particleSpeed || 1) * (1 + aPulse * 0.35);
    const sz = config.particleSize || 1;
    const mx = mouse.x * W, my = mouse.y * H;
    const force = config.mouseInteractive ? (config.particleMouseForce || 0) : 0;

    fxCtx.save();
    if (preset === 'embers' || preset === 'fireflies' || preset === 'bokeh') {
      fxCtx.globalCompositeOperation = 'lighter';
    }

    for (let i = 0; i < particles.length; i++) {
      const p = particles[i];
      p.phase += dt * 2.2;
      p.rot += p.vrot * dt;

      if (preset === 'snow' || preset === 'sakura' || preset === 'fireflies') {
        p.x += (p.vx + Math.sin(p.phase) * 28) * dt * spd;
        p.y += (p.vy + (preset === 'fireflies' ? Math.cos(p.phase * 0.8) * 24 : 0)) * dt * spd;
      } else {
        p.x += p.vx * dt * spd;
        p.y += p.vy * dt * spd;
      }

      // Mouse interaction repulsion/swirl
      if (force > 0.02) {
        const dx = p.x - mx, dy = p.y - my;
        const dist = Math.hypot(dx, dy);
        if (dist < 180 && dist > 1) {
          const push = ((180 - dist) / 180) * 180 * force * dt;
          p.x += (dx / dist) * push;
          p.y += (dy / dist) * push;
        }
      }

      // Wrap bounds
      if (p.y > H + 40) { p.y = -30; p.x = Math.random() * W; }
      if (p.y < -40) { p.y = H + 30; p.x = Math.random() * W; }
      if (p.x > W + 40) p.x = -30;
      if (p.x < -40) p.x = W + 30;

      const rad = p.size * sz;
      if (preset === 'rain') {
        fxCtx.strokeStyle = hexToRgbaStr(config.particleColor, p.alpha);
        fxCtx.lineWidth = rad;
        fxCtx.beginPath();
        fxCtx.moveTo(p.x, p.y);
        fxCtx.lineTo(p.x - 5, p.y + 24 * sz);
        fxCtx.stroke();
      } else if (preset === 'sakura') {
        fxCtx.save();
        fxCtx.translate(p.x, p.y);
        fxCtx.rotate(p.rot);
        fxCtx.fillStyle = hexToRgbaStr(config.particleColor, p.alpha);
        fxCtx.beginPath();
        fxCtx.ellipse(0, 0, rad, rad * 0.52, 0, 0, Math.PI * 2);
        fxCtx.fill();
        fxCtx.restore();
      } else if (preset === 'matrix') {
        fxCtx.fillStyle = hexToRgbaStr(config.particleColor, p.alpha);
        fxCtx.font = `600 ${Math.round(rad)}px Menlo, monospace`;
        fxCtx.fillText(p.char, p.x, p.y);
      } else if (preset === 'bokeh') {
        const g = fxCtx.createRadialGradient(p.x, p.y, 0, p.x, p.y, rad);
        g.addColorStop(0, hexToRgbaStr(config.particleColor, p.alpha));
        g.addColorStop(1, 'rgba(0,0,0,0)');
        fxCtx.fillStyle = g;
        fxCtx.beginPath();
        fxCtx.arc(p.x, p.y, rad, 0, Math.PI * 2);
        fxCtx.fill();
      } else if (preset === 'snow') {
        const g = fxCtx.createRadialGradient(p.x, p.y, 0, p.x, p.y, rad * 1.45);
        g.addColorStop(0, hexToRgbaStr(config.particleColor, p.alpha));
        g.addColorStop(0.55, hexToRgbaStr(config.particleColor, p.alpha * 0.65));
        g.addColorStop(1, 'rgba(255,255,255,0)');
        fxCtx.fillStyle = g;
        fxCtx.beginPath();
        fxCtx.arc(p.x, p.y, rad * 1.45, 0, Math.PI * 2);
        fxCtx.fill();
      } else {
        const twinkle = preset === 'fireflies' ? (0.4 + 0.6 * Math.abs(Math.sin(p.phase * 1.4))) : 1.0;
        fxCtx.fillStyle = hexToRgbaStr(config.particleColor, p.alpha * twinkle);
        fxCtx.beginPath();
        fxCtx.arc(p.x, p.y, rad, 0, Math.PI * 2);
        fxCtx.fill();
      }
    }
    fxCtx.restore();
  }

  function renderWaterRipples(dt) {
    if (!config.waterRipples || ripples.length === 0) return;
    fxCtx.save();
    fxCtx.globalCompositeOperation = 'screen';
    for (let i = ripples.length - 1; i >= 0; i--) {
      const r = ripples[i];
      r.radius += 165 * dt;
      r.alpha -= 0.58 * dt;
      if (r.alpha <= 0) {
        ripples.splice(i, 1);
        continue;
      }
      fxCtx.strokeStyle = hexToRgbaStr(config.secondaryColor, r.alpha * 0.65);
      fxCtx.lineWidth = 2.2;
      fxCtx.beginPath();
      fxCtx.arc(r.x, r.y, r.radius, 0, Math.PI * 2);
      fxCtx.stroke();

      fxCtx.strokeStyle = `rgba(255,255,255,${(r.alpha * 0.35).toFixed(3)})`;
      fxCtx.lineWidth = 1.0;
      fxCtx.beginPath();
      fxCtx.arc(r.x, r.y, r.radius * 0.72, 0, Math.PI * 2);
      fxCtx.stroke();
    }
    fxCtx.restore();
  }

  function renderAudioVisualizer() {
    if (!config.audioReactive || config.visualizerStyle === 'none' || config.visualizerStyle === 'ambientGlow') return;
    const sens = config.audioSensitivity || 1.0;
    fxCtx.save();
    fxCtx.globalCompositeOperation = 'lighter';

    if (config.visualizerStyle === 'bars') {
      const count = 48;
      const barW = (W * 0.64) / count;
      const startX = W * 0.18;
      const baseY = H - 36;
      for (let i = 0; i < count; i++) {
        const val = Math.min(1, (audioBands[i] || 0) * sens);
        const h = 6 + val * (H * 0.22);
        const grad = fxCtx.createLinearGradient(0, baseY - h, 0, baseY);
        grad.addColorStop(0, config.accentColor);
        grad.addColorStop(0.5, config.secondaryColor);
        grad.addColorStop(1, config.primaryColor);
        fxCtx.fillStyle = grad;
        fxCtx.fillRect(startX + i * barW + 2, baseY - h, Math.max(2, barW - 4), h);
      }
    } else if (config.visualizerStyle === 'ring') {
      const cx = W * 0.5, cy = H * 0.5;
      const baseR = Math.min(W, H) * 0.2;
      const count = 64;
      for (let i = 0; i < count; i++) {
        const a = (i / count) * Math.PI * 2 - Math.PI / 2;
        const val = Math.min(1, (audioBands[i] || 0) * sens);
        const len = 8 + val * (Math.min(W, H) * 0.16);
        fxCtx.strokeStyle = i % 2 === 0 ? config.secondaryColor : config.accentColor;
        fxCtx.lineWidth = 3;
        fxCtx.beginPath();
        fxCtx.moveTo(cx + Math.cos(a) * baseR, cy + Math.sin(a) * baseR);
        fxCtx.lineTo(cx + Math.cos(a) * (baseR + len), cy + Math.sin(a) * (baseR + len));
        fxCtx.stroke();
      }
    } else if (config.visualizerStyle === 'wave') {
      fxCtx.strokeStyle = config.secondaryColor;
      fxCtx.lineWidth = 3;
      fxCtx.beginPath();
      for (let i = 0; i < 64; i++) {
        const x = (i / 63) * W;
        const val = (audioBands[i] || 0) * sens;
        const y = H * 0.84 - Math.sin(i * 0.4 + time * 4) * (10 + val * 120);
        if (i === 0) fxCtx.moveTo(x, y); else fxCtx.lineTo(x, y);
      }
      fxCtx.stroke();
    }
    fxCtx.restore();
  }

  // --- Main Render Loop ---
  function tick(now) {
    requestAnimationFrame(tick);
    if (paused) return;

    const minDelta = 1000 / Math.max(10, fpsLimit || 60);
    if (now - lastFrameMs < minDelta - 1) return;
    const dt = Math.min(0.05, Math.max(0.001, (now - lastFrameMs) / 1000));
    lastFrameMs = now;
    time += dt;

    // Smooth mouse interpolation
    mouse.x += (mouse.tx - mouse.x) * Math.min(1, dt * 10);
    mouse.y += (mouse.ty - mouse.y) * Math.min(1, dt * 10);

    // Render all Steam Scene layers + masked WebGL shaders in ONE unified GPU pass (locked 60 FPS!)
    if (layerNodes.length > 0) {
      const pStrength = config.mouseInteractive ? (config.imageParallax || 16) : 0;
      const mxOff = (mouse.x - 0.5);
      const myOff = (mouse.y - 0.5);
      const spd = config.speed3D || 1.0;

      if (SteamFXGL) {
        SteamFXGL.beginFrame(hexToRgb(config.clearColor || '#000000'));
        for (let i = 0; i < layerNodes.length; i++) {
          const node = layerNodes[i];
          const l = node.data;
          if (node.videoEl) {
            const v = node.videoEl;
            if (!paused && v.paused && v.readyState >= 2) {
              v.play().catch(() => {});
            }
            if (v.readyState >= 2 && v.videoWidth > 0) {
              if (!node.glBaseTex) {
                node.glBaseTex = SteamFXGL.createTexFromSource(v, l.pixelated);
              } else {
                SteamFXGL.updateTexFromVideo(node.glBaseTex, v);
              }
            }
          }
          if (!node.glBaseTex) continue;

          const px = -mxOff * pStrength * (l.parallaxX || 0);
          const py = -myOff * pStrength * (l.parallaxY || 0);
          const cx = (l.centerX || 0.5) * sceneBoxW + px;
          const cy = (l.centerY || 0.5) * sceneBoxH + py;
          const hw = (l.widthRatio || 1) * sceneBoxW * 0.5;
          const hh = (l.heightRatio || 1) * sceneBoxH * 0.5;
          const rot = l.rotationRad || 0;
          const alpha = l.alpha ?? 1.0;

          SteamFXGL.drawLayer(
            node.glBaseTex, node.glEffects,
            cx, cy, hw, hh, rot, alpha,
            l.blendMode || 'normal', node.tintRGB,
            time, spd
          );
        }
      } else {
        for (let i = 0; i < layerNodes.length; i++) {
          const node = layerNodes[i];
          if (!node.el) continue;
          const l = node.data;
          const px = -mxOff * pStrength * (l.parallaxX || 0);
          const py = -myOff * pStrength * (l.parallaxY || 0);
          node.el.style.transform = `translate3d(${px.toFixed(2)}px, ${py.toFixed(2)}px, 0) rotate(${(l.rotationRad || 0).toFixed(4)}rad)`;
        }
      }

      // Tick & render authentic Wallpaper Engine particle emitters
      for (let i = 0; i < steamParticleSystems.length; i++) {
        const sys = steamParticleSystems[i];
        stepSteamParticleSystem(sys, dt, time, spd);
        renderSteamParticleSystem(sys, mxOff, myOff, pStrength);
      }
    }

    // Background image parallax + subtle breathing
    if (config.backgroundImageDataURL) {
      const px = config.mouseInteractive ? (mouse.x - 0.5) * -config.imageParallax : 0;
      const py = config.mouseInteractive ? (mouse.y - 0.5) * -config.imageParallax : 0;
      const sc = 1.01 + Math.sin(time * 0.7) * (config.imageBreathing || 0);
      bgImg.style.transform = `translate3d(${px.toFixed(1)}px, ${py.toFixed(1)}px, 0) scale(${sc.toFixed(4)})`;
    }

    const aPulse = config.audioReactive ? Math.min(1.5, audioLevel * (config.audioSensitivity || 1)) : 0;

    // 1. WebGL 3D Shader Layer (only runs when 3D shader is enabled)
    if (config.mode3D === 'aurora') {
      renderWebGLShader(glProgAurora);
    } else if (config.mode3D === 'liquidMesh') {
      renderWebGLShader(glProgLiquid);
    }

    // 2. Canvas2D Composite Layer (only runs when 2D FX / particles / lighting / script are enabled)
    if (needsFX2DCanvas()) {
      fxCtx.clearRect(0, 0, W, H);

      if (config.mode3D === 'starfield') render3DStarfield(dt, aPulse);
      else if (config.mode3D === 'neonGrid') render3DNeonGrid(aPulse);
      else if (config.mode3D === 'crystals') render3DCrystals(dt, aPulse);

      renderLighting(aPulse);
      renderWaterRipples(dt);
      renderParticles(dt, aPulse);
      renderAudioVisualizer();

      // 3. Custom User Script Layer
      if (customFn) {
        try {
          customFn(fxCtx, {
            time, dt, width: W, height: H,
            mouse: { x: mouse.x * W, y: mouse.y * H, nx: mouse.x, ny: mouse.y, down: mouse.down },
            audioLevel: aPulse,
            bands: audioBands
          });
        } catch (e) {}
      }
    }
  }

  // --- Native Swift <-> Scene Engine Bridge ---
  window.auraScene = {
    applyConfig(newCfg) {
      Object.assign(config, newCfg);
      applyStaticConfig();
      updateClock();
    },
    dispose() {
      paused = true;
      for (const n of layerNodes) {
        if (n.videoEl) {
          try { n.videoEl.pause(); n.videoEl.src = ''; n.videoEl.remove(); } catch(e) {}
        }
        if (SteamFXGL) {
          if (n.glBaseTex) SteamFXGL.deleteTex(n.glBaseTex);
          if (n.glEffects) {
            for (const fx of n.glEffects) {
              if (fx.maskTex) SteamFXGL.deleteTex(fx.maskTex);
              if (fx.flowTex) SteamFXGL.deleteTex(fx.flowTex);
            }
          }
        }
      }
      layerNodes = [];
      for (const sys of steamParticleSystems) {
        sys.canvas.width = 1; sys.canvas.height = 1;
      }
      steamParticleSystems = [];
      if (SteamFXGL) SteamFXGL.disposeAll();
      glCanvas.width = 1; glCanvas.height = 1;
      fxCanvas.width = 1; fxCanvas.height = 1;
      if (gl) {
        const ext = gl.getExtension('WEBGL_lose_context');
        if (ext) ext.loseContext();
      }
    },
    setPaused(p) {
      paused = !!p;
      for (const node of layerNodes) {
        if (node.videoEl) {
          if (paused) node.videoEl.pause(); else node.videoEl.play().catch(() => {});
        }
      }
    },
    setFPS(f) {
      fpsLimit = Math.max(10, Math.min(120, f || 60));
    },
    onMouse(nx, ny, down, isClick) {
      mouse.tx = nx;
      mouse.ty = ny;
      mouse.down = !!down;
      if (config.waterRipples && (isClick || Math.random() < 0.14)) {
        if (ripples.length < 28) {
          ripples.push({ x: nx * W, y: ny * H, radius: 6, alpha: isClick ? 0.95 : 0.45 });
        }
      }
    },
    onAudio(level, bands) {
      audioLevel = level || 0;
      if (Array.isArray(bands)) audioBands = bands;
    }
  };

  // Also support direct pointer movement inside Scene Editor preview
  window.addEventListener('pointermove', (e) => {
    window.auraScene.onMouse(e.clientX / Math.max(1, W), e.clientY / Math.max(1, H), e.buttons > 0, false);
  });
  window.addEventListener('pointerdown', (e) => {
    window.auraScene.onMouse(e.clientX / Math.max(1, W), e.clientY / Math.max(1, H), true, true);
  });

  applyStaticConfig();
  initParticles();
  updateClock();
  requestAnimationFrame(tick);
})();
</script>
</body>
</html>
"""#
}
