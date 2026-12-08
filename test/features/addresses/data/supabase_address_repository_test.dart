import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/addresses/data/supabase_address_repository.dart';
import 'package:al_batal_elite/features/addresses/data/supabase_address_sync_remote.dart';
import 'package:al_batal_elite/features/addresses/domain/entities/address.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_repository.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_sync_remote.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/auth_session_port.dart';
import 'package:flutter_test/flutter_test.dart';

Address _address(String id, {bool isDefault = false, String phone = '0100'}) =>
    Address(
      id: id,
      recipient: 'Customer $id',
      line: 'Street $id',
      city: 'Cairo',
      country: 'Egypt',
      phone: phone,
      isDefault: isDefault,
    );

class _FakeLocal implements ClearableAddressRepository {
  _FakeLocal([List<Address>? seed]) : book = [...?seed];

  List<Address> book;
  var failReads = false;
  var failWrites = false;
  var clearCalls = 0;

  @override
  Future<Result<List<Address>>> read() async => failReads
      ? const Failure(AppError('nope', code: kFailureLoad))
      : Success([...book]);

  @override
  Future<Result<void>> save(List<Address> addresses) async {
    if (failWrites) {
      return const Failure(AppError('nope', code: kFailureSave));
    }
    book = [...addresses];
    return const Success(null);
  }

  @override
  Future<Result<void>> clearAddresses() async {
    clearCalls++;
    book = [];
    return const Success(null);
  }
}

class _FakeRemote implements AddressSyncRemote {
  _FakeRemote([List<Address>? seed]) : server = [...?seed];

  List<Address> server;
  var fail = false;
  var pulls = 0;
  var pushes = 0;
  List<Address>? lastPushed;

  @override
  Future<List<Address>> pullAddresses() async {
    pulls++;
    if (fail) throw Exception('network down');
    return [...server];
  }

  @override
  Future<void> pushAddresses(List<Address> addresses) async {
    pushes++;
    lastPushed = [...addresses];
    if (fail) throw Exception('network down');
    server = [...addresses];
  }
}

class _FakeSession implements AuthSessionPort {
  _FakeSession(this.email);

  final String? email;

  @override
  String? currentUserEmail() => email;
}

/// Address cloud sync (migration 095): local-first decorator.
void main() {
  group('parseAddressRows', () {
    test('decodes rows and drops unusable ones', () {
      final rows = parseAddressRows([
        {
          'id': 'a1',
          'recipient': 'Customer',
          'line': 'Street',
          'city': 'Cairo',
          'country': 'Egypt',
          'phone': '0100',
          'is_default': true,
        },
        {'id': '', 'recipient': 'no id'},
        {'recipient': 'missing id'},
        'garbage',
      ]);
      expect(rows.length, 1);
      expect(rows.single.id, 'a1');
      expect(rows.single.isDefault, isTrue);
      expect(rows.single.phone, '0100');
    });

    test('missing fields degrade instead of throwing', () {
      final rows = parseAddressRows([
        {'id': 'a1'},
      ]);
      expect(rows.single.recipient, '');
      expect(rows.single.phone, '');
      expect(rows.single.isDefault, isFalse);
    });
  });

  group('guest (signed out)', () {
    test('read and save stay local with zero remote calls', () async {
      final local = _FakeLocal([_address('a1')]);
      final remote = _FakeRemote();
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession(null),
      );

      final read = await repo.read();
      final save = await repo.save([_address('a2')]);

      expect((read as Success<List<Address>>).value.single.id, 'a1');
      expect(save, isA<Success<void>>());
      expect(remote.pulls, 0);
      expect(remote.pushes, 0);
      expect(local.book.single.id, 'a2');
    });

    test('clearAddresses is local-only (sign-out must keep server rows)',
        () async {
      final local = _FakeLocal([_address('a1')]);
      final remote = _FakeRemote([_address('a1')]);
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      await repo.clearAddresses();

      expect(local.clearCalls, 1);
      expect(remote.pushes, 0);
      expect(remote.server.single.id, 'a1');
    });
  });

  group('signed in', () {
    test('empty server book is seeded from the local one', () async {
      final local = _FakeLocal([_address('a1')]);
      final remote = _FakeRemote();
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      await repo.read();

      expect(remote.pushes, 1);
      expect(remote.server.single.id, 'a1');
    });

    test('non-empty server book wins per id and is persisted', () async {
      final local = _FakeLocal([_address('a1'), _address('a2')]);
      final remote = _FakeRemote([
        _address('a1', isDefault: true, phone: '0111'),
        _address('a3'),
      ]);
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      final result = await repo.read();

      final book = (result as Success<List<Address>>).value;
      expect(book.map((a) => a.id).toSet(), {'a1', 'a2', 'a3'});
      expect(book.firstWhere((a) => a.id == 'a1').phone, '0111');
      expect(local.book.length, 3);
    });

    test('remote read failure falls back to the local book', () async {
      final local = _FakeLocal([_address('a1')]);
      final remote = _FakeRemote()..fail = true;
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      final result = await repo.read();

      expect((result as Success<List<Address>>).value.single.id, 'a1');
    });

    test('save pushes; remote failure returns sync-pending but keeps local',
        () async {
      final local = _FakeLocal();
      final remote = _FakeRemote();
      final repo = SupabaseAddressRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      expect(await repo.save([_address('a1')]), isA<Success<void>>());
      expect(remote.server.single.id, 'a1');

      remote.fail = true;
      final failed = await repo.save([_address('a2')]);

      expect(failed, isA<Failure<void>>());
      expect((failed as Failure<void>).error.code, kFailureSave);
      expect(local.book.single.id, 'a2');
    });
  });
}
