# Get started with CloverTap

[简体中文](USAGE.md) · **English** · [日本語](QUICKSTART.ja.md)

CloverTap lets you read AI coding sessions shared by your Windows PC on an Android phone. With permission, you can also pick up a shared Codex session from your phone.

The public release is **0.4.30 (41)**. GitHub Releases offers the Android APK, and this repository contains the public Windows source. [Current public download](https://github.com/smallclover/CloverTap/releases/latest) · [Build from public source](BUILD.md)

## Pair your phone and read a session

1. On Windows, open **Tools → Add tool**. Preview the source and choose which projects or workspaces to share. Check that the service is running in **Overview**. Keep the PC on and connected.
2. Show the pairing QR code on the PC. On Android, choose **My devices → Pair a phone → Scan QR code**. Each code can pair one phone within five minutes. If the phone is already paired, open the existing PC entry.
3. Choose the PC, then a tool card and a session. The phone prefers the LAN and tries Iroh when the LAN is out of reach. Check the active connection and permission on the device page. Both direct and relayed Iroh connections use the remote permission.

**Codex, OpenCode and DeepSeek Harness** support reading shared sessions, viewing supported images, following activity and receiving completion notifications in the public release.

## Control what the phone can do

New pairings start with read/write access on the LAN and read-only access remotely. To send a task over mobile data, open the paired phone in the Windows overview and grant that phone remote read/write access. Sending is available in shared Codex sessions. You can restore remote read-only access in the same menu.

Type in the multiline composer and tap **Send**. CloverTap first tries to start an interactive turn on the phone when the session is idle and unowned, carrying forward a plan setting when Codex reports one. A running or desktop-owned session uses the native queue when it can accept the message. The status next to the original message distinguishes a queued request from one accepted by Codex. The session record shows how the turn ended. Use **Check status** after a lost receipt and **Needs your attention** to respond to a phone approval or question. A desktop-owned session handles requests in its Codex window.

## Choose a language

Open **Settings → Language** on the device you want to change. Choose **简体中文**, **English**, **日本語**, or **Follow system**. The interface changes immediately and remembers your choice after a restart. Windows and Android save separate preferences.

When following the system, CloverTap uses the first supported language in the device’s preference list. Chinese variants use Simplified Chinese. If the list contains no supported language, the app uses English. The interface follows changes to the list. Messages, model IDs and tool output keep their original text.

## Development preview

The screenshots show the **Android 0.4.40 (51)** development build running in an emulator with synthetic device and session data. The Windows development build is **0.4.37 (48)**. The public download and source are currently at **0.4.30 (41)**. [Preview screenshots](../README.md#开发预览)

- **Qoder, WorkBuddy and Google Antigravity** provide read-only histories and activity when available in local records. Image attachments and completion notifications are unavailable for these tools.
- In the Android preview, Qoder shows **Qwen Flash** and its Qwen portrait when the model is identified in the records. First-time loading is centered in the session area. Confirmed activity shows a green indicator beside **Running**. A saved status awaiting confirmation is labeled **Last seen running**.
- In the **Moe** theme, the character on the front card plays again after a default three-second pause. To play only on tap, open **Settings → Appearance → Card character animation interval**, choose **Auto-play off**, and leave **Play when tapping a character** enabled. Tap playback can also be disabled separately.

[Build from source (中文)](BUILD.md) · [Windows setup and troubleshooting (中文)](../server/QUICKSTART-Windows.md) · [Project home (中文)](../README.md)
