import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/features/auth/password_rules.dart';

void main() {
  test('accepts a password with every required kind of character', () {
    for (final p in ['Abcdef1!', 'Strong#Pass9', 'x9\$Yzzzzzz', 'Pass word1!']) {
      expect(passwordProblem(p), isNull, reason: p);
    }
  });

  test('rejects a password that is short or misses a kind of character', () {
    expect(passwordProblem(''), isNotNull);
    expect(passwordProblem('Ab1!xyz'), contains('8 characters'));
    expect(passwordProblem('abcdefg1!'), contains('uppercase'));
    expect(passwordProblem('ABCDEFG1!'), contains('lowercase'));
    expect(passwordProblem('Abcdefgh!'), contains('number'));
    expect(passwordProblem('Abcdefgh1'), contains('special symbol'));
  });

  test('a space is not a special symbol', () {
    expect(passwordProblem('Abcdefg 1'), contains('special symbol'));
  });
}
