# PomeCode

PomeCode is a Windows desktop app and CLI for building and running iOS projects on an existing macOS VM managed by QEMU and Reims. The Simulator stays in the macOS desktop displayed by QEMU.

## Windows desktop app

With Flutter and the Visual Studio Desktop development with C++ workload installed on Windows, run `.\build-desktop.ps1` from PowerShell. Open `PomeCode.exe` from `desktop\build\windows\x64\runner\Release`. Keep the release folder together so Flutter can load its engine and data. The script copies the Go CLI and, if needed, the local `pome.json` alongside the app.

Choose a project folder, pick Flutter or Xcode, and refresh the iPhone simulator list. Use **Run on iPhone** to build and launch, or **Open Xcode** to use the IDE in the VM. Progress and build logs are available in the app. Sign in to the macOS desktop in QEMU if prompted.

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

2. In macOS, sign in to the desktop and enable **System Settings → General → Sharing → Remote Login** for that account. Set up OpenSSH public-key authentication from Windows and verify the guest's host key when connecting for the first time. PomeCode uses the Windows OpenSSH client and its existing identity, host configuration, and known hosts. [Apple Remote Login guide](https://support.apple.com/guide/mac-help/allow-a-remote-computer-to-access-your-mac-mchlp1066/mac)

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

## Run an app

```powershell
.\pome.exe doctor
.\pome.exe xcode
.\pome.exe devices
.\pome.exe run --source 'C:\Projects\Example' --project Example.xcodeproj --scheme Example --device 'iPhone 17'
.\pome.exe run --source 'C:\Projects\FlutterExample' --flutter --device 'iPhone 17'
```

Use `--workspace` for an Xcode workspace and a shared scheme for native builds. Choose a simulator by UDID if more than one device shares the same name. If you omit `--device`, the CLI uses the only booted iPhone or the only available iPhone. Use `--app Name.app` when the build produces multiple apps.

Each run uploads a snapshot of the source to a temporary directory in macOS, builds a Debug app for iOS Simulator, then installs and launches it. Native dependencies need to be available to the guest build. Flutter builds use the guest SDK and resolve the project's dependencies. `run` writes progress and build logs to stderr, and the resulting device and bundle ID to stdout as JSON. `vm stop` requests graceful shutdown and waits for the guest.

For Flutter projects with generated source, run the project's code generation step in the source folder before building. Keep the generated Dart files alongside the source so they are included in the upload.

Use `run --boot-timeout 8m` to set the wait limit for the Simulator boot, and the global `--ready-timeout` to change the wait for SSH and macOS sign-in. The global `--events` option emits progress records prefixed with `@pome ` on stderr for desktop integration. Build logs remain on stderr and the final result remains JSON on stdout.

## Verified configuration

PomeCode built and launched a SwiftUI app from Windows on a Reims VM using macOS Sequoia 15.8.3 (x86-64), Xcode 26.3 (17C529), and the iOS 26.3.1 runtime on an iPhone 17 simulator. The cold simulator boot took about three minutes during this test. The first runtime initialization also took several minutes.

On the same VM, Flutter 3.50.1 built and launched a sample app from the CLI. The Windows desktop app then rebuilt the sample from edited Windows source, launched it on iPhone 17, and displayed its updated text after a read and write through the `shared_preferences` iOS plugin. The desktop **Open Xcode** action also succeeded.

The CLI also built and launched a test copy of `math-app` (Numi, `com.numi.egg`) on iPhone 17. The test used CocoaPods 1.16.2 for `flutter_tts` and ran the project's Dart code generation before uploading the source.
