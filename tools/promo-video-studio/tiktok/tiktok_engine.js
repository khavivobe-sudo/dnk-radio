import * as THREE from 'three';

const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOutCubic = (t) => 1 - Math.pow(1 - clamp(t), 3);
const easeOutBack = (t) => {
  const x = clamp(t);
  const c1 = 1.70158;
  const c3 = c1 + 1;
  return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2);
};

function roundRectPath(ctx, x, y, w, h, r) {
  const rr = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + rr, y);
  ctx.arcTo(x + w, y, x + w, y + h, rr);
  ctx.arcTo(x + w, y + h, x, y + h, rr);
  ctx.arcTo(x, y + h, x, y, rr);
  ctx.arcTo(x, y, x + w, y, rr);
  ctx.closePath();
}

function drawImageCover(ctx, img, x, y, w, h) {
  const ir = img.width / img.height;
  const r = w / h;
  let dw, dh;
  if (ir > r) {
    dh = h;
    dw = dh * ir;
  } else {
    dw = w;
    dh = dw / ir;
  }
  ctx.drawImage(img, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh);
}

function drawImageContain(ctx, img, x, y, w, h, pad = 20) {
  const aw = w - pad * 2;
  const ah = h - pad * 2;
  const ir = img.width / img.height;
  const r = aw / ah;
  let dw, dh;
  if (ir > r) {
    dw = aw;
    dh = dw / ir;
  } else {
    dh = ah;
    dw = dh * ir;
  }
  ctx.drawImage(img, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh);
}

function loadImage(url) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error(`Failed to load image: ${url}`));
    img.src = url;
  });
}

function makeGlowSpriteTexture() {
  const c = document.createElement('canvas');
  c.width = 128;
  c.height = 128;
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  grad.addColorStop(0, 'rgba(255, 246, 220, 1)');
  grad.addColorStop(0.28, 'rgba(232, 192, 105, 0.72)');
  grad.addColorStop(0.65, 'rgba(212, 162, 76, 0.16)');
  grad.addColorStop(1, 'rgba(8, 6, 10, 0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 128, 128);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function bakePhoneScreenTexture(img, filename) {
  const W = 540;
  const H = 1140;
  const c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  const ctx = c.getContext('2d');
  ctx.fillStyle = '#08060A';
  ctx.fillRect(0, 0, W, H);

  const aspect = img.width / img.height;
  ctx.save();
  roundRectPath(ctx, 8, 8, W - 16, H - 16, 38);
  ctx.clip();

  if (aspect > 1.1 && (filename.startsWith('e2e_') || filename.includes('chrome'))) {
    const stageFracW = img.width >= 1400 ? 0.40 : 0.455;
    const sw = Math.round(img.width * stageFracW);
    const sx = Math.round((img.width - sw) / 2);
    const sy = 12;
    const sh = img.height - 24;
    ctx.save();
    ctx.globalAlpha = 0.35;
    ctx.filter = 'blur(18px)';
    drawImageCover(ctx, img, 0, 0, W, H);
    ctx.restore();
    const dw = W - 16;
    const dh = Math.round(dw * (sh / sw));
    const dy = Math.round((H - dh) / 2);
    ctx.drawImage(img, sx, sy, sw, sh, 8, dy, dw, dh);
  } else if (aspect >= 0.72 && aspect <= 1.25) {
    ctx.save();
    ctx.globalAlpha = 0.28;
    ctx.filter = 'blur(22px)';
    drawImageCover(ctx, img, 0, 0, W, H);
    ctx.restore();
    drawImageContain(ctx, img, 12, 12, W - 24, H - 24, filename === 'app_icon.png' ? 88 : 16);
  } else {
    drawImageCover(ctx, img, 8, 8, W - 16, H - 16);
  }

  const sheen = ctx.createLinearGradient(0, 0, W, H * 0.42);
  sheen.addColorStop(0, 'rgba(255, 240, 203, 0.11)');
  sheen.addColorStop(0.55, 'rgba(255, 255, 255, 0)');
  ctx.fillStyle = sheen;
  ctx.fillRect(8, 8, W - 16, H * 0.42);
  ctx.restore();

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function bakeHeroArtTexture(img) {
  const W = 1024;
  const H = 576;
  const c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  const ctx = c.getContext('2d');
  ctx.fillStyle = '#08060A';
  ctx.fillRect(0, 0, W, H);
  ctx.save();
  ctx.globalAlpha = 0.88;
  drawImageCover(ctx, img, 0, 0, W, H);
  ctx.restore();
  const grad = ctx.createRadialGradient(W * 0.5, H * 0.48, 80, W * 0.5, H * 0.5, W * 0.65);
  grad.addColorStop(0, 'rgba(8,6,10,0.20)');
  grad.addColorStop(1, 'rgba(8,6,10,0.92)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, W, H);

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

const STYLE_THEMES = {
  pov_night: {
    primary: '#F5C469',
    secondary: '#FB923C',
    glow: 0xf5c469,
    hookBg: 'rgba(22, 16, 30, 0.94)',
    hookText: '#FFF4D6',
    hookBorder: '#F5C469',
    hookTilt: -0.015,
    captionAccent: '#FFE08A',
  },
  hype_blast: {
    primary: '#FFE047',
    secondary: '#60A5FA',
    glow: 0xffe047,
    hookBg: '#FFE047',
    hookText: '#110D16',
    hookBorder: '#FFFFFF',
    hookTilt: -0.028,
    captionAccent: '#FFE047',
  },
  review_card: {
    primary: '#FBBF24',
    secondary: '#C084FC',
    glow: 0xfbbf24,
    hookBg: '#FFFFFF',
    hookText: '#140F1C',
    hookBorder: '#FBBF24',
    hookTilt: -0.018,
    captionAccent: '#FDE047',
  },
  romance_skit: {
    primary: '#FF8FB1',
    secondary: '#FDE68A',
    glow: 0xff8fb1,
    hookBg: 'rgba(255, 143, 177, 0.96)',
    hookText: '#1A0C14',
    hookBorder: '#FFF0F5',
    hookTilt: 0.018,
    captionAccent: '#FF9EBB',
  },
  epic_vietnam: {
    primary: '#F4CE74',
    secondary: '#EF4444',
    glow: 0xf4ce74,
    hookBg: 'rgba(32, 18, 12, 0.95)',
    hookText: '#FFE49E',
    hookBorder: '#F4CE74',
    hookTilt: 0.0,
    captionAccent: '#FFD166',
  },
  squad_fomo: {
    primary: '#FDE68A',
    secondary: '#FB7185',
    glow: 0xfb7185,
    hookBg: '#FFE047',
    hookText: '#140F1C',
    hookBorder: '#FB7185',
    hookTilt: -0.025,
    captionAccent: '#FDE68A',
  },
  cyber_secret: {
    primary: '#2DD4BF',
    secondary: '#E8C069',
    glow: 0x2dd4bf,
    hookBg: 'rgba(8, 24, 26, 0.95)',
    hookText: '#5EEAD4',
    hookBorder: '#2DD4BF',
    hookTilt: 0.0,
    captionAccent: '#5EEAD4',
  },
  fast_tutorial: {
    primary: '#FDE047',
    secondary: '#38BDF8',
    glow: 0xfde047,
    hookBg: '#FFFFFF',
    hookText: '#0F172A',
    hookBorder: '#FDE047',
    hookTilt: -0.02,
    captionAccent: '#FDE047',
  },
};

class TikTokSceneEngine {
  constructor() {
    this.width = 1080;
    this.height = 1920;
    this.timelines = null;
    this.spritesMeta = null;
    this.video = null;
    this.viz = null;
    this.images = new Map();
    this.screenTextures = new Map();
    this.artTexture = null;
    this.spriteImg = null;
    this.spriteInfo = null;
    this.ambientSpriteImg = null;
    this.ambientSpriteInfo = null;
    this.glCanvas = document.createElement('canvas');
    this.outCanvas = document.getElementById('out');
    this.outCtx = this.outCanvas.getContext('2d');
    this.renderer = null;
  }

  async bootstrap() {
    await document.fonts.ready;
    const [timelines, spritesMeta] = await Promise.all([
      fetch('/tiktok/tiktok_timelines.json').then((r) => r.json()),
      fetch('/tiktok/sprites/sprites_meta.json').then((r) => r.json()),
    ]);
    this.timelines = timelines;
    this.spritesMeta = spritesMeta;

    this.outCanvas.width = this.width;
    this.outCanvas.height = this.height;
    this.glCanvas.width = this.width;
    this.glCanvas.height = this.height;

    this.renderer = new THREE.WebGLRenderer({
      canvas: this.glCanvas,
      antialias: true,
      alpha: false,
      powerPreference: 'high-performance',
      preserveDrawingBuffer: true,
    });
    const gl = this.renderer.getContext();
    if (!gl) throw new Error('WEBGL2_INIT_FAILED');
    this.renderer.setSize(this.width, this.height, false);
    this.renderer.setPixelRatio(1);
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.16;
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;

    const iconFiles = ['app_icon.png', 'logo.png'];
    await Promise.all(
      iconFiles.map(async (f) => {
        const img = await loadImage(`/assets/screens/${f}`);
        this.images.set(f, img);
      }),
    );

    this._buildScene();
    return {
      videoCount: timelines.videos.length,
      webglRenderer: gl.getParameter(gl.RENDERER),
    };
  }

  _buildScene() {
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x08060a);
    this.scene.fog = new THREE.FogExp2(0x08060a, 0.032);

    this.camera = new THREE.PerspectiveCamera(48, this.width / this.height, 0.1, 120);
    this.camera.position.set(0, 0.2, 9.4);

    this.ambientLight = new THREE.AmbientLight(0xffe9c2, 0.92);
    this.scene.add(this.ambientLight);

    this.keyLight = new THREE.PointLight(0xffe0a3, 46, 30, 1.5);
    this.keyLight.position.set(3.2, 4.2, 5.5);
    this.scene.add(this.keyLight);

    this.rimLight = new THREE.PointLight(0xd4a24c, 38, 28, 1.4);
    this.rimLight.position.set(-4.0, -1.8, 3.2);
    this.scene.add(this.rimLight);

    this.accentLight = new THREE.PointLight(0x5eead4, 16, 22, 1.5);
    this.accentLight.position.set(0, 2.0, 2.5);
    this.scene.add(this.accentLight);

    this.bgPlaneMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.72,
      depthWrite: false,
    });
    this.bgPlane = new THREE.Mesh(new THREE.PlaneGeometry(34, 19.125), this.bgPlaneMat);
    this.bgPlane.position.set(0, 0, -10.5);
    this.scene.add(this.bgPlane);

    const glowTex = makeGlowSpriteTexture();
    const starCount = 380;
    const starPos = new Float32Array(starCount * 3);
    this.starSeeds = [];
    for (let i = 0; i < starCount; i++) {
      const x = (Math.random() - 0.5) * 20;
      const y = (Math.random() - 0.5) * 18;
      const z = -10 + Math.random() * 18;
      starPos[i * 3] = x;
      starPos[i * 3 + 1] = y;
      starPos[i * 3 + 2] = z;
      this.starSeeds.push({ x, y, z, speed: 0.35 + Math.random() * 0.85, phase: Math.random() * 6.28 });
    }
    this.starGeo = new THREE.BufferGeometry();
    this.starGeo.setAttribute('position', new THREE.BufferAttribute(starPos, 3));
    this.starMat = new THREE.PointsMaterial({
      size: 0.25,
      map: glowTex,
      transparent: true,
      opacity: 0.9,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
      color: 0xffe6a8,
    });
    this.stars = new THREE.Points(this.starGeo, this.starMat);
    this.scene.add(this.stars);

    this.haloGroup = new THREE.Group();
    this.halos = [];
    for (let i = 0; i < 3; i++) {
      const r = 1.9 + i * 0.55;
      const torus = new THREE.Mesh(
        new THREE.TorusGeometry(r, 0.02 + (2 - i) * 0.006, 16, 128),
        new THREE.MeshBasicMaterial({ color: 0xe8c069, transparent: true, opacity: 0.45, blending: THREE.AdditiveBlending }),
      );
      this.haloGroup.add(torus);
      this.halos.push(torus);
    }
    this.haloGroup.position.set(0, 0.2, -2.0);
    this.scene.add(this.haloGroup);

    // 3D Hero Smartphone Rig
    const goldMetal = new THREE.MeshStandardMaterial({
      color: 0xe8c069,
      metalness: 0.88,
      roughness: 0.22,
      emissive: 0x3b2608,
      emissiveIntensity: 0.35,
    });
    this.phoneGroup = new THREE.Group();
    const chassis = new THREE.Mesh(
      new THREE.BoxGeometry(1.98, 4.04, 0.14),
      new THREE.MeshStandardMaterial({ color: 0x16131c, metalness: 0.85, roughness: 0.22 }),
    );
    const rim = new THREE.Mesh(new THREE.BoxGeometry(2.04, 4.10, 0.09), goldMetal);
    this.screenMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    const screenMesh = new THREE.Mesh(new THREE.PlaneGeometry(1.86, 3.92), this.screenMat);
    screenMesh.position.z = 0.076;
    const screenBack = new THREE.Mesh(
      new THREE.PlaneGeometry(2.6, 4.8),
      new THREE.MeshBasicMaterial({ map: glowTex, transparent: true, opacity: 0.38, blending: THREE.AdditiveBlending, depthWrite: false }),
    );
    screenBack.position.z = -0.14;
    this.phoneGroup.add(rim, chassis, screenMesh, screenBack);
    this.scene.add(this.phoneGroup);

    // Clean dual-orbit security rings for cyber_secret (high readability, low bitrate bloat!)
    this.shieldGroup = new THREE.Group();
    const orbitRingA = new THREE.Mesh(
      new THREE.TorusGeometry(2.58, 0.028, 16, 128),
      new THREE.MeshBasicMaterial({ color: 0xe8c069, transparent: true, opacity: 0.72, blending: THREE.AdditiveBlending }),
    );
    orbitRingA.rotation.x = 1.15;
    const orbitRingB = new THREE.Mesh(
      new THREE.TorusGeometry(2.86, 0.024, 16, 128),
      new THREE.MeshBasicMaterial({ color: 0x2dd4bf, transparent: true, opacity: 0.72, blending: THREE.AdditiveBlending }),
    );
    orbitRingB.rotation.y = 0.88;
    orbitRingB.rotation.x = -0.75;
    const orbitRingC = new THREE.Mesh(
      new THREE.TorusGeometry(3.12, 0.014, 12, 128),
      new THREE.MeshBasicMaterial({ color: 0x5eead4, transparent: true, opacity: 0.38, blending: THREE.AdditiveBlending }),
    );
    orbitRingC.rotation.x = 0.42;
    orbitRingC.rotation.y = -0.55;
    this.shieldGroup.add(orbitRingA, orbitRingB, orbitRingC);
    this.shieldGroup.visible = false;
    this.scene.add(this.shieldGroup);
  }

  async loadVideo(videoId) {
    const vid = this.timelines.videos.find((v) => v.id === videoId);
    if (!vid) throw new Error(`Unknown videoId: ${videoId}`);
    this.video = vid;

    if (this.artTexture) {
      this.artTexture.dispose();
      this.artTexture = null;
    }
    for (const tex of this.screenTextures.values()) tex.dispose();
    this.screenTextures.clear();

    this.viz = await fetch(`/audio/tiktok_masters/${vid.id}_viz.json`).then((r) => r.json());

    const artImg = await loadImage(`/assets/art/${vid.heroArt}`);
    this.artTexture = bakeHeroArtTexture(artImg);
    this.bgPlaneMat.map = this.artTexture;
    this.bgPlaneMat.needsUpdate = true;

    const screenFiles = [...new Set(vid.beats.map((b) => b.screen).filter(Boolean))];
    await Promise.all(
      screenFiles.map(async (f) => {
        const img = await loadImage(`/assets/screens/${f}`);
        this.screenTextures.set(f, bakePhoneScreenTexture(img, f));
      }),
    );

    const wideFiles = [...new Set(vid.beats.map((b) => b.wideCard).filter(Boolean))];
    await Promise.all(
      wideFiles.map(async (f) => {
        if (!this.images.has(f)) {
          const img = await loadImage(`/assets/screens/${f}`);
          this.images.set(f, img);
        }
      }),
    );

    if (vid.giftIcon) {
      try {
        const gi = await loadImage(`/assets/gifts/${vid.giftIcon}`);
        this.images.set(vid.giftIcon, gi);
      } catch {}
    }

    if (vid.giftSprite && this.spritesMeta[vid.giftSprite]) {
      this.spriteInfo = this.spritesMeta[vid.giftSprite];
      this.spriteImg = await loadImage(this.spriteInfo.file);
    } else {
      this.spriteInfo = null;
      this.spriteImg = null;
    }

    if (vid.ambientSprite && this.spritesMeta[vid.ambientSprite]) {
      this.ambientSpriteInfo = this.spritesMeta[vid.ambientSprite];
      this.ambientSpriteImg = await loadImage(this.ambientSpriteInfo.file);
    } else {
      this.ambientSpriteInfo = null;
      this.ambientSpriteImg = null;
    }

    return {
      id: vid.id,
      totalFrames: vid.totalFrames,
      totalDurationSec: vid.totalDurationSec,
    };
  }

  _getBeatInfo(t) {
    const beats = this.video.beats;
    for (let i = 0; i < beats.length; i++) {
      const b = beats[i];
      const nextStart = i < beats.length - 1 ? beats[i + 1].startSec : this.video.totalDurationSec;
      if (t < nextStart || i === beats.length - 1) {
        return { beat: b, index: i, nextStart };
      }
    }
    return { beat: beats[0], index: 0, nextStart: this.video.totalDurationSec };
  }

  _drawSpriteFrame(ctx, t, x, y, w, h, alpha = 1.0, radius = 24, img = this.spriteImg, sp = this.spriteInfo, composite = 'source-over') {
    if (!img || !sp) return;
    const s0 = sp.trimStart ?? 8;
    const s1 = Math.max(s0 + 1, sp.frameCount - (sp.trimEnd ?? 6));
    const idx = s0 + (Math.floor(t * sp.fps) % (s1 - s0));
    const col = idx % sp.cols;
    const row = Math.floor(idx / sp.cols);
    const sx = col * sp.tileW;
    const sy = row * sp.tileH;
    ctx.save();
    ctx.globalAlpha = alpha;
    ctx.globalCompositeOperation = composite;
    if (radius > 0) {
      roundRectPath(ctx, x, y, w, h, radius);
      ctx.clip();
    }
    ctx.drawImage(img, sx, sy, sp.tileW, sp.tileH, x, y, w, h);
    ctx.restore();
  }

  renderFrame(frameIdx) {
    const vid = this.video;
    const f = clamp(Math.floor(frameIdx), 0, vid.totalFrames - 1);
    const t = f / 30.0;
    const theme = STYLE_THEMES[vid.style] || STYLE_THEMES.pov_night;
    const { beat, index: beatIdx } = this._getBeatInfo(t);
    const beatLocalT = Math.max(0, t - beat.startSec);
    const cutFlash = beatIdx > 0 ? clamp(1 - beatLocalT / 0.22) : 0;

    const vizRow = this.viz.frames[Math.min(f, this.viz.frames.length - 1)] || [0, 0];
    const voEnv = (vizRow[0] || 0) / 255;
    const bassEnv = (vizRow[1] || 0) / 255;
    const bands = vizRow.slice(2).map((x) => x / 255);

    // Bind phone screen
    const scrTex = this.screenTextures.get(beat.screen);
    if (scrTex && this.screenMat.map !== scrTex) {
      this.screenMat.map = scrTex;
      this.screenMat.needsUpdate = true;
    }

    // Dynamic lights & particles
    this.rimLight.color.setHex(theme.glow);
    this.keyLight.intensity = 44 + voEnv * 22 + bassEnv * 16;
    this.accentLight.color.setHex(theme.glow);
    this.accentLight.intensity = vid.style === 'cyber_secret' ? 32 : 16 + bassEnv * 18;

    const posAttr = this.starGeo.attributes.position;
    for (let i = 0; i < this.starSeeds.length; i++) {
      const s = this.starSeeds[i];
      const dz = ((t * (s.speed + bassEnv * 0.9) + s.z + 10) % 18) - 10;
      posAttr.setXYZ(i, s.x + Math.sin(t * 0.65 + s.phase) * 0.2, s.y + Math.cos(t * 0.55 + s.phase) * 0.16, dz);
    }
    posAttr.needsUpdate = true;
    this.starMat.color.set(theme.primary);
    this.starMat.size = 0.22 + voEnv * 0.08 + bassEnv * 0.06;

    // Style-differentiated 3D Halo behavior!
    const showHalos = vid.style !== 'pov_night' && vid.style !== 'cyber_secret' && !beat.wideCard;
    this.haloGroup.visible = showHalos;
    if (showHalos) {
      this.haloGroup.scale.setScalar(1.0 + bassEnv * 0.14 + voEnv * 0.08);
      this.haloGroup.rotation.z = t * 0.24;
      for (let i = 0; i < this.halos.length; i++) {
        const h = this.halos[i];
        const bVal = bands[i * 3] || voEnv;
        h.scale.setScalar(1.0 + bVal * 0.12);
        h.material.color.set(i % 2 === 0 ? theme.primary : theme.secondary);
        h.material.opacity = 0.22 + bVal * 0.42;
        h.rotation.x = Math.sin(t * 0.8 + i) * 0.20;
        h.rotation.y = Math.cos(t * 0.7 + i) * 0.22;
      }
    }

    // Background drift
    this.bgPlane.position.x = Math.sin(t * 0.35) * 0.45;
    this.bgPlane.position.y = Math.cos(t * 0.28) * 0.22;
    this.bgPlane.scale.setScalar(1.02 + (t / vid.totalDurationSec) * 0.06);

    // Organic handheld breathing + dynamic beat-cut camera presets
    const handX = Math.sin(t * 1.9) * 0.055 + Math.cos(t * 3.1) * 0.02;
    const handY = Math.cos(t * 1.6) * 0.04;
    const cutPunch = Math.exp(-beatLocalT * 9.5);
    let camX = handX;
    let camY = 0.14 + handY;
    let camZ = 9.35 - bassEnv * 0.14 - cutPunch * 0.36;

    // Screen-shake punch on hype_blast cuts
    if (vid.style === 'hype_blast' && beatLocalT < 0.25) {
      camX += Math.sin(beatLocalT * 90) * (1 - beatLocalT / 0.25) * 0.09;
      camY += Math.cos(beatLocalT * 75) * (1 - beatLocalT / 0.25) * 0.06;
    }

    let phoneY = 0.56 + Math.sin(t * 1.5) * 0.04;
    let phoneX = 0;
    let phoneRotX = Math.sin(t * 0.9) * 0.04;
    let phoneRotY = Math.sin(t * 0.75) * 0.10;
    let phoneRotZ = Math.cos(t * 0.65) * 0.02;
    let phoneScale = 0.83;

    const cam = beat.camera || 'hook_zoom';
    if (cam === 'hook_zoom' || cam === 'hook_punch') {
      const p = easeOutBack(clamp(t / 0.55));
      camZ = lerp(11.4, 9.2, p) - bassEnv * 0.12;
      phoneScale = lerp(0.70, 0.83, p);
      phoneRotY = (1 - easeOutCubic(clamp(t / 0.6))) * 0.45 + Math.sin(t * 1.1) * 0.08;
    } else if (cam === 'tilt_left') {
      phoneRotY = -0.18 + Math.sin(t * 0.9) * 0.06 + cutPunch * 0.30;
      phoneX = -0.10;
    } else if (cam === 'tilt_right') {
      phoneRotY = 0.18 + Math.sin(t * 0.9) * 0.06 - cutPunch * 0.30;
      phoneX = 0.10;
    } else if (cam === 'whip_left') {
      const wp = easeOutCubic(clamp(beatLocalT / 0.38));
      camX += (1 - wp) * 2.6;
      phoneRotY = (1 - wp) * -0.90 + Math.sin(t * 0.8) * 0.08;
    } else if (cam === 'closeup_zoom') {
      camZ = 8.92 - bassEnv * 0.12;
      phoneScale = 0.85;
    } else if (cam === 'sprite_overlay') {
      phoneX = -0.82;
      phoneY = 0.54 + Math.sin(t * 1.5) * 0.04;
      phoneRotY = 0.16 + Math.sin(t * 0.8) * 0.05;
      phoneScale = 0.74;
    } else if (cam === 'orbit_shield') {
      phoneRotY = Math.sin(t * 0.8) * 0.10;
      phoneScale = 0.80;
    } else if (cam === 'cta_pullback') {
      const pull = easeOutCubic(clamp(beatLocalT / 0.7));
      camZ = lerp(9.0, 9.75, pull);
      phoneScale = 0.80;
    }

    // Shift phone upward when showing a widescreen floating card below/center
    if (beat.wideCard) {
      phoneY = 0.95;
      phoneScale = 0.56;
      phoneX = -0.95;
    }

    this.phoneGroup.visible = !beat.wideCard;
    this.phoneGroup.position.set(phoneX, phoneY, 0.3);
    this.phoneGroup.rotation.set(phoneRotX, phoneRotY, phoneRotZ);
    this.phoneGroup.scale.setScalar(phoneScale);

    this.shieldGroup.visible = (vid.style === 'cyber_secret' || cam === 'orbit_shield') && !beat.wideCard;
    if (this.shieldGroup.visible) {
      this.shieldGroup.position.copy(this.phoneGroup.position);
      this.shieldGroup.rotation.y = t * 0.55;
      this.shieldGroup.rotation.x = Math.sin(t * 0.4) * 0.14;
      this.shieldGroup.scale.setScalar(0.84 + voEnv * 0.03);
    }

    this.haloGroup.position.set(phoneX, phoneY, -2.2);
    this.camera.position.set(camX, camY, camZ);
    this.camera.lookAt(0, 0.14, 0);

    this.renderer.render(this.scene, this.camera);

    // 2D TikTok HUD & Effects Composite
    const ctx = this.outCtx;
    const W = this.width;
    const H = this.height;
    ctx.drawImage(this.glCanvas, 0, 0, W, H);

    // Ambient transparent sprite particles (e.g. cherry blossoms in romance_skit, fireworks in hype_blast hook!)
    if (this.ambientSpriteImg && vid.style === 'romance_skit' && t >= 3.5 && cam !== 'cta_pullback') {
      this._drawSpriteFrame(ctx, t, 40, 340, 1000, 820, 0.62, 0, this.ambientSpriteImg, this.ambientSpriteInfo, 'screen');
    } else if (this.ambientSpriteImg && vid.style === 'hype_blast' && t < 3.4) {
      this._drawSpriteFrame(ctx, t, W / 2 - 260, 350, 520, 520, 0.52, 0, this.ambientSpriteImg, this.ambientSpriteInfo, 'screen');
    }

    // Widescreen floating showcase card (replaces cramped square-in-vertical-phone on CTA / TOP 1 cards!)
    if (beat.wideCard && this.images.has(beat.wideCard)) {
      const wImg = this.images.get(beat.wideCard);
      const cw = 910;
      const ch = Math.round(cw * (wImg.height / wImg.width));
      const cx = (W - cw) / 2;
      const cy = clamp(740 - ch / 2, 410, 760) + Math.sin(t * 1.6) * 8;
      const enterSc = easeOutBack(clamp(beatLocalT / 0.35));

      ctx.save();
      ctx.translate(W / 2, cy + ch / 2);
      ctx.scale(lerp(0.84, 1.0, enterSc), lerp(0.84, 1.0, enterSc));
      ctx.shadowColor = theme.primary;
      ctx.shadowBlur = 32;
      ctx.fillStyle = 'rgba(12, 9, 18, 0.92)';
      roundRectPath(ctx, -cw / 2 - 8, -ch / 2 - 8, cw + 16, ch + 16, 28);
      ctx.fill();
      ctx.shadowBlur = 0;

      roundRectPath(ctx, -cw / 2, -ch / 2, cw, ch, 22);
      ctx.clip();
      ctx.drawImage(wImg, -cw / 2, -ch / 2, cw, ch);
      ctx.restore();

      ctx.save();
      ctx.translate(W / 2, cy + ch / 2);
      ctx.scale(lerp(0.84, 1.0, enterSc), lerp(0.84, 1.0, enterSc));
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 3.5;
      roundRectPath(ctx, -cw / 2, -ch / 2, cw, ch, 22);
      ctx.stroke();
      ctx.restore();
    }

    // Transparent Frosted-Glass Live Gift FX Card (NO ugly opaque black rectangle!)
    if (this.spriteImg && cam === 'sprite_overlay') {
      const cardW = 396;
      const cardH = 396;
      const cardX = W - cardW - 52;
      const cardY = 485 + Math.sin(t * 2.1) * 14;
      const spComposite = this.spriteInfo?.hasAlpha ? 'source-over' : 'screen';

      ctx.save();
      ctx.shadowColor = theme.primary;
      ctx.shadowBlur = 30;
      const cardGrad = ctx.createRadialGradient(
        cardX + cardW / 2,
        cardY + cardH / 2,
        24,
        cardX + cardW / 2,
        cardY + cardH / 2,
        cardW * 0.72,
      );
      cardGrad.addColorStop(0, 'rgba(32, 22, 48, 0.80)');
      cardGrad.addColorStop(1, 'rgba(12, 9, 18, 0.62)');
      ctx.fillStyle = cardGrad;
      roundRectPath(ctx, cardX - 4, cardY - 4, cardW + 8, cardH + 8, 28);
      ctx.fill();
      ctx.restore();

      this._drawSpriteFrame(ctx, t, cardX, cardY, cardW, cardH, 0.98, 24, this.spriteImg, this.spriteInfo, spComposite);

      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 3;
      roundRectPath(ctx, cardX, cardY, cardW, cardH, 24);
      ctx.stroke();

      // Badge on sprite card (high contrast pill, dynamically sized)
      const gTxt = 'LIVE GIFT FX 60FPS';
      ctx.font = '800 18px BeVietnamPro, sans-serif';
      const gbw = ctx.measureText(gTxt).width + 28;
      ctx.fillStyle = theme.primary;
      roundRectPath(ctx, cardX + 16, cardY + 16, gbw, 36, 18);
      ctx.fill();
      ctx.fillStyle = '#0D0914';
      ctx.fillText(gTxt, cardX + 30, cardY + 40);
    }

    this._drawTikTokHud(ctx, W, H, t, vid, beat, beatIdx, beatLocalT, cutFlash, voEnv, bassEnv, bands, theme);
  }

  _drawTikTokHud(ctx, W, H, t, vid, beat, beatIdx, beatLocalT, cutFlash, voEnv, bassEnv, bands, theme) {
    // Top & bottom safe-zone gradient scrims
    const gTop = ctx.createLinearGradient(0, 0, 0, 360);
    gTop.addColorStop(0, 'rgba(8,6,10,0.86)');
    gTop.addColorStop(1, 'rgba(8,6,10,0)');
    ctx.fillStyle = gTop;
    ctx.fillRect(0, 0, W, 360);

    const gBot = ctx.createLinearGradient(0, 1180, 0, H);
    gBot.addColorStop(0, 'rgba(8,6,10,0)');
    gBot.addColorStop(0.35, 'rgba(8,6,10,0.78)');
    gBot.addColorStop(1, 'rgba(8,6,10,0.92)');
    ctx.fillStyle = gBot;
    ctx.fillRect(0, 1180, W, H - 1180);

    // Cinematic letterbox bars for epic_vietnam opening!
    if (vid.style === 'epic_vietnam' && t < 3.4) {
      const barH = Math.round(lerp(56, 0, easeOutCubic(clamp((t - 2.6) / 0.8))));
      if (barH > 2) {
        ctx.fillStyle = '#050408';
        ctx.fillRect(0, 0, W, barH);
        ctx.fillRect(0, H - barH, W, barH);
      }
    }

    // 1. Minimalist Top Brand Pill + LIVE dot + Visualizer
    const padX = 52;
    const topY = 66;
    const logoImg = this.images.get('app_icon.png');
    if (logoImg) {
      ctx.save();
      roundRectPath(ctx, padX, topY, 46, 46, 12);
      ctx.clip();
      ctx.drawImage(logoImg, padX, topY, 46, 46);
      ctx.restore();
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 1.6;
      roundRectPath(ctx, padX, topY, 46, 46, 12);
      ctx.stroke();
    }

    ctx.fillStyle = '#FFF7E4';
    ctx.font = '800 22px BeVietnamPro, sans-serif';
    ctx.fillText('DNK RADIO', padX + 58, topY + 22);

    const pulse = 0.55 + 0.45 * Math.sin(t * 7.0);
    ctx.fillStyle = `rgba(244, 63, 94, ${pulse.toFixed(2)})`;
    ctx.beginPath();
    ctx.arc(padX + 64, topY + 39, 5, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = 'rgba(255, 240, 203, 0.85)';
    ctx.font = '600 15px BeVietnamPro, sans-serif';
    ctx.fillText('LIVE 24/7 · GIỌNG DÝ CUTE', padX + 76, topY + 44);

    // Audio-reactive bars top-right
    const barCount = 12;
    for (let i = 0; i < barCount; i++) {
      const bv = bands[i] ?? voEnv;
      const bh = 6 + bv * 28;
      const bx = W - 52 - (barCount - i) * 9;
      const by = topY + 38 - bh;
      ctx.fillStyle = i % 2 === 0 ? theme.primary : theme.secondary;
      roundRectPath(ctx, bx, by, 5, bh, 2.5);
      ctx.fill();
    }

    // Sleek continuous progress line
    const prog = clamp(t / Math.max(0.1, vid.totalDurationSec));
    ctx.fillStyle = 'rgba(255,255,255,0.14)';
    roundRectPath(ctx, padX, topY + 58, W - padX * 2, 4, 2);
    ctx.fill();
    ctx.fillStyle = theme.primary;
    roundRectPath(ctx, padX, topY + 58, (W - padX * 2) * prog, 4, 2);
    ctx.fill();

    // 2. KỸ THUẬT 3 GIÂY ĐẦU (0.0s .. 3.45s Hook Sticker Stack)
    const hookDur = 3.45;
    if (t <= hookDur) {
      const enter = easeOutBack(clamp(t / 0.24));
      const exit = t > hookDur - 0.35 ? clamp((hookDur - t) / 0.35) : 1.0;
      const sc = lerp(0.75, 1.0, enter) * (0.94 + bassEnv * 0.04);

      ctx.save();
      ctx.globalAlpha = clamp(enter) * exit;
      ctx.translate(W / 2, 236);
      ctx.rotate(theme.hookTilt || 0);
      ctx.scale(sc, sc);

      ctx.font = '800 20px BeVietnamPro, sans-serif';
      const badgeW = ctx.measureText(vid.hookBadge).width + 44;
      ctx.fillStyle = theme.secondary;
      roundRectPath(ctx, -badgeW / 2, -88, badgeW, 36, 18);
      ctx.fill();
      ctx.fillStyle = '#0B0810';
      ctx.textAlign = 'center';
      ctx.fillText(vid.hookBadge, 0, -63);

      ctx.font = '800 37px BeVietnamPro, sans-serif';
      const hw = Math.min(W - 100, ctx.measureText(vid.hookBanner).width + 64);
      ctx.shadowColor = 'rgba(0,0,0,0.55)';
      ctx.shadowBlur = 22;
      ctx.fillStyle = theme.hookBg;
      roundRectPath(ctx, -hw / 2, -40, hw, 74, 20);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.strokeStyle = theme.hookBorder;
      ctx.lineWidth = 3;
      roundRectPath(ctx, -hw / 2, -40, hw, 74, 20);
      ctx.stroke();

      ctx.fillStyle = theme.hookText;
      ctx.fillText(vid.hookBanner, 0, 11, W - 130);

      ctx.font = '700 24px BeVietnamPro, sans-serif';
      ctx.fillStyle = '#FFF7E4';
      ctx.strokeStyle = 'rgba(8,6,10,0.92)';
      ctx.lineWidth = 6;
      ctx.strokeText(vid.hookSub, 0, 66, W - 140);
      ctx.fillText(vid.hookSub, 0, 66, W - 140);

      // Style-specific 3s props (spaced cleanly above phone!)
      if (vid.style === 'hype_blast') {
        const countNum = t < 0.9 ? '3' : t < 1.8 ? '2' : '1';
        ctx.font = '800 48px BeVietnamPro, sans-serif';
        ctx.fillStyle = '#FFE047';
        ctx.strokeStyle = '#110D16';
        ctx.lineWidth = 8;
        ctx.strokeText(`⚡ ${countNum}`, 0, 122);
        ctx.fillText(`⚡ ${countNum}`, 0, 122);
      } else if (vid.style === 'cyber_secret') {
        const locked = t > 1.3;
        const txt = locked ? '🔒 X25519 E2EE · AN TOÀN 100%' : '🔓 ĐANG BỊ ĐỌC LÉN?!';
        ctx.font = '800 22px BeVietnamPro, sans-serif';
        const tw = ctx.measureText(txt).width + 40;
        ctx.fillStyle = locked ? 'rgba(16, 185, 129, 0.92)' : 'rgba(239, 68, 68, 0.92)';
        roundRectPath(ctx, -tw / 2, 88, tw, 40, 20);
        ctx.fill();
        ctx.fillStyle = '#FFFFFF';
        ctx.fillText(txt, 0, 115);
      }
      ctx.restore();
    } else {
      // Compact persistent topic header after 3.45s
      const hdrFade = easeOutCubic(clamp((t - hookDur) / 0.4));
      ctx.save();
      ctx.globalAlpha = hdrFade;
      ctx.textAlign = 'center';
      ctx.fillStyle = theme.primary;
      ctx.font = '700 21px BeVietnamPro, sans-serif';
      ctx.fillText(vid.hookBadge, W / 2, 182);
      ctx.fillStyle = '#FFF7E4';
      ctx.font = '800 32px BeVietnamPro, sans-serif';
      ctx.fillText(vid.hookBanner, W / 2, 228, W - 120);
      ctx.restore();
    }

    // 3. Style-specific mid-video interactive overlays (ALL gated AFTER hookDur=3.45 to prevent overlaps!)
    if (vid.style === 'pov_night' && t > 3.55) {
      // Warm night-owl live clock & audio wave sticker in top-left
      const blink = Math.floor(t * 2) % 2 === 0 ? ':' : ' ';
      ctx.save();
      ctx.fillStyle = 'rgba(22, 16, 30, 0.88)';
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 1.6;
      roundRectPath(ctx, 52, 268, 178, 42, 21);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#F43F5E';
      ctx.beginPath();
      ctx.arc(76, 289, 5, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#FFF4D6';
      ctx.font = '800 20px BeVietnamPro, sans-serif';
      ctx.fillText(`01${blink}14 AM`, 94, 296);
      ctx.restore();
    }

    if (vid.style === 'review_card' && vid.checklist && t > 3.6) {
      const itemsToShow = Math.min(vid.checklist.length, beatIdx);
      for (let i = 0; i < itemsToShow; i++) {
        const cy = 278 + i * 44;
        const txt = `✅ ${vid.checklist[i]}`;
        ctx.save();
        ctx.font = '700 20px BeVietnamPro, sans-serif';
        const bw = ctx.measureText(txt).width + 36;
        ctx.fillStyle = 'rgba(20, 15, 28, 0.88)';
        ctx.strokeStyle = theme.primary;
        ctx.lineWidth = 1.5;
        roundRectPath(ctx, 56, cy, bw, 36, 18);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#FFF7E4';
        ctx.fillText(txt, 74, cy + 25);
        ctx.restore();
      }
      if (beat.ratingBadge) {
        const rPop = easeOutBack(clamp(beatLocalT / 0.35));
        ctx.save();
        ctx.translate(W - 148, 340);
        ctx.scale(rPop, rPop);
        ctx.rotate(0.06);
        ctx.fillStyle = '#FBBF24';
        roundRectPath(ctx, -96, -34, 192, 68, 22);
        ctx.fill();
        ctx.fillStyle = '#140F1C';
        ctx.textAlign = 'center';
        ctx.font = '800 28px BeVietnamPro, sans-serif';
        ctx.fillText(beat.ratingBadge, 0, 10);
        ctx.restore();
      }
    }

    if (vid.style === 'romance_skit' && vid.giftIcon && this.images.has(vid.giftIcon) && t > 3.55 && beat.camera !== 'sprite_overlay') {
      const icon = this.images.get(vid.giftIcon);
      const fy = 330 + Math.sin(t * 2.4) * 10;
      ctx.save();
      ctx.fillStyle = 'rgba(26, 12, 20, 0.88)';
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 2;
      roundRectPath(ctx, 54, fy, 118, 138, 22);
      ctx.fill();
      ctx.stroke();
      ctx.drawImage(icon, 69, fy + 10, 88, 88);
      ctx.fillStyle = '#FFE08A';
      ctx.font = '800 18px BeVietnamPro, sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('10 XU 💘', 113, fy + 124);
      ctx.restore();
    }

    if (vid.style === 'squad_fomo' && t > 3.55) {
      if (beatIdx === 1) {
        // 30 Royal Clan Crests mini-badge floating top-right
        ctx.save();
        ctx.fillStyle = 'rgba(20, 14, 30, 0.90)';
        ctx.strokeStyle = theme.primary;
        ctx.lineWidth = 2;
        roundRectPath(ctx, W - 290, 272, 236, 104, 20);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = theme.primary;
        ctx.font = '800 17px BeVietnamPro, sans-serif';
        ctx.fillText('🏯 30 ẤN KÝ HIỆU', W - 270, 302);
        ctx.font = '700 24px BeVietnamPro, sans-serif';
        ctx.fillText('👑 ⚔️ 🛡️ 🐉 🌸 ⚡', W - 270, 348);
        ctx.restore();
      } else if (beatIdx === 2) {
        // TOP 1 Leaderboard badge
        ctx.save();
        ctx.fillStyle = 'rgba(20, 14, 30, 0.90)';
        ctx.strokeStyle = theme.secondary;
        ctx.lineWidth = 2;
        roundRectPath(ctx, 54, 280, 250, 74, 20);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#FDE68A';
        ctx.font = '800 18px BeVietnamPro, sans-serif';
        ctx.fillText('🏆 TOP 1 GIA TỘC', 74, 310);
        ctx.fillStyle = '#FFF7E4';
        ctx.font = '600 15px BeVietnamPro, sans-serif';
        ctx.fillText('10 Quản lý · Đua BXH Tuần', 74, 336);
        ctx.restore();
      }
    }

    if (vid.style === 'cyber_secret' && beat.cyberDemo) {
      const pop = easeOutBack(clamp(beatLocalT / 0.35));
      ctx.save();
      ctx.translate(W / 2, 1140);
      ctx.scale(lerp(0.86, 1.0, pop), lerp(0.86, 1.0, pop));
      ctx.fillStyle = 'rgba(6, 20, 24, 0.94)';
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 2.2;
      roundRectPath(ctx, -350, -56, 700, 112, 22);
      ctx.fill();
      ctx.stroke();

      ctx.textAlign = 'left';
      if (beat.cyberDemo === 'keygen') {
        ctx.fillStyle = '#5EEAD4';
        ctx.font = '800 20px BeVietnamPro, sans-serif';
        ctx.fillText('🔐 X25519 ECDH · TRAO ĐỔI KHÓA ĐẦU CUỐI', -322, -16);
        ctx.fillStyle = '#E2E8F0';
        ctx.font = '600 18px BeVietnamPro, sans-serif';
        ctx.fillText('Pub: 8a4f...91c2  ⇄  Shared Secret: 100% Local', -322, 22);
      } else if (beat.cyberDemo === 'chat') {
        ctx.fillStyle = '#5EEAD4';
        ctx.font = '800 20px BeVietnamPro, sans-serif';
        ctx.fillText('🔑 CHỈ 2 NGƯỜI GIỮ CHÌA KHÓA GIẢI MÃ', -322, -16);
        ctx.fillStyle = '#FDE68A';
        ctx.font = '600 18px BeVietnamPro, sans-serif';
        ctx.fillText('Cipher: e7b2#9f... -> "Hôm nay ổn không nè? 💛"', -322, 22);
      } else if (beat.cyberDemo === 'fortress') {
        ctx.fillStyle = '#E8C069';
        ctx.font = '800 20px BeVietnamPro, sans-serif';
        ctx.fillText('⚡ CLOUDFLARE FORTRESS · ĐA TẦNG BẢO VỆ', -322, -16);
        ctx.fillStyle = '#5EEAD4';
        ctx.font = '600 18px BeVietnamPro, sans-serif';
        ctx.fillText('Zero Trust Edge · Chống đọc lén & DDoS · Tải tức thì', -322, 22);
      }
      ctx.restore();
    }

    if (vid.style === 'fast_tutorial' && beat.stepBadge) {
      const sPop = easeOutBack(clamp(beatLocalT / 0.28));
      ctx.save();
      ctx.translate(158, 305);
      ctx.scale(sPop, sPop);
      ctx.fillStyle = theme.primary;
      roundRectPath(ctx, -104, -24, 208, 48, 24);
      ctx.fill();
      ctx.fillStyle = '#0F172A';
      ctx.textAlign = 'center';
      ctx.font = '800 22px BeVietnamPro, sans-serif';
      ctx.fillText(beat.stepBadge, 0, 8);
      ctx.restore();
    }

    // Animated UI tap indicator when beat.camera === 'tap_demo' (supports custom per-beat tapPos!)
    if (beat.camera === 'tap_demo') {
      const tapCycle = (t * 1.4) % 1.0;
      const [nx, ny] = beat.tapPos || [0.56, 0.50];
      const tx = W * nx;
      const ty = H * ny;
      ctx.save();
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 4;
      ctx.globalAlpha = 1 - tapCycle;
      ctx.beginPath();
      ctx.arc(tx, ty, 16 + tapCycle * 48, 0, Math.PI * 2);
      ctx.stroke();
      ctx.globalAlpha = 0.94;
      ctx.fillStyle = '#FFFFFF';
      ctx.beginPath();
      ctx.arc(tx, ty, 12, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }

    // 4. Feature Pill (Safe Zone Center y=1285)
    if (beat.pill) {
      const pPop = easeOutBack(clamp(beatLocalT / 0.25));
      ctx.save();
      ctx.translate(W * 0.47, 1285);
      ctx.scale(lerp(0.82, 1.0, pPop), lerp(0.82, 1.0, pPop));
      ctx.font = '800 22px BeVietnamPro, sans-serif';
      const pw = Math.min(W - 220, ctx.measureText(beat.pill).width + 52);
      ctx.fillStyle = 'rgba(18, 13, 26, 0.90)';
      ctx.strokeStyle = theme.primary;
      ctx.lineWidth = 2;
      roundRectPath(ctx, -pw / 2, -24, pw, 46, 23);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#FFF7E4';
      ctx.textAlign = 'center';
      ctx.fillText(beat.pill, 0, 7);
      ctx.restore();
    }

    // 5. Native TikTok Dynamic Word-Pop Captions (Safe Zone y=1355..1470, centered left-safe to dodge right action rail!)
    const activeChunks = beat.captionChunks || [];
    if (activeChunks.length > 0 && t >= beat.startSec - 0.04 && t <= beat.endSec + 0.16) {
      const bProg = clamp((t - beat.startSec) / Math.max(0.2, beat.durationSec));
      const chunkIdx = Math.min(activeChunks.length - 1, Math.floor(bProg * activeChunks.length));
      const chunkText = activeChunks[chunkIdx];
      const chunkSpan = 1 / activeChunks.length;
      const chunkLocal = clamp((bProg - chunkIdx * chunkSpan) / chunkSpan);
      const popScale = lerp(0.86, 1.0, easeOutBack(clamp(chunkLocal / 0.22)));

      ctx.save();
      const capX = W * 0.47;
      const capY = 1385;
      ctx.translate(capX, capY);
      ctx.scale(popScale, popScale);
      ctx.textAlign = 'center';

      ctx.font = '800 44px BeVietnamPro, sans-serif';
      const maxCapW = 760;
      const words = chunkText.split(' ');
      const lines = [];
      let cur = '';
      for (const w of words) {
        const test = cur ? `${cur} ${w}` : w;
        if (ctx.measureText(test).width > maxCapW && cur) {
          lines.push(cur);
          cur = w;
        } else {
          cur = test;
        }
      }
      if (cur) lines.push(cur);

      const lineH = 58;
      const startY = -((lines.length - 1) * lineH) / 2;

      lines.forEach((ln, li) => {
        const ly = startY + li * lineH;
        ctx.lineJoin = 'round';
        ctx.strokeStyle = 'rgba(8, 6, 10, 0.96)';
        ctx.lineWidth = 12;
        ctx.strokeText(ln, 0, ly, maxCapW);

        ctx.fillStyle = '#FFFFFF';
        ctx.fillText(ln, 0, ly, maxCapW);

        const lw = Math.min(maxCapW, ctx.measureText(ln).width);
        const lineFrac = clamp((chunkLocal * lines.length) - li);
        if (lineFrac > 0.02) {
          ctx.save();
          ctx.beginPath();
          ctx.rect(-lw / 2 - 4, ly - 46, lw * lineFrac + 8, 62);
          ctx.clip();
          ctx.fillStyle = theme.captionAccent;
          ctx.fillText(ln, 0, ly, maxCapW);
          ctx.restore();
        }
      });
      ctx.restore();
    }

    // 6. Final 2.3s End-Card CTA Pill (Safe Zone y=1495)
    const timeRemaining = vid.totalDurationSec - t;
    if (timeRemaining <= 2.3) {
      const ctaIn = easeOutBack(clamp((2.3 - timeRemaining) / 0.35));
      ctx.save();
      ctx.translate(W * 0.47, 1495);
      ctx.scale(lerp(0.8, 1.0, ctaIn), lerp(0.8, 1.0, ctaIn));
      ctx.font = '800 24px BeVietnamPro, sans-serif';
      const cw = Math.min(780, ctx.measureText(vid.ctaText).width + 56);
      ctx.fillStyle = theme.primary;
      roundRectPath(ctx, -cw / 2, -24, cw, 48, 24);
      ctx.fill();
      ctx.fillStyle = '#0D0914';
      ctx.textAlign = 'center';
      ctx.fillText(vid.ctaText, 0, 8);
      ctx.restore();
    }

    // Beat-cut crisp white-gold flash
    if (cutFlash > 0.01) {
      ctx.fillStyle = `rgba(255, 240, 200, ${(cutFlash * 0.16).toFixed(3)})`;
      ctx.fillRect(0, 0, W, H);
    }
  }
}

const engine = new TikTokSceneEngine();
window.__ttEngine = engine;
window.bootstrapTikTok = () => engine.bootstrap();
window.loadTikTokVideo = (videoId) => engine.loadVideo(videoId);
window.renderTikTokFrame = (idx) => engine.renderFrame(idx);

window.streamTikTokVideo = async (wsUrl, totalFrames) => {
  const ws = new WebSocket(wsUrl);
  ws.binaryType = 'arraybuffer';
  await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = () => reject(new Error('WS frame stream failed'));
  });
  try {
    for (let f = 0; f < totalFrames; f++) {
      engine.renderFrame(f);
      const blob = await new Promise((resolve) => engine.outCanvas.toBlob(resolve, 'image/jpeg', 0.90));
      while (ws.bufferedAmount > 4 * 1024 * 1024) {
        await new Promise((r) => setTimeout(r, 8));
      }
      ws.send(blob);
      if (f % 10 === 9) await new Promise((r) => setTimeout(r, 0));
    }
    ws.send('DONE');
    await new Promise((resolve) => {
      ws.onmessage = (ev) => {
        if (ev.data === 'ACK') resolve();
      };
    });
  } finally {
    try { ws.close(); } catch {}
  }
};
