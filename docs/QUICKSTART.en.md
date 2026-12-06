# CloverTap quick start

[简体中文](USAGE.md) · **English** · [日本語](QUICKSTART.ja.md)

CloverTap lets an Android phone read Codex, OpenCode and DeepSeek Harness sessions shared by a Windows PC.

## Start with the public source · 0.4.23 (34)

1. Build the Android app and the Windows manager from this repository, or run the Node service on the PC. Open **本机工具** (local tools) in the Windows manager, add a source and select the projects to share. Keep the service running. [Build instructions (中文)](BUILD.md)
2. For a first connection over Wi-Fi, put the phone and PC on the same LAN. On the PC, select the LAN address and show the pairing code. On Android, open **我的设备 → 配对电脑 → 扫描二维码** and scan it. The code pairs one phone within five minutes. This version has separate setup steps for LAN, USB and Iroh. [Connection options (中文)](USAGE.md)
3. Open the paired PC, then a tool and a session. New pairings are read-only by default. The PC can grant an individual phone **可追问（纯文字）** for text follow-ups in shared, idle Codex sessions. OpenCode and DeepSeek Harness are read-only.

## Choose a language · development preview 0.4.29 (40)

The language selector is a **0.4.29 development feature**. The public 0.4.23 source uses a Chinese interface.

On the device you want to change, open **Settings → Language**. Choose **简体中文**, **English** or **日本語** for an immediate change that persists after restart. Windows and Android remember their choices independently. Session text, model IDs and tool output keep their original wording.

The default follows the system. CloverTap checks the preferred languages in order and uses the first Chinese, English or Japanese entry. All Chinese variants display Simplified Chinese. An empty list or a list with no supported language falls back to English. When following the system, changing its language order updates the app.

The preview uses one pairing code for LAN and Iroh. Each phone has separate permissions for the two routes. New pairings allow read/write on the LAN and read-only access remotely. Both direct and relayed Iroh connections use the remote permission. To send a task remotely to a shared Codex session, grant that phone remote read/write access in the Windows overview.

[Project home](../README.md) · [Data and privacy (中文)](PRIVACY.md)
