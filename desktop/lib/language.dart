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
  'Open macOS Console': 'Mở console macOS',
  'Opening macOS console…': 'Đang mở console macOS…',
  'macOS console opened.': 'Đã mở console macOS.',
  'macOS Connection': 'Kết nối macOS',
  'Reims VM': 'Máy ảo Reims',
  'Automatic selection': 'Tự động chọn',
  'SSH destination': 'Địa chỉ SSH',
  'SSH port': 'Cổng SSH',
  'OpenSSH config': 'Tệp cấu hình OpenSSH',
  'Use OpenSSH defaults': 'Dùng cấu hình OpenSSH mặc định',
  'Enter an SSH alias or user@host.': 'Nhập bí danh SSH hoặc user@host.',
  'Enter a port from 0 to 65535.': 'Nhập cổng từ 0 đến 65535.',
  'Save connection': 'Lưu kết nối',
  'Check connection': 'Kiểm tra kết nối',
  'Request screen recording': 'Yêu cầu quyền ghi màn hình',
  'Check macOS for the screen recording prompt.':
      'Kiểm tra hộp thoại cấp quyền ghi màn hình trong macOS.',
  'macOS connection settings saved.': 'Đã lưu cài đặt kết nối macOS.',
  'Could not load macOS connection settings.':
      'Không tải được cài đặt kết nối macOS.',
  'macOS command failed.': 'Không thực hiện được lệnh macOS.',
  'macOS sign-in': 'Đăng nhập macOS',
  'iOS Simulator runtime': 'Runtime của iOS Simulator',
  'Screen recording': 'Ghi màn hình',
  'Waiting for prerequisites.': 'Đang chờ các bước cần thiết.',
  'Select an existing Reims VM.': 'Chọn một máy ảo Reims có sẵn.',
  'The VM is running.': 'Máy ảo đang chạy.',
  'Open the macOS console to start the VM.':
      'Mở console macOS để khởi động máy ảo.',
  'Configure the OpenSSH connection.': 'Cấu hình kết nối OpenSSH.',
  'Check Remote Login, the host key, and SSH authentication.':
      'Kiểm tra Remote Login, khóa máy chủ và xác thực SSH.',
  'SSH authentication succeeded.': 'Xác thực SSH thành công.',
  'The SSH account is signed in to macOS.': 'Tài khoản SSH đã đăng nhập macOS.',
  'Sign in to macOS with the SSH account.':
      'Đăng nhập macOS bằng tài khoản SSH.',
  'The guest did not return desktop status. Check again.':
      'Máy ảo chưa trả về trạng thái desktop. Hãy kiểm tra lại.',
  'Xcode first-launch setup is complete.':
      'Xcode đã hoàn thành thiết lập ban đầu.',
  'Install Xcode and select its developer directory.':
      'Cài Xcode và chọn thư mục Developer của Xcode.',
  'Open Xcode in macOS to finish first-launch setup.':
      'Mở Xcode trong macOS để hoàn thành thiết lập ban đầu.',
  'Simulator did not return its runtimes. Check again.':
      'Simulator chưa trả về danh sách runtime. Hãy kiểm tra lại.',
  'Install an iOS Simulator runtime in Xcode.':
      'Cài runtime của iOS Simulator trong Xcode.',
  'An iOS Simulator runtime is installed.': 'Đã cài runtime của iOS Simulator.',
  'Screen recording is allowed for Pome Simulator Capture.':
      'Pome Simulator Capture đã có quyền ghi màn hình.',
  'Allow Pome Simulator Capture in macOS Screen & System Audio Recording.': 'Cấp quyền cho Pome Simulator Capture trong mục Ghi màn hình và âm thanh hệ thống của macOS.',
  'Update Pome Simulator Capture to check permission.':
      'Cập nhật Pome Simulator Capture để kiểm tra quyền.',
  'Install Pome Simulator Capture in macOS.':
      'Cài Pome Simulator Capture trong macOS.',
  'The capture helper did not answer. Open it in macOS and check again.': 'Helper ghi màn hình chưa phản hồi. Mở helper trên macOS rồi kiểm tra lại.',
  'Shut down macOS': 'Tắt macOS',
  'Shut down macOS?': 'Tắt macOS?',
  'Cancel': 'Hủy',
  'Save your work in Xcode. Shutting down macOS closes Xcode and disconnects the Simulator.': 'Hãy lưu công việc trong Xcode. Tắt macOS sẽ đóng Xcode và ngắt kết nối Simulator.',
  'Shutting down': 'đang tắt',
  'Shutting down macOS…': 'Đang tắt macOS…',
  'Waiting for macOS to shut down': 'Đang chờ macOS tắt',
  'Requesting graceful shutdown through Reims':
      'Đang yêu cầu Reims tắt macOS an toàn',
  'macOS is still running': 'Máy ảo macOS vẫn đang chạy',
  'Open the macOS console to check for unsaved work or a confirmation. Force Stop powers off the VM immediately and can lose unsaved work.': 'Mở console macOS để kiểm tra công việc chưa lưu hoặc hộp thoại xác nhận. Buộc tắt sẽ ngắt nguồn máy ảo ngay và có thể làm mất công việc chưa lưu.',
  'Force Stop': 'Buộc tắt',
  'Powering off the macOS VM…': 'Đang ngắt nguồn máy ảo macOS…',
  'macOS VM powered off.': 'Đã ngắt nguồn máy ảo macOS.',
  'macOS shut down.': 'Đã tắt macOS.',
  'Build output': 'Kết quả build',
  'Copy full build log': 'Sao chép toàn bộ nhật ký build',
  'Save build log': 'Lưu nhật ký build',
  'Build log saved.': 'Đã lưu nhật ký build.',
  'Could not save the build log.': 'Không thể lưu nhật ký build.',
  'Filter log source': 'Lọc theo nguồn nhật ký',
  'Filter log severity': 'Lọc theo mức độ',
  'All sources': 'Mọi nguồn',
  'All levels': 'Mọi mức độ',
  'Xcode App': 'Xcode ứng dụng',
  'Xcode Pods': 'Xcode (Pods)',
  'Info': 'Thông tin',
  'Warnings': 'Cảnh báo',
  'Errors': 'Lỗi',
  'Notes': 'Ghi chú',
  'No log lines match these filters.': 'Không có dòng nhật ký khớp bộ lọc.',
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
  'Installing CocoaPods dependencies': 'Đang cài thư viện qua CocoaPods',
  'iOS build succeeded.': 'Đã build iOS thành công.',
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
