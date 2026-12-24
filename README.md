# In Ancient Time

<!-- iat-downloads -->
### In Ancient Time 1.3.81

[Download the Windows installer](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.81/Install-In-Ancient-Time.bat) · [Mod ZIP](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.81/In-Ancient-Time.zip) · [Release page](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/tag/v1.3.81)

The installer includes the map. If your old installer cannot update, download this version once. Use the links above for the playable files. The green **Code** button downloads only the setup files.

The BAT also backs up and corrects recognised versions of eleven supported mods when present. See the release page for the list. Keep host and client fixes matched. Use `/modfixes` for these file edits alone or `/verify` for a read-only check.

**Multiplayer checks** — On a copy of the host files, run `python IAT-Join-Check.py --mods mods --workshop 108600 --ini Server/Kent.ini --build 42.23.0 --out IAT-Match.json` with Python 3.10 or newer. Substitute your paths and build. Omit the Workshop option if all active mods are in the local mods folder. Share only the JSON with players. Keep the INI and saves private.

For a dedicated host, [IAT-Server-Fixes.py](IAT-Server-Fixes.py) and [IAT-Fixes.json](IAT-Fixes.json) prepare the same supported fixes without changing originals. On a stopped server copy, run `python IAT-Server-Fixes.py --mods mods --workshop 108600 --ini Server/Kent.ini --out Prepared`. Merge the new files into the matching backed-up staging folders, preserving paths, before creating your report. Keep the prepared files private. Verify again after Workshop updates.

On Windows, run `Install-In-Ancient-Time.bat /mpcheck "IAT-Match.json"` with the JSON from your admin. This checks the mod files selected by the host. Check the game build, Java extensions, full map archive and live connection separately.

Map SHA-256 `262f5b709b545b8ec381faeddc5dadc84be0970c15b092e8d3305f7bcc167e03`

Installer SHA-256 `6f779cb43797ffc0e0a90e6253b1e0f879f9fe3d53d0f6b86083bde4199c7af0`
<!-- /iat-downloads -->

A
