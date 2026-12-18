import 'gender.dart';

/// Employee profile domain model mapped to PostgreSQL `public.employee_profiles`.
class EmployeeModel {
  const EmployeeModel({
    required this.id,
    required this.authUserId,
    required this.employeeId,
    required this.fullName,
    required this.email,
    required this.mobileNumber,
    required this.gender,
    required this.address,
    required this.dateOfJoining,
    this.photoPath,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  static const String tableName = 'employee_profiles';

  final String id;
  final String authUserId;
  final String employeeId;
  final String fullName;
  final String email;
  final String mobileNumber;
  final Gender gender;
  final String address;
  final DateTime dateOfJoining;
  final String? photoPath;
  final bool emailVerified;
  final bool phoneVerified;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory EmployeeModel.fromJson(Map<String, dynamic> json) {
    return EmployeeModel(
      id: json['id'] as String,
      authUserId: json['auth_user_id'] as String,
      employeeId: json['employee_id'] as String,
      fullName: json['full_name'] as String,
      email: json['email'] as String,
      mobileNumber: json['mobile_number'] as String,
      gender: Gender.fromDbValue(json['gender'] as String?),
      address: json['address'] as String,
      dateOfJoining: DateTime.parse(json['date_of_joining'] as String),
      photoPath: json['photo_path'] as String?,
      emailVerified: json['email_verified'] as bool? ?? false,
      phoneVerified: json['phone_verified'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toInsertJson() {
    return {
      'auth_user_id': authUserId,
      'employee_id': employeeId.trim(),
      'full_name': fullName.trim(),
      'email': email.trim().toLowerCase(),
      'mobile_number': mobileNumber.trim(),
      'gender': gender.dbValue,
      'address': address.trim(),
      'date_of_joining': dateOfJoining.toIso8601String().split('T').first,
      'photo_path': photoPath,
      'email_verified': emailVerified,
      'phone_verified': phoneVerified,
    };
  }
}
