/// Comprehensive Form & Input Validators for User Authentication, Account & Profile Fields
class FormValidators {
  /// Standard RFC 5322 compliant email regex matching UrbanGreen test criteria
  static final RegExp _emailRegex = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z]{1,})+$",
  );

  /// Alphanumeric with underscores for usernames
  static final RegExp _usernameRegex = RegExp(r'^[a-zA-Z0-9_]+$');

  /// At least one letter
  static final RegExp _hasLetterRegex = RegExp(r'[a-zA-Z]');

  /// At least one digit
  static final RegExp _hasDigitRegex = RegExp(r'[0-9]');

  /// Strict 5-digit Malaysian Postcode regex (excluding all zeros)
  static final RegExp _postcodeRegex = RegExp(r'^(?!00000)[0-9]{5}$');

  /// Malaysian Mobile Phone Number regex
  static final RegExp _phoneRegex = RegExp(r'^(\+?6?01)[0-46-9]-*[0-9]{7,8}$');

  /// Allowed city/state character set (letters, spaces, hyphens, and apostrophes)
  static final RegExp _alphaTextRegex = RegExp(r"^[a-zA-Z\s\-']+$");

  /// Validates an email address
  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your email address';
    }
    final trimmed = value.trim();
    if (trimmed.length > 128) {
      return 'Email address cannot exceed 128 characters';
    }
    if (trimmed.contains(' ')) {
      return 'Email address cannot contain spaces';
    }
    if (trimmed.contains('..')) {
      return 'Email address cannot contain consecutive dots';
    }
    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Please enter a valid email address (e.g. name@domain.com)';
    }
    return null;
  }

  /// Validates a username with optional current username check for change screen
  static String? validateUsername(String? value, {String? currentUsername}) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a username';
    }
    final trimmed = value.trim();
    if (trimmed.length < 3) {
      return 'Username must be at least 3 characters long';
    }
    if (trimmed.length > 25) {
      return 'Username cannot exceed 25 characters';
    }
    if (!_usernameRegex.hasMatch(trimmed)) {
      return 'Username can only contain letters, numbers, and underscores';
    }
    if (!_hasLetterRegex.hasMatch(trimmed)) {
      return 'Username must contain at least one letter';
    }
    if (currentUsername != null &&
        trimmed.toLowerCase() == currentUsername.trim().toLowerCase()) {
      return 'New username must be different from current username';
    }
    return null;
  }

  /// Validates user password for login, registration, or password change
  static String? validatePassword(String? value, {bool isNewPassword = false}) {
    if (value == null || value.isEmpty) {
      return 'Please enter your password';
    }
    if (value.length < 6) {
      return 'Password must be at least 6 characters long';
    }
    if (value.length > 128) {
      return 'Password cannot exceed 128 characters';
    }
    if (isNewPassword) {
      if (!_hasLetterRegex.hasMatch(value)) {
        return 'Password must include at least one letter (a-z, A-Z)';
      }
      if (!_hasDigitRegex.hasMatch(value)) {
        return 'Password must include at least one number (0-9)';
      }
    }
    return null;
  }

  /// Validates password confirmation
  static String? validateConfirmPassword(String? value, String? originalPassword) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }
    if (value != originalPassword) {
      return 'Passwords do not match';
    }
    return null;
  }

  /// Validates login identifier which can be either an email or a username
  static String? validateLoginIdentifier(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your email or username';
    }
    final trimmed = value.trim();
    if (trimmed.contains('@')) {
      return validateEmail(trimmed);
    }
    if (trimmed.length < 3) {
      return 'Username must be at least 3 characters long';
    }
    if (trimmed.length > 25) {
      return 'Username cannot exceed 25 characters';
    }
    return null;
  }

  /// Validates a new password against the current password in change password screen
  static String? validateNewPassword(String? newPassword, String? currentPassword) {
    final basicCheck = validatePassword(newPassword, isNewPassword: true);
    if (basicCheck != null) return basicCheck;

    if (currentPassword != null &&
        newPassword != null &&
        newPassword.trim() == currentPassword.trim()) {
      return 'New password must be different from current password';
    }
    return null;
  }

  /// Validates street address
  static String? validateStreet(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a street address';
    }
    final trimmed = value.trim();
    if (trimmed.length < 5) {
      return 'Street address must be at least 5 characters';
    }
    if (trimmed.length > 150) {
      return 'Street address cannot exceed 150 characters';
    }
    return null;
  }

  /// Validates city name
  static String? validateCity(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter city name';
    }
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      return 'City must be at least 2 characters';
    }
    if (trimmed.length > 50) {
      return 'City cannot exceed 50 characters';
    }
    if (!_alphaTextRegex.hasMatch(trimmed)) {
      return 'City can only contain letters, spaces, and hyphens';
    }
    return null;
  }

  /// Validates state name
  static String? validateState(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter state name';
    }
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      return 'State must be at least 2 characters';
    }
    if (trimmed.length > 50) {
      return 'State cannot exceed 50 characters';
    }
    if (!_alphaTextRegex.hasMatch(trimmed)) {
      return 'State can only contain letters, spaces, and hyphens';
    }
    return null;
  }

  /// Validates postcode
  static String? validatePostcode(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a postal code';
    }
    final trimmed = value.trim();
    if (!_postcodeRegex.hasMatch(trimmed)) {
      return 'Please enter a valid 5-digit postal code (e.g. 50000)';
    }
    return null;
  }

  /// Validates phone number
  static String? validatePhone(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a phone number';
    }
    final trimmed = value.trim();
    if (!_phoneRegex.hasMatch(trimmed)) {
      return 'Please enter a valid Malaysian mobile number (e.g. 012-3456789)';
    }
    return null;
  }
}
