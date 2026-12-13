# PomeCode

PomeCode is a Windows desktop app and CLI for building and running iOS projects on an existing macOS VM managed by QEMU and Reims. Apple Simulator runs inside macOS, and PomeCode can show its live view in a separate Windows window.

## Windows desktop app

With Flutter and the Visual Studio Desktop development with C++ workload installed on Windows, run `.\build-desktop.ps1` from PowerShell. Open `PomeCode.exe` from `desktop\build\windows\x64\runner\Release`. Keep the release folder together so Flutter can load its engine and data. The script copies the Go CLI and, if needed, the local `pome.json` alongside the app.

PomeCode opens in a compact project chooser with Windows acrylic when enabled. Choose **Open Project…**, enter a folder path, or click a recent project. You can select a project folder, an Xcode project, or an Xcode workspace. PomeCode opens the editor in the workspace window and keeps the last ten selections in your Windows profile. Click the red workspace button to return to the chooser. PomeCode asks how to handle any unsaved edits.

Use **Clone Git Repository…** to enter a repository URL and choose where to save the checkout. The editor opens the new folder after the clone succeeds. This action uses Git for Windows on your PATH and its configured credential helper.

### Linear workspace

The PomeCode logo opens **Workspace actions** (F10). Select the project name at the top of the menu to configure Flutter or Xcode and choose an Xcode project or workspace. **Open Project…** (Ctrl+O) and **Recent Projects** let you switch projects. The project name appears in Files and the active scheme appears next to the device.

The three buttons on the left close the workspace (red), toggle full screen (green) and minimize the window (yellow). Press F11 to toggle full screen or Esc to leave it. Double-click empty space in the title bar to maximize or restore the window. Choose **Settings → Appearance → Windows-style controls** to move the controls to the right.

Pick a scheme and iPhone simulator in the title bar. **Build** (Ctrl+B) compiles the project. **Run** (Ctrl+R) also installs and launches it. Both save modified tabs before taking the build snapshot. For native projects, F5 starts LLDB and F9 toggles a breakpoint on the current line. Run also starts LLDB when breakpoints are set.

Press Ctrl+P to filter file paths, then Enter to open the first result. Use Ctrl+Shift+F to search file contents. Drag file tabs to reorder them or right-click a tab to copy its relative path or close it. Drag a panel divider to resize it, or focus the divider and use the arrow keys. Ctrl+0 toggles the navigator, Ctrl+Alt+0 the inspector and Ctrl+Shift+Y the bottom panel.

**Canvas** opens the right pane. A Swift preview stays paused until you choose **Resume previews**, which starts a preview build on macOS. Choose **Simulator** from the logo menu for the separate viewer. Click the macOS status in the bottom bar to open connection settings, or use **Tools → Check connection** to check availability.

PomeCode reads shared schemes from local Xcode project files. For native projects, **Refresh schemes** also queries `xcodebuild` on macOS, including automatically generated schemes. Flutter projects offer **Flutter default** and compatible shared iOS flavor schemes. The Xcode window can stay closed.

Open **View → Dependencies** to see locked CocoaPods, Swift Package Manager, and Flutter Pub dependencies. The tab reads `Podfile.lock`, `Package.resolved`, and `pubspec.lock` from the local project and shows the path of each lockfile. Refresh the tab after updating a lockfile.

In **Output** below the editor, filter warnings and errors by source. **Issues** groups diagnostics. F8 cycles through issues with a source location. **Builds** opens the log in the main editor area. CocoaPods installation output is separate from Xcode diagnostics for the app and the Pods targets. Click a diagnostic linked to a file in the uploaded project to open its source line. Logs keep the original path and message for generated files on macOS. The complete log of the current or most recent build stays available while you refresh devices or open Xcode. Copy or save the full log for later review.

For initial setup or macOS sign-in, use **Tools → Open macOS Console**. PomeCode starts a stopped VM with its display window or opens a Reims console for a running VM. Enter the password on the macOS screen. If a build starts a stopped VM in the background, the console is available when PomeCode is waiting for the desktop sign-in. The CLI equivalent is `pome vm console`. **Open Xcode** opens the IDE on the macOS desktop.

Closing PomeCode leaves the Reims VM running in the background. Save your work in macOS, then use **Tools → Shut down macOS**. The CLI equivalent is `pome vm stop`. On Windows, PomeCode tries macOS's shutdown action using the signed-in guest account when it can verify that the selected Reims process owns the configured `127.0.0.1` SSH port. This uses the default OpenSSH identities and known hosts. If the SSH request fails or the VM is still running after a brief wait, PomeCode asks Reims for a graceful shutdown. PomeCode reports success after Reims shows **stopped**. After two minutes, the desktop offers to open the console so you can check macOS for a prompt. **Force Stop** is also available at that point and can lose unsaved work.

To sign in to a running headless VM, open its console with `reims-ctl view VM_NAME` in a terminal. For an unattended startup, configure the SSH account to sign in automatically in the macOS guest. [Apple automatic login guide](https://support.apple.com/102316)

## Live Simulator window

Install version 5 of **Pome Simulator Capture** on macOS using the helper package below or `tools/simulator-capture/build.sh`. PomeCode checks `/Applications` first and also supports local builds in `~/Applications`. If macOS asks for screen recording access again after an upgrade, review **Screen & System Audio Recording** for the new app.

With macOS signed in and the iPhone Simulator window open, select the iPhone in PomeCode and click **Open Simulator Window**. The viewer streams H.264 from ScreenCaptureKit over SSH and decodes it with Windows Media Foundation. Choose **JPEG** from the video codec menu if needed. Resize the window to fit and use **Reconnect** after a disconnect.

The viewer starts with a 30 FPS capture limit. Choose **60 FPS max** from the frame-rate menu to reconnect at a higher limit. Actual FPS depends on Simulator updates, encoding, transport and Windows rendering. [ScreenCaptureKit frame interval](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/minimumframeinterval)

To enable controls, build the input helper on the macOS guest:

```sh
sh tools/simulator-capture/build.sh "$HOME/Applications/Pome Simulator Input.app" input
```

The input helper uses Xcode's SimulatorKit APIs and is versioned separately from screen capture. Version 2 connects to the selected Simulator device and uses the existing Screen Recording approval for the live view.

Open the viewer and wait for **Input ready**. Click the iPhone display to tap and focus the keyboard, and drag with the primary mouse button to swipe. The keyboard forwards printable ASCII and editing keys using the Simulator's hardware keyboard. If you change the Simulator's orientation or size in macOS, click **Reconnect** to align the input area again. The live image remains available when controls cannot connect.

The viewer uses `pome stream --input --device UDID --codec h264`. Standard output carries a four-byte big-endian length followed by each Annex B access unit. In JPEG mode the same framing carries individual JPEG images. A zero length is a heartbeat. Input travels in the opposite direction through standard input as newline-delimited JSON events. Diagnostics go to standard error. For read-only streaming, omit `--input`.

### Benchmark the Simulator stream

Close other viewers and open the top of the Settings screen on a portrait iPhone 17. On Windows, run the benchmark against the same device, helper and SSH settings.

```powershell
go run ./tools/simulator-benchmark -cli .\pome.exe -device 'iPhone 17' -fps 30
go run ./tools/simulator-benchmark -cli .\pome.exe -device 'iPhone 17' -fps 60
go run ./tools/simulator-benchmark -cli .\pome.exe -device 'iPhone 17' -fps 60 -ffmpeg 'C:\Tools\ffmpeg.exe'
```

Return to the top of Settings before each run. The benchmark alternates 30 taps on General and Back, then counts decoded frames while dragging the list. Tap latency starts at the Windows input write and ends at the first decoded frame with a visible change in the phone area. The larger-change measurement includes more of the page transition.

## Build

Install Go 1.23 or later, Windows OpenSSH Client, and a version of `reims-ctl` that supports `list --json`. From this directory in PowerShell, build and check the CLI.

```powershell
go test ./...
go build -o pome.exe .
.\pome.exe vm status
```

## Connect the VM

1. Set an unused host port for SSH. Reims binds this port to the Windows loopback interface. Start the VM after changing the port so QEMU picks up the new setting. [Reims documentation](https://github.com/steelbrain/reims-vgpu)

   ```powershell
   reims-ctl set sequoia-reims --ssh-port 2222
   .\pome.exe --vm sequoia-reims vm start
   ```

2. In macOS, sign in to the desktop and enable **System Settings → General → Sharing → Remote Login** for that account. Set up OpenSSH public-key authentication from Windows and verify the guest's host key when connecting for the first time. PomeCode uses the Windows OpenSSH client and its existing identity, host configuration, and known hosts. An unattended cold boot needs the same macOS account signed in to the desktop. [Apple Remote Login guide](https://support.apple.com/guide/mac-help/allow-a-remote-computer-to-access-your-mac-mchlp1066/mac)

3. Install Xcode and an iOS Simulator runtime in the guest, open Xcode once to finish setup, and make its developer directory active with `xcode-select`. Create at least one iPhone simulator. For Flutter projects, install Flutter and project tooling such as CocoaPods in the guest if the project needs it. [Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) · [Flutter iOS setup](https://docs.flutter.dev/platform-integration/ios/setup)

Save a `pome.json` in the directory where you run the CLI, or point `--config` at it. Replace `mac-user` with the guest account's short name. Set `flutter` to the macOS path to the executable if it is outside the SSH session's PATH. The Flutter build can find guest tools in `~/.local/bin`, `/usr/local/bin`, or `/opt/homebrew/bin`.

```json
{
  "vm": "sequoia-reims",
  "ssh": "mac-user@127.0.0.1",
  "port": 2222
}
```

Set `sshConfig` in `pome.json` or pass `--ssh-config` before the command to use a separate OpenSSH config file. For a direct host such as `mac-user@127.0.0.1`, use `none` to skip OpenSSH config files. OpenSSH still checks the guest's host key and uses its default identities.

### macOS connection settings

Open **Settings → macOS Connection** to enter the VM name, SSH destination, optional port, and optional OpenSSH config path. An empty VM name selects the only configured VM. **Save connection** writes `%LOCALAPPDATA%\PomeCode\pome.json`. The desktop app reads the legacy `pome.json` beside `pome.exe` until you save a profile. **Check connection** reports VM state, SSH authentication, macOS sign-in, Xcode first-launch setup, the iOS Simulator runtime, and the capture helper's screen recording permission. The equivalent CLI command is `pome --config "$env:LOCALAPPDATA\PomeCode\pome.json" doctor --json` in PowerShell after saving a profile.

Use **Open macOS Console** to sign in and **Open Xcode** to finish Xcode setup. The SSH account runs builds and the Simulator. **Request screen recording** launches the capture helper from that account so macOS can show its permission prompt. In **Privacy & Security → Screen & System Audio Recording**, enable Pome Simulator Capture and run the connection check again. On a dedicated VM, automatic login is an optional macOS preference when FileVault and managed policy permit it. [Apple automatic login guide](https://support.apple.com/102316) · [Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) · [Apple screen recording settings](https://support.apple.com/guide/mac-help/mchld6aa7d23/mac)

### Build the installers

On Windows, install Inno Setup 6.3+ and use the build command below.

```powershell
.\build-desktop.ps1 -Installer
```

The per-user Windows installer is written to `dist`. It includes the Flutter app, Go CLI, and app-local Visual C++ runtime. Each user configures their own connection. The Windows app expects an existing Reims installation and access to a configured macOS VM.

On a Mac with Xcode, use the development build below to create a test package for Intel and Apple silicon.

```sh
sh tools/simulator-capture/package.sh "$PWD/dist/PomeCode-macOS-Helpers-development.pkg" --development
```

For distribution, set `POME_DEVELOPER_ID_APPLICATION` and `POME_DEVELOPER_ID_INSTALLER` to the corresponding signing identities, and `POME_NOTARY_PROFILE` to a `notarytool` Keychain profile. Run the same script with a release filename and omit `--development`. It signs both helpers with hardened runtime, signs the installer, submits the package for notarization, and staples and validates the ticket. The package installs the two PomeCode helpers into `/Applications` on macOS 15 or later. Test input against each supported Xcode release because the input helper uses SimulatorKit. Users obtain macOS and Xcode from Apple. Review the Apple-branded host terms before offering a VM-based install. [Apple packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) · [macOS Sequoia license, section 2](https://www.apple.com/legal/sla/docs/macOSSequoia.pdf#page=2)

## Build or run an app

```powershell
.\pome.exe doctor
.\pome.exe xcode
.\pome.exe devices
.\pome.exe schemes --source 'C:\Projects\Example' --project Example.xcodeproj
.\pome.exe build --source 'C:\Projects\Example' --project Example.xcodeproj --scheme Example --device 'iPhone 17'
.\pome.exe run --source 'C:\Projects\Example' --project Example.xcodeproj --scheme Example --device 'iPhone 17'
.\pome.exe run --source 'C:\Projects\FlutterExample' --flutter --device 'iPhone 17'
```

Use `schemes` to list native schemes for a project or workspace. Use `--workspace` to select an existing workspace or to name a workspace that your Podfile generates under a custom name. Use `--flutter --flavor staging` to select a configured Flutter flavor for build or run. Choose a simulator by UDID if more than one device shares the same name. If you omit `--device`, the CLI uses the only booted iPhone or the only available iPhone. Use `--app Name.app` when the build produces multiple apps.

Both commands upload a snapshot of the source to a temporary directory in macOS and build a Debug app for iOS Simulator. `run` also boots the simulator, installs the app, and launches it. For native projects with a `Podfile` next to the selected project or workspace, PomeCode installs Pods and builds the workspace in macOS. Flutter builds use the guest SDK and its dependency setup. Both commands write progress and build logs to stderr and the selected device and bundle ID to stdout as JSON. `vm stop` requests graceful shutdown and waits for the guest.

`build`, `run`, `devices`, and `stream` set `REIMS_VGPU_WINDOW=0` in the Reims VM configuration when starting a stopped VM. Starting a stopped VM through `pome vm start` or `pome xcode` clears that override to open the display window. [Reims display options](https://github.com/steelbrain/reims-vgpu#environment-overrides)

For quiet Simulator launches, turn off **Play sound on startup** in the macOS guest under **System Settings → Sound**. Reims OpenCore honors this setting on subsequent boots, and app audio continues to use the VM's configured audio device. [Apple startup sound settings](https://support.apple.com/102230) · [Reims OpenCore audio](https://github.com/steelbrain/reims-util#opencore-and-ovmf)

For Flutter projects with generated source, run the project's code generation step in the source folder before building. Keep the generated Dart files alongside the source so they are included in the upload.

Use `run --boot-timeout 8m` to set the wait limit for the Simulator boot, and the global `--ready-timeout` to change the wait for SSH and macOS sign-in. The global `--events` option emits progress and structured build log records prefixed with `@pome ` on stderr for desktop integration. It also enables verbose Flutter output. Flutter may display the output from CocoaPods and Xcode after those subprocesses finish. The final result remains JSON on stdout.

## Verified configuration

PomeCode built and launched a SwiftUI app from Windows on a Reims VM using macOS Sequoia 15.8.3 (x86-64), Xcode 26.3 (17C529), and the iOS 26.3.1 runtime on an iPhone 17 simulator. The cold simulator boot took about three minutes during this test. The first runtime initialization also took several minutes.

On the same VM, Flutter 3.50.1 built and launched a sample app from the CLI. The Windows desktop app then rebuilt the sample from edited Windows source, launched it on iPhone 17, and displayed its updated text after a read and write through the `shared_preferences` iOS plugin. The desktop **Open Xcode** action also succeeded.

The CLI also built and launched a test copy of `math-app` (Numi, `com.numi.egg`) on iPhone 17. The test used CocoaPods 1.16.2 for `flutter_tts` and ran the project's Dart code generation before uploading the source.

## Simulator capture probe

On the macOS guest, build the helper with Xcode and open the iPhone Simulator window you want to test.

```sh
helper="$HOME/Applications/Pome Simulator Capture.app"
sh tools/simulator-capture/build.sh "$helper"
capture=$(mktemp -d)
open -n -W -a "$helper" --args "$capture" 'iPhone 17' 20
cat "$capture/status.txt"
```

If the helper reports `permission-required`, grant **Pome Simulator Capture** access under **Privacy & Security → Screen & System Audio Recording**. Repeat the last three commands with the same app bundle. The probe saves PNG frames for the matching Simulator window into the capture directory.

Verified on the Sequoia 15.8.3 x86-64 Reims VM with Xcode 26.3. ScreenCaptureKit captured the iPhone 17 window at 506 × 1080 and produced 12 complete frames over a 35-second test. The frames transferred to Windows showed Numi, the transition to Settings, and Numi again while Xcode covered 48% of the Simulator window. PNG snapshots are limited to two per second in this probe.
