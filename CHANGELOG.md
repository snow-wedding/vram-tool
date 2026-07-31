# Changelog

All notable changes to this project are documented here. This project adheres to [Semantic Versioning](https://semver.org).

## [1.0.0] - 2026-07-31

### Added
- Per-process GPU VRAM report (`status`) using Windows performance counters, with total/used/free bar via `nvidia-smi`.
- Safe cleanup command (`free`) with per-process confirmation, graceful close before force-kill, and a protected list of system-critical processes.
- `-TargetFreeGB` to close only as many apps as needed, plus `-MinMB`, `-Yes`, and `-DryRun` options.
- Interactive menu mode (`menu`) and a double-clickable `VRAM Tool.bat` launcher.
- Detection of bogus (terabyte-scale) counter values caused by an NVIDIA driver bug, flagged as `??` instead of being reported as real usage.
