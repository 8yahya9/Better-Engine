import Foundation

enum BuiltInPresets {
    static let nebulaID = UUID(uuidString: "11111111-1111-1111-1111-111111110001")!
    static let synthwaveID = UUID(uuidString: "11111111-1111-1111-1111-111111110002")!
    static let crystalID = UUID(uuidString: "11111111-1111-1111-1111-111111110003")!
    static let zenSakuraID = UUID(uuidString: "11111111-1111-1111-1111-111111110004")!
    static let warpStarID = UUID(uuidString: "11111111-1111-1111-1111-111111110005")!

    static let webClockID = UUID(uuidString: "22222222-2222-2222-2222-222222220001")!
    static let webConstellationID = UUID(uuidString: "22222222-2222-2222-2222-222222220002")!
    static let webMatrixID = UUID(uuidString: "22222222-2222-2222-2222-222222220003")!

    static let sampleVideoID = UUID(uuidString: "33333333-3333-3333-3333-333333330001")!

    static func makeDefaultWallpapers(sampleVideoPath: String?) -> [WallpaperItem] {
        var list: [WallpaperItem] = [
            // 1. Scene: Aurora Nebula (3D WebGL Shader + Bokeh + Volumetric Lighting + Audio Reactive)
            WallpaperItem(
                id: nebulaID,
                name: "Aurora Nebula 3D",
                subtitle: "Volumetric WebGL aurora, dynamic light orbs, bokeh & audio pulse",
                type: .scene,
                isBuiltIn: true,
                isFavorite: true,
                tags: ["3D", "Aurora", "Audio Reactive", "Interactive"],
                previewGradient: ["#080d22", "#3b1c7a", "#00b4d8"],
                hasNativeMouseTracking: true,
                sceneConfig: SceneConfig(
                    gradientColorA: "#070b1a",
                    gradientColorB: "#170e3b",
                    gradientColorC: "#052030",
                    gradientAngle: 140,
                    mode3D: .auroraShader,
                    primaryColor: "#7c5cff",
                    secondaryColor: "#00e5ff",
                    accentColor: "#ff4fd8",
                    speed3D: 1.0,
                    cameraParallax: 0.7,
                    particlePreset: .bokeh,
                    particleCount: 75,
                    particleSpeed: 0.8,
                    particleSize: 1.0,
                    particleColor: "#8ef6ff",
                    particleMouseForce: 0.75,
                    lightingEnabled: true,
                    lightOrbCount: 3,
                    lightIntensity: 0.65,
                    cursorGlowEnabled: true,
                    cursorGlowColor: "#48f0ff",
                    cursorGlowRadius: 270,
                    vignetteStrength: 0.45,
                    audioReactive: true,
                    audioSensitivity: 1.2,
                    visualizerStyle: .ambientGlow
                )
            ),

            // 2. Scene: Cyber Synthwave 3D (3D Grid + Neon Rain + Audio Spectrum Bars)
            WallpaperItem(
                id: synthwaveID,
                name: "Cyber Synthwave Horizon",
                subtitle: "3D retro terrain, neon rain, cursor lighting & spectrum bars",
                type: .scene,
                isBuiltIn: true,
                isFavorite: true,
                tags: ["3D", "Synthwave", "Audio Visualizer", "Neon"],
                previewGradient: ["#120324", "#5c0f6e", "#ff2a85"],
                hasNativeMouseTracking: true,
                sceneConfig: SceneConfig(
                    gradientColorA: "#0b021a",
                    gradientColorB: "#250642",
                    gradientColorC: "#100626",
                    gradientAngle: 180,
                    mode3D: .neonGrid,
                    primaryColor: "#b829ff",
                    secondaryColor: "#00f0ff",
                    accentColor: "#ff2a85",
                    speed3D: 1.15,
                    cameraParallax: 0.8,
                    particlePreset: .rain,
                    particleCount: 110,
                    particleSpeed: 1.1,
                    particleSize: 1.0,
                    particleColor: "#7bf6ff",
                    particleMouseForce: 0.45,
                    lightingEnabled: true,
                    lightOrbCount: 2,
                    lightIntensity: 0.55,
                    cursorGlowEnabled: true,
                    cursorGlowColor: "#ff3ca6",
                    cursorGlowRadius: 240,
                    vignetteStrength: 0.5,
                    audioReactive: true,
                    audioSensitivity: 1.35,
                    visualizerStyle: .bars
                )
            ),

            // 3. Scene: Crystal Orbit 3D (3D Geometric Crystals + Radial Audio Ring + Embers)
            WallpaperItem(
                id: crystalID,
                name: "Crystal Orbit 3D",
                subtitle: "Interactive 3D wireframe polyhedra, floating embers & audio ring",
                type: .scene,
                isBuiltIn: true,
                isFavorite: false,
                tags: ["3D", "Geometry", "Audio Ring", "Interactive"],
                previewGradient: ["#0a0f1e", "#1e3a5f", "#f97316"],
                hasNativeMouseTracking: true,
                sceneConfig: SceneConfig(
                    gradientColorA: "#070a14",
                    gradientColorB: "#101b38",
                    gradientColorC: "#1c1026",
                    gradientAngle: 125,
                    mode3D: .crystalOrbit,
                    primaryColor: "#38bdf8",
                    secondaryColor: "#a855f7",
                    accentColor: "#fb923c",
                    speed3D: 0.95,
                    cameraParallax: 0.9,
                    particlePreset: .embers,
                    particleCount: 85,
                    particleSpeed: 0.9,
                    particleSize: 1.0,
                    particleColor: "#fbbf24",
                    particleMouseForce: 0.85,
                    lightingEnabled: true,
                    lightOrbCount: 3,
                    lightIntensity: 0.6,
                    cursorGlowEnabled: true,
                    cursorGlowColor: "#38bdf8",
                    cursorGlowRadius: 260,
                    vignetteStrength: 0.45,
                    audioReactive: true,
                    audioSensitivity: 1.25,
                    visualizerStyle: .ring
                )
            ),

            // 4. Scene: Sakura Water Ripples (2D + Liquid Shader + Mouse Ripples + Petals + Clock)
            WallpaperItem(
                id: zenSakuraID,
                name: "Sakura Midnight Pond",
                subtitle: "Mouse-reactive water ripples, drifting sakura petals & ambient clock",
                type: .scene,
                isBuiltIn: true,
                isFavorite: true,
                tags: ["2D", "Interactive", "Ripples", "Sakura", "Clock"],
                previewGradient: ["#120c22", "#3b1745", "#ec4899"],
                hasNativeMouseTracking: true,
                sceneConfig: SceneConfig(
                    gradientColorA: "#0d091a",
                    gradientColorB: "#241133",
                    gradientColorC: "#101c33",
                    gradientAngle: 150,
                    waterRipples: true,
                    mode3D: .liquidMesh,
                    primaryColor: "#4c1d95",
                    secondaryColor: "#ec4899",
                    accentColor: "#f9a8d4",
                    speed3D: 0.65,
                    cameraParallax: 0.5,
                    particlePreset: .sakura,
                    particleCount: 65,
                    particleSpeed: 0.85,
                    particleSize: 1.1,
                    particleColor: "#fbcfe8",
                    particleMouseForce: 0.95,
                    lightingEnabled: true,
                    lightOrbCount: 2,
                    lightIntensity: 0.48,
                    cursorGlowEnabled: true,
                    cursorGlowColor: "#f472b6",
                    cursorGlowRadius: 220,
                    vignetteStrength: 0.48,
                    audioReactive: true,
                    audioSensitivity: 0.9,
                    visualizerStyle: .ambientGlow,
                    showClockWidget: true
                )
            ),

            // 5. Scene: Hyperspace Starfield 3D
            WallpaperItem(
                id: warpStarID,
                name: "Hyperspace Warp 3D",
                subtitle: "Deep space 3D starfield tunnel steered by your cursor",
                type: .scene,
                isBuiltIn: true,
                isFavorite: false,
                tags: ["3D", "Space", "Interactive"],
                previewGradient: ["#020617", "#0f172a", "#0ea5e9"],
                hasNativeMouseTracking: true,
                sceneConfig: SceneConfig(
                    gradientColorA: "#02040d",
                    gradientColorB: "#09112b",
                    gradientColorC: "#030714",
                    gradientAngle: 180,
                    mode3D: .starfield,
                    primaryColor: "#60a5fa",
                    secondaryColor: "#22d3ee",
                    accentColor: "#c084fc",
                    speed3D: 1.2,
                    cameraParallax: 1.0,
                    particlePreset: .fireflies,
                    particleCount: 45,
                    particleSpeed: 0.6,
                    particleSize: 0.9,
                    particleColor: "#93c5fd",
                    particleMouseForce: 0.6,
                    lightingEnabled: true,
                    lightOrbCount: 2,
                    lightIntensity: 0.4,
                    cursorGlowEnabled: true,
                    cursorGlowColor: "#38bdf8",
                    cursorGlowRadius: 240,
                    vignetteStrength: 0.6,
                    audioReactive: true,
                    audioSensitivity: 1.4,
                    visualizerStyle: .ambientGlow
                )
            ),

            // 6. Web: Frosted Glass Clock & Audio Visualizer Widget
            WallpaperItem(
                id: webClockID,
                name: "Frosted Glass Clock & Audio",
                subtitle: "Interactive HTML5/CSS/JS clock widget with live audio spectrum & 3D tilt",
                type: .web,
                isBuiltIn: true,
                isFavorite: true,
                tags: ["Web", "Widget", "Clock", "Audio Reactive"],
                inlineHTML: webClockHTML,
                previewGradient: ["#0f172a", "#1e293b", "#06b6d4"],
                hasNativeMouseTracking: true
            ),

            // 7. Web: Interactive Particle Constellation Toy (Mini-Game / Physics Sandbox)
            WallpaperItem(
                id: webConstellationID,
                name: "Quantum Constellation Sandbox",
                subtitle: "Interactive HTML5 Canvas physics web — move & click to trigger energy waves",
                type: .web,
                isBuiltIn: true,
                isFavorite: false,
                tags: ["Web", "Interactive", "Physics", "Mini-Game"],
                inlineHTML: webConstellationHTML,
                previewGradient: ["#090d16", "#132a4a", "#14b8a6"],
                hasNativeMouseTracking: true
            ),

            // 8. Web: Matrix Digital Rain
            WallpaperItem(
                id: webMatrixID,
                name: "Cyber Matrix Rain",
                subtitle: "Interactive green/cyan cascading code rain with cursor distortion",
                type: .web,
                isBuiltIn: true,
                isFavorite: false,
                tags: ["Web", "Matrix", "Code"],
                inlineHTML: webMatrixHTML,
                previewGradient: ["#020a04", "#063b1c", "#22c55e"],
                hasNativeMouseTracking: true
            )
        ]

        if let videoPath = sampleVideoPath {
            list.append(
                WallpaperItem(
                    id: sampleVideoID,
                    name: "Prism Wave Loop (Sample Video)",
                    subtitle: "Seamless 60fps H.264 MP4 hardware-decoded video wallpaper",
                    type: .video,
                    isBuiltIn: true,
                    isFavorite: false,
                    tags: ["Video", "MP4", "Loop"],
                    filePath: videoPath,
                    previewGradient: ["#1e1b4b", "#7e22ce", "#06b6d4"],
                    hasNativeMouseTracking: false
                )
            )
        }

        return list
    }

    // MARK: - Built-in Web Wallpaper HTML Sources

    private static let webClockHTML: String = #"""
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
  *{margin:0;padding:0;box-sizing:border-box}
  html,body{width:100%;height:100%;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display",sans-serif;background:#070b14;color:#fff;}
  canvas#bg{position:fixed;inset:0;width:100%;height:100%;}
  .wrap{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;perspective:1100px;}
  .card{
    padding:42px 68px;border-radius:30px;text-align:center;
    background:rgba(255,255,255,0.06);
    border:1px solid rgba(255,255,255,0.16);
    backdrop-filter:blur(26px);-webkit-backdrop-filter:blur(26px);
    box-shadow:0 30px 90px rgba(0,0,0,0.45), inset 0 1px 0 rgba(255,255,255,0.2);
    transition:transform 0.12s ease-out;
  }
  .time{font-size:clamp(54px,8vw,120px);font-weight:700;letter-spacing:-0.04em;line-height:1;}
  .sec{font-size:0.35em;opacity:0.6;font-weight:500;vertical-align:top;margin-left:6px;}
  .date{margin-top:12px;font-size:clamp(14px,1.5vw,21px);letter-spacing:0.18em;text-transform:uppercase;color:rgba(220,240,255,0.78);}
  canvas#viz{margin-top:26px;width:360px;max-width:70vw;height:56px;display:block;margin-left:auto;margin-right:auto;}
</style></head><body>
<canvas id="bg"></canvas>
<div class="wrap">
  <div class="card" id="card">
    <div class="time"><span id="hm">00:00</span><span class="sec" id="sc">00</span></div>
    <div class="date" id="dt">LOADING</div>
    <canvas id="viz" width="360" height="56"></canvas>
  </div>
</div>
<script>
  const bg = document.getElementById('bg'), bctx = bg.getContext('2d');
  const viz = document.getElementById('viz'), vctx = viz.getContext('2d');
  const card = document.getElementById('card');
  let W = innerWidth, H = innerHeight, DPR = Math.min(window.devicePixelRatio || 1, 3), t = 0, bands = new Array(64).fill(0);
  let mx = 0.5, my = 0.5;
  function resize(){
    DPR = Math.min(window.devicePixelRatio || 1, 3);
    W = innerWidth; H = innerHeight;
    bg.width = Math.floor(W * DPR); bg.height = Math.floor(H * DPR);
    bctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    viz.width = Math.floor(360 * DPR); viz.height = Math.floor(56 * DPR);
    vctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  }
  addEventListener('resize', resize); resize();
  addEventListener('mousemove', e => {
    mx = e.clientX / Math.max(1, W); my = e.clientY / Math.max(1, H);
    card.style.transform = `rotateY(${(mx-0.5)*16}deg) rotateX(${(0.5-my)*14}deg)`;
  });
  if (window.wallpaperRegisterAudioListener) {
    window.wallpaperRegisterAudioListener(arr => { for(let i=0;i<64;i++) bands[i]=arr[i]||0; });
  }
  function updateClock(){
    const d = new Date();
    document.getElementById('hm').textContent = String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0');
    document.getElementById('sc').textContent = String(d.getSeconds()).padStart(2,'0');
    document.getElementById('dt').textContent = d.toLocaleDateString(undefined,{weekday:'long',month:'long',day:'numeric'});
  }
  setInterval(updateClock, 500); updateClock();
  function draw(){
    requestAnimationFrame(draw);
    if (window.__auraPaused) return;
    t += 0.008;
    bctx.fillStyle = '#070b14'; bctx.fillRect(0,0,W,H);
    const orbs = [
      [W*(0.28+Math.sin(t)*0.15), H*(0.35+Math.cos(t*0.8)*0.12), Math.max(W,H)*0.45, 'rgba(99,102,241,0.34)'],
      [W*(0.72+Math.cos(t*0.9)*0.14), H*(0.62+Math.sin(t*0.7)*0.14), Math.max(W,H)*0.42, 'rgba(6,182,212,0.30)'],
      [W*(0.5+Math.sin(t*1.2)*0.2), H*(0.5+Math.cos(t*1.1)*0.18), Math.max(W,H)*0.36, 'rgba(236,72,153,0.22)']
    ];
    bctx.globalCompositeOperation = 'screen';
    for (const [x,y,r,c] of orbs){
      const g = bctx.createRadialGradient(x,y,0,x,y,r);
      g.addColorStop(0,c); g.addColorStop(1,'rgba(0,0,0,0)');
      bctx.fillStyle = g; bctx.beginPath(); bctx.arc(x,y,r,0,Math.PI*2); bctx.fill();
    }
    bctx.globalCompositeOperation = 'source-over';

    vctx.clearRect(0,0,360,56);
    const n = 36, bw = 360 / n;
    for(let i=0;i<n;i++){
      const v = Math.max(0.08, Math.min(1, (bands[i]||0)*1.3));
      const h = v * 56;
      const g = vctx.createLinearGradient(0,56-h,0,56);
      g.addColorStop(0,'#22d3ee'); g.addColorStop(1,'#818cf8');
      vctx.fillStyle = g;
      vctx.beginPath();
      vctx.roundRect(i*bw+2, (56-h)/2, bw-4, h, 4);
      vctx.fill();
    }
  }
  draw();
</script></body></html>
"""#

    private static let webConstellationHTML: String = #"""
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
  html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#060a14;}
  canvas{display:block;width:100vw;height:100vh;}
</style></head><body><canvas id="c"></canvas><script>
  const c = document.getElementById('c'), ctx = c.getContext('2d');
  let W, H, DPR = Math.min(window.devicePixelRatio || 1, 3), nodes = [], pulses = [], mx = -999, my = -999, audio = 0;
  function resize(){
    DPR = Math.min(window.devicePixelRatio || 1, 3);
    W = innerWidth; H = innerHeight;
    c.width = Math.floor(W * DPR); c.height = Math.floor(H * DPR);
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  }
  addEventListener('resize', resize); resize();
  for(let i=0;i<115;i++){
    nodes.push({x:Math.random()*W, y:Math.random()*H, vx:(Math.random()-0.5)*1.1, vy:(Math.random()-0.5)*1.1, r:2+Math.random()*2.5, h:175+Math.random()*110});
  }
  addEventListener('mousemove', e => { mx = e.clientX; my = e.clientY; });
  addEventListener('click', e => { pulses.push({x:e.clientX, y:e.clientY, r:10, a:0.9}); });
  if (window.wallpaperRegisterAudioListener) {
    window.wallpaperRegisterAudioListener(arr => {
      let s=0; for(let i=0;i<16;i++) s+=arr[i]||0; audio = s/16;
    });
  }
  function loop(){
    requestAnimationFrame(loop);
    if (window.__auraPaused) return;
    ctx.fillStyle = 'rgba(6,10,20,0.22)'; ctx.fillRect(0,0,W,H);
    const linkDist = 145 + audio * 65;

    for (let i=pulses.length-1;i>=0;i--){
      const p = pulses[i]; p.r += 10; p.a -= 0.018;
      if (p.a <= 0){ pulses.splice(i,1); continue; }
      ctx.strokeStyle = `rgba(56,189,248,${p.a})`; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(p.x,p.y,p.r,0,Math.PI*2); ctx.stroke();
      for(const n of nodes){
        const dx = n.x-p.x, dy = n.y-p.y, d = Math.hypot(dx,dy);
        if (Math.abs(d-p.r) < 30 && d > 1){ n.vx += (dx/d)*0.35; n.vy += (dy/d)*0.35; }
      }
    }

    for(let i=0;i<nodes.length;i++){
      const n = nodes[i];
      n.x += n.vx; n.y += n.vy;
      n.vx *= 0.992; n.vy *= 0.992;
      if (Math.hypot(n.vx,n.vy) < 0.35){ n.vx += (Math.random()-0.5)*0.12; n.vy += (Math.random()-0.5)*0.12; }
      const mdx = n.x-mx, mdy = n.y-my, md = Math.hypot(mdx,mdy);
      if (md < 180 && md > 1){ n.vx += (mdx/md)*0.14; n.vy += (mdy/md)*0.14; }
      if (n.x<0||n.x>W) n.vx*=-1;
      if (n.y<0||n.y>H) n.vy*=-1;

      for(let j=i+1;j<nodes.length;j++){
        const m = nodes[j], d = Math.hypot(n.x-m.x, n.y-m.y);
        if (d < linkDist){
          const a = (1 - d/linkDist) * 0.52;
          ctx.strokeStyle = `hsla(${n.h},90%,65%,${a})`; ctx.lineWidth = 1.1;
          ctx.beginPath(); ctx.moveTo(n.x,n.y); ctx.lineTo(m.x,m.y); ctx.stroke();
        }
      }
      ctx.fillStyle = `hsl(${n.h},95%,72%)`;
      ctx.beginPath(); ctx.arc(n.x,n.y,n.r*(1+audio*0.5),0,Math.PI*2); ctx.fill();
    }
  }
  loop();
</script></body></html>
"""#

    private static let webMatrixHTML: String = #"""
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
  html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#010804;}
  canvas{display:block;width:100vw;height:100vh;}
</style></head><body><canvas id="c"></canvas><script>
  const c = document.getElementById('c'), ctx = c.getContext('2d');
  let W, H, DPR = Math.min(window.devicePixelRatio || 1, 3), cols, drops, fontSize = 18, mx = -999, my = -999;
  const chars = "アイウエオカキクケコサシスセソタチツテトナニヌネノ0123456789ABCDEF";
  function resize(){
    DPR = Math.min(window.devicePixelRatio || 1, 3);
    W = innerWidth; H = innerHeight;
    c.width = Math.floor(W * DPR); c.height = Math.floor(H * DPR);
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    cols = Math.ceil(W / fontSize);
    drops = Array.from({length:cols}, () => Math.random() * -50);
  }
  addEventListener('resize', resize); resize();
  addEventListener('mousemove', e => { mx = e.clientX; my = e.clientY; });
  function draw(){
    requestAnimationFrame(draw);
    if (window.__auraPaused) return;
    ctx.fillStyle = 'rgba(1,10,5,0.08)';
    ctx.fillRect(0,0,W,H);
    ctx.font = `600 ${fontSize}px Menlo, monospace`;
    for(let i=0;i<cols;i++){
      const x = i * fontSize, y = drops[i] * fontSize;
      const dist = Math.hypot(x-mx, y-my);
      const near = dist < 130;
      const ch = chars[Math.floor(Math.random()*chars.length)];
      ctx.fillStyle = near ? '#67e8f9' : (Math.random() > 0.94 ? '#bbf7d0' : '#22c55e');
      ctx.fillText(ch, x, y);
      if (y > H && Math.random() > 0.975) drops[i] = 0;
      drops[i] += near ? 0.45 : 0.72;
    }
  }
  draw();
</script></body></html>
"""#
}
