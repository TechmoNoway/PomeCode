import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum CheckState { info, ready, attention, unknown }

typedef SystemCheck = ({String label, String value, CheckState state});

// Ask Windows for its connectivity status. No request leaves the app and no
// device identifiers, paths or credentials are included in the report.
const _probe = r'''
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$hostInfo = Get-CimInstance Win32_ComputerSystem
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:LOCALAPPDATA))
$network = [Activator]::CreateInstance([Type]::GetTypeFromCLSID([guid]'DCB00C01-570F-4A9B-8D69-199FDBA5723B'))
@{
  os = $os.Caption
  arch = $env:PROCESSOR_ARCHITECTURE
  cpu = $cpu.Name
  virtualization = $cpu.VirtualizationFirmwareEnabled
  hypervisor = $hostInfo.HypervisorPresent
  freeMemory = $os.FreePhysicalMemory
  totalMemory = $os.TotalVisibleMemorySize
  drive = $drive.Name
  freeSpace = $drive.AvailableFreeSpace
  gpu = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ', '
  internet = $network.IsConnectedToInternet
  ssh = [bool](Get-Command ssh.exe -CommandType Application)
  reims = [bool](Get-Command reims-ctl.exe -CommandType Application)
} | ConvertTo-Json -Compress
''';

Future<List<SystemCheck>> checkWindows() async {
  final root = Platform.environment['SystemRoot'];
  if (!Platform.isWindows || root == null) {
    throw UnsupportedError('Windows required');
  }
  final process = await Process.start(
    '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
    ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command', _probe],
    mode: ProcessStartMode.normal,
  );
  final result =
      await (
        process.exitCode,
        process.stdout.transform(utf8.decoder).join(),
        process.stderr.drain<void>(),
      ).wait.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          process.kill();
          throw TimeoutException('Windows checks timed out');
        },
      );
  if (result.$1 != 0) throw const FormatException();
  final data = jsonDecode(result.$2);
  if (data is! Map<String, dynamic>) throw const FormatException();
  return systemChecks(data);
}

List<SystemCheck> systemChecks(Map<String, dynamic> data) {
  SystemCheck info(String label, String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty
        ? (label: label, value: 'Unknown', state: CheckState.unknown)
        : (label: label, value: text, state: CheckState.info);
  }

  SystemCheck flag(String label, String key, String yes, String no) =>
      switch (data[key]) {
        true => (label: label, value: yes, state: CheckState.ready),
        false => (label: label, value: no, state: CheckState.attention),
        _ => info(label, null),
      };

  final free = data['freeMemory'] as num?;
  final total = data['totalMemory'] as num?;
  final space = data['freeSpace'] as num?;
  final os = data['os'];
  final arch = data['arch'];
  String gib(num kib) => (kib / 1048576).toStringAsFixed(1);
  return [
    info('Operating system', os == null ? null : '$os ${arch ?? ''}'),
    info('Processor', data['cpu']),
    info(
      'Memory available',
      free == null || total == null ? null : '${gib(free)} / ${gib(total)} GiB',
    ),
    info(
      'Free storage',
      space == null ? null : "${data['drive'] ?? ''}  ${gib(space / 1024)} GiB",
    ),
    info('Graphics', data['gpu']),
    if (data['hypervisor'] == true)
      info('Virtualization', 'Hypervisor detected')
    else
      flag(
        'Virtualization',
        'virtualization',
        'Enabled',
        'Check firmware settings',
      ),
    flag('Internet', 'internet', 'Connected', 'Offline'),
    flag('OpenSSH Client', 'ssh', 'Found', 'Missing from PATH'),
    flag('Reims CLI', 'reims', 'Found', 'Missing from PATH'),
  ];
}
