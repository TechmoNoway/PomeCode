import 'package:material_ui/material_ui.dart';

const supportedLanguages = [Locale('en'), Locale('vi')];

Locale appLocale(Object? value) =>
    value == 'vi' ? const Locale('vi') : const Locale('en');

extension AppLanguage on BuildContext {
  String tr(String english) {
    if (Localizations.localeOf(this).languageCode != 'vi') return english;
    return _vietnamese[english] ?? english;
  }

  String message(String english) {
    final translated = tr(english);
    if (translated != english ||
        Localizations.localeOf(this).languageCode != 'vi') {
      return translated;
    }
    for (final entry in _messagePrefixes.entries) {
      if (english.startsWith(entry.key)) {
        return '${entry.value}${english.substring(entry.key.length)}';
      }
    }
    final opened = _openedMessage.firstMatch(english);
    if (opened != null) return 'Đã mở ${opened[1]} trên ${opened[2]}.';
    return english;
  }
}

final _openedMessage = RegExp(r'^Opened (.+) on (.+)\.$');

const _messagePrefixes = {
  'Command exited with ': 'Lệnh kết thúc với mã ',
  'Could not open Simulator window: ': 'Không thể mở cửa sổ Simulator: ',
  'Simulator stream disconnected · ': 'Ngắt kết nối luồng Simulator · ',
  'Live · ': 'Trực tiếp · ',
  'Connecting to macOS via ': 'Đang kết nối tới macOS qua ',
  'Sending project source for ': 'Đang gửi mã nguồn dự án cho ',
};

const _vietnamese = {
  'Workspace': 'Không gian làm việc',
  'Settings': 'Cài đặt',
  'Close settings': 'Đóng cài đặt',
  'Acrylic transparency': 'Độ trong của Acrylic',
  'Panel opacity': 'Độ đục của bảng',
  'Glass sample': 'Mẫu kính',
  'Let background colors show through frosted glass.':
      'Cho màu nền phía sau cửa sổ hiện nhẹ qua lớp kính mờ.',
  'Appearance': 'Giao diện',
  'Language': 'Ngôn ngữ',
  'Color mode': 'Chế độ màu',
  'Choose how PomeCode looks.': 'Chọn chế độ màu cho PomeCode.',
  'Use the Windows setting, or choose Light or Dark.':
      'Dùng cài đặt Windows hoặc chọn chế độ Sáng hay Tối.',
  'App language': 'Ngôn ngữ ứng dụng',
  'Choose the language used across PomeCode.':
      'Chọn ngôn ngữ hiển thị trong PomeCode.',
  'System': 'Hệ thống',
  'Light': 'Sáng',
  'Dark': 'Tối',
  'Back': 'Quay lại',
  'Minimize': 'Thu nhỏ',
  'Maximize': 'Phóng to',
  'Restore': 'Khôi phục kích thước',
  'Close': 'Đóng',
  'Could not save the preference.': 'Không thể lưu cài đặt.',
  'Project': 'Dự án',
  'Project folder': 'Thư mục dự án',
  'Browse…': 'Duyệt…',
  'Choose a project folder': 'Chọn thư mục dự án',
  'Project or workspace path': 'Đường dẫn dự án hoặc workspace',
  'Shared scheme': 'Scheme dùng chung',
  'iPhone Simulator': 'Trình mô phỏng iPhone',
  'Automatic device selection': 'Tự động chọn thiết bị',
  'Refresh devices': 'Làm mới thiết bị',
  'Run on iPhone': 'Chạy trên iPhone',
  'Open Simulator Window': 'Mở cửa sổ Simulator',
  'Open Xcode': 'Mở Xcode',
  'Build output': 'Kết quả build',
  'Copy build output': 'Sao chép kết quả build',
  'Build logs will appear here.': 'Nhật ký build sẽ hiển thị ở đây.',
  'Ready': 'Sẵn sàng',
  'Unknown': 'Chưa rõ',
  'running': 'đang chạy',
  'stopped': 'đã dừng',
  'paused': 'tạm dừng',
  'Project selected.': 'Đã chọn dự án.',
  'Choose an existing project folder.': 'Hãy chọn một thư mục dự án có sẵn.',
  'Enter an Xcode project or workspace and its shared scheme.':
      'Nhập dự án hoặc workspace Xcode và scheme dùng chung.',
  'Finding iPhone simulators…': 'Đang tìm trình mô phỏng iPhone…',
  'Add an iPhone simulator in Xcode.':
      'Hãy thêm một trình mô phỏng iPhone trong Xcode.',
  'Choose an iPhone simulator.': 'Hãy chọn một trình mô phỏng iPhone.',
  'Preparing project…': 'Đang chuẩn bị dự án…',
  'Packing project source': 'Đang đóng gói mã nguồn dự án',
  'Waiting for the macOS desktop sign-in': 'Đang chờ đăng nhập vào macOS',
  'Finding available iPhone simulators':
      'Đang tìm các trình mô phỏng iPhone hiện có',
  'Opening Xcode…': 'Đang mở Xcode…',
  'Xcode opened.': 'Đã mở Xcode.',
  'Connecting…': 'Đang kết nối…',
  'Connecting controls…': 'Đang kết nối điều khiển…',
  'Controls disconnected · Reconnect':
      'Mất kết nối điều khiển · Hãy kết nối lại',
  'Aligning iPhone screen…': 'Đang căn chỉnh màn hình iPhone…',
  'Input ready': 'Đã sẵn sàng điều khiển',
  'Click the iPhone image to align controls':
      'Bấm vào hình iPhone để căn chỉnh điều khiển',
  'Simulator stream disconnected': 'Ngắt kết nối luồng Simulator',
  'Video codec': 'Bộ mã hóa video',
  'Maximum capture frame rate': 'Tốc độ ghi hình tối đa',
  '30 FPS max': 'Tối đa 30 FPS',
  '60 FPS max': 'Tối đa 60 FPS',
  'Reconnect': 'Kết nối lại',
};
