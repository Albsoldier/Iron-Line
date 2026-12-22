#!/usr/bin/env python3
"""Builds Iron Line's sounds (Phase 11, docs/PHASE_11_AUDIO_ATMOSPHERE.md).

    python3 tools/audio/build_audio.py [--cache <dir>]

Needs python3 with numpy, ffmpeg (with libvorbis) and npm. The high-quality sources are
downloaded into the cache (default ~/.cache/ironline-audio), outside the repository and
outside every export; only the finished game files are written into the project:

  game/sounds/win/<name>_<n>.wav   Windows (primary): 44.1 kHz 16-bit; Godot imports these with
                                   QOA compression (project.godot [importer_defaults])
  game/sounds/web/<name>_<n>.wav   browser (secondary): 22.05 kHz mono
  game/sounds/{win,web}/amb_*.ogg  the long ambience loops, streamed: Vorbis q5 stereo for
                                   Windows, q1 mono 22 kHz for the browser
  game/sounds/manifest.json        every sound: how many variations, file type, looped or not
Short effects are WAV, not Vorbis, because starting a Vorbis sound costs about 0.7 ms
of main-thread time (decoder set-up) against 0.03 ms for WAV, and a battle starts
about 50 sounds a second.

Sources (all CC0 1.0, pinned by npm integrity hash):
  @fastmotion/sfx 0.7.0                 the "SFX Kit by Wyzowl" (github.com/wyzowl/sfx-kit)
  com.mavrodiev.asset-library 1.4.0     Freesound recordings (authors in CREDITS.md)
  @netforge/asset-library-files 0.2.0   Kenney sound packs (hurt, land, metal impact)
Guns, explosions' blast and the hit-marker tones are synthesised here (numpy): no CC0
gun recordings were available on the sources this project can reach.
Deterministic: fixed random seeds, so a rebuild gives the same sounds.
"""
import argparse, base64, hashlib, json, os, subprocess, sys, tarfile
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "game", "sounds")
SR = 44100

PACKAGES = {
    "wyzowl": ("@fastmotion/sfx@0.7.0",
               "sha512-HsjnggdW4k6iZWdWO1Pu1N2jGZm+h7nEI8u7zry20z0G8ftqa7U2R5FEy02jtCbKR3Z+S3cRDS+rCxHPPu2PHQ=="),
    "mavrodiev": ("com.mavrodiev.asset-library@1.4.0",
                  "sha512-fcdgZoxoTmyNd8zBA8LQAS+RZ6FDGBuSK23RHPjiY/kL4fXNr0xlqX06kIf7t28FL5PY3NpjrBmyIj3LdUT7+A=="),
    "netforge": ("@netforge/asset-library-files@0.2.0",
                 "sha512-X4gGGUruDss512QMgHkYtJye5UUQptptEgk5bS0yCpJ7E8XBeh5cH9LHKkb0Ia3hWBBZZU/IIL4/qByJlijTDQ=="),
}


# --- Sources -----------------------------------------------------------------------------

def fetch(cache):
    """Downloads and unpacks the pinned packages (checked against their integrity hash)."""
    dirs = {}
    os.makedirs(cache, exist_ok=True)
    for key, (spec, integrity) in PACKAGES.items():
        dest = os.path.join(cache, key)
        if not os.path.isdir(os.path.join(dest, "package")):
            tgz = subprocess.run(["npm", "pack", spec, "--silent", "--pack-destination", cache],
                                 capture_output=True, text=True, check=True).stdout.strip().splitlines()[-1]
            path = os.path.join(cache, tgz)
            algo, want = integrity.split("-", 1)
            got = base64.b64encode(hashlib.new(algo, open(path, "rb").read()).digest()).decode()
            if got != want:
                sys.exit("integrity check failed for %s" % spec)
            os.makedirs(dest, exist_ok=True)
            with tarfile.open(path) as t:
                t.extractall(dest, filter="data")
        dirs[key] = os.path.join(dest, "package")
    return dirs


def decode(path, sr=SR, channels=1):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", str(channels), "-ar", str(sr), "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return x.reshape(-1, channels) if channels > 1 else x


def encode(x, path, sr, quality, channels):
    """Vorbis when `quality` is given, else 16-bit WAV."""
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1 and channels == 2:
        x = np.stack([x, x], axis=1)
    if x.ndim == 2 and channels == 1:
        x = x.mean(axis=1)
    data = np.clip(x, -1.0, 1.0).astype(np.float32).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(2 if x.ndim == 2 else 1), "-i", "-",
                    "-ar", str(sr), "-ac", str(channels)] + (["-c:a", "libvorbis", "-q:a", str(quality)] if quality is not None
                                                             else ["-c:a", "pcm_s16le"]) + ["-map_metadata", "-1",
                    "-fflags", "+bitexact", "-flags:a", "+bitexact", path], input=data, check=True)


# --- Signal helpers ------------------------------------------------------------------------

def t_axis(n):
    return np.arange(n) / SR


def lowpass(x, hz):
    a = 1.0 - np.exp(-2.0 * np.pi * hz / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += (x[i] - acc) * a
        y[i] = acc
    return y


def highpass(x, hz):
    return x - lowpass(x, hz)


def peak_norm(x, db):
    p = np.max(np.abs(x))
    return x if p == 0 else x * (10 ** (db / 20.0) / p)


def fade(x, fade_in=0.002, fade_out=0.02):
    x = x.copy()
    n_in, n_out = int(fade_in * SR), int(fade_out * SR)
    if n_in:
        x[:n_in] *= np.linspace(0, 1, n_in)[:, None] if x.ndim == 2 else np.linspace(0, 1, n_in)
    if n_out:
        x[-n_out:] *= np.linspace(1, 0, n_out)[:, None] if x.ndim == 2 else np.linspace(1, 0, n_out)
    return x


def resample(x, ratio):
    """Pitch shift by resampling (ratio > 1: higher and shorter)."""
    n = int(len(x) / ratio)
    return np.interp(np.arange(n) * ratio, np.arange(len(x)), x)


def place(parts, length):
    """Mixes (start seconds, samples, gain) into one track."""
    out = np.zeros(int(length * SR))
    for start, s, g in parts:
        i = int(start * SR)
        n = min(len(s), len(out) - i)
        if n > 0:
            out[i:i + n] += s[:n] * g
    return out


def trim_silence(x, db=-50.0):
    thr = 10 ** (db / 20.0) * np.max(np.abs(x))
    idx = np.nonzero(np.abs(x) > thr)[0]
    return x if len(idx) == 0 else x[max(idx[0] - int(0.003 * SR), 0):idx[-1] + 1]


def slices(x, count, length, min_gap=0.28):
    """Single footsteps from a recording of many: the loudest onsets, each `length` s."""
    env = np.convolve(np.abs(x), np.ones(int(0.01 * SR)) / int(0.01 * SR), mode="same")
    order = np.argsort(env)[::-1]
    picks = []
    for i in order:
        if env[i] < 0.15 * env[order[0]]:
            break
        if all(abs(i - p) > min_gap * SR for p in picks):
            picks.append(i)
        if len(picks) >= count:
            break
    out = []
    for p in sorted(picks):
        # Back up to the step's start: where the envelope first rises above 20% of this peak.
        start = p
        while start > 0 and env[start] > 0.2 * env[p] and p - start < int(0.15 * SR):
            start -= 1
        seg = x[max(start - int(0.005 * SR), 0):start + int(length * SR)]
        out.append(fade(seg, 0.003, 0.06))
    return out


def seamless_loop(x, seconds, xfade=2.0):
    """A loop of `seconds` whose end crossfades into its start (no click, no gap)."""
    n, f = int(seconds * SR), int(xfade * SR)
    x = x[: n + f]
    ramp = np.linspace(0.0, 1.0, f)
    if x.ndim == 2:
        ramp = ramp[:, None]
    head = x[:f] * ramp + x[n:n + f] * (1.0 - ramp)
    return np.concatenate([head, x[f:n]])


# --- Synthesis -------------------------------------------------------------------------------

GUNS = {
    #           length thump_hz body_hz crack tail  tail_len
    "rifle":   (0.55, 62.0, 3600.0, 1.0, 0.32, 0.45),
    "pistol":  (0.40, 95.0, 4200.0, 0.9, 0.24, 0.30),
    "smg":     (0.34, 85.0, 4600.0, 0.85, 0.22, 0.26),
    "shotgun": (0.85, 48.0, 2600.0, 1.0, 0.40, 0.60),
    "sniper":  (1.10, 55.0, 3000.0, 1.0, 0.45, 0.80),
}


def gunshot(name, seed, far=False):
    length, thump_hz, body_hz, crack, tail_lvl, tail_len = GUNS[name]
    rng = np.random.default_rng(seed)
    j = lambda v: v * rng.uniform(0.94, 1.06)
    length = length + (0.6 if far else 0.0)
    n = int(length * SR)
    t = t_axis(n)
    noise = rng.uniform(-1, 1, n)
    # The supersonic crack and muzzle blast: a very short bright burst.
    crack_s = highpass(noise, 1800.0) * np.exp(-t * j(900.0)) * crack
    # The body: band-limited noise, falling fast.
    body = lowpass(noise, j(body_hz)) * np.exp(-t * j(38.0)) * 1.1
    # The thump: a sine sweeping down.
    f = j(thump_hz) * (1.0 + 2.5 * np.exp(-t * 55.0))
    thump = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * j(18.0)) * 0.7
    # The action: a tiny metallic click 6-9 ms later.
    click_at = int(j(0.007) * SR)
    click = np.zeros(n)
    k = np.arange(int(0.012 * SR))
    click[click_at:click_at + len(k)] = np.sin(2 * np.pi * j(3300.0) * k / SR) * np.exp(-k / SR * 500.0) * 0.12
    # Outdoor tail: early reflections off walls, then a diffuse decay.
    dry = crack_s + body + thump + click
    tail_src = lowpass(rng.uniform(-1, 1, n), j(1400.0 if not far else 700.0))
    tail = tail_src * np.exp(-t / j(tail_len) * 3.0) * tail_lvl * np.clip(t / 0.03, 0, 1)
    echo = np.zeros(n)
    for delay, gain in [(0.045, 0.28), (0.095, 0.18), (0.17, 0.12), (0.26, 0.07)]:
        d = int(j(delay) * SR)
        echo[d:] += lowpass(dry, 2500.0)[: n - d] * gain
    x = dry + tail + echo
    if far:
        # Far away: the high end is lost to the air, the tail carries.
        x = lowpass(lowpass(x, 1100.0), 1100.0) * 0.5 + tail * 0.8
    x = fade(x, 0.0005, 0.08)
    return peak_norm(x, -3.0 if not far else -8.0)


def blast(seed, far=False):
    rng = np.random.default_rng(seed)
    n = int((2.4 if not far else 3.0) * SR)
    t = t_axis(n)
    noise = rng.uniform(-1, 1, n)
    hit = lowpass(noise, 3000.0) * np.exp(-t * 16.0)
    f = 42.0 * (1.0 + 1.5 * np.exp(-t * 9.0))
    sub = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 3.5) * 0.9
    rumble = lowpass(lowpass(noise, 220.0), 220.0) * np.exp(-t * 1.6) * 6.0
    x = hit + sub + rumble
    if far:
        x = lowpass(x, 600.0) * 1.6
    return x


def tones(times, hz, length, decay=45.0):
    t = t_axis(int(length * SR))
    x = np.zeros_like(t)
    for s in times:
        dt = t - s
        m = dt >= 0
        x[m] += np.sin(2 * np.pi * hz * dt[m]) * np.exp(-dt[m] * decay)
    return x


# --- The sound list ---------------------------------------------------------------------------

def build(src):
    W = os.path.join(src["wyzowl"], "sounds")
    M = os.path.join(src["mavrodiev"], "Sounds")
    K = os.path.join(src["netforge"], "library", "audio", "sfx")
    w = lambda cat, name: trim_silence(decode(os.path.join(W, cat, name + ".flac")))
    sounds = {}   # name -> {"clips": [...], "kind": "sfx"|"ui"|"ambience", "loop": bool, "stereo": bool}

    def add(name, clips, kind="sfx", loop=False, stereo=False):
        sounds[name] = {"clips": clips, "kind": kind, "loop": loop, "stereo": stereo}

    # Guns: four variations each (two for the slow ones), and two distant versions.
    for gun in GUNS:
        n = 3 if gun in ("shotgun", "sniper") else 4
        add(gun, [gunshot(gun, 100 * i + len(gun)) for i in range(n)])
        add(gun + "_far", [gunshot(gun, 900 + 100 * i + len(gun), far=True) for i in range(2)])
    # The launcher: a rushing whoosh with a dull thump.
    for_launcher = []
    for i, wh in enumerate(["whoosh-fast-hard", "whoosh-medium-hard"]):
        thump = gunshot("shotgun", 4000 + i)[: int(0.4 * SR)] * 0.5
        for_launcher.append(peak_norm(place([(0.0, thump, 1.0), (0.02, w("whooshes", wh), 1.0)], 1.0), -3.0))
    add("launcher", for_launcher)
    # Explosions: a synthesised blast with recorded boom and falling debris.
    rubble = trim_silence(decode(os.path.join(M, "Effects", "Impacts", "Rubble-Debris-Crash.ogg")))
    booms = [w("booms-and-bass", b) for b in ("boom-hit-strong", "boom-drop-strong", "boom-hit-medium")]
    add("explosion", [peak_norm(fade(place([(0.0, blast(7000 + i), 1.0), (0.0, booms[i], 0.8),
                                             (0.12 + 0.05 * i, resample(rubble, 1.0 + 0.06 * i), 0.35)], 2.6), 0.001, 0.4), -1.5)
                      for i in range(3)])
    add("explosion_far", [peak_norm(fade(blast(7500 + i, far=True), 0.01, 0.6), -6.0) for i in range(2)])
    # Weapon handling, from recorded mechanisms.
    m = lambda name: w("mechanical", name)
    add("reload", [peak_norm(place([(0.05, m(a), 1.0), (0.55, m(b), 1.0), (0.95, m(c), 0.9)], 1.25), -6.0)
                   for a, b, c in [("mechanical-slider-light", "mechanical-latch-light", "mechanical-slider-heavy"),
                                   ("mechanical-slider-heavy", "mechanical-latch-heavy", "mechanical-ratchet-light"),
                                   ("mechanical-shutter-light", "mechanical-latch-light", "mechanical-slider-light")]])
    add("pump", [peak_norm(place([(0.0, m(a), 1.0), (0.16, m(b), 1.0)], 0.4), -6.0)
                 for a, b in [("mechanical-slider-heavy", "mechanical-slider-light"), ("mechanical-ratchet-heavy", "mechanical-slider-heavy")]])
    add("bolt", [peak_norm(place([(0.0, m(a), 1.0), (0.2, m(b), 1.0), (0.32, m(c), 0.8)], 0.55), -6.0)
                 for a, b, c in [("mechanical-latch-heavy", "mechanical-slider-heavy", "mechanical-latch-light"),
                                 ("mechanical-lock-heavy", "mechanical-slider-light", "mechanical-latch-heavy")]])
    add("dry", [peak_norm(m(a), -10.0) for a in ("mechanical-switch-light", "mechanical-latch-light")])
    fabric = w("foley", "foley-fabric-touch")
    add("equip", [peak_norm(place([(0.0, fabric, 0.6), (0.08, m(a), 1.0)], 0.35), -8.0)
                  for a in ("mechanical-latch-light", "mechanical-switch-heavy", "mechanical-lock-light")])
    add("throw", [peak_norm(place([(0.0, m("mechanical-latch-light"), 0.5), (0.05, w("whooshes", wh), 1.0)], 0.7), -6.0)
                  for wh in ("whoosh-fast-soft", "whoosh-fast-medium", "whoosh-medium-soft")])
    # Footsteps: single steps cut from boot recordings on two surfaces.
    grass = decode(os.path.join(M, "Effects", "Footsteps", "Footsteps-Grass-Boots.ogg"))
    concrete = decode(os.path.join(M, "Effects", "Footsteps", "Footsteps-Concrete-Corridor.ogg"))
    dirt_steps = slices(grass, 8, 0.32, 0.25)
    while len(dirt_steps) < 8:  # a short recording: pitch variants fill the set
        dirt_steps.append(resample(dirt_steps[len(dirt_steps) % 4], [0.95, 1.05, 0.92, 1.08][len(dirt_steps) % 4]))
    add("step_dirt", [peak_norm(s, -9.0) for s in dirt_steps[:8]])
    add("step_concrete", [peak_norm(s, -9.0) for s in slices(concrete, 8, 0.3, 0.3)])
    land_k = decode(os.path.join(K, "land.ogg"))
    thud = trim_silence(decode(os.path.join(M, "Effects", "Impacts", "Thud-Heavy-Dirt.ogg")))[: int(0.35 * SR)]
    add("land", [peak_norm(fade(land_k), -8.0), peak_norm(fade(thud, 0.002, 0.12), -8.0)])
    # Bullet impacts by surface.
    add("impact_concrete", [peak_norm(fade(resample(w("impacts", a), r)), -8.0)
                            for a, r in [("impact-light-hard", 1.0), ("impact-medium-hard", 1.0), ("impact-light-hard", 1.12), ("impact-medium-hard", 0.9)]])
    add("impact_dirt", [peak_norm(fade(resample(w("impacts", a), r)), -10.0)
                        for a, r in [("impact-light-soft", 1.0), ("impact-medium-soft", 1.0), ("impact-light-soft", 1.15)]]
        + [peak_norm(fade(thud[: int(0.18 * SR)], 0.001, 0.06), -12.0)])
    metal = trim_silence(decode(os.path.join(M, "Effects", "Impacts", "Metal-Hit.ogg")))
    metal_k = decode(os.path.join(K, "impact.ogg"))
    add("impact_metal", [peak_norm(fade(x), -8.0) for x in (metal[: int(0.5 * SR)], resample(metal, 1.15)[: int(0.45 * SR)],
                                                         metal_k, resample(metal_k, 0.9))])
    hurt = decode(os.path.join(K, "hurt.ogg"))
    add("hurt", [peak_norm(fade(hurt), -6.0), peak_norm(fade(resample(hurt, 0.93)), -6.0)])
    # Interface: hit markers (crisp tones), clicks and match notifications.
    add("hit", [peak_norm(tones([0.0], 1900.0, 0.06), -10.0)], "ui")
    add("kill", [peak_norm(tones([0.0, 0.07], 1500.0, 0.18), -9.0)], "ui")
    add("headshot", [peak_norm(tones([0.0], 2600.0, 0.09) + tones([0.0], 1300.0, 0.09) * 0.4, -9.0)], "ui")
    add("ui_click", [peak_norm(w("interface", a), -12.0) for a in ("click-button-soft", "click-button-medium", "click-tap-soft")], "ui")
    add("notify_start", [peak_norm(w("notifications", "notification-attention-soft"), -10.0)], "ui")
    add("notify_end", [peak_norm(w("notifications", "notification-alert-soft"), -10.0)], "ui")
    add("notify_promotion", [peak_norm(w("notifications", "notification-success-warm"), -9.0)], "ui")
    # Ambience: seamless loops, and single gusts.
    wind = decode(os.path.join(M, "Soundscape", "Bed", "Bed-Wind.ogg"), channels=2)
    add("amb_wind", [peak_norm(seamless_loop(wind, 58.0), -14.0)], "ambience", loop=True, stereo=True)
    room = decode(os.path.join(M, "Soundscape", "Bed", "Bed-Room-Tone.ogg"), channels=2)
    add("amb_room", [peak_norm(seamless_loop(room, 44.0), -20.0)], "ambience", loop=True, stereo=True)
    hum = decode(os.path.join(M, "Soundscape", "Mid", "Mid-Ventilation-Hum.ogg"))
    add("amb_hum", [peak_norm(seamless_loop(hum, 32.0), -16.0)], "ambience", loop=True)
    gust = decode(os.path.join(M, "Effects", "Weather", "Wind-Gust-Corridor.ogg"))
    add("amb_gust", [peak_norm(fade(gust[int(a * SR):int((a + 5.5) * SR)], 1.2, 2.0), -16.0) for a in (0.5, 6.0, 12.0)],
        "ambience")
    return sounds


def write(sounds):
    manifest = {"_comment": "Made by tools/audio/build_audio.py; do not edit. name -> variations, loop, bus.",
                "sounds": {}}
    sizes = {"win": 0, "web": 0}
    for plat in ("win", "web"):
        d = os.path.join(OUT, plat)
        os.makedirs(d, exist_ok=True)
        for f in os.listdir(d):
            if f.endswith((".ogg", ".wav")):
                os.remove(os.path.join(d, f))
    for name, s in sorted(sounds.items()):
        amb = s["kind"] == "ambience"
        ext = "ogg" if amb else "wav"
        for i, clip in enumerate(s["clips"]):
            fname = "%s_%d.%s" % (name, i + 1, ext)
            win = os.path.join(OUT, "win", fname)
            web = os.path.join(OUT, "web", fname)
            encode(clip, win, 44100, 5 if amb else None, 2 if s["stereo"] else 1)
            encode(clip, web, 22050, 1 if amb else None, 1)
            sizes["win"] += os.path.getsize(win)
            sizes["web"] += os.path.getsize(web)
        manifest["sounds"][name] = {"count": len(s["clips"]), "loop": s["loop"], "ext": ext,
                                    "bus": {"sfx": "SFX", "ui": "UI", "ambience": "Ambience"}[s["kind"]]}
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)
        f.write("\n")
    total = sum(m["count"] for m in manifest["sounds"].values())
    print("%d sounds, %d files per platform; Windows %.2f MB, browser %.2f MB"
          % (len(sounds), total, sizes["win"] / 1048576, sizes["web"] / 1048576))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", default=os.path.join(os.path.expanduser("~"), ".cache", "ironline-audio"))
    a = ap.parse_args()
    write(build(fetch(a.cache)))
