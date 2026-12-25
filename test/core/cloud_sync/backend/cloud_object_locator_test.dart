import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_object_locator.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

void main() {
  test('a complete listing answers for every object', () async {
    final located = await locateCloudObjects<int>(
      expectedIds: const ['present', 'absent'],
      maxConcurrentItems: 4,
      readListing: (_) async =>
          const CloudObjectListing({'present': 1}, isComplete: true),
      lookUp: (id) => fail('$id was already answered by the listing.'),
    );

    expect(located, {'present': 1});
  });

  test('objects missing from a partial listing are looked up', () async {
    final lookedUp = <String>[];
    final progress = <(int, int)>[];

    final located = await locateCloudObjects<int>(
      expectedIds: const ['listed', 'later', 'absent'],
      maxConcurrentItems: 1,
      readListing: (_) async =>
          const CloudObjectListing({'listed': 1}, isComplete: false),
      lookUp: (id) async {
        lookedUp.add(id);
        return id == 'later' ? 2 : null;
      },
      onProgress: (value) =>
          progress.add((value.objectsCompleted, value.objectsTotal)),
    );

    expect(located, {'listed': 1, 'later': 2});
    expect(lookedUp, ['later', 'absent']);
    expect(progress, [(2, 3), (3, 3)]);
  });

  test('the listing may be larger the more objects are needed', () async {
    Future<int> budgetFor(int objects) async {
      late int budget;
      await locateCloudObjects<int>(
        expectedIds: [for (var index = 0; index < objects; index++) '$index'],
        maxConcurrentItems: 4,
        readListing: (maxFiles) async {
          budget = maxFiles;
          return const CloudObjectListing({}, isComplete: true);
        },
        lookUp: (_) async => null,
      );
      return budget;
    }

    expect(await budgetFor(1), 10000);
    expect(await budgetFor(2000), 80000);
  });

  group('a listing that fails', () {
    Future<Map<String, int>> locateAfter(CloudBackendException error) =>
        locateCloudObjects<int>(
          expectedIds: const ['present', 'absent'],
          maxConcurrentItems: 4,
          readListing: (_) async => throw error,
          lookUp: (id) async => id == 'present' ? 1 : null,
        );

    const invalid = CloudBackendErrorKind.invalidResponse;
    for (final (reason, error) in const [
      ('is too large', CloudUnreadableResponseException(invalid, '')),
      (
        'loses the connection',
        CloudBackendException(CloudBackendErrorKind.network, ''),
      ),
      ('times out', CloudBackendException(invalid, '', statusCode: 504)),
      ('exceeds a proxy', CloudBackendException(invalid, '', statusCode: 524)),
      (
        'is not implemented',
        CloudBackendException(invalid, '', statusCode: 501),
      ),
    ]) {
      test('because it $reason gives way to lookups', () async {
        expect(await locateAfter(error), {'present': 1});
      });
    }

    for (final (reason, error) in const [
      (
        'credentials',
        CloudBackendException(
          CloudBackendErrorKind.authentication,
          '',
          statusCode: 401,
        ),
      ),
      (
        'rate limits',
        CloudBackendException(
          CloudBackendErrorKind.rateLimited,
          '',
          statusCode: 429,
        ),
      ),
      (
        'credentials that expire between two pages',
        CloudUnreadableResponseException(
          CloudBackendErrorKind.authentication,
          '',
          statusCode: 401,
        ),
      ),
      (
        'a rate limit between two pages',
        CloudUnreadableResponseException(
          CloudBackendErrorKind.rateLimited,
          '',
          statusCode: 429,
        ),
      ),
      ('inconsistent entries', CloudBackendException(invalid, '')),
    ]) {
      test('because of $reason ends the operation', () async {
        await expectLater(locateAfter(error), throwsA(same(error)));
      });
    }
  });

  test('cancelling stops the lookups', () async {
    final token = OperationToken();
    var lookups = 0;

    final locating = locateCloudObjects<int>(
      expectedIds: [for (var index = 0; index < 100; index++) '$index'],
      maxConcurrentItems: 1,
      token: token,
      readListing: (_) async => const CloudObjectListing({}, isComplete: false),
      lookUp: (_) async {
        if (++lookups == 3) token.cancel();
        return null;
      },
    );

    await expectLater(locating, throwsA(isA<OperationCancelledException>()));
    expect(lookups, 3);
  });
}
