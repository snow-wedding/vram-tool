# Changelog

All notable changes to this project are documented here. This project adheres to [Semantic Versioning](https://semver.org).

## [1.0.1] - 2026-12-23

### Fixed
- Per-app VRAM figures no longer show wildly inflated values (such as 24 GB for NVIDIA Overlay); the tool now reads the Windows `Local Usage` counter instead of `Dedicated Usage`.
- Cleanup no longer offers to close apps based on those inflated figures.
- Desktop Window Manager (`dwm`) now shows a real figure instead of `??`.

### Added
- Summary line showing how much VRAM belongs to apps and how much isn't tied to any one app.

### Removed
- The note calling NVIDIA Overlay a VRAM leaker, which was not backed by measurements.

## [1.0.0] - 2026-07-31

### Added
- Per-process GPU VRAM report (`status`) using Windows performance counters, with total/used/free bar via `nvidia-smi`.
- Safe cleanup command (`free`) with per-process confirmation, graceful close before force-kill, and a protected list of system-critical processes.
- `-TargetFreeGB` to close only as many apps as needed, plus `-MinMB`, `-Yes`, and `-DryRun` options.
- Interactive menu mode (`menu`) and a double-clickable `VRAM Tool.bat` launcher.
- Detection of bogus (terabyte-scale) counter values caused by an NVIDIA driver bug, flagged as `??` instead of being reported as real usage.
