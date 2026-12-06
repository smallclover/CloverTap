# Get started with CloverTap

[简体中文](USAGE.md) · **English** · [日本語](QUICKSTART.ja.md)

These instructions cover the Android release and Windows source version **0.4.30 (41)**. CloverTap lets you read the sessions your PC shares from Codex, OpenCode and DeepSeek Harness. [Android 0.4.30 APK](https://github.com/smallclover/CloverTap/releases/download/v0.4.30/CloverTap-v0.4.30.apk)

## Choose a language

Open **Settings → Language** on the device you want to change. Choose **简体中文**, **English**, **日本語**, or **Follow system**. The interface changes immediately and remembers your choice after a restart. Windows and Android save separate preferences.

On first launch, or when you choose to follow the system, CloverTap checks the device’s preferred languages in order. The first Chinese, English or Japanese entry wins. Every Chinese variant uses Simplified Chinese. If the list is empty or contains none of these languages, the app uses English. While following the system, the interface updates when the language order changes. Messages, model IDs and tool output keep their original text.

## Pair your phone and read a session

1. Open CloverTap on Windows. In the tools view, add a source and select the projects or workspaces to share. Check that the service is running in the overview. Keep the PC on and connected.
2. Open the phone pairing code on the PC. In the Android app, open the devices view, choose the pairing action and scan the code. One code pairs one phone within five minutes. If the phone is already paired, open the existing PC entry.
3. Open the PC on your phone, check the active connection and its permission, then choose a tool and session. The phone prefers the LAN and tries Iroh when the LAN is out of reach. Both direct and relayed Iroh connections use the remote permission.

## Control what the phone can do

New pairings start with read/write access on the LAN and read-only access remotely. To send a task over mobile data, open the paired phone in the Windows overview and grant that phone remote read/write access. The grant applies to shared Codex sessions. OpenCode and DeepSeek Harness sessions are read-only. You can restore remote read-only access in the same menu.

Type in the multiline composer and tap **Send**. CloverTap first tries to start an interactive turn on the phone when the session is idle and unowned, carrying forward a plan setting when Codex reports one. A running or desktop-owned session uses the native queue when it can accept the message. The status next to the original message distinguishes a queued request from one accepted by Codex. The session record shows how the turn ended. Use **Check status** after a lost receipt and **Needs your attention** to respond to a phone approval or question. A desktop-owned session handles requests in its Codex window.

[Build from source (中文)](BUILD.md) · [Windows setup and troubleshooting (中文)](../server/QUICKSTART-Windows.md) · [Project home (中文)](../README.md)
