/// Result from PostgreSQL `check_employee_registration_availability` RPC.
class RegistrationAvailability {
  const RegistrationAvailability({
    required this.employeeIdAvailable,
    required this.emailAvailable,
    required this.mobileAvailable,
    this.alreadyRegistered = false,
  });

  final bool employeeIdAvailable;
  final bool emailAvailable;
  final bool mobileAvailable;
  final bool alreadyRegistered;

  bool get allAvailable =>
      !alreadyRegistered &&
      employeeIdAvailable &&
      emailAvailable &&
      mobileAvailable;

  factory RegistrationAvailability.fromJson(Map<String, dynamic> json) {
    return RegistrationAvailability(
      employeeIdAvailable: json['employee_id_available'] as bool? ?? true,
      emailAvailable: json['email_available'] as bool? ?? true,
      mobileAvailable: json['mobile_available'] as bool? ?? true,
      alreadyRegistered: json['already_registered'] as bool? ?? false,
    );
  }
}
