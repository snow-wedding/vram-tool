# VRAM Tool

A small Windows PowerShell tool that shows **which processes are using your GPU's VRAM** and helps you **safely free it up** — handy for clearing space before loading a local LLM.

`nvidia-smi` can't report per-process memory on Windows (a WDDM driver limitation), so this tool reads the per-process GPU memory counters that Windows itself maintains.

## Usage

**Double-click** `VRAM Tool.bat` for an interactive menu:

- **Enter** — refresh the usage report
- **F** — free VRAM (asks yes/no per process, largest first)
- **T** — free until a target (e.g. "24" closes only enough apps to reach 24 GB free)
- **Q** — quit

**Or from a terminal:**

```powershell
.\vram.ps1                      # per-process VRAM report
.\vram.ps1 free                 # interactive cleanup
.\vram.ps1 free -TargetFreeGB 24
.\vram.ps1 free -DryRun         # preview only, touch nothing
.\vram.ps1 free -Yes -MinMB 500 # close everything >= 500 MB without prompting
```

## Safety

- System-critical processes (dwm, explorer, shell hosts, your terminal, …) are marked `[protected]` and never touched.
- Every close asks for confirmation unless you pass `-Yes`.
- Apps get a graceful window-close (a chance to save) before a force-kill is ever offered.
- With `-TargetFreeGB`, it stops as soon as enough VRAM is free — closing the minimum necessary.

## Requirements

- Windows 10/11 (uses Windows performance counters; any GPU vendor works for the per-process report)
- NVIDIA GPU + `nvidia-smi` for the totals bar and the free-space target feature (degrades gracefully without it)

## About the numbers

- The per-app figures come from the Windows `Local Usage` counter: VRAM the app is holding right now. The similar `Dedicated Usage` counter is not used because it can be hugely inflated for some processes (for example, 24 GB for **NVIDIA Overlay** when it really held 16 MB).
- Per-app figures add up to less than the total in the usage bar. The tool shows the rest on its own line, as memory Windows doesn't attribute to any one app.

## License

MIT
