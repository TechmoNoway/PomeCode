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
  'Version': 'Phiên bản',
  'Create New Project…': 'Tạo dự án mới…',
  'Open Existing Project…': 'Mở dự án có sẵn…',
  'No Recent Projects': 'Chưa có dự án gần đây',
  'Choose an empty folder for the new Flutter project':
      'Chọn thư mục trống cho dự án Flutter mới',
  'Choose an empty folder to create a project.':
      'Hãy chọn thư mục trống để tạo dự án.',
  'Could not create the Flutter project.': 'Không thể tạo dự án Flutter.',
  'Flutter SDK is required to create a project.':
      'Cần cài Flutter SDK để tạo dự án.',
  'Open Project': 'Mở dự án',
  'Open Project…': 'Mở dự án…',
  'Clone Git Repository…': 'Clone kho Git…',
  'Clone Git Repository': 'Clone kho Git',
  'Repository URL or path': 'URL hoặc đường dẫn kho Git',
  'Destination folder': 'Thư mục lưu',
  'Folder name': 'Tên thư mục',
  'Choose a folder for the cloned repository': 'Chọn nơi lưu kho Git đã clone',
  'Could not choose the destination folder.': 'Không thể chọn thư mục lưu.',
  'Clone': 'Clone',
  'Cancel clone': 'Hủy clone',
  'Canceling clone…': 'Đang hủy clone…',
  'Cloning repository…': 'Đang clone kho Git…',
  'Preparing cloned project…': 'Đang chuẩn bị dự án đã clone…',
  'Could not clone the repository.': 'Không thể clone kho Git.',
  'Git clone canceled.': 'Đã hủy clone kho Git.',
  'A file or folder already exists at the destination.':
      'Đã có tệp hoặc thư mục tại đường dẫn đích.',
  'Could not create the cloned project in the destination folder.':
      'Không thể tạo dự án trong thư mục lưu.',
  'Use an HTTPS or SSH Git URL, or a local repository path.':
      'Dùng URL Git HTTPS, SSH hoặc đường dẫn kho Git trên máy.',
  'Remove credentials and parameters from the repository URL.':
      'Hãy bỏ thông tin xác thực và tham số khỏi URL kho Git.',
  'Enter a Git repository URL or local path.':
      'Nhập URL hoặc đường dẫn kho Git trên máy.',
  'Choose a valid folder name.': 'Hãy nhập tên thư mục hợp lệ.',
  'Choose an existing destination folder.': 'Hãy chọn một thư mục lưu có sẵn.',
  'Install Git for Windows and make it available on PATH.':
      'Cài Git for Windows và thêm Git vào PATH.',
  'Git clone timed out.': 'Đã hết thời gian chờ clone kho Git.',
  'Git authentication failed. Check your Git credentials or SSH key.': 'Xác thực Git thất bại. Hãy kiểm tra thông tin đăng nhập Git hoặc khóa SSH.',
  'Git could not clone this repository. Check its address and your Git credentials.': 'Git không thể clone kho này. Hãy kiểm tra địa chỉ và thông tin xác thực Git.',
  'Browse…': 'Duyệt…',
  'Enter folder path': 'Nhập đường dẫn thư mục',
  'Open a local project to edit and build for iOS.':
      'Mở dự án trên máy để chỉnh sửa và build iOS.',
  'Recent Projects': 'Dự án gần đây',
  'No recent projects yet.': 'Chưa có dự án gần đây.',
  'Loading recent projects…': 'Đang tải dự án gần đây…',
  'Remove from recent projects': 'Bỏ khỏi dự án gần đây',
  'Could not load recent projects.': 'Không thể tải danh sách dự án gần đây.',
  'Could not save recent projects.': 'Không thể lưu danh sách dự án gần đây.',
  'Could not update recent projects.':
      'Không thể cập nhật danh sách dự án gần đây.',
  'This project folder is no longer available.':
      'Không còn tìm thấy thư mục dự án này.',
  'Open project launcher': 'Về màn hình chọn dự án',
  'Project settings': 'Cài đặt dự án',
  'Files': 'Tệp',
  'Project files': 'Tệp dự án',
  'Hide project sidebar': 'Ẩn thanh bên dự án',
  'Show project sidebar': 'Hiện thanh bên dự án',
  'Dependencies': 'Thư viện',
  'Lockfiles': 'Tệp khóa phiên bản',
  'Refresh dependencies': 'Làm mới thư viện',
  'Reading lockfiles…': 'Đang đọc tệp khóa phiên bản…',
  'Could not load project lockfiles.': 'Không thể tải tệp khóa của dự án.',
  'Swift Package Manager': 'Swift Package Manager',
  'Flutter Pub': 'Flutter Pub',
  'Lockfile not found.': 'Không tìm thấy tệp khóa phiên bản.',
  'Could not read this lockfile.': 'Không thể đọc tệp khóa phiên bản này.',
  'No dependencies are locked.': 'Tệp khóa chưa có thư viện nào.',
  'Apply': 'Áp dụng',
  'Save changes before closing the project?':
      'Lưu thay đổi trước khi đóng dự án?',
  'Discard changes': 'Bỏ thay đổi',
  'Save and close': 'Lưu và đóng',
  'Choose a file inside the project.': 'Hãy chọn một tệp trong dự án.',
  'Choose a project file.': 'Hãy chọn một tệp dự án.',
  'Could not open this file.': 'Không thể mở tệp này.',
  'The file exceeds the editor size limit.':
      'Tệp vượt giới hạn kích thước của trình soạn thảo.',
  'Could not save this file.': 'Không thể lưu tệp này.',
  'Open a UTF-8 text file to edit it.':
      'Hãy mở tệp văn bản UTF-8 để chỉnh sửa.',
  'This file changed outside PomeCode. Review it before saving.':
      'Tệp đã được sửa bên ngoài PomeCode. Hãy kiểm tra trước khi lưu.',
  'Discard unsaved changes?': 'Bỏ các thay đổi chưa lưu?',
  'Discard': 'Bỏ thay đổi',
  'Close file': 'Đóng tệp',
  'Save file': 'Lưu tệp',
  'Select a file from the project tree.':
      'Chọn một tệp trong cây thư mục dự án.',
  'Could not read this folder.': 'Không thể đọc thư mục này.',
  'Loading project files…': 'Đang tải tệp dự án…',
  'No files here.': 'Thư mục này trống.',
  'Refresh project files': 'Làm mới cây tệp dự án',
  'Choose a project folder to browse its files.':
      'Chọn thư mục dự án để xem các tệp.',
  'Choose a project folder': 'Chọn thư mục dự án',
  'Project or workspace path': 'Đường dẫn dự án hoặc workspace',
  'Shared scheme': 'Scheme dùng chung',
  'Build scheme': 'Scheme build',
  'Choose a scheme': 'Chọn scheme',
  'Flutter default': 'Mặc định của Flutter',
  'Loading schemes…': 'Đang tải scheme…',
  'Refresh schemes': 'Làm mới danh sách scheme',
  'Finding Xcode schemes': 'Đang tìm scheme Xcode',
  'Finding Xcode schemes…': 'Đang tìm scheme Xcode…',
  'Build schemes refreshed.': 'Đã làm mới danh sách scheme.',
  'No build schemes found.': 'Không tìm thấy scheme build.',
  'Could not read the project schemes.': 'Không thể đọc scheme của dự án.',
  'Choose a scheme on the toolbar.': 'Hãy chọn scheme trên thanh Build/Run.',
  'Choose an Xcode project or workspace in Project settings.':
      'Hãy chọn dự án hoặc workspace Xcode trong cài đặt dự án.',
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
  'Open source location': 'Mở vị trí trong mã nguồn',
  'This file changed after the build. Build again for current locations.': 'Tệp đã thay đổi sau lần build. Hãy build lại để cập nhật vị trí cảnh báo.',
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
