import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/services/account_manager_provider.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late _MemorySecureStorage storage;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('account_identity_test_');
    Hive.init(p.join(tempDir.path, 'hive'));
    storage = _MemorySecureStorage();
  });

  tearDown(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer(
      overrides: [secureStorageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('同一第三方站点使用不同 Token 时并存为两个账号', () async {
    final container = createContainer();
    final notifier = container.read(accountManagerNotifierProvider.notifier);
    await notifier.whenLoaded;

    final endpoint = NaiApiEndpointConfig.fromInput(
      mainBaseUrl: 'https://relay.example.com/api',
    );

    final first = await notifier.addAccount(
      identifier: endpoint.mainBaseUrl,
      token: 'relay-token-a',
      nickname: '账号 A',
      setAsDefault: true,
      apiEndpoint: endpoint,
    );
    final second = await notifier.addAccount(
      identifier: endpoint.mainBaseUrl,
      token: 'relay-token-b',
      nickname: '账号 B',
      setAsDefault: true,
      apiEndpoint: endpoint,
    );

    expect(second.id, isNot(first.id));

    final state = container.read(accountManagerNotifierProvider);
    expect(state.accounts, hasLength(2));
    expect(state.accounts.map((a) => a.nickname), ['账号 A', '账号 B']);
    expect(
      state.accounts.map((a) => a.email),
      everyElement(endpoint.mainBaseUrl),
    );
    expect(
      state.accountApiEndpoints.keys,
      unorderedEquals([first.id, second.id]),
    );

    // 两份凭据各自独立保存，后添加的账号没有覆盖前一个。
    expect(await storage.getAccountToken(first.id), 'relay-token-a');
    expect(await storage.getAccountToken(second.id), 'relay-token-b');

    // 只有一个默认账号，且是最新添加的那个。
    expect(state.accounts.where((a) => a.isDefault).map((a) => a.id), [
      second.id,
    ]);
  });

  test('同一第三方站点重复添加同一 Token 时复用原账号而不新增', () async {
    final container = createContainer();
    final notifier = container.read(accountManagerNotifierProvider.notifier);
    await notifier.whenLoaded;

    final endpoint = NaiApiEndpointConfig.fromInput(
      mainBaseUrl: 'https://relay.example.com',
    );

    final first = await notifier.addAccount(
      identifier: endpoint.mainBaseUrl,
      token: 'relay-token',
      nickname: '旧昵称',
      apiEndpoint: endpoint,
    );
    final again = await notifier.addAccount(
      identifier: endpoint.mainBaseUrl,
      token: 'relay-token',
      nickname: '新昵称',
      apiEndpoint: endpoint,
    );

    expect(again.id, first.id);

    final state = container.read(accountManagerNotifierProvider);
    expect(state.accounts, hasLength(1));
    expect(state.accounts.single.nickname, '新昵称');
    expect(await storage.getAccountToken(first.id), 'relay-token');
  });

  test('官方账号沿用标识符判定，重新登录仍更新原账号的凭据', () async {
    final container = createContainer();
    final notifier = container.read(accountManagerNotifierProvider.notifier);
    await notifier.whenLoaded;

    final first = await notifier.addAccount(
      identifier: 'user@example.com',
      token: 'pst-old',
      nickname: 'Official',
    );
    final refreshed = await notifier.addAccount(
      identifier: 'user@example.com',
      token: 'pst-new',
      nickname: 'Official',
    );

    expect(refreshed.id, first.id);
    expect(
      container.read(accountManagerNotifierProvider).accounts,
      hasLength(1),
    );
    expect(await storage.getAccountToken(first.id), 'pst-new');
  });
}

class _MemorySecureStorage extends SecureStorageService {
  final _tokens = <String, String>{};
  final _accessKeys = <String, String>{};

  @override
  Future<void> saveAccountToken(String accountId, String token) async {
    _tokens[accountId] = token;
  }

  @override
  Future<String?> getAccountToken(String accountId) async => _tokens[accountId];

  @override
  Future<void> deleteAccountToken(String accountId) async {
    _tokens.remove(accountId);
  }

  @override
  Future<void> saveAccountAccessKey(String accountId, String accessKey) async {
    _accessKeys[accountId] = accessKey;
  }

  @override
  Future<String?> getAccountAccessKey(String accountId) async =>
      _accessKeys[accountId];

  @override
  Future<void> deleteAccountAccessKey(String accountId) async {
    _accessKeys.remove(accountId);
  }
}
