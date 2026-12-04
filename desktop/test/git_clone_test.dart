import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/git_clone.dart';

void main() {
  late Directory temporary;
  late Directory output;
  final git = Platform.isWindows ? 'git.exe' : 'git';
  var hasGit = false;

  setUpAll(() async {
    try {
      hasGit = (await Process.run(git, ['--version'])).exitCode == 0;
    } on ProcessException {
      // Only the local Git fixture tests need Git installed.
    }
  });

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('pome-git-clone-');
    output = await Directory('${temporary.path}/Chosen Folder').create();
  });

  tearDown(() async {
    await temporary.delete(recursive: true);
  });

  test('suggests folder names for HTTPS, SSH and local paths', () {
    expect(
      suggestCloneFolder('https://github.com/org/Demo%20App.git'),
      'Demo App',
    );
    expect(suggestCloneFolder('git@github.com:org/Starter.git'), 'Starter');
    expect(
      suggestCloneFolder('ssh://git@example.org:2222/a/MyApp.git/'),
      'MyApp',
    );
    expect(suggestCloneFolder(r'C:\Projects\Example.git\'), 'Example');
    expect(suggestCloneFolder(''), isEmpty);
  });

  test(
    'rejects credentials and traversal without creating a destination',
    () async {
      const token = 'sample-secret';
      for (final repo in [
        'https://token:$token@example.org/project.git',
        'https://example.org/project.git?access_token=$token',
        'ssh://git:$token@example.org/project.git',
      ]) {
        await expectLater(
          cloneGitRepository(
            repository: repo,
            parent: output.path,
            folder: 'App',
          ),
          throwsA(
            isA<GitCloneException>()
                .having(
                  (error) => error.message,
                  'message',
                  contains('Remove credentials'),
                )
                .having(
                  (error) => error.toString(),
                  'safe detail',
                  isNot(contains(token)),
                ),
          ),
        );
      }
      await expectLater(
        cloneGitRepository(
          repository: temporary.path,
          parent: output.path,
          folder: '../escape',
        ),
        throwsA(
          isA<GitCloneException>().having(
            (e) => e.message,
            'message',
            'Choose a valid folder name.',
          ),
        ),
      );
      expect(await output.list().isEmpty, isTrue);
    },
  );

  test('never replaces an existing file or directory', () async {
    final sentinel = File('${output.path}/App');
    await sentinel.writeAsString('keep this');
    await expectLater(
      cloneGitRepository(
        repository: temporary.path,
        parent: output.path,
        folder: 'App',
      ),
      throwsA(
        isA<GitCloneException>().having(
          (e) => e.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
    expect(await sentinel.readAsString(), 'keep this');
    final folder = await Directory('${output.path}/Existing Folder').create();
    await expectLater(
      cloneGitRepository(
        repository: temporary.path,
        parent: output.path,
        folder: 'Existing Folder',
      ),
      throwsA(
        isA<GitCloneException>().having(
          (e) => e.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
    expect(await folder.exists(), isTrue);
    expect(await output.list().length, 2);
  });

  Future<void> gitCommand(List<String> arguments) async {
    final result = await Process.run(git, arguments);
    if (result.exitCode != 0) {
      fail('Temporary fixture Git failed: ${result.stderr}');
    }
  }

  Future<Directory> fixture() async {
    final source = await Directory('${temporary.path}/Local Source').create();
    await gitCommand(['init', source.path]);
    await File('${source.path}/project.txt').writeAsString('hello project');
    await gitCommand(['-C', source.path, 'add', '--', 'project.txt']);
    await gitCommand([
      '-C',
      source.path,
      '-c',
      'user.name=PomeCode Test',
      '-c',
      'user.email=pomecode@example.invalid',
      '-c',
      'commit.gpgsign=false',
      '-c',
      'core.hooksPath=${temporary.path}/empty-hooks',
      'commit',
      '-m',
      'Local fixture',
    ]);
    return source;
  }

  test(
    'clones a local repository and publishes only its final folder',
    () async {
      if (!hasGit) return markTestSkipped('Git is unavailable on PATH.');
      final source = await fixture();
      final progress = <String>[];
      final path = await cloneGitRepository(
        repository: source.path,
        parent: output.path,
        folder: 'App Copy',
        onProgress: progress.add,
      );
      expect(
        path,
        await Directory('${output.path}/App Copy').resolveSymbolicLinks(),
      );
      expect(await File('$path/project.txt').readAsString(), 'hello project');
      expect(await Directory('$path/.git').exists(), isTrue);
      expect(await output.list().length, 1);
      expect(progress, ['Cloning repository…', 'Preparing cloned project…']);
    },
  );

  test('keeps a destination that appears while Git is cloning', () async {
    if (!hasGit) return markTestSkipped('Git is unavailable on PATH.');
    final source = await fixture();
    final destination = Directory('${output.path}/App');
    final sentinel = File('${destination.path}/existing.txt');
    await expectLater(
      cloneGitRepository(
        repository: source.path,
        parent: output.path,
        folder: 'App',
        onProgress: (status) {
          if (status == 'Preparing cloned project…') {
            destination.createSync();
            sentinel.writeAsStringSync('untouched');
          }
        },
      ),
      throwsA(
        isA<GitCloneException>().having(
          (e) => e.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
    expect(await sentinel.readAsString(), 'untouched');
    expect(await output.list().length, 1);
  });

  test('a failed clone leaves no partial project', () async {
    await expectLater(
      cloneGitRepository(
        repository: '${temporary.path}/missing repo',
        parent: output.path,
        folder: 'App',
      ),
      throwsA(isA<GitCloneException>()),
    );
    expect(await output.list().isEmpty, isTrue);
  });

  test('canceling leaves no files at the destination', () async {
    final operation = startGitClone(
      repository: temporary.path,
      parent: output.path,
      folder: 'App',
    );
    operation.cancel();
    await expectLater(
      operation.result,
      throwsA(
        isA<GitCloneException>().having(
          (error) => error.cancelled,
          'cancelled',
          isTrue,
        ),
      ),
    );
    expect(await output.list().isEmpty, isTrue);
  });
}
