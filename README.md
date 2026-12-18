# Soniq Music

An offline multi-format music player for jailbroken iOS (**iOS 9.0 – 16+**, 64-bit `arm64` / `arm64e`, **Rootful & Rootless**; Home Screen widgets iOS 14+, Lock Screen widgets iOS 16+) with Samsung Music–style dynamic color equalizers and classic iOS 18 UI.

## Features
- **Open-Source Multi-Format Audio Engine**: Powered by [`mackron/miniaudio`](https://github.com/mackron/miniaudio), [`stb_vorbis`](https://github.com/nothings/stb), and CoreAudio `ExtAudioFile` fallback (`MP3`, `FLAC`, `WAV`, `OGG`, `M4A`, `AAC`, `ALAC`, `AIFF`, `CAF`).
- **Dynamic Background & Equalizer Visualizer**:
  - Live `Accelerate` (`vDSP`) 60fps FFT + orbiting `CAGradientLayer` palette extracted from album art.
  - **Bottom** or **Around Picture** visualizer placement (`Bars` & `Glow Rings`).
  - **Artwork Styles**: Round, Spinning Vinyl, Rounded Card with perimeter-hugging EQ, or No Picture.
- **10-Band EQ, Smart 150% Volume Booster & Caffeine Mode**: Parametric biquad EQ + presets, envelope-following smart loudness boost with soft limiter (`<= 100%` hardware max speakers), and keep-screen-awake toggle.
- **Video-to-Audio Extractor & Trimmer**: Pick a video from Photos or Files, trim start/end with live audio preview, edit Title/Artist, and attach any cropped photo/screenshot as cover art.
- **Library Management & LocalSend Sharing**: Rename songs, set cover art later anytime, star Favorites, tap-to-seek timeline, mini-player Previous/Play-Pause/Next bar, and native Share Sheet (**LocalSend**, Files, AirDrop).
- **WidgetKit Home & Lock Screen Widgets**: Playback controls (`Prev` / `Play-Pause` / `Next`) and quick-launch tiles for Favorite tracks.

## Installation (Sileo / Zebra / Filza)
Download the `.deb` matching your jailbreak from [Releases](https://github.com/zero-ahmed/SoniqMusic/releases) and open/install via **Sileo**, **Zebra**, or **Filza**:
- **Rootless** (Dopamine, palera1n rootless, nathanlr): `com.zeroahmed.soniqmusic_1.0.0_iphoneos-arm64.deb`
- **Rootful** (palera1n rootful, checkra1n, unc0ver): `com.zeroahmed.soniqmusic_1.0.0_iphoneos-arm.deb`

## Building from Source (Theos)
```sh
# Rootless (iphoneos-arm64)
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_ARCH=iphoneos-arm64

# Rootful (iphoneos-arm)
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME= THEOS_PACKAGE_ARCH=iphoneos-arm
```
Or run `./build_releases.sh` to build both rootless and rootful `.deb` packages.

## Support / Donations
I'm not taking any donations for open-source stuff — I'm only available for hire. If you still want to donate, please donate to Gaza 🇵🇸
