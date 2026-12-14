import * as THREE from 'three';

const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOutCubic = (t) => 1 - Math.pow(1 - clamp(t), 3);
const easeInOutCubic = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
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
  grad.addColorStop(0, 'rgba(255, 244, 214, 1)');
  grad.addColorStop(0.28, 'rgba(232, 192, 105, 0.72)');
  grad.addColorStop(0.65, 'rgba(212, 162, 76, 0.16)');
  grad.addColorStop(1, 'rgba(8, 6, 10, 0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 128, 128);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function makeArchedPortalGlowTexture() {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 384;
  const g = c.getContext('2d');
  // Clip strictly to arched doorway silhouette
  g.beginPath();
  g.moveTo(16, 380);
  g.lineTo(16, 140);
  g.arc(128, 140, 112, Math.PI, 0, false);
  g.lineTo(240, 380);
  g.closePath();
  g.clip();
  const grad = g.createRadialGradient(128, 210, 8, 128, 195, 165);
  grad.addColorStop(0, 'rgba(255, 246, 214, 0.96)');
  grad.addColorStop(0.35, 'rgba(232, 192, 105, 0.55)');
  grad.addColorStop(0.75, 'rgba(212, 162, 76, 0.14)');
  grad.addColorStop(1, 'rgba(8, 6, 10, 0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 256, 384);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

/**
 * Bakes a DNK Radio screenshot cleanly into a 540x1140 phone screen CanvasTexture ONCE:
 * - Desktop Studio captures (1280x900 / 1440x900) extract the centered 560px app column uncropped!
 * - Tall mobile screenshots fill edge-to-edge cleanly.
 * - Square artwork/banners render centered over a dark ambient-blurred obsidian frame.
 */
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
    // Desktop Web Studio 1280x900 (stage 360..920) or 1440x900 -> extract full centered phone column cleanly!
    const stageFracW = img.width >= 1400 ? 0.40 : 0.455;
    const sw = Math.round(img.width * stageFracW);
    const sx = Math.round((img.width - sw) / 2);
    const sy = 12;
    const sh = img.height - 24;
    // Soft ambient fill top/bottom
    ctx.save();
    ctx.globalAlpha = 0.35;
    ctx.filter = 'blur(18px)';
    drawImageCover(ctx, img, 0, 0, W, H);
    ctx.restore();
    // Sharp centered mobile stage
    const dw = W - 16;
    const dh = Math.round(dw * (sh / sw));
    const dy = Math.round((H - dh) / 2);
    ctx.drawImage(img, sx, sy, sw, sh, 8, dy, dw, dh);
  } else if (aspect >= 0.72 && aspect <= 1.25) {
    // Square/4:3 artwork (Reading Girl, Global Banner Showcase, App Icon)
    ctx.save();
    ctx.globalAlpha = 0.28;
    ctx.filter = 'blur(22px)';
    drawImageCover(ctx, img, 0, 0, W, H);
    ctx.restore();
    drawImageContain(ctx, img, 12, 12, W - 24, H - 24, filename === 'app_icon.png' ? 88 : 16);
  } else {
    // Portrait 9:16 / 9:19.5 app screenshot
    drawImageCover(ctx, img, 8, 8, W - 16, H - 16);
  }

  // Subtle top glass sheen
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

/**
 * Bakes a 16:9 Hero Art backdrop onto a 1024x576 CanvasTexture ONCE with moody vignette.
 */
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
  ctx.globalAlpha = 0.90;
  drawImageCover(ctx, img, 0, 0, W, H);
  ctx.restore();
  const grad = ctx.createRadialGradient(W * 0.52, H * 0.48, 80, W * 0.5, H * 0.5, W * 0.64);
  grad.addColorStop(0, 'rgba(8,6,10,0.16)');
  grad.addColorStop(1, 'rgba(8,6,10,0.90)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, W, H);

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

const MOOD_PALETTES = {
  hook:     { primary: '#E8C069', secondary: '#FF9E6D', glow: 0xe8c069 },
  warm:     { primary: '#F0CE8E', secondary: '#E59F52', glow: 0xf0ce8e },
  studio:   { primary: '#F5C469', secondary: '#C084FC', glow: 0xf5c469 },
  romantic: { primary: '#F8A5C2', secondary: '#E8C069', glow: 0xf8a5c2 },
  climax:   { primary: '#FFD166', secondary: '#60A5FA', glow: 0xffd166 },
  serene:   { primary: '#E8C069', secondary: '#A78BFA', glow: 0xe8c069 },
  royal:    { primary: '#F4CE74', secondary: '#FB7185', glow: 0xf4ce74 },
  cyber:    { primary: '#5EEAD4', secondary: '#E8C069', glow: 0x5eead4 },
  bright:   { primary: '#FDE68A', secondary: '#F4B95F', glow: 0xfde68a },
  finale:   { primary: '#FFF0CB', secondary: '#E8C069', glow: 0xfff0cb },
};

class DnkPromoSceneEngine {
  constructor() {
    this.width = 1920;
    this.height = 1080;
    this.portrait = false;
    this.timeline = null;
    this.viz = null;
    this.images = new Map();
    this.artTextures = new Map();
    this.screenTextures = new Map();
    this.glCanvas = document.createElement('canvas');
    this.outCanvas = document.getElementById('out');
    this.outCtx = this.outCanvas.getContext('2d');
  }

  async init({ width, height }) {
    this.width = width;
    this.height = height;
    this.portrait = height > width;
    this.outCanvas.width = width;
    this.outCanvas.height = height;
    this.glCanvas.width = width;
    this.glCanvas.height = height;

    await document.fonts.ready;

    const [timeline, viz] = await Promise.all([
      fetch('/timeline.json').then((r) => r.json()),
      fetch('/audio/audio_viz.json').then((r) => r.json()),
    ]);
    this.timeline = timeline;
    this.viz = viz;

    const artFiles = new Set();
    const screenFiles = new Set(['app_icon.png', 'logo.png']);
    for (const ch of timeline.chapters) {
      if (ch.heroArt) artFiles.add(ch.heroArt);
      for (const k of ['screenA', 'screenB', 'screenC', 'screenD']) {
        if (ch[k]) screenFiles.add(ch[k]);
      }
    }

    await Promise.all([
      ...[...artFiles].map(async (f) => {
        const img = await loadImage(`/assets/art/${f}`);
        this.images.set(`/assets/art/${f}`, img);
        this.artTextures.set(f, bakeHeroArtTexture(img));
      }),
      ...[...screenFiles].map(async (f) => {
        const img = await loadImage(`/assets/screens/${f}`);
        this.images.set(`/assets/screens/${f}`, img);
        this.screenTextures.set(f, bakePhoneScreenTexture(img, f));
      }),
    ]);

    this.renderer = new THREE.WebGLRenderer({
      canvas: this.glCanvas,
      antialias: true,
      alpha: false,
      powerPreference: 'high-performance',
      preserveDrawingBuffer: true,
    });
    const gl = this.renderer.getContext();
    if (!gl) {
      throw new Error('WEBGL2_INIT_FAILED: Unable to create WebGL context');
    }
    this.renderer.setSize(width, height, false);
    this.renderer.setPixelRatio(1);
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.12;
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;

    this._buildScene();
    return {
      totalFrames: timeline.totalFrames,
      totalDurationSec: timeline.totalDurationSec,
      webglRenderer: gl.getParameter(gl.RENDERER),
    };
  }

  _buildScene() {
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x08060a);
    this.scene.fog = new THREE.FogExp2(0x08060a, 0.032);

    const aspect = this.width / this.height;
    this.camera = new THREE.PerspectiveCamera(this.portrait ? 48 : 40, aspect, 0.1, 120);
    this.camera.position.set(0, 0.15, this.portrait ? 9.6 : 7.8);

    this.ambientLight = new THREE.AmbientLight(0xffe9c2, 0.85);
    this.scene.add(this.ambientLight);

    this.keyLight = new THREE.PointLight(0xffe0a3, 45, 30, 1.5);
    this.keyLight.position.set(3.5, 4.2, 5.5);
    this.scene.add(this.keyLight);

    this.rimLight = new THREE.PointLight(0xd4a24c, 36, 28, 1.4);
    this.rimLight.position.set(-4.2, -1.8, 3.2);
    this.scene.add(this.rimLight);

    this.accentLight = new THREE.PointLight(0x5eead4, 0, 22, 1.5);
    this.accentLight.position.set(0, 2.0, 2.5);
    this.scene.add(this.accentLight);

    // 1. Hero Art Backdrop Plane (swaps pre-baked CanvasTextures at 0 CPU cost!)
    this.bgPlaneMat = new THREE.MeshBasicMaterial({
      map: this.artTextures.values().next().value,
      transparent: true,
      opacity: 0.78,
      depthWrite: false,
    });
    this.bgPlane = new THREE.Mesh(new THREE.PlaneGeometry(34, 19.125), this.bgPlaneMat);
    this.bgPlane.position.set(0, 0, -10.5);
    this.scene.add(this.bgPlane);

    // 2. Reflective Obsidian Stage Floor + Gold Ring
    this.floor = new THREE.Mesh(
      new THREE.CircleGeometry(14, 64),
      new THREE.MeshStandardMaterial({ color: 0x0d0912, metalness: 0.82, roughness: 0.24, transparent: true, opacity: 0.86 }),
    );
    this.floor.rotation.x = -Math.PI / 2;
    this.floor.position.y = -2.45;
    this.scene.add(this.floor);

    this.floorRing = new THREE.Mesh(
      new THREE.RingGeometry(2.6, 2.66, 96),
      new THREE.MeshBasicMaterial({ color: 0xe8c069, side: THREE.DoubleSide, transparent: true, opacity: 0.45 }),
    );
    this.floorRing.rotation.x = -Math.PI / 2;
    this.floorRing.position.y = -2.44;
    this.scene.add(this.floorRing);

    // 3. 3D Starfield & Golden Stardust Particles
    const glowTex = makeGlowSpriteTexture();
    const starCount = 720;
    const starPos = new Float32Array(starCount * 3);
    this.starSeeds = [];
    for (let i = 0; i < starCount; i++) {
      const x = (Math.random() - 0.5) * 24;
      const y = (Math.random() - 0.5) * 16;
      const z = -12 + Math.random() * 20;
      starPos[i * 3] = x;
      starPos[i * 3 + 1] = y;
      starPos[i * 3 + 2] = z;
      this.starSeeds.push({ x, y, z, speed: 0.25 + Math.random() * 0.65, phase: Math.random() * 6.28 });
    }
    this.starGeo = new THREE.BufferGeometry();
    this.starGeo.setAttribute('position', new THREE.BufferAttribute(starPos, 3));
    this.starMat = new THREE.PointsMaterial({
      size: 0.24,
      map: glowTex,
      transparent: true,
      opacity: 0.9,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
      color: 0xffe6a8,
    });
    this.stars = new THREE.Points(this.starGeo, this.starMat);
    this.scene.add(this.stars);

    // 4. Audio-Reactive 3D Concentric Halo Rings
    this.haloGroup = new THREE.Group();
    this.halos = [];
    for (let i = 0; i < 3; i++) {
      const r = 1.95 + i * 0.58;
      const torus = new THREE.Mesh(
        new THREE.TorusGeometry(r, 0.018 + (2 - i) * 0.006, 16, 128),
        new THREE.MeshBasicMaterial({ color: 0xe8c069, transparent: true, opacity: 0.52, blending: THREE.AdditiveBlending }),
      );
      this.haloGroup.add(torus);
      this.halos.push(torus);
    }
    this.haloGroup.position.set(0, 0, -1.8);
    this.scene.add(this.haloGroup);

    // 5. 3D Arched Portal Doorway (True arched volumetric glow texture — NO hard white box!)
    this.portalGroup = new THREE.Group();
    const goldMetal = new THREE.MeshStandardMaterial({
      color: 0xe8c069,
      metalness: 0.88,
      roughness: 0.22,
      emissive: 0x3b2608,
      emissiveIntensity: 0.35,
    });
    const darkDoorMat = new THREE.MeshStandardMaterial({
      color: 0x16111e,
      metalness: 0.6,
      roughness: 0.35,
      emissive: 0x241709,
      emissiveIntensity: 0.25,
    });
    const pillarGeo = new THREE.BoxGeometry(0.24, 3.2, 0.28);
    const pLeft = new THREE.Mesh(pillarGeo, goldMetal);
    pLeft.position.set(-1.35, -0.5, 0);
    const pRight = new THREE.Mesh(pillarGeo, goldMetal);
    pRight.position.set(1.35, -0.5, 0);
    const archMesh = new THREE.Mesh(new THREE.TorusGeometry(1.35, 0.13, 24, 64, Math.PI), goldMetal);
    archMesh.position.set(0, 1.1, 0);
    const baseStep = new THREE.Mesh(new THREE.BoxGeometry(3.4, 0.18, 0.7), goldMetal);
    baseStep.position.set(0, -2.18, 0);
    this.portalGroup.add(pLeft, pRight, archMesh, baseStep);

    this.leftDoorPivot = new THREE.Group();
    this.leftDoorPivot.position.set(-1.22, -0.45, 0);
    const leftLeaf = new THREE.Mesh(new THREE.BoxGeometry(1.18, 3.1, 0.08), darkDoorMat);
    leftLeaf.position.set(0.61, 0, 0);
    const leftTrim = new THREE.Mesh(new THREE.BoxGeometry(0.95, 2.7, 0.095), goldMetal);
    leftTrim.position.set(0.61, 0, 0);
    leftTrim.scale.set(0.92, 0.92, 1);
    this.leftDoorPivot.add(leftLeaf, leftTrim);

    this.rightDoorPivot = new THREE.Group();
    this.rightDoorPivot.position.set(1.22, -0.45, 0);
    const rightLeaf = new THREE.Mesh(new THREE.BoxGeometry(1.18, 3.1, 0.08), darkDoorMat);
    rightLeaf.position.set(-0.61, 0, 0);
    const rightTrim = new THREE.Mesh(new THREE.BoxGeometry(0.95, 2.7, 0.095), goldMetal);
    rightTrim.position.set(-0.61, 0, 0);
    rightTrim.scale.set(0.92, 0.92, 1);
    this.rightDoorPivot.add(rightLeaf, rightTrim);

    const portalGlowTex = makeArchedPortalGlowTexture();
    this.portalCore = new THREE.Mesh(
      new THREE.PlaneGeometry(2.6, 4.4),
      new THREE.MeshBasicMaterial({
        map: portalGlowTex,
        transparent: true,
        opacity: 0.75,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
      }),
    );
    this.portalCore.position.set(0, 0.15, -0.25);
    this.portalGroup.add(this.leftDoorPivot, this.rightDoorPivot, this.portalCore);
    this.scene.add(this.portalGroup);

    // 6. Hero 3D Obsidian-Gold Smartphone Rig (Dual crossfade screen layers = 0 CPU redraws!)
    this.phoneGroup = new THREE.Group();
    const chassis = new THREE.Mesh(
      new THREE.BoxGeometry(1.98, 4.04, 0.14),
      new THREE.MeshStandardMaterial({ color: 0x16131c, metalness: 0.85, roughness: 0.22 }),
    );
    const rim = new THREE.Mesh(new THREE.BoxGeometry(2.04, 4.10, 0.09), goldMetal);
    const firstScreenTex = this.screenTextures.values().next().value;
    this.screenMatA = new THREE.MeshBasicMaterial({ map: firstScreenTex });
    this.screenMatB = new THREE.MeshBasicMaterial({ map: firstScreenTex, transparent: true, opacity: 0 });
    const screenMeshA = new THREE.Mesh(new THREE.PlaneGeometry(1.86, 3.92), this.screenMatA);
    screenMeshA.position.z = 0.075;
    const screenMeshB = new THREE.Mesh(new THREE.PlaneGeometry(1.86, 3.92), this.screenMatB);
    screenMeshB.position.z = 0.077;
    const screenBack = new THREE.Mesh(
      new THREE.PlaneGeometry(2.5, 4.6),
      new THREE.MeshBasicMaterial({ map: glowTex, transparent: true, opacity: 0.34, blending: THREE.AdditiveBlending, depthWrite: false }),
    );
    screenBack.position.z = -0.14;
    this.phoneGroup.add(rim, chassis, screenMeshA, screenMeshB, screenBack);
    this.scene.add(this.phoneGroup);

    // 7. Orbiting Left & Right Hologram Gallery Wings
    this.wingMatL = new THREE.MeshBasicMaterial({ map: firstScreenTex });
    this.wingMatR = new THREE.MeshBasicMaterial({ map: firstScreenTex });
    const makeWing = (mat) => {
      const grp = new THREE.Group();
      const frame = new THREE.Mesh(new THREE.BoxGeometry(1.62, 2.94, 0.04), goldMetal);
      const face = new THREE.Mesh(new THREE.PlaneGeometry(1.52, 2.84), mat);
      face.position.z = 0.025;
      grp.add(frame, face);
      return grp;
    };
    this.leftWing = makeWing(this.wingMatL);
    this.rightWing = makeWing(this.wingMatR);
    this.scene.add(this.leftWing, this.rightWing);

    // 8. 3D Geodesic Cyber-Fortress Shield
    this.shieldGroup = new THREE.Group();
    const shieldWire = new THREE.Mesh(
      new THREE.IcosahedronGeometry(2.45, 2),
      new THREE.MeshBasicMaterial({ color: 0x5eead4, wireframe: true, transparent: true, opacity: 0.34, blending: THREE.AdditiveBlending }),
    );
    const shieldCore = new THREE.Mesh(
      new THREE.IcosahedronGeometry(2.42, 2),
      new THREE.MeshPhysicalMaterial({ color: 0x10b981, transparent: true, opacity: 0.10, roughness: 0.1, metalness: 0.2 }),
    );
    const orbitRingA = new THREE.Mesh(new THREE.TorusGeometry(2.85, 0.022, 16, 96), new THREE.MeshBasicMaterial({ color: 0xe8c069, transparent: true, opacity: 0.72 }));
    orbitRingA.rotation.x = 1.05;
    const orbitRingB = new THREE.Mesh(new THREE.TorusGeometry(3.05, 0.018, 16, 96), new THREE.MeshBasicMaterial({ color: 0x5eead4, transparent: true, opacity: 0.62 }));
    orbitRingB.rotation.y = 0.85;
    orbitRingB.rotation.x = -0.7;
    this.shieldGroup.add(shieldWire, shieldCore, orbitRingA, orbitRingB);
    this.shieldGroup.visible = false;
    this.scene.add(this.shieldGroup);
  }

  _getChapterAt(t) {
    const chs = this.timeline.chapters;
    for (let i = 0; i < chs.length; i++) {
      if (t < chs[i].endSec || i === chs.length - 1) return chs[i];
    }
    return chs[0];
  }

  _getBeatAt(t) {
    for (const b of this.timeline.beats) {
      if (t >= b.startSec - 0.04 && t <= b.endSec + 0.14) return b;
    }
    return null;
  }

  _bindTextures(t, ch, chProgress) {
    const artTex = this.artTextures.get(ch.heroArt);
    if (artTex && this.bgPlaneMat.map !== artTex) {
      this.bgPlaneMat.map = artTex;
      this.bgPlaneMat.needsUpdate = true;
    }
    // Gentle parallax drift of 3D backdrop plane (zero Canvas2D redraw!)
    this.bgPlane.position.x = Math.sin(t * 0.22) * 0.35;
    this.bgPlane.position.y = Math.cos(t * 0.18) * 0.18;
    this.bgPlane.scale.setScalar(1.0 + chProgress * 0.04);

    const screens = ['screenA', 'screenB', 'screenC', 'screenD'].map((k) => ch[k]).filter(Boolean);
    const exactSlot = chProgress * screens.length;
    const sIdx = Math.min(screens.length - 1, Math.floor(exactSlot));
    const nextIdx = Math.min(screens.length - 1, sIdx + 1);
    const localFrac = exactSlot - sIdx;
    const cross = sIdx !== nextIdx && localFrac > 0.82 ? easeInOutCubic((localFrac - 0.82) / 0.18) : 0;

    const texA = this.screenTextures.get(screens[sIdx]);
    const texB = this.screenTextures.get(screens[nextIdx]);
    if (texA && this.screenMatA.map !== texA) this.screenMatA.map = texA;
    if (texB && this.screenMatB.map !== texB) this.screenMatB.map = texB;
    this.screenMatB.opacity = cross;

    const wTexL = this.screenTextures.get(screens[(sIdx + 1) % screens.length]);
    const wTexR = this.screenTextures.get(screens[(sIdx + 2) % screens.length]);
    if (wTexL && this.wingMatL.map !== wTexL) this.wingMatL.map = wTexL;
    if (wTexR && this.wingMatR.map !== wTexR) this.wingMatR.map = wTexR;
  }

  renderFrame(frameIdx, opts = {}) {
    const f = clamp(Math.floor(frameIdx), 0, this.timeline.totalFrames - 1);
    const t = f / 30.0;
    const ch = this._getChapterAt(t);
    const chProgress = clamp((t - ch.startSec) / Math.max(0.1, ch.durationSec));
    const transIn = clamp((t - ch.startSec) / 0.95);
    const transOut = clamp((ch.endSec - t) / 0.55);
    const vizRow = this.viz.frames[Math.min(f, this.viz.frames.length - 1)] || [0, 0];
    const voEnv = (vizRow[0] || 0) / 255;
    const bassEnv = (vizRow[1] || 0) / 255;
    const bands = vizRow.slice(2).map((x) => x / 255);
    const mood = MOOD_PALETTES[ch.mood] || MOOD_PALETTES.hook;

    this._bindTextures(t, ch, chProgress);

    this.rimLight.color.setHex(mood.glow);
    this.keyLight.intensity = 42 + voEnv * 22 + bassEnv * 14;
    this.accentLight.color.setHex(mood.glow);
    this.accentLight.intensity = ch.id === 'ch08' ? 35 : 14 + bassEnv * 18;

    const warp = transIn < 0.7 ? (1 - easeOutCubic(transIn / 0.7)) * 4.5 : 0;
    const posAttr = this.starGeo.attributes.position;
    for (let i = 0; i < this.starSeeds.length; i++) {
      const s = this.starSeeds[i];
      const dz = ((t * (s.speed + warp * 0.4) + s.z + 12) % 20) - 12;
      posAttr.setXYZ(i, s.x + Math.sin(t * 0.5 + s.phase) * 0.18, s.y + Math.cos(t * 0.4 + s.phase) * 0.14, dz);
    }
    posAttr.needsUpdate = true;
    this.starMat.color.set(mood.primary);
    this.starMat.size = 0.22 + voEnv * 0.08 + warp * 0.04;

    const haloScale = 1.0 + bassEnv * 0.16 + voEnv * 0.09;
    this.haloGroup.scale.setScalar(haloScale);
    this.haloGroup.rotation.z = t * 0.18;
    for (let i = 0; i < this.halos.length; i++) {
      const h = this.halos[i];
      const bVal = bands[i * 3] || voEnv;
      h.scale.setScalar(1.0 + bVal * 0.12);
      h.material.color.set(i % 2 === 0 ? mood.primary : mood.secondary);
      h.material.opacity = 0.25 + bVal * 0.48;
      h.rotation.x = Math.sin(t * 0.7 + i) * 0.18;
      h.rotation.y = Math.cos(t * 0.6 + i) * 0.22;
    }

    const isPortalScene = ch.id === 'ch01' || ch.id === 'ch10';
    this.portalGroup.visible = isPortalScene;
    this.shieldGroup.visible = ch.id === 'ch08';

    const enterEase = easeOutBack(transIn);
    const baseZ = this.portrait ? 9.4 : 7.4;
    let camX = Math.sin(t * 0.35) * 0.20;
    let camY = (this.portrait ? 0.2 : 0.12) + Math.cos(t * 0.28) * 0.10;
    let camZ = baseZ;

    if (ch.transitionType === 'whip_orbit' && transIn < 1) {
      camX += Math.sin((1 - easeOutCubic(transIn)) * Math.PI) * 3.6;
      camZ += (1 - easeOutCubic(transIn)) * 1.4;
    } else if (ch.transitionType === 'z_tunnel' && transIn < 1) {
      camZ = lerp(12.2, baseZ, easeOutCubic(transIn));
    } else if (ch.transitionType === 'epic_zoom' && transIn < 1) {
      camZ = lerp(11.0, baseZ - 0.35, easeOutCubic(transIn));
    }

    if (ch.id === 'ch01') {
      // Doors swing wide open (0.3s..2.6s), then camera flies cleanly THROUGH the doorway (2.4s..4.2s)
      // so the portal passes behind camera as the 3D phone glides unobstructed onto the stage!
      const openT = easeInOutCubic(clamp((t - 0.3) / 2.2));
      this.leftDoorPivot.rotation.y = -openT * 1.48;
      this.rightDoorPivot.rotation.y = openT * 1.48;
      const flyT = easeInOutCubic(clamp((t - 2.2) / 2.3));
      this.portalGroup.visible = flyT < 0.98;
      this.portalCore.material.opacity = (0.45 + openT * 0.45) * (1 - flyT);
      this.portalGroup.position.set(this.portrait ? 0 : lerp(0.4, 0.7, flyT), 0.12, lerp(0.8, 8.8, flyT));
      this.portalGroup.scale.setScalar(lerp(1.0, 1.45, flyT));

      const phoneIn = easeOutCubic(clamp((t - 3.3) / 1.7));
      this.phoneGroup.visible = t > 3.25;
      this.phoneGroup.position.set(this.portrait ? 0 : 2.05, this.portrait ? 0.36 : -0.04, lerp(-1.8, 0.35, phoneIn));
      this.phoneGroup.rotation.set(0.03, (this.portrait ? 0 : -0.22) + Math.sin(t * 0.7) * 0.08, 0);
      this.phoneGroup.scale.setScalar(lerp(0.55, this.portrait ? 0.94 : 1.0, phoneIn));
    } else if (ch.id === 'ch10') {
      // Grand Constellation Finale: Arched golden portal stands cleanly open like a royal halo behind the phone!
      const pull = easeInOutCubic(chProgress);
      this.leftDoorPivot.rotation.y = -1.48;
      this.rightDoorPivot.rotation.y = 1.48;
      const centerX = this.portrait ? 0 : 2.05;
      this.portalGroup.position.set(centerX, this.portrait ? 0.38 : 0.15, -2.5);
      this.portalGroup.scale.setScalar(1.48);
      this.portalCore.material.opacity = 0.70;
      this.phoneGroup.visible = true;
      this.phoneGroup.position.set(centerX, this.portrait ? 0.34 : 0.02, lerp(0.5, -0.2, pull));
      this.phoneGroup.rotation.set(0, Math.sin(t * 0.6) * 0.12 - (this.portrait ? 0 : 0.2), 0);
      this.phoneGroup.scale.setScalar(this.portrait ? 0.90 : 0.94);
      camZ = lerp(baseZ, baseZ + 1.9, pull);
    } else {
      this.phoneGroup.visible = true;
      const targetX = this.portrait ? 0 : (ch.id === 'ch05' || ch.id === 'ch04' ? 1.95 : 2.08);
      const targetY = this.portrait ? 0.36 : -0.05;
      const orbitRot = (1 - easeOutCubic(transIn)) * 0.85;
      this.phoneGroup.position.set(targetX, targetY + Math.sin(t * 1.1) * 0.06, 0.30);
      this.phoneGroup.rotation.set(
        Math.sin(t * 0.8) * 0.04,
        (this.portrait ? 0 : -0.20) + Math.sin(t * 0.65) * 0.10 + orbitRot,
        Math.cos(t * 0.5) * 0.02,
      );
      this.phoneGroup.scale.setScalar(lerp(0.84, this.portrait ? 0.94 : 1.03, clamp(enterEase)));
    }

    // Spread flanking hologram cards wider so zero overlap with main phone
    const showWings = !this.portrait && ['ch03', 'ch04', 'ch05', 'ch06', 'ch07', 'ch09'].includes(ch.id);
    this.leftWing.visible = showWings;
    this.rightWing.visible = showWings;
    if (showWings) {
      const wEase = easeOutCubic(transIn);
      this.leftWing.position.set(lerp(-0.20, -0.58, wEase), -0.06 + Math.sin(t * 0.9 + 1) * 0.08, -1.65);
      this.leftWing.rotation.set(0.04, 0.34, -0.03);
      this.rightWing.position.set(lerp(4.10, 4.58, wEase), -0.04 + Math.sin(t * 0.9 + 2.4) * 0.08, -1.55);
      this.rightWing.rotation.set(0.04, -0.36, 0.03);
    }

    if (ch.id === 'ch08') {
      this.shieldGroup.position.copy(this.phoneGroup.position);
      this.shieldGroup.rotation.y = t * 0.55;
      this.shieldGroup.rotation.x = Math.sin(t * 0.4) * 0.18;
      this.shieldGroup.scale.setScalar(0.88 + voEnv * 0.05);
    }

    this.haloGroup.position.set(this.phoneGroup.visible ? this.phoneGroup.position.x : 0.7, this.portrait ? 0.34 : 0, -2.2);
    this.camera.position.set(camX, camY, camZ);
    this.camera.lookAt(this.portrait ? 0 : 0.7, 0.05, 0);

    this.renderer.render(this.scene, this.camera);

    const ctx = this.outCtx;
    const W = this.width;
    const H = this.height;
    ctx.drawImage(this.glCanvas, 0, 0, W, H);
    if (!opts.skipHud) {
      this._drawHudOverlay(ctx, W, H, t, ch, chProgress, transIn, transOut, voEnv, bassEnv, bands, mood);
    }
    return f;
  }

  _drawHudOverlay(ctx, W, H, t, ch, chProgress, transIn, transOut, voEnv, bassEnv, bands, mood) {
    const sc = this.portrait ? W / 1080 : W / 1920;

    if (!this.portrait) {
      const gLeft = ctx.createLinearGradient(0, 0, W * 0.54, 0);
      gLeft.addColorStop(0, 'rgba(8,6,10,0.88)');
      gLeft.addColorStop(0.65, 'rgba(8,6,10,0.48)');
      gLeft.addColorStop(1, 'rgba(8,6,10,0)');
      ctx.fillStyle = gLeft;
      ctx.fillRect(0, 0, W * 0.54, H);
    } else {
      const gTop = ctx.createLinearGradient(0, 0, 0, 380 * sc);
      gTop.addColorStop(0, 'rgba(8,6,10,0.86)');
      gTop.addColorStop(1, 'rgba(8,6,10,0)');
      ctx.fillStyle = gTop;
      ctx.fillRect(0, 0, W, 380 * sc);

      const gBot = ctx.createLinearGradient(0, 1200 * sc, 0, H);
      gBot.addColorStop(0, 'rgba(8,6,10,0)');
      gBot.addColorStop(0.45, 'rgba(8,6,10,0.82)');
      gBot.addColorStop(1, 'rgba(8,6,10,0.94)');
      ctx.fillStyle = gBot;
      ctx.fillRect(0, 1200 * sc, W, H - 1200 * sc);
    }

    const padX = this.portrait ? 54 * sc : 76 * sc;
    const topY = this.portrait ? 64 * sc : 46 * sc;
    const logoImg = this.images.get('/assets/screens/app_icon.png');
    if (logoImg) {
      ctx.save();
      roundRectPath(ctx, padX, topY, 44 * sc, 44 * sc, 12 * sc);
      ctx.clip();
      ctx.drawImage(logoImg, padX, topY, 44 * sc, 44 * sc);
      ctx.restore();
      ctx.strokeStyle = 'rgba(232, 192, 105, 0.7)';
      ctx.lineWidth = 1.5 * sc;
      roundRectPath(ctx, padX, topY, 44 * sc, 44 * sc, 12 * sc);
      ctx.stroke();
    }

    ctx.fillStyle = '#FFF0CB';
    ctx.font = `700 ${Math.round(21 * sc)}px BeVietnamPro, sans-serif`;
    ctx.fillText('DUNUKHA RADIO', padX + 58 * sc, topY + 23 * sc);
    ctx.fillStyle = 'rgba(232, 192, 105, 0.85)';
    ctx.font = `500 ${Math.round(13 * sc)}px BeVietnamPro, sans-serif`;
    ctx.fillText('NGÔI NHÀ ÂM NHẠC · v8.5 FORTRESS · GIỌNG DÝ CUTE', padX + 58 * sc, topY + 42 * sc);

    const specRightX = this.portrait ? W - 56 * sc : W - 76 * sc;
    const barCount = 12;
    const barW = 4.5 * sc;
    const barGap = 4 * sc;
    for (let i = 0; i < barCount; i++) {
      const bv = bands[i] ?? voEnv;
      const bh = (6 + bv * 26) * sc;
      const bx = specRightX - (barCount - i) * (barW + barGap);
      const by = topY + 34 * sc - bh;
      ctx.fillStyle = i % 2 === 0 ? mood.primary : mood.secondary;
      roundRectPath(ctx, bx, by, barW, bh, 2 * sc);
      ctx.fill();
    }

    const progY = topY + 58 * sc;
    const progW = this.portrait ? W - padX * 2 : 520 * sc;
    const segGap = 6 * sc;
    const segW = (progW - segGap * 9) / 10;
    for (let i = 0; i < 10; i++) {
      const sx = padX + i * (segW + segGap);
      ctx.fillStyle = 'rgba(255,255,255,0.12)';
      roundRectPath(ctx, sx, progY, segW, 3.5 * sc, 2 * sc);
      ctx.fill();
      const fillRatio = i + 1 < ch.index ? 1 : (i + 1 === ch.index ? chProgress : 0);
      if (fillRatio > 0) {
        ctx.fillStyle = mood.primary;
        roundRectPath(ctx, sx, progY, segW * fillRatio, 3.5 * sc, 2 * sc);
        ctx.fill();
      }
    }

    const enterT = easeOutCubic(clamp(transIn * 1.15));
    const exitFade = easeOutCubic(transOut);
    ctx.save();
    ctx.globalAlpha = enterT * exitFade;

    if (!this.portrait) {
      const textX = padX;
      const slideX = (1 - enterT) * -36 * sc;
      const baseY = 300 * sc;

      const badgeTxt = `CHƯƠNG ${String(ch.index).padStart(2, '0')} / 10`;
      ctx.font = `700 ${Math.round(14 * sc)}px BeVietnamPro, sans-serif`;
      const bw = ctx.measureText(badgeTxt).width + 32 * sc;
      ctx.fillStyle = 'rgba(232, 192, 105, 0.16)';
      ctx.strokeStyle = mood.primary;
      ctx.lineWidth = 1.2 * sc;
      roundRectPath(ctx, textX + slideX, baseY - 36 * sc, bw, 32 * sc, 16 * sc);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = mood.primary;
      ctx.fillText(badgeTxt, textX + slideX + 16 * sc, baseY - 15 * sc);

      ctx.fillStyle = '#FFF7E4';
      ctx.font = `800 ${Math.round(50 * sc)}px BeVietnamPro, sans-serif`;
      const words = ch.title.split(' ');
      const lines = [];
      let cur = '';
      for (const w of words) {
        const test = cur ? `${cur} ${w}` : w;
        if (ctx.measureText(test).width > 700 * sc && cur) {
          lines.push(cur);
          cur = w;
        } else {
          cur = test;
        }
      }
      if (cur) lines.push(cur);
      lines.forEach((ln, li) => {
        ctx.fillText(ln, textX + slideX, baseY + 52 * sc + li * 62 * sc);
      });

      const afterTitleY = baseY + 52 * sc + lines.length * 62 * sc + 12 * sc;
      ctx.fillStyle = 'rgba(232, 192, 105, 0.92)';
      ctx.font = `600 ${Math.round(24 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText(ch.subtitle, textX + slideX, afterTitleY);

      const pills = ch.pills || [];
      pills.forEach((pill, pi) => {
        const pReveal = easeOutBack(clamp((t - ch.startSec - 0.35 - pi * 0.55) / 0.55));
        if (pReveal <= 0.01) return;
        const py = afterTitleY + 46 * sc + pi * 54 * sc;
        const px = textX + (1 - pReveal) * -28 * sc;
        ctx.save();
        ctx.globalAlpha = clamp(pReveal) * exitFade;
        ctx.font = `700 ${Math.round(18 * sc)}px BeVietnamPro, sans-serif`;
        const pw = ctx.measureText(pill).width + 44 * sc;
        ctx.fillStyle = 'rgba(20, 15, 28, 0.86)';
        ctx.strokeStyle = 'rgba(232, 192, 105, 0.45)';
        ctx.lineWidth = 1.4 * sc;
        roundRectPath(ctx, px, py, pw, 42 * sc, 21 * sc);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = mood.primary;
        ctx.beginPath();
        ctx.arc(px + 20 * sc, py + 21 * sc, 4.5 * sc, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#F7EFE2';
        ctx.fillText(pill, px + 34 * sc, py + 27 * sc);
        ctx.restore();
      });
    } else {
      const cy = 185 * sc;
      ctx.textAlign = 'center';
      ctx.fillStyle = mood.primary;
      ctx.font = `700 ${Math.round(22 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText(`CHƯƠNG ${String(ch.index).padStart(2, '0')} · ${ch.subtitle.toUpperCase()}`, W / 2, cy);

      ctx.fillStyle = '#FFF7E4';
      ctx.font = `800 ${Math.round(46 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText(ch.title, W / 2, cy + 56 * sc, W - 110 * sc);

      const activePillIdx = Math.min((ch.pills || []).length - 1, Math.floor(chProgress * (ch.pills || []).length));
      const activePill = (ch.pills || [])[activePillIdx];
      if (activePill) {
        ctx.font = `700 ${Math.round(24 * sc)}px BeVietnamPro, sans-serif`;
        const pw = Math.min(W - 180 * sc, ctx.measureText(activePill).width + 64 * sc);
        const py = 1280 * sc;
        ctx.fillStyle = 'rgba(20, 15, 28, 0.90)';
        ctx.strokeStyle = mood.primary;
        ctx.lineWidth = 1.8 * sc;
        roundRectPath(ctx, (W - pw) / 2, py, pw, 54 * sc, 27 * sc);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#FFF0CB';
        ctx.fillText(activePill, W / 2, py + 35 * sc);
      }
      ctx.textAlign = 'left';
    }
    ctx.restore();

    const beat = this._getBeatAt(t);
    if (beat) {
      const bProg = clamp((t - beat.startSec) / Math.max(0.2, beat.durationSec));
      const bFade = clamp((t - beat.startSec + 0.04) / 0.18) * clamp((beat.endSec + 0.14 - t) / 0.18);
      ctx.save();
      ctx.globalAlpha = bFade;
      const fontSize = this.portrait ? Math.round(25 * sc) : Math.round(28 * sc);
      ctx.font = `700 ${fontSize}px BeVietnamPro, sans-serif`;
      const lines = beat.subtitleLines || [];
      const lineWidths = lines.map((l) => ctx.measureText(l).width);
      const maxLw = Math.max(200 * sc, ...lineWidths);
      const boxW = Math.min(this.portrait ? W - 210 * sc : W - 180 * sc, maxLw + 52 * sc);
      const lineH = fontSize * 1.40;
      const boxH = lines.length * lineH + 26 * sc;
      const boxY = this.portrait ? 1365 * sc : H - boxH - 42 * sc;
      const boxX = (W - boxW) / 2;

      ctx.fillStyle = 'rgba(8, 6, 10, 0.84)';
      ctx.strokeStyle = 'rgba(232, 192, 105, 0.36)';
      ctx.lineWidth = 1.5 * sc;
      roundRectPath(ctx, boxX, boxY, boxW, boxH, 18 * sc);
      ctx.fill();
      ctx.stroke();

      const totalChars = Math.max(1, lines.join('').length);
      let charCursor = 0;
      const litChars = bProg * totalChars;

      ctx.textAlign = 'center';
      lines.forEach((ln, li) => {
        const ly = boxY + 18 * sc + (li + 0.78) * lineH;
        const cx = W / 2;
        const lw = lineWidths[li];
        const lineStartChar = charCursor;
        const lineEndChar = charCursor + ln.length;
        charCursor = lineEndChar;

        ctx.fillStyle = '#EFE7DA';
        ctx.fillText(ln, cx, ly, boxW - 36 * sc);

        const lineLit = clamp((litChars - lineStartChar) / Math.max(1, ln.length));
        if (lineLit > 0.005) {
          ctx.save();
          ctx.beginPath();
          const leftEdge = cx - Math.min(lw, boxW - 36 * sc) / 2;
          ctx.rect(leftEdge - 4, ly - lineH, Math.min(lw, boxW - 36 * sc) * lineLit + 8, lineH * 1.3);
          ctx.clip();
          ctx.fillStyle = '#FFE08A';
          ctx.fillText(ln, cx, ly, boxW - 36 * sc);
          ctx.restore();
        }
      });
      ctx.textAlign = 'left';
      ctx.restore();
    }

    if (transIn < 0.32) {
      const gleam = Math.sin((transIn / 0.32) * Math.PI) * 0.22;
      ctx.fillStyle = `rgba(255, 232, 175, ${gleam.toFixed(3)})`;
      ctx.fillRect(0, 0, W, H);
    }
  }

  renderStaticCover(kind) {
    const ch5 = this.timeline.chapters.find((c) => c.id === 'ch05') || this.timeline.chapters[0];
    this.renderFrame(Math.round((ch5.startSec + 4.5) * 30), { skipHud: true });
    const ctx = this.outCtx;
    const W = this.width;
    const H = this.height;
    const sc = this.portrait ? W / 1080 : W / 1920;
    const logoImg = this.images.get('/assets/screens/app_icon.png');

    if (!this.portrait) {
      // Sleek left directional scrim for crisp YouTube thumbnail typography (zero ghosting!)
      const gLeft = ctx.createLinearGradient(0, 0, W * 0.62, 0);
      gLeft.addColorStop(0, 'rgba(8,6,10,0.94)');
      gLeft.addColorStop(0.65, 'rgba(8,6,10,0.72)');
      gLeft.addColorStop(1, 'rgba(8,6,10,0)');
      ctx.fillStyle = gLeft;
      ctx.fillRect(0, 0, W * 0.62, H);

      ctx.save();
      if (logoImg) {
        roundRectPath(ctx, 84 * sc, 94 * sc, 72 * sc, 72 * sc, 18 * sc);
        ctx.save();
        ctx.clip();
        ctx.drawImage(logoImg, 84 * sc, 94 * sc, 72 * sc, 72 * sc);
        ctx.restore();
        ctx.strokeStyle = 'rgba(232,192,105,0.85)';
        ctx.lineWidth = 2.5 * sc;
        roundRectPath(ctx, 84 * sc, 94 * sc, 72 * sc, 72 * sc, 18 * sc);
        ctx.stroke();
      }
      ctx.fillStyle = '#FFE08A';
      ctx.font = `800 ${Math.round(34 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('DUNUKHA RADIO · v8.5 FORTRESS', 176 * sc, 142 * sc);

      ctx.fillStyle = '#FFFFFF';
      ctx.font = `800 ${Math.round(114 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('NGÔI NHÀ', 84 * sc, 340 * sc);
      ctx.fillText('ÂM NHẠC', 84 * sc, 476 * sc);
      ctx.fillStyle = '#E8C069';
      ctx.fillText('LIVE 24/7', 84 * sc, 612 * sc);

      const pillTxt = '1 DJ + 8 MIC · QUÀ 60 FPS · GIỌNG DÝ CUTE';
      ctx.font = `700 ${Math.round(32 * sc)}px BeVietnamPro, sans-serif`;
      const pw = ctx.measureText(pillTxt).width + 64 * sc;
      ctx.fillStyle = 'rgba(20, 15, 28, 0.90)';
      ctx.strokeStyle = '#E8C069';
      ctx.lineWidth = 2.2 * sc;
      roundRectPath(ctx, 84 * sc, 680 * sc, pw, 64 * sc, 32 * sc);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#FFF0CB';
      ctx.fillText(pillTxt, 116 * sc, 724 * sc);

      ctx.fillStyle = 'rgba(239, 231, 218, 0.9)';
      ctx.font = `600 ${Math.round(30 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('dunukha.store  ·  app.dunukha.store', 84 * sc, 825 * sc);
      ctx.restore();
    } else {
      // Sleek top + bottom portrait cover scrims (zero HUD ghosting underneath!)
      const gTop = ctx.createLinearGradient(0, 0, 0, 460 * sc);
      gTop.addColorStop(0, 'rgba(8,6,10,0.95)');
      gTop.addColorStop(1, 'rgba(8,6,10,0)');
      ctx.fillStyle = gTop;
      ctx.fillRect(0, 0, W, 460 * sc);

      const gBot = ctx.createLinearGradient(0, 1280 * sc, 0, H);
      gBot.addColorStop(0, 'rgba(8,6,10,0)');
      gBot.addColorStop(0.35, 'rgba(8,6,10,0.92)');
      gBot.addColorStop(1, 'rgba(8,6,10,0.98)');
      ctx.fillStyle = gBot;
      ctx.fillRect(0, 1280 * sc, W, H - 1280 * sc);

      ctx.save();
      ctx.textAlign = 'center';
      if (logoImg) {
        ctx.save();
        roundRectPath(ctx, (W - 92 * sc) / 2, 125 * sc, 92 * sc, 92 * sc, 24 * sc);
        ctx.clip();
        ctx.drawImage(logoImg, (W - 92 * sc) / 2, 125 * sc, 92 * sc, 92 * sc);
        ctx.restore();
        ctx.strokeStyle = '#E8C069';
        ctx.lineWidth = 2.5 * sc;
        roundRectPath(ctx, (W - 92 * sc) / 2, 125 * sc, 92 * sc, 92 * sc, 24 * sc);
        ctx.stroke();
      }
      ctx.fillStyle = '#FFE08A';
      ctx.font = `800 ${Math.round(32 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('DUNUKHA RADIO · v8.5 FORTRESS', W / 2, 275 * sc);

      ctx.fillStyle = '#FFFFFF';
      ctx.font = `800 ${Math.round(66 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('NGÔI NHÀ ÂM NHẠC', W / 2, 1465 * sc);
      ctx.fillStyle = '#E8C069';
      ctx.font = `800 ${Math.round(44 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('LIVE 24/7 · GIỌNG DÝ CUTE', W / 2, 1532 * sc);
      ctx.fillStyle = '#EFE7DA';
      ctx.font = `600 ${Math.round(30 * sc)}px BeVietnamPro, sans-serif`;
      ctx.fillText('dunukha.store  ·  app.dunukha.store', W / 2, 1605 * sc);
      ctx.restore();
    }
    return kind;
  }
}

const engine = new DnkPromoSceneEngine();
window.__dnkEngine = engine;
window.initDnkScene = (opts) => engine.init(opts);
window.renderFrame = (idx) => engine.renderFrame(idx);
window.renderStaticCover = (kind) => engine.renderStaticCover(kind);
window.encodeAndPostFrame = async (endpoint) => {
  const blob = await new Promise((resolve) => engine.outCanvas.toBlob(resolve, 'image/jpeg', 0.90));
  const res = await fetch(endpoint, { method: 'POST', body: blob });
  if (!res.ok) throw new Error(`Frame upload failed: ${res.status}`);
};
window.streamAllFrames = async (wsUrl, startFrame, totalFrames) => {
  const ws = new WebSocket(wsUrl);
  ws.binaryType = 'arraybuffer';
  await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = () => reject(new Error('WS frame stream failed'));
  });
  try {
    for (let f = startFrame; f < totalFrames; f++) {
      engine.renderFrame(f);
      const blob = await new Promise((resolve) => engine.outCanvas.toBlob(resolve, 'image/jpeg', 0.89));
      // Light backpressure throttle on WS buffer so memory stays < 40 MB
      while (ws.bufferedAmount > 4 * 1024 * 1024) {
        await new Promise((r) => setTimeout(r, 8));
      }
      ws.send(blob);
      // Yield briefly every 10 frames so Chrome GC stays spotless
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
