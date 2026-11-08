# asar-proxy-inject

The Gemini desktop app reads its proxy from Chromium command-line switches and has no UI for that. `asar-proxy-inject.ps1` unpacks its `app.asar`, prepends a small block that appends `--proxy-server` and `--ignore-certificate-errors`, packs it back and replaces the original. The untouched file is kept as `app.asar.bak`.

For the Chrome side (Gemini sidebar behind a PAC proxy), see [chrome-gemini-sidebar-proxy](https://github.com/qtgt/chrome-gemini-sidebar-proxy).

## Usage

```powershell
# finds every app.asar under %LOCALAPPDATA%\Google\Gemini
.\asar-proxy-inject.ps1

# a specific file or folder, and a different proxy
.\asar-proxy-inject.ps1 -Path "D:\Apps\Gemini\resources\app.asar" -Proxy 127.0.0.1:7890

# leave out ignore-certificate-errors
.\asar-proxy-inject.ps1 -NoCertBypass

# put the backup back
.\asar-proxy-inject.ps1 -Revert
```

## Notes

- `asar` comes from npm (`npm install -g asar`); the script installs it when it's missing and npm is available.
- Patching is skipped when the entry file already contains `[Added by Proxy Script]`, so running it twice is safe.
- Close Gemini before running the script. On Windows a locked `app.asar` cannot be replaced; the script packs to a `.tmp` first and reports the failure instead of leaving you without the original.
- `-Path` works for other Electron apps too, as long as the entry file can be found the usual way (`main.js`, `index.js`, `dist/main.js`, `app.js`, or whatever `package.json`'s `main` points at).
