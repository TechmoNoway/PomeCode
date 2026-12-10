import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'language.dart';
import 'project_files.dart';

typedef NewProjectOptions = ({
  String name,
  String organization,
  String interface,
});

final _productName = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');
final _organizationId = RegExp(
  r'^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z][A-Za-z0-9-]*)+$',
);

Future<NewProjectOptions?> chooseProjectOptions(BuildContext context) {
  var name = '', organization = 'com.example', interface = 'SwiftUI';
  return showDialog<NewProjectOptions>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final validName = _productName.hasMatch(name);
        final validOrg = _organizationId.hasMatch(organization);
        return AlertDialog(
          scrollable: true,
          title: Text(context.tr('Choose options for your new project')),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Product name'),
                  ),
                  onChanged: (v) => update(() => name = v.trim()),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: interface,
                  decoration: InputDecoration(
                    labelText: context.tr('Interface'),
                  ),
                  items: [
                    for (final option in ['SwiftUI', 'Storyboard', 'Flutter'])
                      DropdownMenuItem(value: option, child: Text(option)),
                  ],
                  onChanged: (v) => update(() => interface = v!),
                ),
                if (interface != 'Flutter') ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    initialValue: organization,
                    decoration: InputDecoration(
                      labelText: context.tr('Organization identifier'),
                    ),
                    onChanged: (v) => update(() => organization = v.trim()),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$organization.${name.replaceAll('_', '-')}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: validName && (interface == 'Flutter' || validOrg)
                  ? () => Navigator.pop(dialog, (
                      name: name,
                      organization: organization,
                      interface: interface,
                    ))
                  : null,
              child: Text(context.tr('Choose location…')),
            ),
          ],
        );
      },
    ),
  );
}

Future<String> createAppProject(
  String parent,
  NewProjectOptions options,
) async {
  final name = normalizeProjectPath(options.name);
  if (!_productName.hasMatch(name)) {
    throw const FormatException('Invalid product name.');
  }
  if (!['Flutter', 'SwiftUI', 'Storyboard'].contains(options.interface) ||
      options.interface != 'Flutter' &&
          !_organizationId.hasMatch(options.organization)) {
    throw const FormatException('Invalid project options.');
  }
  final destination = Directory('$parent/$name');
  if (await FileSystemEntity.type(destination.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw const ProjectEditorException(
      'A file or folder with this name already exists.',
    );
  }
  final staging = await Directory(parent).createTemp('.pome-new-');
  final project = Directory('${staging.path}/$name');
  try {
    await project.create();
    if (options.interface == 'Flutter') {
      final result = await Process.run(
        Platform.isWindows ? 'flutter.bat' : 'flutter',
        [
          'create',
          '--platforms=ios',
          '--no-pub',
          '--project-name',
          name.toLowerCase(),
          '.',
        ],
        workingDirectory: project.path,
      );
      if (result.exitCode != 0) {
        throw ProjectEditorException(result.stderr.toString().trim());
      }
    } else {
      final sources = await Directory('${project.path}/$name').create();
      final container = await Directory('${project.path}/$name.xcodeproj')
          .create();
      final swiftUI = options.interface == 'SwiftUI';
      final config =
          'PRODUCT_NAME = "$name"; PRODUCT_BUNDLE_IDENTIFIER = "${options.organization}.${name.replaceAll('_', '-')}"; MARKETING_VERSION = 1.0; CURRENT_PROJECT_VERSION = 1; GENERATE_INFOPLIST_FILE = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES; TARGETED_DEVICE_FAMILY = "1,2"; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; ${swiftUI ? "INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;" : "INFOPLIST_KEY_UIMainStoryboardFile = Main;"}';
      final template = await rootBundle.loadString(
        'assets/templates/project.pbxproj',
      );
      await File('${container.path}/project.pbxproj').writeAsString(
        template
            .replaceAll('__PRODUCT__', name)
            .replaceAll('__TARGET_SETTINGS__', config),
      );
      final schemes = await Directory(
        '${container.path}/xcshareddata/xcschemes',
      ).create(recursive: true);
      final ref =
          '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="000000000000000000000005" BuildableName="$name.app" BlueprintName="$name" ReferencedContainer="container:$name.xcodeproj"/>';
      await File('${schemes.path}/$name.xcscheme').writeAsString(
        '''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2600" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">$ref</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug"/><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB"><BuildableProductRunnable runnableDebuggingMode="0">$ref</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release"/><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''',
      );
      if (swiftUI) {
        await File('${sources.path}/${name}App.swift').writeAsString(
          'import SwiftUI\n\n@main\nstruct ${name}App: App {\n    var body: some Scene {\n        WindowGroup { ContentView() }\n    }\n}\n',
        );
        await File('${sources.path}/ContentView.swift')
            .writeAsString('''import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack {
            Image(systemName: "globe")
                .foregroundStyle(.tint)
            Text("Hello, world!")
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
''');
      } else {
        await File('${sources.path}/AppDelegate.swift').writeAsString(
          'import UIKit\n\n@main\nclass AppDelegate: UIResponder, UIApplicationDelegate {\n    var window: UIWindow?\n}\n',
        );
        await File('${sources.path}/Main.storyboard').writeAsString(
          await rootBundle.loadString('assets/templates/Main.storyboard'),
        );
      }
    }
    await project.rename(destination.path);
    return destination.path;
  } finally {
    await staging.delete(recursive: true);
  }
}
