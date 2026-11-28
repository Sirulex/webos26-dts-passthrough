# Working on this repository

Start with README.md and docs/{investigation,porting,validation}.md. The target is LG G5 firmware 43.21.96, webOS 26, kernel 6.12.44-352. Treat addresses, enums, structure offsets, and procfs syntax as firmware-specific.

- Work offline by default. Get explicit authorization before sideloading, changing the TV, restarting anything, or interrupting playback.
- Preserve exact target, fingerprint, codec, input and eARC scope checks. A firmware change requires a newly analyzed target.
- Preserve cleanup and stock-gate verification. Load a single DTS patch at a time, keep boot startup opt-in, and retain the startup wait limit. Avoid direct writes to input DSP properties.
- Keep firmware, rootfs dumps, SSH keys, LAN addresses, tokens, private diagnostics and proprietary binaries out of Git. Use ignored inputs/ for private inputs and build/ or .cache/ for local output.
- Use scripts/build.sh, scripts/package.py and scripts/test.sh. Verify IPK and payload checksums after packaging. Distinguish offline tests, ABI checks and TV observations in reports.
- Document any change to boot behavior or rollback. The goal is compressed passthrough over eARC, with DTS-HD/DTS:X payloads intact.
