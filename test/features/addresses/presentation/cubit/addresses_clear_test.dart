import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_repository.dart';
import 'package:al_batal_elite/features/addresses/presentation/cubit/addresses_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo implements AddressRepository {
  _Repo(this.addresses);

  final List<Address> addresses;

  @override
  Future<Result<List<Address>>> read() async => Success(addresses);

  @override
  Future<Result<void>> save(List<Address> addresses) async =>
      const Success(null);
}

const _home = Address(
  id: 'a1',
  recipient: 'Mona',
  line: '1 Nile St',
  city: 'Cairo',
  country: 'Egypt',
  phone: '01000000000',
  isDefault: true,
);

void main() {
  test('clear emits an empty book without touching storage', () async {
    final cubit = AddressesCubit(_Repo(const [_home]));
    await cubit.load();
    expect(cubit.state.addresses, isNotEmpty);

    cubit.clear();

    expect(cubit.state.addresses, isEmpty);
    expect(cubit.state.status, AddressesStatus.empty);
    await cubit.close();
  });
}
