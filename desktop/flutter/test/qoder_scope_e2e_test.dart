import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/bridge.dart';
import '../lib/main.dart';

class _LiveHttps extends HttpOverrides {}

void main() {
  final fixtureFile = Platform.environment['CLOVERTAP_QODER_SCOPE_FIXTURE'];
  testWidgets(
    'Flutter scope clicks narrow paired HTTPS from nine Qoder sessions to archived history only',
    (tester) async {
      final fixture = jsonDecode(File(fixtureFile!).readAsStringSync()) as Json;
      final state = Directory(fixture['state'] as String);
      expect(
        state.path,
        matches(RegExp(r'[/\\]clover-qoder-scope-[^/\\]+[/\\]state$')),
      );
      expect(state.parent.path, File(fixtureFile).parent.path);
      final bridge = DesktopBridge(
        programDirectory: Directory(fixture['programDir'] as String),
      );
      final selected = fixture['selectedId'] as String;
      final other = fixture['otherId'] as String;
      final token = fixture['token'] as String;
      final pem = fixture['cert'] as String;
      String normalizedPem(String input) => input.replaceAll(RegExp(r'\s'), '');
      HttpClient? client;
      addTearDown(() async {
        client?.close(force: true);
        await tester.runAsync(bridge.close);
      });
      final initial = await tester.runAsync(() async {
        await bridge.open([
          '--state-dir',
          state.path,
          '--codex-home',
          fixture['codex'] as String,
          '--port',
          fixture['port'].toString(),
        ]);
        client = HttpOverrides.runWithHttpOverrides(() {
          final context = SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificatesBytes(utf8.encode(pem));
          return HttpClient(context: context)
            ..connectionTimeout = const Duration(seconds: 2)
            ..badCertificateCallback = (certificate, _, _) =>
                normalizedPem(certificate.pem) == normalizedPem(pem);
        }, _LiveHttps());
        return await bridge.call('init') as Json;
      });
      expect(initial?['valid'], true);
      final configured = rows(initial!['tools']);
      final original = configured.singleWhere((tool) => tool['id'] == 'qoder');
      expect(original['projectIds'], isNull);

      Future<(int, Json)> get(Uri origin, String route) async {
        final request = await client!.getUrl(origin.resolve(route));
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        final response = await request.close().timeout(
          const Duration(seconds: 2),
        );
        final body = await response.transform(utf8.decoder).join();
        return (response.statusCode, jsonDecode(body) as Json);
      }

      Future<Uri> waitForSessions(int count) async {
        Object? last;
        for (var attempt = 0; attempt < 40; attempt++) {
          final info = await bridge.call('info') as Json;
          final addresses = (info['lanUrls'] as List).whereType<String>();
          if (addresses.isNotEmpty) {
            final origin = Uri.parse(addresses.first);
            try {
              final (status, data) = await get(origin, '/v2/sessions');
              final items = rows(data['sessions']);
              if (status == 200 && items.length == count) return origin;
              last = (status, items.length);
            } on Exception catch (error) {
              last = error.runtimeType;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        throw StateError(
          'Did not get $count authorized sessions. Last response $last',
        );
      }

      await tester.runAsync(() => waitForSessions(9));
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Json? updated;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => updated = await showDialog<Json>(
                  context: context,
                  builder: (_) => ToolSetup(
                    bridge: bridge,
                    configured: configured,
                    original: original,
                    revision: initial['revision'] as String,
                  ),
                ),
                child: const Text('打开来源管理'),
              ),
            ),
          ),
        ),
      );

      Future<void> waitForWidget(bool Function() ready) async {
        for (var attempt = 0; attempt < 500; attempt++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        fail('Flutter view did not reach the expected state.');
      }

      await tester.tap(find.text('打开来源管理'));
      final scope = find.text('选择共享项目');
      await waitForWidget(() => scope.evaluate().isNotEmpty);
      await tester.tap(scope);
      final archived = find.text('qoder-project-0');
      await waitForWidget(() => archived.evaluate().isNotEmpty);
      await tester.ensureVisible(archived);
      await tester.tap(archived);
      await tester.pump();
      await tester.tap(find.text('保存'));
      await waitForWidget(() => updated != null);
      expect(rows(updated!['tools']).single['projectIds'], [selected]);
      await tester.runAsync(() async {
        final origin = await waitForSessions(1);
        final (_, data) = await get(origin, '/v2/sessions');
        expect(rows(data['sessions']).single['id'], 'qoder-0');
        expect(
          (await get(origin, '/v2/sessions/qoder/$selected/qoder-0')).$1,
          200,
        );
        for (final suffix in ['', '/activity', '/directory']) {
          expect(
            (await get(origin, '/v2/sessions/qoder/$other/qoder-1$suffix')).$1,
            404,
          );
        }
      });
    },
    skip: fixtureFile == null,
  );
}
