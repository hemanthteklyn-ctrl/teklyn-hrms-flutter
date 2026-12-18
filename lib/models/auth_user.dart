import 'package:clerk_auth/clerk_auth.dart' as clerk;

/// Lightweight authenticated user representation backed by Clerk [clerk.User].
class AuthUser {
  const AuthUser({
    required this.id,
    this.email,
    this.username,
    this.firstName,
    this.lastName,
    this.phoneNumber,
    this.imageUrl,
    this.employeeId,
    this.department,
    this.createdAt,
    this.lastSignInAt,
  });

  final String id;
  final String? email;
  final String? username;
  final String? firstName;
  final String? lastName;
  final String? phoneNumber;
  final String? imageUrl;
  final String? employeeId;
  final String? department;
  final DateTime? createdAt;
  final DateTime? lastSignInAt;

  String get displayName {
    final full = [
      if (firstName != null && firstName!.trim().isNotEmpty) firstName!.trim(),
      if (lastName != null && lastName!.trim().isNotEmpty) lastName!.trim(),
    ].join(' ');
    if (full.isNotEmpty) return full;
    if (username != null && username!.trim().isNotEmpty) {
      return username!.trim();
    }
    if (email != null && email!.trim().isNotEmpty) return email!.trim();
    return 'Authenticated User';
  }

  String get initials {
    final name = displayName.trim();
    if (name.isEmpty) return 'U';
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name[0].toUpperCase();
  }

  factory AuthUser.fromClerkUser(clerk.User user) {
    final rawEmployeeId = user.unsafeMetadata?['employee_id'];
    final employeeId = rawEmployeeId is String && rawEmployeeId.trim().isNotEmpty
        ? rawEmployeeId.trim()
        : null;

    final rawDepartment =
        user.publicMetadata?['department'] ?? user.unsafeMetadata?['department'];
    final department = rawDepartment is String && rawDepartment.trim().isNotEmpty
        ? rawDepartment.trim()
        : null;

    final rawImage = (user.hasImage == true ? user.imageUrl : null) ??
        user.profileImageUrl;

    return AuthUser(
      id: user.id,
      email: user.email,
      username: user.username,
      firstName: user.firstName,
      lastName: user.lastName,
      phoneNumber: user.phoneNumber,
      imageUrl: (rawImage != null && rawImage.trim().isNotEmpty)
          ? rawImage.trim()
          : null,
      employeeId: employeeId,
      department: department,
      createdAt: user.createdAt,
      lastSignInAt: user.lastSignInAt,
    );
  }
}
