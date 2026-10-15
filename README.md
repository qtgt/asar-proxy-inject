# asar-proxy-inject

Electron desktop apps take proxy settings from Chromium command-line switches, and some of them don't expose that in the UI. These PowerShell scripts unpack `app.asar`, prepend a few lines that append `--proxy-server` and `--ignore-certificate-errors`, and pack it back. Written for the Gemini desktop app and Antigravity; the original `app.asar` is kept as `app.asar.bak` next to it.

## Scripts

- `gemini-proxy.ps1` — one Gemini version directory, path hardcoded near the top
- `gemini-proxy-auto.ps1` — finds every `app.asar` under `%LOCALAPPDATA%\Google\Gemini` and patches each
- `antigravity-proxy-auto.ps1` — same for Antigravity's single `resources\app.asar`
- `代理与忽略证书错误.ps1` — asks for the asar path (Enter uses Antigravity), same injection
- `app.asar.autoproxymodify.ps1` — asks for the asar path, quotes arguments passed to asar
- `Fix_Chrome_Gemini.ps1` — not an asar script: edits Chrome's `Local State` (variations country, `is_glic_eligible`) and sets the file read-only

## ChromeGeminiSidebar

- `GeminiSidebar.pac` — PAC file that sends Google domains to `PROXY 127.0.0.1:8080`, everything else DIRECT
- `GeminiSidebar.ps1` — starts Chrome with the PAC as a base64 data URL
- `GeminiSidebarReg.ps1` / `GeminiSidebarRegAdmin.ps1` — write `ProxyMode`/`ProxyPacUrl` under HKCU or HKLM Chrome policies
- `ChromePromotionsEnabled.reg` — sets `PromotionsEnabled=0` under HKLM Chrome policies
- `delreg.ps1` — removes both Chrome policy keys

## Notes

- `asar` comes from npm: `npm install -g asar`, the scripts run that themselves if it's missing.
- Change `$ProxyServer` at the top of each script if your proxy isn't on 127.0.0.1:8080 (8087 in 代理与忽略证书错误.ps1).
- Injection is skipped when the marker `[Added by Proxy Script]` is already in the entry file, so it's safe to run twice.
- Close the app before running a script; they don't do it for you.
