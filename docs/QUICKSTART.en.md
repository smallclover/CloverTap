# Get started with CloverTap

[简体中文](USAGE.md) · **English** · [日本語](QUICKSTART.ja.md)

CloverTap lets you read AI coding sessions shared by your Windows PC on an Android phone. With permission, you can also pick up a shared Codex session from your phone.

GitHub Releases offers the **Android 0.4.56 (67)** APK. The source on `main` is **0.4.30 (41)** and can be used to build the Windows app and service. You can install this APK over an earlier GitHub release and keep your pairing. [Current public download](https://github.com/smallclover/CloverTap/releases/latest) · [Build from public source](BUILD.md)

For **Android 0.4.63 (74)** and the Windows 0.4.40 (51) companion service, see the [develop guide](https://github.com/smallclover/CloverTap/blob/develop/docs/QUICKSTART.en.md) and [build instructions](https://github.com/smallclover/CloverTap/blob/develop/docs/BUILD.md). The steps below cover the downloadable APK and the Windows app on `main`.

## Pair your phone and read a session

1. On Windows, open **Local tools → Add tool**. Preview the source and choose which projects or workspaces to share. Check that the service is running in **Overview**. Keep the PC on and connected.
2. On Windows, open **Pair a phone**. On Android, go to **My devices → Pair**, choose **Scan QR code**, and tap the frame to open the camera. Each code can pair one phone within five minutes. If the phone is already paired, open the existing PC entry.
3. Choose the PC, tap **View sessions** on a tool card, and open a session. The phone prefers the LAN and tries Iroh when the LAN is out of reach. Check the active connection and permission on the device page. Both direct and relayed Iroh connections use the remote permission.

**Codex, OpenCode and DeepSeek Harness** support reading shared sessions, viewing supported images, following activity and receiving completion notifications in the public release.

## Control what the phone can do

New pairings start with read/write access on the LAN and read-only access remotely. To send a task over mobile data, open the paired phone in the Windows overview and grant that phone remote read/write access. Sending is available in shared Codex sessions. You can restore remote read-only access in the same menu.

Type in the multiline composer and tap **Send**. CloverTap first tries to start an interactive turn on the phone when the session is idle and unowned, carrying forward a plan setting when Codex reports one. A running or desktop-owned session uses the native queue when it can accept the message. The status next to the original message distinguishes a queued request from one accepted by Codex. The session record shows how the turn ended. Use **Check status** after a lost receipt and **Needs your attention** to respond to a phone approval or question. A desktop-owned session handles requests in its Codex window.

## Choose a language

Open **Settings → Language** on the device you want to change. Choose **简体中文**, **English**, **日本語**, or **Follow system**. The interface changes immediately and remembers your choice after a restart. Windows and Android save separate preferences.

When following the system, CloverTap uses the first supported language in the device’s preference list. Chinese variants use Simplified Chinese. If the list contains no supported language, the app uses English. The interface follows changes to the list. Messages, model IDs and tool output keep their original text.

## Android 0.4.56 interface

- While reading older replies, open the conversation index to search by turn, topic, or message. Select a result to open it, or tap **Jump to latest** to return to the newest turn.
- In the **Moe** theme, visible expanded cards animate in turn. When stacked, the front card animates. The default interval is three seconds. Open **Settings → Appearance → Card motion** to adjust auto-play and tap playback. Card animations respect the system’s reduced-motion setting. To switch themes, use **Minimal layout** in **Settings**.
- Open **Gallery** from the device list menu. Switch between close-up and full-length views, and tap the call button to see the character respond. All 17 entries have a blink or cursor animation. [Interface examples](../README.md#android-0456-界面)

## Development preview

In the [Android 0.4.63 preview](../README.md#android-0463-开发预览), **My devices** counts online, offline and pending connections separately. In the Moe theme, tap **More → Card album** for 20 cards featuring 17 characters. You can also filter sessions by project and model, and open the latest completed reply from a grouped notification.

The Windows service on `develop` can read **Qoder, WorkBuddy and Google Antigravity** sessions and activity from local records. Image attachments and completion notifications are unavailable for these tools. Earlier Android **0.4.40 (51)** emulator captures show Qoder’s **Qwen Flash** card, session status, and initial loading with synthetic data. [Earlier preview screenshots](../README.md#开发预览)

[Build from source (中文)](BUILD.md) · [Windows setup and troubleshooting (中文)](../server/QUICKSTART-Windows.md) · [Project home (中文)](../README.md)
