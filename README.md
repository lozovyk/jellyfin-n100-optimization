# My Jellyfin Optimization Experience on Intel N100

> How I fixed playback issues across all devices and optimized Jellyfin on Proxmox LXC with Intel N100 (FireBat T8 Pro)

## 📊 My Results

### Before:
- ❌ Series wouldn't start on Android TV (60 seconds wait → failure)
- ❌ Movies took 30+ seconds to start
- ❌ tmpfs would fill up and crash Jellyfin
- ❌ Subtitles caused massive delays

### After:
- ✅ **Android TV:** Series now start (was: completely broken)
- ✅ **Windows app:** Instant playback via Direct Play
- ✅ **Phone:** Stable playback
- ✅ **Browser:** Reliable playback
- ✅ **Subtitles:** Automatic extraction → instant loading

## 🖥️ My Environment

- **CPU:** Intel N100 (4 cores) with Quick Sync Video
- **RAM:** 16GB
- **OS:** Proxmox VE 8.x
- **Jellyfin:** LXC Container - 4 cores, 8GB RAM
- **Storage:** 5TB HDD for media

## 🔍 How I Found the Problems

### Problem 1: Android TV wouldn't start series at all
**Symptom:** 60 seconds of waiting, then failure

**What I discovered:**
- The problem was **subtitles**!
- Without subtitles everything started instantly
- With subtitles - complete failure

**Root cause:**
- Jellyfin was trying to burn-in text subtitles into video
- This forced transcoding
- Transcoding without hardware acceleration = slow
- Android TV couldn't wait for buffering

### Problem 2: Subtitles slowed everything down
**What I discovered:**
- Subtitles were extracted on-the-fly from MKV on first playback
- This added 30-60 seconds delay
- Android TV suffered the most from this

### Problem 3: tmpfs cache filled up and crashed Jellyfin
**What I discovered:**
- Jellyfin's `EnableSegmentDeletion` doesn't work properly
- Old transcoding files never got deleted
- tmpfs would fill to 100% (2.5GB)
- Jellyfin would crash with "No space left on device"

## 🔧 What I Did

### 1. Configured Hardware Acceleration (CRITICAL!)

**Pass GPU to LXC container:**

On Proxmox host, edit `/etc/pve/lxc/YOUR_CONTAINER_ID.conf`:
```bash
lxc.cgroup2.devices.allow: c 226:0 rwm
lxc.cgroup2.devices.allow: c 226:128 rwm
lxc.mount.entry: /dev/dri dev/dri none bind,optional,create=dir
```

**Add jellyfin user to groups:**
```bash
pct exec YOUR_CONTAINER_ID -- usermod -aG render jellyfin
pct exec YOUR_CONTAINER_ID -- usermod -aG video jellyfin
```

**Restart container:**
```bash
pct stop YOUR_CONTAINER_ID
pct start YOUR_CONTAINER_ID
```

**Verify GPU access (IMPORTANT!):**
```bash
# Check if /dev/dri is accessible
pct exec YOUR_CONTAINER_ID -- ls -la /dev/dri/

# Expected output:
# drwxr-xr-x 2 root root        80 May  7 12:00 .
# crw-rw---- 1 root video  226,   0 May  7 12:00 card0
# crw-rw---- 1 root render 226, 128 May  7 12:00 renderD128

# Verify jellyfin user can access it
pct exec YOUR_CONTAINER_ID -- su - jellyfin -s /bin/bash -c "ls -la /dev/dri/renderD128"

# Check VAAPI support
pct exec YOUR_CONTAINER_ID -- vainfo

# Should show Intel iHD driver and supported profiles
```

### 2. Optimized encoding.xml (KEY SOLUTION!)

File: `/etc/jellyfin/encoding.xml`

**Most important changes:**

```xml
<!-- Subtitles - THIS FIXED Android TV! -->
<EnableSubtitleExtraction>true</EnableSubtitleExtraction>
<SubtitleBurnInMode>OnlyImageFormats</SubtitleBurnInMode>
<!-- Now text subtitles (SRT/ASS) are sent separately, 
     burn-in only for graphical (PGS/VOBSUB) -->

<!-- Hardware decoding - critical for N100 -->
<HardwareDecodingCodecs>
  <string>h264</string>
  <string>vc1</string>
  <string>hevc</string>   <!-- ADDED -->
  <string>vp9</string>    <!-- ADDED -->
  <string>av1</string>    <!-- ADDED (decode only on N100) -->
</HardwareDecodingCodecs>

<!-- Unlimited threads for fast transcoding -->
<EncodingThreadCount>-1</EncodingThreadCount>

<!-- Automatic cache cleanup -->
<EnableSegmentDeletion>true</EnableSegmentDeletion>
<SegmentKeepSeconds>300</SegmentKeepSeconds>

<!-- Low Power mode for N100 -->
<EnableIntelLowPowerH264HwEncoder>true</EnableIntelLowPowerH264HwEncoder>
<EnableIntelLowPowerHevcHwEncoder>true</EnableIntelLowPowerHevcHwEncoder>
```

Full file: [`configs/encoding.xml`](configs/encoding.xml)

**Note:** You can also configure these settings via Jellyfin UI (see section below).

### 3. Configured Jellyfin UI Settings (Alternative to manual XML editing)

**Dashboard → Playback → Transcoding:**

**Hardware Acceleration (CRITICAL):**
- ✅ Hardware acceleration: **Intel Quick Sync (QSV)**
- ✅ Enable hardware decoding for: **All codecs** (H264, HEVC, VP9, VC1)
- ✅ Enable hardware encoding: **Yes**
- ✅ Enable Intel Low Power H.264 hardware encoder: **Yes**
- ✅ Enable Intel Low Power HEVC hardware encoder: **Yes**
- Hardware device: `/dev/dri/renderD128`

**Transcoding Settings:**
- Thread count: **-1** (unlimited)
- ✅ Enable throttling: **Yes**
- Segment keep duration: **300** seconds

**Subtitle Settings (THE KEY FIX!):**
- ✅ Allow subtitle extraction on the fly: **Yes**
- Subtitle burn-in mode: **Only image formats** (CRITICAL - this fixes Android TV!)

**These UI settings will update the encoding.xml file automatically.**

### 4. Set Up Automatic Subtitle Extraction

**Install mkvtoolnix:**
```bash
pct exec YOUR_CONTAINER_ID -- apt update && apt install -y mkvtoolnix
```

**Create script:** [`scripts/extract-subtitles.sh`](scripts/extract-subtitles.sh)

**Set up cron (every 2 hours):**
```bash
pct exec YOUR_CONTAINER_ID -- bash -c 'echo "0 */2 * * * /usr/local/bin/extract-subtitles.sh /media >> /var/log/jellyfin/subtitle-extraction-cron.log 2>&1" | crontab -'
```

**What the script does:**
- Scans `/media` for MKV files
- Extracts all subtitle tracks
- Converts ASS → SRT for better compatibility
- Tracks processed files (no duplicates)
- Pauses every 10 files (to avoid system overload)

**Result:** Subtitles now load instantly on all devices

### 5. Set Up Automatic Cache Cleanup (CRITICAL!)

**The Problem:**
`EnableSegmentDeletion` in Jellyfin only works during active transcoding, but doesn't clean up old files after sessions end. This causes tmpfs to fill up and crash Jellyfin.

**The Solution:**
Automatic cleanup script that runs every hour.

**Create script:** [`scripts/cleanup-jellyfin-cache.sh`](scripts/cleanup-jellyfin-cache.sh)

**Set up cron (every hour):**
```bash
pct exec YOUR_CONTAINER_ID -- bash -c 'echo "0 * * * * /usr/local/bin/cleanup-jellyfin-cache.sh >> /var/log/jellyfin/cache-cleanup-cron.log 2>&1" | crontab -'
```

**What the script does:**
- Deletes transcoding files older than 10 minutes
- Logs cleanup results
- Prevents tmpfs from filling up

**Result:** tmpfs stays clean, no more crashes

## 💡 What I Learned About Direct Play vs Transcoding

### Direct Play (best)
- Video/audio sent without processing
- **Windows app:** Direct Play for most content → instant start
- CPU: 0%

### Transcoding (requires processing)
- Video converted to format client supports
- **Browser:** Always transcodes HEVC → H.264 (browsers don't support HEVC natively)
- **Android TV with subtitles:** May transcode if burn-in needed
- CPU with hardware acceleration: 40-60%
- CPU without hardware acceleration: 100% (unusable)

**Check in Jellyfin:**
Dashboard → Activity → "Play Method" column
- DirectPlay = no processing
- Transcode = conversion (needs hardware acceleration)

## 📈 My Metrics

### Startup Time

| Platform | Content | Before | After |
|----------|---------|--------|-------|
| Windows app | Any | Good | Instant |
| Android TV | Series without subs | Broken | Instant |
| Android TV | Series with subs | Broken | Works* |
| Phone | Any | Slow | ~5-15 sec |
| Browser | Movies | 5+ min | ~5-30 sec |

*With automatic subtitle extraction - instant. Without it - 30-60 sec on first playback.

## 📁 Configuration Files

- [`configs/encoding.xml`](configs/encoding.xml) - Optimized Jellyfin configuration
- [`configs/lxc-gpu-passthrough.md`](configs/lxc-gpu-passthrough.md) - How to pass GPU to LXC
- [`scripts/extract-subtitles.sh`](scripts/extract-subtitles.sh) - Automatic subtitle extraction script
- [`scripts/cleanup-jellyfin-cache.sh`](scripts/cleanup-jellyfin-cache.sh) - Automatic cache cleanup script (prevents tmpfs overflow)

## 🛠️ Tools I Used

The entire process of diagnostics, log analysis, and optimization was done with **Claude Code**:
- Analyze Jellyfin logs and find root causes
- Understand how hardware acceleration works on Intel N100
- Configure proper settings for multi-device playback
- Create automatic subtitle extraction script
- Optimize resource usage

## 🤝 Why I'm Sharing This

I'm sharing my specific experience optimizing Jellyfin on Intel N100. Maybe someone has a similar problem and my approach will help.

If you have different hardware or a different problem - these solutions might not fit. But the approach to diagnostics and optimization might be useful.

## 📄 License

MIT License - use as you wish

---

**Made with ❤️ for the Jellyfin community**
