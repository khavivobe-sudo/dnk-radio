#!/usr/bin/env node
/**
 * DNK Radio v6.4 — REAL Multi-User / Multi-Account Headless Chromium WebRTC Audio Simulation
 *
 * Boots the REAL Node `backend/` server (HTTP REST + Socket.IO `/rt`) on an ephemeral
 * SQLite database, launches REAL Headless Chromium with WebAudio synthetic voices
 * (distinct frequencies per speaker) and real `RTCPeerConnection` instances executing
 * the exact same W3C Perfect Negotiation + Single Persistent Audio Transceiver +
 * Opus/48000/2 + RED/FEC + Listener-to-Listener Mesh Pruning protocol as `LiveAudioEngine`.
 *
 * Exercises 6 demanding real-world scenarios across 8 distinct accounts:
 *   1. DJ opens room + 4 Listeners join → all 4 receive DJ's Opus audio; ZERO L↔L waste PCs.
 *   2. 3 Listeners climb onto seats via ALL 3 paths (Direct Request, Mic Queue Approval,
 *      DJ Invite) → FULL 4-speaker bidirectional RTP audio matrix (DJ ↔ G1 ↔ G2 ↔ G3) +
 *      passive Listener 4 hears all 4 speakers, strictly 1 transceiver/PC.
 *   3. Simultaneous Glare Storm + Mute/Unmute Churn + `speechMono` ↔ `djMusicStereo` switch.
 *   4. Multi-Account Switching & Rotating Guests (Users 5, 6, 7 log in, swap seats, host-mute,
 *      remove, re-queue) → 100% live bidirectional RTP audio between every new speaker pair.
 *   5. Socket Disconnect / Network Flap & Live-Edge Recovery mid-conversation.
 *   6. Real-time `audio:level` speaking-ring relay between seated speakers.
 *
 * Usage:
 *   node tools/sim_multi_speaker_webrtc.mjs
 */
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const BACKEND_DIR = path.join(ROOT, 'backend');
const SIO_CLIENT_JS = path.join(
  BACKEND_DIR,
  'node_modules',
  'socket.io',
  'client-dist',
  'socket.io.min.js',
);

function findChrome() {
  const candidates = [
    process.env.CHROME_PATH,
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    '/usr/bin/google-chrome',
    '/usr/bin/chromium',
  ].filter(Boolean);
  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  throw new Error('Chrome/Edge executable not found. Set CHROME_PATH.');
}

async function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = http.createServer();
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      srv.close(() => resolve(addr.port));
    });
    srv.on('error', reject);
  });
}

async function waitForHealth(baseUrl, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(`${baseUrl}/api/v1/health`);
      if (res.ok) return;
    } catch {
      // retry
    }
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error(`Backend failed to start within ${timeoutMs}ms`);
}

function buildHarnessHtml(backendUrl) {
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>DNK Radio Multi-Speaker WebRTC Simulation</title>
  <script src="/socket.io.min.js"></script>
</head>
<body>
<pre id="out">Booting...</pre>
<script>
(async () => {
  const BACKEND = ${JSON.stringify(backendUrl)};
  const logs = [];
  const log = (msg) => {
    const line = '[' + new Date().toISOString().slice(11, 23) + '] ' + msg;
    logs.push(line);
    document.getElementById('out').textContent = logs.slice(-40).join('\\n');
    fetch('/sim-log', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ line }),
    }).catch(() => {});
  };

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  async function api(method, path, { token, body } = {}) {
    const res = await fetch(BACKEND + path, {
      method,
      headers: {
        'content-type': 'application/json',
        ...(token ? { authorization: 'Bearer ' + token } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    let json = null;
    try { json = JSON.parse(text); } catch {}
    if (!res.ok) {
      throw new Error(method + ' ' + path + ' -> ' + res.status + ' ' + text);
    }
    return json?.data ?? json;
  }

  // Exact mirror of DualModeOpusSdpTransformer + OpusTuning (RED 63 + FEC + fullband 48kHz + usedtx=0)
  function tuneSdp(sdp, { stereo = false, maxBitrate = 64000 } = {}) {
    if (!sdp) return sdp;
    const lines = sdp.split(/\\r?\\n/);
    let opusPt = null;
    let redPt = null;
    for (const l of lines) {
      const om = l.match(/^a=rtpmap:(\\d+)\\s+opus\\/48000\\/2/i);
      if (om && !opusPt) opusPt = om[1];
      const rm = l.match(/^a=rtpmap:(\\d+)\\s+red\\/48000\\/2/i);
      if (rm && !redPt) redPt = rm[1];
    }
    if (!opusPt) return sdp;
    const fmtp = stereo
      ? 'minptime=10;ptime=20;useinbandfec=1;usedtx=0;stereo=1;sprop-stereo=1;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=128000'
      : 'minptime=20;ptime=20;useinbandfec=1;usedtx=0;stereo=0;sprop-stereo=0;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=' + maxBitrate;

    let fmtpWritten = false;
    const out = [];
    for (const l of lines) {
      if (l.startsWith('m=audio ') && redPt) {
        const parts = l.split(' ');
        const header = parts.slice(0, 3);
        const payloads = parts.slice(3);
        const ordered = [
          ...(payloads.includes(redPt) ? [redPt] : []),
          ...(payloads.includes(opusPt) ? [opusPt] : []),
          ...payloads.filter((p) => p !== redPt && p !== opusPt),
        ];
        out.push([...header, ...ordered].join(' '));
        continue;
      }
      if (l.startsWith('a=fmtp:' + opusPt + ' ')) {
        out.push('a=fmtp:' + opusPt + ' ' + fmtp);
        fmtpWritten = true;
        continue;
      }
      out.push(l);
    }
    if (!fmtpWritten) {
      const idx = out.findIndex((l) => l.startsWith('a=rtpmap:' + opusPt + ' '));
      if (idx >= 0) out.splice(idx + 1, 0, 'a=fmtp:' + opusPt + ' ' + fmtp);
    }
    if (redPt && !out.some((l) => l.startsWith('a=fmtp:' + redPt + ' '))) {
      const ridx = out.findIndex((l) => l.startsWith('a=rtpmap:' + redPt + ' '));
      if (ridx >= 0) out.splice(ridx + 1, 0, 'a=fmtp:' + redPt + ' ' + opusPt + '/' + opusPt);
    }
    return out.join('\\r\\n');
  }

  // Synthesize a continuous voice-modulated WebAudio MediaStream per speaker
  const audioCtx = new (window.AudioContext || window.webkitAudioContext)({ sampleRate: 48000 });
  function createSyntheticVoiceStream(freqHz) {
    const dest = audioCtx.createMediaStreamDestination();
    const osc = audioCtx.createOscillator();
    osc.type = 'triangle';
    osc.frequency.value = freqHz;
    const lfo = audioCtx.createOscillator();
    lfo.frequency.value = 3.5; // speech-like syllable modulation
    const lfoGain = audioCtx.createGain();
    lfoGain.gain.value = 0.18;
    const masterGain = audioCtx.createGain();
    masterGain.gain.value = 0.35;
    lfo.connect(lfoGain);
    lfoGain.connect(masterGain.gain);
    osc.connect(masterGain);
    masterGain.connect(dest);
    osc.start();
    lfo.start();
    const stream = dest.stream;
    stream._cleanup = () => {
      try { osc.stop(); lfo.stop(); osc.disconnect(); lfo.disconnect(); } catch {}
    };
    return stream;
  }

  /**
   * SimClient — Faithful JS mirror of our upgraded Flutter LiveAudioEngine:
   * - Single persistent audio transceiver per peer (replaceTrack + setDirection)
   * - Strict W3C Perfect Negotiation (immutable polite, makingOffer, ignoreOffer,
   *   isSettingRemoteAnswerPending, serialized per-peer async queue)
   * - Listener-to-listener mesh pruning via server isSpeaker metadata
   * - Opus/48000/2 + RED/FEC + Dual-Mode Speech/Music Stereo
   */
  class SimClient {
    constructor(label, freqHz) {
      this.label = label;
      this.freqHz = freqHz;
      this.token = null;
      this.user = null;
      this.socket = null;
      this.roomId = null;
      this.selfIsSpeaker = false;
      this.micOn = false;
      this.stereoMode = false;
      this.localStream = null;
      this.peers = new Map(); // userId -> peer obj
      this.serverPeers = new Set();
      this.speakerPeers = new Set();
      this.hasRoleMeta = false;
      this.peerMic = new Map();
      this.peerMicSeq = new Map();
      this.receivedAudioLevels = new Map(); // userId -> count
      this.audioEls = new Map();
      this.seats = [];
      this.disposed = false;
    }

    async login(emailKey, displayName) {
      const data = await api('POST', '/api/v1/auth/dev-login', {
        body: {
          email: emailKey + '.' + Date.now() + '@sim.dnk.vn',
          displayName,
          deviceId: 'sim-device-' + emailKey + '-' + Date.now(),
        },
      });
      this.token = data.accessToken;
      this.user = data.user;
      return this;
    }

    async connectSocket() {
      if (this.socket) {
        try { this.socket.disconnect(); } catch {}
      }
      this.socket = io(BACKEND, {
        path: '/rt',
        auth: { token: this.token },
        transports: ['websocket'],
        reconnection: false,
        forceNew: true,
      });

      this.socket.on('rtc:peers', (data) => void this._onPeers(data));
      this.socket.on('rtc:signal', (data) => void this._onSignal(data));
      this.socket.on('seat:update', (data) => {
        if (data?.roomId === this.roomId && Array.isArray(data.seats)) {
          this.seats = data.seats;
          const onSeat = this.seats.some((s) => s.state === 'occupied' && s.user?.id === this.user.id);
          if (onSeat && !this.selfIsSpeaker) {
            this.selfIsSpeaker = true;
            void this._syncMesh();
          }
        }
      });
      this.socket.on('audio:level', (data) => {
        if (data?.roomId === this.roomId && data?.userId) {
          this.receivedAudioLevels.set(
            data.userId,
            (this.receivedAudioLevels.get(data.userId) ?? 0) + 1,
          );
        }
      });

      await new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error(this.label + ' socket timeout')), 8000);
        this.socket.once('session:ready', () => { clearTimeout(t); resolve(); });
        this.socket.once('connect_error', (e) => { clearTimeout(t); reject(e); });
      });
    }

    async joinRoom(roomId, { isDj = false } = {}) {
      this.roomId = roomId;
      this.selfIsSpeaker = isDj;
      const snap = new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error(this.label + ' snapshot timeout')), 8000);
        const h = (p) => {
          if (p?.room?.id === roomId) {
            clearTimeout(t);
            this.socket.off('room:snapshot', h);
            this.seats = p.room.seats ?? [];
            resolve(p);
          }
        };
        this.socket.on('room:snapshot', h);
      });
      this.socket.emit('room:join', { roomId });
      await snap;
      this.socket.emit('rtc:announce', { roomId, micOn: this.micOn });
    }

    _wantedPeers() {
      const wanted = new Set();
      if (this.selfIsSpeaker || this.micOn) {
        for (const id of this.serverPeers) wanted.add(id);
      } else if (this.hasRoleMeta || this.speakerPeers.size > 0) {
        for (const id of this.speakerPeers) wanted.add(id);
      } else {
        for (const id of this.serverPeers) wanted.add(id);
      }
      wanted.delete(this.user.id);
      return wanted;
    }

    async _syncMesh() {
      if (this.disposed || !this.roomId) return;
      const wanted = this._wantedPeers();
      for (const id of [...this.peers.keys()]) {
        if (!wanted.has(id)) await this._closePeer(id);
      }
      const existingBefore = new Set(this.peers.keys());
      for (const id of wanted) {
        const peer = await this._ensurePeer(id);
        if (peer && peer.initialOfferer && !existingBefore.has(id)) {
          void this._negotiatePeer(peer);
        }
      }
    }

    async _ensurePeer(userId) {
      const existing = this.peers.get(userId);
      if (existing && !existing.closed) return existing;
      const selfId = this.user.id;
      const initialOfferer = selfId < userId;
      const polite = selfId > userId;

      const pc = new RTCPeerConnection({
        iceServers: [],
        bundlePolicy: 'max-bundle',
        rtcpMuxPolicy: 'require',
      });

      const peer = {
        userId,
        pc,
        initialOfferer,
        polite,
        makingOffer: false,
        ignoreOffer: false,
        isSettingRemoteAnswerPending: false,
        needsNegotiation: false,
        audioTransceiver: null,
        pendingIce: [],
        hasRemoteDescription: false,
        remoteTrack: null,
        closed: false,
        _chain: Promise.resolve(),
        enqueue(fn) {
          const next = this._chain.then(async () => {
            if (this.closed) return;
            await fn();
          });
          this._chain = next.catch(() => {});
          return next;
        },
      };

      pc.onicecandidate = (ev) => {
        if (!ev.candidate || !ev.candidate.candidate || peer.closed) return;
        this.socket.emit('rtc:ice', {
          roomId: this.roomId,
          toUserId: userId,
          candidate: {
            candidate: ev.candidate.candidate,
            sdpMid: ev.candidate.sdpMid,
            sdpMLineIndex: ev.candidate.sdpMLineIndex,
          },
        });
      };

      pc.ontrack = (ev) => {
        if (ev.track.kind !== 'audio') return;
        ev.track.enabled = true;
        peer.remoteTrack = ev.track;
        const stream = ev.streams?.[0] ?? new MediaStream([ev.track]);
        let el = this.audioEls.get(userId);
        if (!el) {
          el = document.createElement('audio');
          el.autoplay = true;
          el.muted = false; // headless Chrome has null sink; unmuted lets WebRTC populate real inbound audioLevel!
          document.body.appendChild(el);
          this.audioEls.set(userId, el);
        }
        el.srcObject = stream;
        el.play().catch(() => {});
      };

      this.peers.set(userId, peer);

      if (initialOfferer) {
        await this._ensureAudioTransceiver(peer, true);
        await this._syncLocalTrackOnPeer(peer, true);
      }
      return peer;
    }

    async _ensureAudioTransceiver(peer, allowCreate) {
      if (peer.closed) return null;
      const activeAudio = peer.pc.getTransceivers().filter(
        (t) => !t.stopped && (t.receiver.track?.kind === 'audio' || t.sender.track?.kind === 'audio'),
      );
      if (activeAudio.length > 0) {
        const associated = activeAudio.filter((t) => t.mid != null && t.mid !== '');
        const canonical = associated.length > 0 ? associated[0] : activeAudio[0];
        if (associated.length > 0 && activeAudio.length > 1) {
          for (const extra of activeAudio) {
            if (extra === canonical) continue;
            if (extra.mid == null || extra.mid === '') {
              try {
                await extra.sender.replaceTrack(null);
                extra.stop();
              } catch {}
            }
          }
        }
        peer.audioTransceiver = canonical;
        return canonical;
      }
      if (!allowCreate) return null;
      const track = this.micOn && this.localStream ? this.localStream.getAudioTracks()[0] : null;
      const tr = track
        ? peer.pc.addTransceiver(track, { direction: 'sendrecv', streams: [this.localStream] })
        : peer.pc.addTransceiver('audio', {
            direction: this.micOn || this.selfIsSpeaker ? 'sendrecv' : 'recvonly',
          });
      peer.audioTransceiver = tr;
      return tr;
    }

    async _syncLocalTrackOnPeer(peer, allowCreate) {
      if (peer.closed) return false;
      const tr = await this._ensureAudioTransceiver(peer, allowCreate);
      if (!tr) return false;
      const track = this.micOn && this.localStream ? this.localStream.getAudioTracks()[0] : null;
      const desiredDir = track ? 'sendrecv' : 'recvonly';
      let changed = false;
      if (tr.sender.track?.id !== track?.id) {
        await tr.sender.replaceTrack(track);
      }
      if (tr.direction !== desiredDir) {
        tr.direction = desiredDir;
        changed = true;
      }
      if (desiredDir === 'sendrecv' && tr.currentDirection !== 'sendrecv') {
        changed = true;
      }
      return changed;
    }

    _negotiatePeer(peer, { iceRestart = false } = {}) {
      return peer.enqueue(async () => {
        if (this.disposed || peer.closed) return;
        if (peer.pc.signalingState !== 'stable' || peer.isSettingRemoteAnswerPending) {
          peer.needsNegotiation = true;
          return;
        }
        peer.makingOffer = true;
        try {
          await this._syncLocalTrackOnPeer(peer, true);
          const offer = await peer.pc.createOffer(iceRestart ? { iceRestart: true } : undefined);
          const tuned = {
            type: offer.type,
            sdp: tuneSdp(offer.sdp, { stereo: this.stereoMode }),
          };
          await peer.pc.setLocalDescription(tuned);
          peer.needsNegotiation = false;
          this.socket.emit('rtc:offer', {
            roomId: this.roomId,
            toUserId: peer.userId,
            sdp: tuned,
          });
        } finally {
          peer.makingOffer = false;
        }
      });
    }

    async _onOffer(fromUserId, sdp) {
      const peer = await this._ensurePeer(fromUserId);
      if (!peer || peer.closed || !sdp?.sdp) return;
      await peer.enqueue(async () => {
        if (this.disposed || peer.closed) return;
        const stable = peer.pc.signalingState === 'stable';
        const collision = peer.makingOffer || !stable || peer.isSettingRemoteAnswerPending;
        peer.ignoreOffer = !peer.polite && collision;
        if (peer.ignoreOffer) return;
        if (collision) {
          await peer.pc.setLocalDescription({ type: 'rollback' });
        }
        await peer.pc.setRemoteDescription(sdp);
        peer.hasRemoteDescription = true;
        await this._flushIce(peer);
        await this._syncLocalTrackOnPeer(peer, false);
        const remoteWantsStereo = (sdp.sdp ?? '').includes('stereo=1') || (sdp.sdp ?? '').includes('sprop-stereo=1');
        const answer = await peer.pc.createAnswer();
        const tuned = {
          type: answer.type,
          sdp: tuneSdp(answer.sdp, {
            stereo: this.stereoMode || remoteWantsStereo,
            maxBitrate: (this.stereoMode || remoteWantsStereo) ? 128000 : 64000,
          }),
        };
        await peer.pc.setLocalDescription(tuned);
        this.socket.emit('rtc:answer', {
          roomId: this.roomId,
          toUserId: peer.userId,
          sdp: tuned,
        });
        const tr = peer.audioTransceiver;
        if (this.micOn && tr && tr.currentDirection !== 'sendrecv' && tr.currentDirection !== 'sendonly') {
          void this._negotiatePeer(peer);
        } else {
          peer.needsNegotiation = false;
        }
      });
    }

    async _onAnswer(fromUserId, sdp) {
      const peer = this.peers.get(fromUserId);
      if (!peer || peer.closed || !sdp?.sdp) return;
      await peer.enqueue(async () => {
        if (this.disposed || peer.closed) return;
        if (peer.pc.signalingState !== 'have-local-offer') return;
        peer.isSettingRemoteAnswerPending = true;
        try {
          await peer.pc.setRemoteDescription(sdp);
          peer.hasRemoteDescription = true;
          peer.ignoreOffer = false;
        } finally {
          peer.isSettingRemoteAnswerPending = false;
        }
        await this._flushIce(peer);
        if (peer.needsNegotiation) {
          void this._negotiatePeer(peer);
        }
      });
    }

    async _onIce(fromUserId, candidate) {
      const peer = this.peers.get(fromUserId);
      if (!peer || peer.closed || peer.ignoreOffer || !candidate?.candidate) return;
      if (!peer.hasRemoteDescription) {
        peer.pendingIce.push(candidate);
        return;
      }
      try { await peer.pc.addIceCandidate(candidate); } catch {}
    }

    async _flushIce(peer) {
      const list = peer.pendingIce.splice(0);
      for (const c of list) {
        try { await peer.pc.addIceCandidate(c); } catch {}
      }
    }

    async _onSignal(data) {
      if (this.disposed) return;
      if (data?.roomId && data.roomId !== this.roomId) return;
      const from = data?.fromUserId;
      if (!from || from === this.user.id) return;
      if (data.kind === 'offer') await this._onOffer(from, data.payload);
      else if (data.kind === 'answer') await this._onAnswer(from, data.payload);
      else if (data.kind === 'ice') await this._onIce(from, data.payload);
      else if (data.kind === 'bye') await this._closePeer(from);
    }

    async _onPeers(data) {
      if (this.disposed || data?.roomId !== this.roomId || !Array.isArray(data?.peers)) return;
      const prevMic = new Map(this.peerMic);
      const prevSeq = new Map(this.peerMicSeq);
      this.serverPeers.clear();
      this.speakerPeers.clear();
      this.peerMic.clear();
      this.peerMicSeq.clear();
      let sawMeta = false;
      for (const p of data.peers) {
        if (!p?.userId) continue;
        const hasRole = 'isSpeaker' in p || 'role' in p;
        if (hasRole) sawMeta = true;
        const isSpeaker = p.isSpeaker === true || p.role === 'dj' || p.role === 'speaker' || p.micOn === true;
        if (p.userId === this.user.id) {
          if (hasRole) this.selfIsSpeaker = isSpeaker;
          continue;
        }
        this.serverPeers.add(p.userId);
        if (isSpeaker) this.speakerPeers.add(p.userId);
        this.peerMic.set(p.userId, p.micOn === true);
        this.peerMicSeq.set(p.userId, Number(p.micSeq ?? 0));
      }
      this.hasRoleMeta = sawMeta;
      await this._syncMesh();

      for (const id of this.serverPeers) {
        const wasOn = prevMic.get(id) ?? false;
        const nowOn = this.peerMic.get(id) ?? false;
        const pSeq = prevSeq.get(id) ?? 0;
        const nSeq = this.peerMicSeq.get(id) ?? 0;
        if ((nowOn && !wasOn) || (nowOn && nSeq > pSeq)) {
          const peer = this.peers.get(id);
          if (peer && !peer.closed && peer.initialOfferer) {
            void this._negotiatePeer(peer);
          }
        }
      }
    }

    async startMic() {
      if (this.micOn && this.localStream) return;
      if (audioCtx.state === 'suspended') await audioCtx.resume();
      this.localStream = createSyntheticVoiceStream(this.freqHz);
      this.micOn = true;
      this.selfIsSpeaker = true;
      await this._syncMesh();
      const toNeg = [];
      for (const peer of this.peers.values()) {
        if (peer.closed) continue;
        if (!peer.hasRemoteDescription && !peer.initialOfferer) {
          peer.needsNegotiation = true;
          setTimeout(() => {
            if (!this.disposed && !peer.closed && (!peer.hasRemoteDescription || peer.needsNegotiation)) {
              void this._negotiatePeer(peer);
            }
          }, 220);
          continue;
        }
        const needs = await this._syncLocalTrackOnPeer(peer, true);
        if (needs || peer.pc.connectionState !== 'connected') toNeg.push(peer);
      }
      this.socket.emit('rtc:announce', {
        roomId: this.roomId,
        micOn: true,
        renegotiate: true,
      });
      for (const peer of toNeg) void this._negotiatePeer(peer);
    }

    async stopMic() {
      const old = this.localStream;
      this.localStream = null;
      this.micOn = false;
      for (const peer of this.peers.values()) {
        if (peer.closed) continue;
        const needs = await this._syncLocalTrackOnPeer(peer, false);
        if (needs) void this._negotiatePeer(peer);
      }
      if (old) {
        old._cleanup?.();
        for (const t of old.getTracks()) t.stop();
      }
      this.socket.emit('rtc:announce', { roomId: this.roomId, micOn: false });
    }

    async setStereoMode(stereo) {
      this.stereoMode = stereo;
      for (const peer of this.peers.values()) {
        if (!peer.closed) void this._negotiatePeer(peer);
      }
    }

    async _closePeer(userId) {
      const peer = this.peers.get(userId);
      if (!peer) return;
      this.peers.delete(userId);
      peer.closed = true;
      try { peer.pc.close(); } catch {}
      const el = this.audioEls.get(userId);
      if (el) { el.srcObject = null; el.remove(); this.audioEls.delete(userId); }
    }

    async leaveAndDisconnect() {
      await this.stopMic();
      for (const id of [...this.peers.keys()]) await this._closePeer(id);
      if (this.socket && this.roomId) {
        this.socket.emit('room:leave', { roomId: this.roomId });
      }
      await sleep(100);
      this.socket?.disconnect();
      this.socket = null;
      this.roomId = null;
      this.selfIsSpeaker = false;
    }

    async peerMetrics(targetUserId) {
      const peer = this.peers.get(targetUserId);
      if (!peer || peer.closed) return null;
      const stats = await peer.pc.getStats();
      const codecs = new Map();
      let bytesReceived = 0;
      let bytesSent = 0;
      let inAudioLevel = 0;
      let outAudioLevel = 0;
      let inboundCodec = null;
      let outboundCodec = null;
      let inboundFmtp = '';
      for (const r of stats.values()) {
        if (r.type === 'codec') codecs.set(r.id, r);
      }
      for (const r of stats.values()) {
        if (r.type === 'inbound-rtp' && r.kind === 'audio') {
          bytesReceived += r.bytesReceived ?? 0;
          if (typeof r.audioLevel === 'number') inAudioLevel = Math.max(inAudioLevel, r.audioLevel);
          const c = codecs.get(r.codecId);
          if (c) {
            inboundCodec = c.mimeType;
            inboundFmtp = c.sdpFmtpLine ?? '';
          }
        } else if (r.type === 'outbound-rtp' && r.kind === 'audio') {
          bytesSent += r.bytesSent ?? 0;
          const c = codecs.get(r.codecId);
          if (c) outboundCodec = c.mimeType;
        } else if (r.type === 'media-source' && r.kind === 'audio') {
          if (typeof r.audioLevel === 'number') outAudioLevel = Math.max(outAudioLevel, r.audioLevel);
        }
      }
      return {
        connectionState: peer.pc.connectionState,
        iceState: peer.pc.iceConnectionState,
        signalingState: peer.pc.signalingState,
        transceiverCount: peer.pc.getTransceivers().filter((t) => !t.stopped).length,
        bytesReceived,
        bytesSent,
        inAudioLevel,
        outAudioLevel,
        inboundCodec,
        outboundCodec,
        inboundFmtp,
      };
    }
  }

  async function waitUntil(desc, fn, timeoutMs = 12000) {
    const start = Date.now();
    let lastErr = '';
    while (Date.now() - start < timeoutMs) {
      try {
        const res = await fn();
        if (res === true) return;
        lastErr = typeof res === 'string' ? res : 'condition false';
      } catch (e) {
        lastErr = String(e?.message ?? e);
      }
      await sleep(200);
    }
    throw new Error('TIMEOUT [' + desc + ']: ' + lastErr);
  }

  async function verifyAudioPair(receiver, sender, { requireOpus = true, minBytes = 400 } = {}) {
    await waitUntil(receiver.label + ' <- ' + sender.label, async () => {
      const m = await receiver.peerMetrics(sender.user.id);
      if (!m) return 'no PC to ' + sender.label;
      if (m.connectionState !== 'connected' && m.iceState !== 'connected' && m.iceState !== 'completed') {
        return 'state=' + m.connectionState + '/' + m.iceState + ' sig=' + m.signalingState;
      }
      if (m.signalingState !== 'stable') return 'sig=' + m.signalingState;
      if (m.transceiverCount !== 1) return 'DUPLICATE TRANSCEIVERS: ' + m.transceiverCount;
      if (m.bytesReceived < minBytes) return 'bytesReceived=' + m.bytesReceived;
      if (requireOpus && m.inboundCodec && !m.inboundCodec.toLowerCase().includes('opus')) {
        return 'wrong codec=' + m.inboundCodec;
      }
      return true;
    }, 14000);
    return receiver.peerMetrics(sender.user.id);
  }

  const results = [];
  const runScenario = async (name, fn) => {
    log('=== SCENARIO: ' + name + ' ===');
    const t0 = Date.now();
    try {
      const detail = await fn();
      const ms = Date.now() - t0;
      log('PASS: ' + name + ' (' + ms + 'ms) ' + (detail ?? ''));
      results.push({ name, ok: true, ms, detail: detail ?? '' });
    } catch (err) {
      const ms = Date.now() - t0;
      log('FAIL: ' + name + ' (' + ms + 'ms): ' + (err?.stack ?? err));
      results.push({ name, ok: false, ms, error: String(err?.message ?? err) });
      throw err;
    }
  };

  let allOk = false;
  let fatalError = null;

  try {
    const dj = await new SimClient('DJ', 220).login('sim.dj', 'DJ Minh Anh');
    const l1 = await new SimClient('Guest1', 330).login('sim.l1', 'Khach 1 An');
    const l2 = await new SimClient('Guest2', 440).login('sim.l2', 'Khach 2 Binh');
    const l3 = await new SimClient('Guest3', 550).login('sim.l3', 'Khach 3 Chi');
    const l4 = await new SimClient('Listener4', 0).login('sim.l4', 'Nguoi Nghe 4');

    const room = await api('POST', '/api/v1/rooms', {
      token: dj.token,
      body: { title: 'DNK Multi-Speaker Stress Test', guestSeatCount: 4 },
    });
    const roomId = room.id;

    // ----------------------------------------------------------------------
    // SCENARIO 1: DJ + 4 Listeners (Verify Opus audio + ZERO L↔L waste PCs!)
    // ----------------------------------------------------------------------
    await runScenario('1. DJ + 4 Listeners (Opus + Mesh Pruning)', async () => {
      await Promise.all([dj, l1, l2, l3, l4].map((c) => c.connectSocket()));
      await dj.joinRoom(roomId, { isDj: true });
      await dj.startMic();
      for (const l of [l1, l2, l3, l4]) {
        await l.joinRoom(roomId, { isDj: false });
      }
      for (const l of [l1, l2, l3, l4]) {
        const m = await verifyAudioPair(l, dj);
        if (l.peers.size !== 1) {
          throw new Error(l.label + ' has ' + l.peers.size + ' PCs (expected 1 to DJ, listener↔listener pruning broken!)');
        }
        log('  ' + l.label + ' <- DJ: ' + m.bytesReceived + 'B codec=' + m.inboundCodec + ' lvl=' + m.inAudioLevel.toFixed(3) + ' PCs=' + l.peers.size);
      }
      return '4/4 listeners receive Opus from DJ; 0 wasted L↔L PeerConnections';
    });

    // ----------------------------------------------------------------------
    // SCENARIO 2: 3 Listeners Take Seats via ALL 3 Paths & Talk TO EACH OTHER!
    // ----------------------------------------------------------------------
    await runScenario('2. 4-Way Multi-Speaker Conversation (DJ ↔ G1 ↔ G2 ↔ G3 + L4)', async () => {
      // Path A: L1 direct seat request -> DJ accepts seat 0
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/request', { token: l1.token });
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/accept', {
        token: dj.token,
        body: { userId: l1.user.id },
      });
      await l1.startMic();

      // Path B: L2 joins Mic Queue -> DJ approves queue entry -> lands on seat 1!
      const qJoin = await api('POST', '/api/v1/rooms/' + roomId + '/queue', { token: l2.token });
      const qApp = await api('POST', '/api/v1/rooms/queue/' + qJoin.entry.id + '/approve', { token: dj.token });
      if (qApp.seatIndex !== 1) throw new Error('Expected queue approve onto seat 1, got ' + qApp.seatIndex);
      await l2.startMic();

      // Path C: DJ invites L3 to seat 2 -> L3 accepts invite!
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/invite', {
        token: dj.token,
        body: { userId: l3.user.id },
      });
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/accept', { token: l3.token });
      await l3.startMic();

      // Assert FULL BIDIRECTIONAL AUDIO MATRIX across ALL 4 speakers (12 directed paths!)
      const speakers = [dj, l1, l2, l3];
      let checked = 0;
      for (const rx of speakers) {
        for (const tx of speakers) {
          if (rx === tx) continue;
          const m = await verifyAudioPair(rx, tx);
          checked++;
          log('  ' + rx.label + ' <- ' + tx.label + ': ' + m.bytesReceived + 'B codec=' + m.inboundCodec + ' tr=' + m.transceiverCount + ' lvl=' + m.inAudioLevel.toFixed(3));
        }
      }
      // Assert passive Listener 4 receives ALL 4 speakers!
      for (const tx of speakers) {
        const m = await verifyAudioPair(l4, tx);
        checked++;
        log('  ' + l4.label + ' <- ' + tx.label + ': ' + m.bytesReceived + 'B codec=' + m.inboundCodec + ' tr=' + m.transceiverCount);
      }
      if (l4.peers.size !== 4) {
        throw new Error('Listener4 should have exactly 4 speaker PCs, has ' + l4.peers.size);
      }
      return checked + '/16 directed RTP audio paths flowing at Opus 48kHz (strictly 1 transceiver/PC)';
    });

    // ----------------------------------------------------------------------
    // SCENARIO 3: Simultaneous Glare Storm + Mute/Unmute + Stereo Preset Switch
    // ----------------------------------------------------------------------
    await runScenario('3. Simultaneous Glare Storm + Mute/Unmute + Stereo 128k Switch', async () => {
      // All 3 guests mute simultaneously
      await Promise.all([l1.stopMic(), l2.stopMic(), l3.stopMic()]);
      await sleep(300);

      // All 3 guests unmute AT THE EXACT SAME INSTANT + DJ switches to djMusicStereo!
      await Promise.all([
        l1.startMic(),
        l2.startMic(),
        l3.startMic(),
        dj.setStereoMode(true),
      ]);

      // Snapshot current byte counts then confirm fresh bytes keep flowing AFTER glare!
      const speakers = [dj, l1, l2, l3];
      const before = new Map();
      for (const rx of speakers) {
        for (const tx of speakers) {
          if (rx === tx) continue;
          const m = await rx.peerMetrics(tx.user.id);
          before.set(rx.label + '<-' + tx.label, m?.bytesReceived ?? 0);
        }
      }
      await sleep(1200);
      for (const rx of speakers) {
        for (const tx of speakers) {
          if (rx === tx) continue;
          const base = before.get(rx.label + '<-' + tx.label);
          await waitUntil('post-glare ' + rx.label + '<-' + tx.label, async () => {
            const m = await rx.peerMetrics(tx.user.id);
            if (!m) return 'missing PC';
            if (m.signalingState !== 'stable') return 'stuck sig=' + m.signalingState;
            if (m.transceiverCount !== 1) return 'tr=' + m.transceiverCount;
            if (m.bytesReceived <= base + 300) return 'no new RTP bytes: ' + m.bytesReceived + ' vs ' + base;
            return true;
          }, 12000);
        }
      }
      // Verify DJ's stereo 128k SDP actually negotiated stereo=1 on Guest1 (NOT downmixed to mono!)
      const mDj = await l1.peerMetrics(dj.user.id);
      log('  Post-glare DJ->Guest1 fmtp=' + mDj.inboundFmtp + ' audioLevel=' + mDj.inAudioLevel.toFixed(3));
      if (!mDj.inboundFmtp.includes('stereo=1') || !mDj.inboundFmtp.includes('maxaveragebitrate=128000')) {
        throw new Error('DJ Stereo 128k was downmixed by answerer! fmtp=' + mDj.inboundFmtp);
      }
      await dj.setStereoMode(false);
      return 'Zero glare deadlocks; Stereo 128k preserved end-to-end; all 12 speaker↔speaker paths streaming fresh RTP';
    });

    // ----------------------------------------------------------------------
    // SCENARIO 4: Account Switching & Rotating Guests (Users 5, 6, 7!)
    // ----------------------------------------------------------------------
    let u5, u6, u7;
    await runScenario('4. Rotating Multi-Account Swaps (Users 5, 6, 7 + Host Mute + Queue)', async () => {
      // Guest1 leaves seat 0 & logs out -> User 5 logs in with brand-new account & takes seat 0
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/leave', { token: l1.token });
      await l1.leaveAndDisconnect();

      u5 = await new SimClient('User5_New', 290).login('sim.u5', 'Tai Khoan Moi 5');
      await u5.connectSocket();
      await u5.joinRoom(roomId);
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/request', { token: u5.token });
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/accept', {
        token: dj.token,
        body: { userId: u5.user.id },
      });
      await u5.startMic();

      // DJ removes Guest2 from seat 1 -> Guest2 disconnects -> User 6 joins queue & gets approved!
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/1/remove', { token: dj.token });
      await l2.leaveAndDisconnect();

      u6 = await new SimClient('User6_Queue', 390).login('sim.u6', 'Tai Khoan Moi 6');
      await u6.connectSocket();
      await u6.joinRoom(roomId);
      const q6 = await api('POST', '/api/v1/rooms/' + roomId + '/queue', { token: u6.token });
      await api('POST', '/api/v1/rooms/queue/' + q6.entry.id + '/approve', { token: dj.token });
      await u6.startMic();

      // DJ host-mutes Guest3, then Guest3 leaves and User 7 takes seat 2 via invite!
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/host-mute', {
        token: dj.token,
        body: { muted: true },
      });
      await l3.stopMic();
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/leave', { token: l3.token });
      await l3.leaveAndDisconnect();

      u7 = await new SimClient('User7_Invite', 490).login('sim.u7', 'Tai Khoan Moi 7');
      await u7.connectSocket();
      await u7.joinRoom(roomId);
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/invite', {
        token: dj.token,
        body: { userId: u7.user.id },
      });
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/2/accept', { token: u7.token });
      await u7.startMic();

      // Verify FULL 4-WAY BIDIRECTIONAL AUDIO among NEW roster (DJ, User5, User6, User7) + Listener4!
      const activeSpeakers = [dj, u5, u6, u7];
      for (const rx of activeSpeakers) {
        for (const tx of activeSpeakers) {
          if (rx === tx) continue;
          const m = await verifyAudioPair(rx, tx);
          log('  [SWAP] ' + rx.label + ' <- ' + tx.label + ': ' + m.bytesReceived + 'B codec=' + m.inboundCodec + ' tr=' + m.transceiverCount);
        }
      }
      for (const tx of activeSpeakers) {
        await verifyAudioPair(l4, tx);
      }
      return '3/3 old accounts cleanly swapped for 3 brand-new accounts; 16/16 fresh RTP paths verified';
    });

    // ----------------------------------------------------------------------
    // SCENARIO 5: Socket Disconnect / Network Flap & Live-Edge Recovery
    // ----------------------------------------------------------------------
    await runScenario('5. Mid-Call Network Drop & Live-Edge Recovery', async () => {
      // Simulate abrupt network drop on User5
      await u5.stopMic();
      for (const id of [...u5.peers.keys()]) await u5._closePeer(id);
      u5.socket.disconnect();
      await sleep(400);

      // Reconnect socket, rejoin room, reclaim seat 0, and talk again!
      await u5.connectSocket();
      await u5.joinRoom(roomId);
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/request', { token: u5.token });
      await api('POST', '/api/v1/rooms/' + roomId + '/seats/0/accept', {
        token: dj.token,
        body: { userId: u5.user.id },
      });
      await u5.startMic();

      for (const peer of [dj, u6, u7]) {
        await verifyAudioPair(u5, peer);
        await verifyAudioPair(peer, u5);
      }
      await verifyAudioPair(l4, u5);
      return 'User5 recovered cleanly from abrupt disconnect with full bidirectional audio to DJ, U6, U7, L4';
    });

    // ----------------------------------------------------------------------
    // SCENARIO 6: Audio Level Relay (Speaking Rings Between Seated Guests)
    // ----------------------------------------------------------------------
    await runScenario('6. Speaking-Ring Audio Level Relay Across Seated Guests', async () => {
      u5.socket.emit('audio:level', { roomId, level: 0.72, speaking: true });
      u6.socket.emit('audio:level', { roomId, level: 0.65, speaking: true });
      await waitUntil('audio:level received', () => {
        const djSawU5 = (dj.receivedAudioLevels.get(u5.user.id) ?? 0) >= 1;
        const u7SawU5 = (u7.receivedAudioLevels.get(u5.user.id) ?? 0) >= 1;
        const l4SawU6 = (l4.receivedAudioLevels.get(u6.user.id) ?? 0) >= 1;
        if (!djSawU5 || !u7SawU5 || !l4SawU6) {
          return 'djSawU5=' + djSawU5 + ' u7SawU5=' + u7SawU5 + ' l4SawU6=' + l4SawU6;
        }
        return true;
      }, 5000);
      return 'Speaking-ring levels delivered across DJ, fellow seated guests, and listeners';
    });

    // Clean shutdown
    await Promise.all([dj, u5, u6, u7, l4].map((c) => c.leaveAndDisconnect().catch(() => {})));
    allOk = true;
  } catch (err) {
    fatalError = String(err?.stack ?? err);
  }

  await fetch('/sim-done', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ ok: allOk, results, error: fatalError }),
  });
})();
</script>
</body>
</html>`;
}

async function main() {
  const chromePath = findChrome();
  if (!existsSync(SIO_CLIENT_JS)) {
    throw new Error(`Missing socket.io client bundle at ${SIO_CLIENT_JS}`);
  }
  const sioClientSource = readFileSync(SIO_CLIENT_JS);
  const tmpDir = mkdtempSync(path.join(os.tmpdir(), 'dnk-webrtc-sim-'));
  const dbPath = path.join(tmpDir, 'sim.sqlite');
  const backendPort = await getFreePort();
  const harnessPort = await getFreePort();
  const backendUrl = `http://127.0.0.1:${backendPort}`;

  console.log(`[SIM] Starting real DNK backend on ${backendUrl} ...`);
  const backendProc = spawn(process.execPath, ['src/main.ts'], {
    cwd: BACKEND_DIR,
    env: {
      ...process.env,
      PORT: String(backendPort),
      HOST: '127.0.0.1',
      NODE_ENV: 'test',
      DB_DRIVER: 'sqlite',
      SQLITE_PATH: dbPath,
      JOBS_ENABLED: '0',
      ALLOW_DEV_LOGIN: '1',
      LOG_LEVEL: 'error',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let backendStderr = '';
  backendProc.stderr.on('data', (d) => { backendStderr += d.toString(); });

  let chromeProc = null;
  let harnessServer = null;

  try {
    await waitForHealth(backendUrl, 20000);
    console.log('[SIM] Real backend is LIVE and healthy!');

    let doneResolve;
    const donePromise = new Promise((resolve) => { doneResolve = resolve; });

    harnessServer = http.createServer((req, res) => {
      if (req.url === '/') {
        res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
        res.end(buildHarnessHtml(backendUrl));
        return;
      }
      if (req.url === '/socket.io.min.js') {
        res.writeHead(200, { 'content-type': 'application/javascript; charset=utf-8' });
        res.end(sioClientSource);
        return;
      }
      if (req.url === '/sim-log' && req.method === 'POST') {
        let body = '';
        req.on('data', (c) => { body += c; });
        req.on('end', () => {
          try {
            const parsed = JSON.parse(body);
            if (parsed.line) console.log(parsed.line);
          } catch {}
          res.writeHead(204);
          res.end();
        });
        return;
      }
      if (req.url === '/sim-done' && req.method === 'POST') {
        let body = '';
        req.on('data', (c) => { body += c; });
        req.on('end', () => {
          res.writeHead(204);
          res.end();
          try {
            doneResolve(JSON.parse(body));
          } catch (e) {
            doneResolve({ ok: false, error: 'Malformed report: ' + e.message, results: [] });
          }
        });
        return;
      }
      res.writeHead(404);
      res.end('Not found');
    });

    await new Promise((resolve) => harnessServer.listen(harnessPort, '127.0.0.1', resolve));
    const harnessUrl = `http://127.0.0.1:${harnessPort}/`;
    const chromeUserDir = path.join(tmpDir, 'chrome-profile');

    console.log(`[SIM] Launching Headless Chrome (${chromePath}) -> ${harnessUrl}`);
    chromeProc = spawn(
      chromePath,
      [
        '--headless=new',
        '--disable-gpu',
        '--no-sandbox',
        '--autoplay-policy=no-user-gesture-required',
        '--use-fake-ui-for-media-stream',
        '--use-fake-device-for-media-stream',
        '--disable-background-timer-throttling',
        '--disable-renderer-backgrounding',
        `--user-data-dir=${chromeUserDir}`,
        harnessUrl,
      ],
      { stdio: ['ignore', 'pipe', 'pipe'] },
    );

    const timeout = new Promise((_, reject) =>
      setTimeout(() => reject(new Error('Simulation timed out after 120s')), 120_000),
    );
    const report = await Promise.race([donePromise, timeout]);

    console.log('\n================ MULTI-SPEAKER WEBRTC SIMULATION SUMMARY ================');
    for (const r of report.results ?? []) {
      console.log(`  ${r.ok ? 'PASS' : 'FAIL'} | ${r.name} (${r.ms}ms)${r.detail ? ' — ' + r.detail : ''}${r.error ? ' — ' + r.error : ''}`);
    }
    console.log('=========================================================================');

    if (!report.ok) {
      console.error('[SIM] FAILED:', report.error);
      process.exitCode = 1;
    } else {
      console.log(`[SIM] ALL ${report.results.length}/${report.results.length} REAL WEBRTC MULTI-SPEAKER SCENARIOS PASSED 100%!`);
    }
  } finally {
    try { chromeProc?.kill('SIGKILL'); } catch {}
    try { harnessServer?.closeAllConnections?.(); harnessServer?.close(); } catch {}
    try { backendProc?.kill('SIGKILL'); } catch {}
    await new Promise((r) => setTimeout(r, 300));
    try { rmSync(tmpDir, { recursive: true, force: true }); } catch {}
    if (process.exitCode && backendStderr.trim()) {
      console.error('[SIM] Backend stderr:\n', backendStderr);
    }
    process.exit(process.exitCode ?? 0);
  }
}

main().catch((err) => {
  console.error('[SIM] FATAL:', err);
  process.exit(1);
});
