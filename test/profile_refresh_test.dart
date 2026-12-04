import 'package:baraka_funds/models/user.dart';
import 'package:baraka_funds/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _stored({String? phone, String? birth, String? address}) =>
    User.fromJson({
      'id': 'u1',
      'user_id': 'u1',
      'first_name': 'Dewa',
      'last_name': 'N',
      'email': 'a@x.id',
      if (phone != null) 'phone': phone,
      if (birth != null) 'birth_date': birth,
      if (address != null) 'address': address,
    }).toJson();

void main() {
  test('login gave no phone: /profile fills phone, birth date and address', () {
    final next = refreshedProfile(
      _stored(),
      {'phone': '081218042838', 'birth_date': '1981-06-05', 'address': 'Jl Batuhulung 18 A'},
      '',
    )!;
    final u = User.fromJson(next);
    expect(u.phone, '081218042838');
    expect(u.birthDate, '1981-06-05');
    expect(u.address, 'Jl Batuhulung 18 A');
    expect(u.name, 'Dewa N'); // the rest is untouched
    expect(u.userId, 'u1');
  });

  test('nothing new: null, so nothing is saved', () {
    final cur = _stored(phone: '0812', birth: '1981-06-05', address: 'Jl');
    expect(
        refreshedProfile(cur, {'phone': '0812', 'birth_date': '1981-06-05', 'address': 'Jl'}, ''),
        isNull);
  });

  test('a key the answer lacks is left alone; one it sends empty clears ours', () {
    final cur = _stored(phone: '0812', address: 'Jl');
    final keep = refreshedProfile(cur, {'birth_date': '1990-01-02'}, '')!;
    expect(User.fromJson(keep).phone, '0812');
    expect(User.fromJson(keep).address, 'Jl');
    final cleared = refreshedProfile(cur, {'phone': '', 'address': ''}, '')!;
    expect(User.fromJson(cleared).phone, isNull.or(isEmpty));
    expect(User.fromJson(cleared).address, anyOf(isNull, isEmpty));
  });

  test('address survives the stored round trip', () {
    final u = User.fromJson(_stored(address: 'Jl Batuhulung 18 A'));
    expect(User.fromJson(u.toJson()).address, 'Jl Batuhulung 18 A');
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
