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
  'Account & login': 'Tài khoản và đăng nhập',
  'Standard account': 'Tài khoản tiêu chuẩn',
  'Administrator': 'Quản trị viên',
  'Hide password': 'Ẩn mật khẩu',
  'Show password': 'Hiện mật khẩu',
  'Generate password': 'Tạo mật khẩu mới',
  'Use the saved password for this VM': 'Dùng mật khẩu đã lưu cho máy ảo này',
  'The SSH key will be stored separately from your saved password.':
      'Khóa SSH được lưu riêng với mật khẩu đã lưu.',
  'Waiting for SSH and macOS login…': 'Đang chờ SSH và phiên đăng nhập macOS…',
  'Waiting for automatic macOS login': 'Đang chờ macOS tự động đăng nhập',
  'Startup can take up to three minutes.':
      'Quá trình khởi động có thể mất đến ba phút.',
  'Waiting for macOS SSH: context deadline exceeded':
      'Đã hết thời gian chờ SSH. Kiểm tra Remote Login rồi thử lại.',
  'Connection changed. Reopen Account & login.':
      'Kết nối đã thay đổi. Hãy mở lại phần Tài khoản và đăng nhập.',
  'Automatic login is configured for this account.':
      'Tài khoản này đã bật đăng nhập tự động.',
  'Automatic login is not configured for this account.':
      'Tài khoản này chưa bật đăng nhập tự động.',
  'Automatic login requires FileVault to be off. Check Users & Groups.': 'Chỉ có thể tự động đăng nhập khi FileVault tắt. Xem phần Users & Groups.',
  'Use a standard account for automatic login. Anyone who starts the VM can access its desktop.': 'Nên dùng tài khoản tiêu chuẩn để tự động đăng nhập. Bất kỳ ai mở máy ảo cũng có thể truy cập màn hình làm việc.',
  'Turn off automatic login': 'Tắt đăng nhập tự động',
  'Enable automatic login': 'Bật đăng nhập tự động',
  'Open Users & Groups': 'Mở Users & Groups',
  'Create standard account': 'Tạo tài khoản tiêu chuẩn',
  'Open the macOS console and sign in, then refresh.':
      'Mở console macOS và đăng nhập rồi kiểm tra lại.',
  'Create a separate standard account in this VM. Approve the administrator prompt in macOS.': 'Tạo tài khoản tiêu chuẩn riêng trên máy ảo này. Xác nhận quyền quản trị trong macOS.',
  'Save the new password in Windows Credential Manager':
      'Lưu mật khẩu mới trong Windows Credential Manager',
  'Automatically sign in to this account on startup':
      'Tự đăng nhập tài khoản này khi khởi động',
  'This replaces the current automatic login. Anyone who starts the VM can access this desktop.': 'Thiết lập này thay thế đăng nhập tự động hiện tại. Ai mở máy ảo cũng có thể truy cập màn hình làm việc.',
  'I have a copy of the password and want to create this account.':
      'Tôi đã lưu một bản mật khẩu và muốn tạo tài khoản này.',
  'Approve the change in macOS. The password is used once.':
      'Xác nhận thay đổi trong macOS. Mật khẩu chỉ dùng một lần.',
  'The next startup will require manual desktop sign-in. Approve this change in macOS.': 'Lần khởi động sau bạn cần đăng nhập thủ công. Xác nhận thay đổi này trong macOS.',
  'Standard account created': 'Đã tạo tài khoản tiêu chuẩn',
  'Password saved in Windows Credential Manager.':
      'Đã lưu mật khẩu trong Windows Credential Manager.',
  'Could not save this password. Keep a copy before closing.':
      'Không thể lưu mật khẩu. Hãy lưu một bản trước khi đóng.',
  'Automatic login was not confirmed. Check Users & Groups.':
      'Chưa xác nhận được đăng nhập tự động. Kiểm tra Users & Groups.',
  'Enable Remote Login for the new account, then pair SSH.':
      'Bật Remote Login cho tài khoản mới rồi ghép nối SSH.',
  'Check the macOS console for an authorization prompt.':
      'Kiểm tra yêu cầu cấp quyền trong console macOS.',
  'Sign in with a macOS administrator to create an account.':
      'Đăng nhập bằng tài khoản quản trị macOS để tạo tài khoản.',
  'Choose a new short name using lowercase letters, digits or underscores.':
      'Chọn tên mới gồm chữ thường, số hoặc dấu gạch dưới.',
  'Use at least 12 characters for a new password.':
      'Mật khẩu mới cần ít nhất 12 ký tự.',
  'Choose a standard account for automatic login.':
      'Chọn tài khoản tiêu chuẩn để tự động đăng nhập.',
  'Enter a valid macOS password.': 'Nhập mật khẩu macOS hợp lệ.',
  'Open Users & Groups in macOS System Settings.':
      'Mở Users & Groups trong System Settings của macOS.',
  'This name or home folder already exists. No changes made.':
      'Tên tài khoản hoặc thư mục cá nhân đã tồn tại. Chưa có thay đổi nào.',
  'Could not confirm account creation. Check Users & Groups before retrying.': 'Chưa xác nhận được việc tạo tài khoản. Kiểm tra Users & Groups trước khi thử lại.',
  'Choose a local VM, a non-root account and a valid forwarded port.':
      'Chọn máy ảo cục bộ, tài khoản khác root và cổng SSH hợp lệ.',
  'macOS did not return its login state.':
      'macOS không trả về trạng thái đăng nhập.',
  'Setup': 'Thiết lập',
  'Step': 'Bước',
  'Welcome to PomeCode': 'Chào mừng bạn đến với PomeCode',
  'Set up a new environment': 'Thiết lập môi trường mới',
  'Check this PC and create a macOS VM with Reims.':
      'Kiểm tra máy tính và tạo máy ảo macOS bằng Reims.',
  'Connect an existing environment': 'Kết nối môi trường có sẵn',
  'Use a macOS VM already configured in Reims.':
      'Sử dụng máy ảo macOS đã cấu hình trong Reims.',
  'System requirements': 'Yêu cầu hệ thống',
  'Check again': 'Kiểm tra lại',
  'Checking this PC…': 'Đang kiểm tra máy tính…',
  'Windows checks failed. Try again or continue with manual setup.': 'Không thể kiểm tra Windows. Hãy thử lại hoặc tiếp tục thiết lập thủ công.',
  'These checks are informational. You can still open the editor.':
      'Kết quả chỉ để tham khảo. Bạn vẫn có thể mở trình soạn thảo.',
  'Operating system': 'Hệ điều hành',
  'Processor': 'Bộ xử lý',
  'Memory available': 'RAM còn trống',
  'Free storage': 'Ổ đĩa còn trống',
  'Graphics': 'Đồ họa',
  'Virtualization': 'Ảo hóa',
  'Hypervisor detected': 'Đã phát hiện trình ảo hóa',
  'Enabled': 'Đã bật',
  'Check firmware settings': 'Kiểm tra cài đặt ảo hóa trong BIOS/UEFI',
  'Offline': 'Ngoại tuyến',
  'Found': 'Đã tìm thấy',
  'Missing from PATH': 'Không tìm thấy trong PATH',
  'Prepare a macOS VM': 'Chuẩn bị máy ảo macOS',
  'Connect your macOS VM': 'Kết nối máy ảo macOS',
  'Reims downloads Recovery from Apple, creates a VM with 8 GB of RAM and sets up a local SSH port. Finish installation in the VM.':
      'Reims tải bộ phục hồi từ Apple, tạo máy ảo với 8 GB RAM và cấu hình cổng SSH cục bộ. Bạn hoàn tất cài đặt trong máy ảo.',
  'VM name': 'Tên máy ảo',
  'Up to 40 letters, numbers, hyphens or underscores.':
      'Tối đa 40 ký tự gồm chữ không dấu, số, gạch ngang hoặc gạch dưới.',
  'macOS version': 'Phiên bản macOS',
  'Virtual disk': 'Ổ đĩa ảo',
  'Create VM and start': 'Tạo và khởi động máy ảo',
  'Use an existing VM': 'Dùng máy ảo có sẵn',
  'Set up another VM': 'Thiết lập máy ảo khác',
  'Opening macOS Recovery…': 'Đang mở trình phục hồi macOS…',
  'Preparing Recovery and creating the VM. Keep PomeCode open…':
      'Đang chuẩn bị bộ phục hồi và tạo máy ảo. Vui lòng giữ PomeCode mở…',
  'Choose a valid VM name.':
      'Hãy chọn tên máy ảo hợp lệ, bắt đầu bằng chữ không dấu hoặc số và tránh tên dành riêng của Windows.',
  'Invalid VM setup request.': 'Cấu hình máy ảo không hợp lệ.',
  'This VM already exists. Choose another name or connect the existing VM.':
      'Máy ảo này đã tồn tại. Hãy chọn tên khác hoặc kết nối máy ảo có sẵn.',
  'No free local SSH port was found.': 'Không tìm thấy cổng SSH cục bộ còn trống.',
  'Install or update Reims and make sure reims-ctl is on PATH.':
      'Hãy cài đặt hoặc cập nhật Reims và thêm reims-ctl vào PATH.',
  'Reims could not create the VM. Check the network, free space and Reims installation before retrying.':
      'Reims không tạo được máy ảo. Kiểm tra mạng, dung lượng trống và bản cài Reims rồi thử lại.',
  'Could not confirm VM creation. Check Reims before retrying.':
      'Chưa xác nhận được việc tạo máy ảo. Kiểm tra Reims trước khi thử lại.',
  'VM created. Use Open macOS Console to retry startup.':
      'Đã tạo máy ảo. Chọn Mở console macOS để thử khởi động lại.',
  'The new VM was not found. Check Reims and refresh.':
      'Không tìm thấy máy ảo vừa tạo. Kiểm tra Reims và tải lại danh sách.',
  'Finish installing macOS': 'Hoàn tất cài đặt macOS',
  '1. In Recovery, install macOS on the new virtual disk. If it is blank, use Disk Utility to format only that new disk as APFS.':
      '1. Trong Recovery, cài macOS lên ổ đĩa ảo mới. Nếu ổ chưa được định dạng, dùng Disk Utility để định dạng APFS riêng cho ổ mới này.',
  '2. Create your first administrator and password in macOS. Remember the short account name.':
      '2. Tạo tài khoản quản trị đầu tiên và đặt mật khẩu trong macOS. Ghi nhớ tên tài khoản ngắn.',
  '3. In System Settings → General → Sharing, enable Remote Login for this account.':
      '3. Vào System Settings → General → Sharing và bật Remote Login cho tài khoản này.',
  '4. Enter the short name below and choose Pair SSH. After signing in, eject the installer for the next startup.':
      '4. Nhập tên ngắn bên dưới và chọn Ghép nối SSH. Sau khi đăng nhập, tháo bộ cài cho lần khởi động tiếp theo.',
  'Eject installer': 'Tháo bộ cài',
  'Installer ejected for the next startup.': 'Đã tháo bộ cài cho lần khởi động tiếp theo.',
  'Could not eject the installer. Try again in Reims.':
      'Không tháo được bộ cài. Hãy thử lại trong Reims.',
  'Keep your existing macOS account and connection settings.':
      'Bạn có thể giữ nguyên tài khoản macOS và cấu hình kết nối hiện tại.',
  'Refresh VMs': 'Tải lại danh sách',
  'macOS username': 'Tên tài khoản macOS',
  'macOS password': 'Mật khẩu macOS',
  'Check & save': 'Kiểm tra và lưu',
  'Pair SSH': 'Ghép nối SSH',
  'Pair & save': 'Ghép nối và lưu',
  'No VMs found. Create one in Reims, then refresh.':
      'Chưa có máy ảo. Hãy tạo máy ảo trong Reims rồi tải lại danh sách.',
  'Cannot load Reims VMs. Check reims-ctl and connection settings.': 'Không tải được danh sách máy ảo. Hãy kiểm tra reims-ctl và cấu hình kết nối.',
  'Enter a non-root macOS username and port from 1 to 65535.':
      'Nhập tên tài khoản macOS khác root và cổng từ 1 đến 65535.',
  'Connected and saved. The macOS desktop is ready.':
      'Đã kết nối và lưu. macOS đã sẵn sàng.',
  'SSH saved. Open the console and sign in with the same account.':
      'Đã lưu kết nối SSH. Mở console và đăng nhập bằng cùng tài khoản.',
  'Forget local key?': 'Xóa khóa trên máy này?',
  'This deletes the private key from Windows. The public key remains on the VM.':
      'Khóa riêng sẽ bị xóa khỏi Windows. Khóa công khai vẫn còn trong máy ảo.',
  'Forget key': 'Xóa khóa',
  'Local key removed.': 'Đã xóa khóa trên máy này.',
  'Open the console, sign in to macOS and refresh the VM list.':
      'Mở console, đăng nhập macOS rồi tải lại danh sách máy ảo.',
  'Enable Remote Login in macOS. Check an existing key or pair using your password.': 'Bật Remote Login trong macOS. Kiểm tra khóa có sẵn hoặc dùng mật khẩu để ghép nối.',
  'Verify the macOS host': 'Xác minh máy ảo macOS',
  'Compare this fingerprint with the result in macOS Terminal.': 'Đối chiếu dấu vân tay này với kết quả chạy lệnh sau trong Terminal của macOS.',
  'The fingerprints match.': 'Hai dấu vân tay trùng khớp.',
  'Adds a public key to this account. Windows Credential Manager stores the private key. Your password is not saved.': 'PomeCode thêm khóa công khai vào tài khoản và lưu khóa riêng trong Windows Credential Manager. Mật khẩu sẽ không được lưu.',
  'Paired with PomeCode. Editing connection details switches to OpenSSH.': 'Đã ghép nối với PomeCode. Thay đổi cấu hình kết nối sẽ chuyển sang OpenSSH.',
  'The SSH host key has changed. Verify the VM before pairing again.': 'Khóa máy chủ SSH đã thay đổi. Hãy xác minh máy ảo trước khi ghép nối lại.',
  'The paired key is unavailable. Pair this VM again.':
      'Không tìm thấy khóa đã lưu. Hãy ghép nối lại máy ảo này.',
  'Cannot access Windows Credential Manager.':
      'Không truy cập được Windows Credential Manager.',
  'Cannot reach SSH. Check the port and enable Remote Login in macOS.':
      'Không kết nối được SSH. Kiểm tra cổng và bật Remote Login trong macOS.',
  'SSH authentication failed. Check the account or pair again.':
      'Xác thực SSH thất bại. Kiểm tra tài khoản hoặc ghép nối lại.',
  'Start the selected VM and try again.':
      'Hãy khởi động máy ảo đã chọn rồi thử lại.',
  'The selected VM does not own this SSH port.':
      'Cổng SSH này không thuộc máy ảo đã chọn.',
  'OpenSSH could not connect. Check Remote Login or pair with SSH.':
      'OpenSSH không kết nối được. Kiểm tra Remote Login hoặc ghép nối SSH.',
  'Could not add the public key to the macOS account.':
      'Không thể thêm khóa công khai vào tài khoản macOS.',
  'Could not save setup progress.': 'Không thể lưu tiến trình thiết lập.',
  'Skip for now': 'Bỏ qua lúc này',
  'Open PomeCode': 'Mở PomeCode',
  'Connected': 'Đã kết nối',
  'Enter full screen': 'Toàn màn hình',
  'Exit full screen': 'Thoát toàn màn hình',
  'Close workspace': 'Đóng không gian làm việc',
  'Keyboard shortcuts': 'Phím tắt',
  'Windows-style controls': 'Dùng nút cửa sổ Windows',
  'Replace the three colored buttons in the workspace.':
      'Thay ba nút màu trong không gian làm việc.',
  'Toggle full screen': 'Bật hoặc tắt toàn màn hình',
  'Go to file…': 'Đi tới tệp…',
  'Save all': 'Lưu tất cả',
  'Breakpoint': 'Điểm dừng',
  'Next issue': 'Sự cố tiếp theo',
  'Show navigator': 'Hiển thị thanh điều hướng',
  'Window mode could not be changed.': 'Không thể đổi chế độ cửa sổ.',
  'File': 'Tệp',
  'Preview': 'Xem trước',
  'Inspector': 'Thuộc tính',
  'Running': 'Đang chạy',
  'Open a Swift file to preview it.': 'Mở tệp Swift để xem trước.',
  'Show simulator': 'Hiện trình mô phỏng',
  'Toggle bottom panel': 'Bật hoặc tắt bảng dưới',
  'Switch theme': 'Đổi giao diện',
  'Simulator': 'Trình mô phỏng',
  'Resize panel': 'Đổi kích thước bảng',
  'Edit': 'Chỉnh sửa',
  'View': 'Hiển thị',
  'Build': 'Build',
  'Run': 'Chạy',
  'Tools': 'Công cụ',
  'Scheme': 'Scheme',
  'Device': 'Thiết bị',
  'macOS connected': 'Đã kết nối macOS',
  'macOS disconnected': 'Đã ngắt kết nối macOS',
  'macOS disconnecting…': 'Đang ngắt kết nối macOS…',
  'macOS sign-in required': 'Cần đăng nhập macOS',
  'Checking macOS…': 'Đang kiểm tra macOS…',
  'macOS running · SSH unverified': 'macOS đang chạy · Chưa xác minh SSH',
  'macOS stopped': 'macOS đã dừng',
  'macOS status unavailable': 'Không rõ trạng thái macOS',
  'Build in progress': 'Đang build',
  'Run in progress': 'Đang chạy',
  'Last build succeeded': 'Lần build gần nhất thành công',
  'Last build failed': 'Lần build gần nhất thất bại',
  'No build yet': 'Chưa build',
  'View log': 'Xem log',
  'Hide log': 'Ẩn log',
  'Builds': 'Lịch sử build',
  'Devices': 'Thiết bị',
  'Back to editor': 'Về trình sửa code',
  'Close Builds': 'Đóng tab Builds',
  'Close Devices': 'Đóng tab Thiết bị',
  'Run target': 'Cấu hình chạy',
  'No schemes found': 'Chưa tìm thấy scheme',
  'error': 'lỗi',
  'errors': 'lỗi',
  'Jump to first build error': 'Về lỗi build đầu tiên',
  'Hide build output': 'Ẩn đầu ra build',
  'Show build output': 'Hiện đầu ra build',
  'Collapse console': 'Thu gọn console',
  'Debug with LLDB': 'Gỡ lỗi bằng LLDB',
  'Open project copy in Xcode': 'Mở bản sao dự án trong Xcode',
  'Project copy opened in Xcode': 'Đã mở bản sao dự án trong Xcode',
  'Debug session ended.': 'Đã kết thúc gỡ lỗi.',
  'Running in debugger': 'Đang chạy trong trình gỡ lỗi',
  'Paused in debugger': 'Đã tạm dừng để gỡ lỗi',
  'Continue': 'Tiếp tục',
  'Pause': 'Tạm dừng',
  'Step over': 'Chạy qua dòng',
  'Step into': 'Bước vào hàm',
  'Step out': 'Chạy ra khỏi hàm',
  'Design': 'Thiết kế',
  'Source': 'Mã nguồn',
  'Text': 'Văn bản',
  'Frame': 'Khung',
  'Selected object': 'Đối tượng đang chọn',
  'New file': 'Tệp mới',
  'Project-relative path': 'Đường dẫn trong dự án',
  'Quick open': 'Mở nhanh',
  'Copy relative path': 'Sao chép đường dẫn tương đối',
  'Filter files': 'Lọc tệp',
  'Find and replace': 'Tìm và thay thế',
  'Replace with': 'Thay bằng',
  'Replacements': 'Số chỗ đã thay',
  'Replace all matches': 'Thay tất cả kết quả',
  'Save all files': 'Lưu tất cả tệp',
  'File properties': 'Thuộc tính tệp',
  'Quick Help': 'Trợ giúp nhanh',
  'Select a symbol in the editor.': 'Chọn một tên trong trình soạn thảo.',
  'No declaration found in this project.':
      'Không tìm thấy khai báo trong dự án.',
  'Find a control': 'Tìm điều khiển',
  'No view controller scene': 'Không có cảnh View Controller',
  'Choose options for your new project': 'Chọn cấu hình dự án mới',
  'Product name': 'Tên sản phẩm',
  'Interface': 'Giao diện',
  'Organization identifier': 'Định danh tổ chức',
  'Choose location…': 'Chọn vị trí…',
  'Choose a location for the new project': 'Chọn nơi lưu dự án mới',
  'Search': 'Tìm kiếm',
  'No matches': 'Không có kết quả',
  'Jump to symbol': 'Đi tới khai báo',
  'Building preview…': 'Đang biên dịch bản xem trước…',
  'Preview paused': 'Đã tạm dừng xem trước',
  'Pause previews': 'Tạm dừng xem trước',
  'Resume previews': 'Chạy bản xem trước',
  'Name': 'Tên',
  'Type': 'Loại',
  'Workspace actions': 'Tác vụ workspace',
  'Canvas': 'Canvas',
  'Debug area': 'Vùng gỡ lỗi',
  'Stop app': 'Dừng ứng dụng',
  'Stopping app…': 'Đang dừng ứng dụng…',
  'App stopped.': 'Đã dừng ứng dụng.',
  'File Inspector': 'Thông tin tệp',
  'Object Library': 'Thư viện thành phần',
  'Open a Swift file to insert a view.': 'Mở tệp Swift để chèn thành phần.',
  'Find a SwiftUI view': 'Tìm thành phần SwiftUI',
  'Find in project': 'Tìm trong dự án',
  'Find in file': 'Tìm trong tệp',
  'matches': 'kết quả',
  'Issues': 'Sự cố',
  'No issues': 'Không có sự cố',
  'No selection': 'Chưa chọn tệp',
  'Identity and Type': 'Thông tin và loại tệp',
  'Full path': 'Đường dẫn đầy đủ',
  'Text encoding': 'Mã hóa văn bản',
  'Line endings': 'Kiểu xuống dòng',
  'Changes': 'Thay đổi',
  'Modified': 'Đã sửa',
  'Saved': 'Đã lưu',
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
  'Choose a scheme in Run target.': 'Hãy chọn scheme trong Cấu hình chạy.',
  'Choose an Xcode project or workspace in Project settings.':
      'Hãy chọn dự án hoặc workspace Xcode trong cài đặt dự án.',
  'iPhone Simulator': 'Trình mô phỏng iPhone',
  'Automatic device selection': 'Tự động chọn thiết bị',
  'Automatic': 'Tự động',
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
  'Output': 'Đầu ra',
  'Terminal': 'Dòng lệnh',
  'Show bottom panel': 'Mở panel bên dưới',
  'Hide bottom panel': 'Ẩn panel bên dưới',
  'Project shell': 'Dòng lệnh dự án',
  'Starting terminal…': 'Đang mở dòng lệnh…',
  'Restart terminal': 'Mở lại dòng lệnh',
  'Terminal session ended.': 'Phiên dòng lệnh đã kết thúc.',
  'Could not open the terminal.': 'Không mở được dòng lệnh.',
  'Error': 'Lỗi',
  'Warning': 'Cảnh báo',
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
