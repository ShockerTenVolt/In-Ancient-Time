# In Ancient Time

<!-- iat-downloads -->
### In Ancient Time 1.3.70

[Download the Windows installer](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.70/Install-In-Ancient-Time.bat) · [Mod ZIP](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.70/In-Ancient-Time.zip) · [Release page](https://github.com/ShockerTenVolt/In-Ancient-Time/releases/tag/v1.3.70)

The installer includes the map. If your old installer cannot update, download this version once. Use the links above for the playable files. The green **Code** button downloads only the setup files.

The BAT also backs up and corrects recognised versions of eleven supported mods when present. See the release page for the list. Keep host and client fixes matched. Use `/modfixes` for these file edits alone or `/verify` for a read-only check.

**Multiplayer checks** — On a copy of the host files, run `python IAT-Join-Check.py --mods mods --workshop 108600 --ini Server/Kent.ini --build 42.23.0 --out IAT-Match.json` with Python 3.10 or newer. Substitute your paths and build. Omit the Workshop option if all active mods are in the local mods folder. Share only the JSON with players. Keep the INI and saves private.

For a dedicated host, [IAT-Server-Fixes.py](IAT-Server-Fixes.py) and [IAT-Fixes.json](IAT-Fixes.json) prepare the same supported fixes without changing originals. On a stopped server copy, run `python IAT-Server-Fixes.py --mods mods --workshop 108600 --ini Server/Kent.ini --out Prepared`. Merge the new files into the matching backed-up staging folders, preserving paths, before creating your report. Keep the prepared files private. Verify again after Workshop updates.

On Windows, run `Install-In-Ancient-Time.bat /mpcheck "IAT-Match.json"` with the JSON from your admin. This checks the mod files selected by the host. Check the game build, Java extensions, full map archive and live connection separately.

Map SHA-256 `651eac92ec4aef88da60270e76786344d2079c6f0900d4f5d05509ca9e246ffd`

Installer SHA-256 `06e97cb6fa4468f254725715be20bc171a6bce56647c08ec2e16ed46aa1767dd`
<!-- /iat-downloads -->

A
