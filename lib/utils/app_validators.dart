/// Password policy configuration derived from Clerk [clerk.PasswordSettings]
/// with secure client-side fallback defaults.
class ClerkPasswordPolicy {
  const ClerkPasswordPolicy({
    this.minLength = 8,
    this.maxLength = 0,
    this.requireUppercase = false,
    this.requireLowercase = false,
    this.requireNumbers = false,
    this.requireSpecialChar = false,
    this.allowedSpecialCharacters =
        r'!@#$%^&*(),.?":{}|<>_-+=/\[];`~'
        "'",
  });

  final int minLength;
  final int maxLength;
  final bool requireUppercase;
  final bool requireLowercase;
  final bool requireNumbers;
  final bool requireSpecialChar;
  final String allowedSpecialCharacters;
}

/// Input validators for login, registration, and password recovery forms.
abstract final class AppValidators {
  static String? requiredField(
    String? value, {
    String fieldName = 'This field',
  }) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required';
    }
    return null;
  }

  static String? fullName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Full Name is required';
    }
    if (value.trim().length < 2) {
      return 'Name must be at least 2 characters';
    }
    return null;
  }

  static String? personName(
    String? value, {
    required String label,
    bool required = true,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$label is required' : null;
    }
    if (trimmed.length < 2) {
      return '$label must be at least 2 characters';
    }
    return null;
  }

  static String? username(String? value, {bool required = true}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Username is required' : null;
    }
    if (trimmed.contains(' ')) {
      return 'Username cannot contain spaces';
    }
    if (trimmed.length < 3) {
      return 'Username must be at least 3 characters';
    }
    return null;
  }

  static String? address(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Address is required';
    }
    if (value.trim().length < 4) {
      return 'Enter a complete residential address (min 4 characters)';
    }
    return null;
  }

  static String? email(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email address is required';
    }
    final regex = RegExp(
      r'^[^\s@]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*\.[a-zA-Z]{2,}$',
    );
    if (!regex.hasMatch(value.trim())) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? emailOrUsername(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email address or username is required';
    }
    final trimmed = value.trim();
    if (trimmed.contains('@')) {
      return email(trimmed);
    }
    if (trimmed.contains(' ')) {
      return 'Username cannot contain spaces';
    }
    if (trimmed.length < 3) {
      return 'Enter a valid email or username (min 3 characters)';
    }
    return null;
  }

  static String? emailOrEmployeeId(String? value) => emailOrUsername(value);

  static String? password(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    if (value.length < 6) {
      return 'Password must be at least 6 characters';
    }
    return null;
  }

  static String? registrationPassword(
    String? value, {
    ClerkPasswordPolicy policy = const ClerkPasswordPolicy(),
  }) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    final effectiveMin = policy.minLength > 0 ? policy.minLength : 8;
    if (value.length < effectiveMin) {
      return 'Password must be at least $effectiveMin characters';
    }
    if (policy.maxLength > 0 && value.length > policy.maxLength) {
      return 'Password must be at most ${policy.maxLength} characters';
    }
    if (policy.requireUppercase && !RegExp(r'[A-Z]').hasMatch(value)) {
      return 'Include at least one uppercase letter';
    }
    if (policy.requireLowercase && !RegExp(r'[a-z]').hasMatch(value)) {
      return 'Include at least one lowercase letter';
    }
    if (policy.requireNumbers && !RegExp(r'\d').hasMatch(value)) {
      return 'Include at least one number';
    }
    if (policy.requireSpecialChar) {
      final allowed = policy.allowedSpecialCharacters.runes.toSet();
      final hasAllowedSpecial = value.runes.any(allowed.contains);
      if (!hasAllowedSpecial) {
        return 'Include at least one special character';
      }
    }
    return null;
  }

  /// Strict password policy for Forgot Password reset (8+ chars, upper, lower, digit, symbol).
  static String? strongPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'New password is required';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters';
    }
    if (!RegExp(r'[A-Z]').hasMatch(value)) {
      return 'Include at least one uppercase letter';
    }
    if (!RegExp(r'[a-z]').hasMatch(value)) {
      return 'Include at least one lowercase letter';
    }
    if (!RegExp(r'\d').hasMatch(value)) {
      return 'Include at least one number';
    }
    if (!RegExp(r'''[!@#\$%^&*(),.?":{}|<>_\-+=/\\\[\];'`~]''')
        .hasMatch(value)) {
      return 'Include at least one special character (e.g. @, #, !)';
    }
    return null;
  }

  static String? confirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }
    if (value != password) {
      return 'Passwords do not match';
    }
    return null;
  }

  static String? employeeId(String? value, {bool required = false}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Employee ID is required' : null;
    }
    if (trimmed.contains(' ')) {
      return 'Employee ID cannot contain spaces';
    }
    if (trimmed.length < 3) {
      return 'Employee ID must be at least 3 characters';
    }
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{2,31}$').hasMatch(trimmed)) {
      return 'Use letters, numbers, hyphens, or underscores (3-32 chars)';
    }
    return null;
  }

  static String? otpSixDigits(String? value) {
    if (value == null || value.trim().isEmpty) {
      return '6-digit OTP is required';
    }
    if (!RegExp(r'^\d{6}$').hasMatch(value.trim())) {
      return 'Enter a valid 6-digit OTP';
    }
    return null;
  }
}
