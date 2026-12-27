# Contributing

Thanks for improving this setup guide.

## Pull requests

- Keep changes focused and describe the hardware, driver version, Windows build and llama.cpp build used for any benchmark change.
- Do not include model weights, `.exe`, `.dll`, `.zip` archives, local logs or machine-specific absolute paths.
- If you add a script, keep it portable: take paths from parameters, `$PSScriptRoot`, `$env:LLAMA_CPP_DIR` or relative paths, and avoid hard-coded drive letters or user directories.
- For benchmark updates, include the command line, exact config, raw output and note thermal drift/background load. Compare numbers within the same session.
- Update both the Chinese and English docs when changing user-facing instructions.

## Issues

Please use the issue template and include:

- CPU / iGPU / RAM / Windows version / AMD driver version
- llama.cpp build and exact launch arguments
- whether VGM High is active (`--list-devices` Vulkan line)
- relevant lines from `srv_muse_glimmer.log.err`