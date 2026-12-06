import 'package:flutter_test/flutter_test.dart';
import 'package:urbangreen/utils/form_validators.dart';

void main() {
  group('FormValidators - Email Validation', () {
    test('Valid email addresses pass', () {
      final validEmails = [
        'user@example.com',
        'botanist.jane@urbangreen.my',
        'gardener+indoor@domain.co.uk',
        'plant_lover123@garden.net',
        'sarah.tan@malaysia.com.my',
      ];
      for (final email in validEmails) {
        expect(FormValidators.validateEmail(email), isNull, reason: 'Failed on $email');
      }
    });

    test('Empty or null email fails', () {
      expect(FormValidators.validateEmail(null), contains('enter your email'));
      expect(FormValidators.validateEmail(''), contains('enter your email'));
      expect(FormValidators.validateEmail('   '), contains('enter your email'));
    });

    test('Malformed emails fail', () {
      final invalidEmails = [
        'plainaddress',
        '@missinguser.com',
        'user@.com',
        'user@domain',
        'user name@domain.com',
        'user@domain..com',
        'user@',
        'user@@domain.com',
        'user@ domain.com',
      ];
      for (final email in invalidEmails) {
        expect(FormValidators.validateEmail(email), isNotNull, reason: 'Allowed invalid: $email');
      }
    });

    test('Email exceeding 128 characters fails', () {
      final longEmail = '${'a' * 120}@example.com';
      expect(FormValidators.validateEmail(longEmail), contains('exceed 128 characters'));
    });
  });

  group('FormValidators - Username Validation', () {
    test('Valid usernames pass', () {
      final validUsernames = [
        'botanist',
        'green_thumb_99',
        'PlantLover',
        'ficus_123',
        'abc',
      ];
      for (final u in validUsernames) {
        expect(FormValidators.validateUsername(u), isNull, reason: 'Failed on $u');
      }
    });

    test('Empty or null username fails', () {
      expect(FormValidators.validateUsername(null), contains('enter a username'));
      expect(FormValidators.validateUsername(''), contains('enter a username'));
      expect(FormValidators.validateUsername('   '), contains('enter a username'));
    });

    test('Too short username fails (< 3 chars)', () {
      expect(FormValidators.validateUsername('ab'), contains('at least 3 characters'));
      expect(FormValidators.validateUsername('a'), contains('at least 3 characters'));
    });

    test('Too long username fails (> 25 chars)', () {
      expect(FormValidators.validateUsername('a' * 26), contains('cannot exceed 25 characters'));
    });

    test('Disallowed special characters fail', () {
      expect(FormValidators.validateUsername('user@name'), contains('letters, numbers, and underscores'));
      expect(FormValidators.validateUsername('user-name'), contains('letters, numbers, and underscores'));
      expect(FormValidators.validateUsername('user!'), contains('letters, numbers, and underscores'));
      expect(FormValidators.validateUsername('user name'), contains('letters, numbers, and underscores'));
    });

    test('Username without any letter fails', () {
      expect(FormValidators.validateUsername('12345'), contains('must contain at least one letter'));
      expect(FormValidators.validateUsername('____'), contains('must contain at least one letter'));
      expect(FormValidators.validateUsername('123_456'), contains('must contain at least one letter'));
    });

    test('Username identical to current username fails when updating', () {
      expect(
        FormValidators.validateUsername('Botanist_Jane', currentUsername: 'botanist_jane'),
        contains('must be different from current username'),
      );
    });
  });

  group('FormValidators - Password Validation', () {
    test('Valid basic password passes', () {
      expect(FormValidators.validatePassword('secret123'), isNull);
      expect(FormValidators.validatePassword('mypassword'), isNull);
    });

    test('Empty or null password fails', () {
      expect(FormValidators.validatePassword(null), contains('enter your password'));
      expect(FormValidators.validatePassword(''), contains('enter your password'));
    });

    test('Too short password fails (< 6 chars)', () {
      expect(FormValidators.validatePassword('12345'), contains('at least 6 characters'));
    });

    test('New password requires both letters and numbers', () {
      expect(
        FormValidators.validatePassword('abcdef', isNewPassword: true),
        contains('at least one number'),
      );
      expect(
        FormValidators.validatePassword('123456', isNewPassword: true),
        contains('at least one letter'),
      );
      expect(
        FormValidators.validatePassword('Pass12', isNewPassword: true),
        isNull,
      );
    });

    test('Confirm password matching validation', () {
      expect(FormValidators.validateConfirmPassword('pass123', 'pass123'), isNull);
      expect(FormValidators.validateConfirmPassword('pass123', 'pass456'), contains('do not match'));
      expect(FormValidators.validateConfirmPassword('', 'pass123'), contains('confirm your password'));
      expect(FormValidators.validateConfirmPassword(null, 'pass123'), contains('confirm your password'));
    });

    test('New password cannot match current password on password change', () {
      expect(
        FormValidators.validateNewPassword('Password123', 'Password123'),
        contains('must be different from current password'),
      );
      expect(
        FormValidators.validateNewPassword('NewPassword123', 'OldPassword123'),
        isNull,
      );
    });
  });

  group('FormValidators - Login Identifier Validation', () {
    test('Valid email identifier passes', () {
      expect(FormValidators.validateLoginIdentifier('user@urbangreen.com'), isNull);
    });

    test('Valid username identifier passes', () {
      expect(FormValidators.validateLoginIdentifier('botanist_jane'), isNull);
    });

    test('Invalid email identifier fails', () {
      expect(FormValidators.validateLoginIdentifier('user@invalid'), isNotNull);
    });

    test('Invalid short username identifier fails', () {
      expect(FormValidators.validateLoginIdentifier('ab'), contains('at least 3 characters'));
    });

    test('Empty identifier fails', () {
      expect(FormValidators.validateLoginIdentifier(''), contains('enter your email or username'));
    });
  });

  group('FormValidators - Address and Phone Validation', () {
    test('Street address validation', () {
      expect(FormValidators.validateStreet('12 Jalan Botanika'), isNull);
      expect(FormValidators.validateStreet('No 1'), contains('at least 5 characters'));
      expect(FormValidators.validateStreet(''), contains('enter a street address'));
    });

    test('City and state validation', () {
      expect(FormValidators.validateCity('Petaling Jaya'), isNull);
      expect(FormValidators.validateCity('Kuala-Lumpur'), isNull);
      expect(FormValidators.validateCity('P'), contains('at least 2 characters'));
      expect(FormValidators.validateCity('City123'), contains('letters, spaces, and hyphens'));

      expect(FormValidators.validateState('Selangor'), isNull);
      expect(FormValidators.validateState(''), contains('enter state name'));
    });

    test('Postcode validation', () {
      expect(FormValidators.validatePostcode('50000'), isNull);
      expect(FormValidators.validatePostcode('47400'), isNull);
      expect(FormValidators.validatePostcode('00000'), contains('valid 5-digit postal code'));
      expect(FormValidators.validatePostcode('1234'), contains('valid 5-digit postal code'));
      expect(FormValidators.validatePostcode('5000A'), contains('valid 5-digit postal code'));
    });

    test('Malaysian phone number validation', () {
      expect(FormValidators.validatePhone('012-3456789'), isNull);
      expect(FormValidators.validatePhone('+60123456789'), isNull);
      expect(FormValidators.validatePhone('01112345678'), isNull);
      expect(FormValidators.validatePhone('123456'), contains('valid Malaysian mobile number'));
      expect(FormValidators.validatePhone('+12025550143'), contains('valid Malaysian mobile number'));
    });
  });
}
