/// Supported employee gender options aligned with PostgreSQL `gender_type`.
enum Gender {
  male('male', 'Male'),
  female('female', 'Female'),
  other('other', 'Other'),
  preferNotToSay('prefer_not_to_say', 'Prefer not to say');

  const Gender(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static Gender fromDbValue(String? value) {
    for (final g in Gender.values) {
      if (g.dbValue == value) return g;
    }
    return Gender.preferNotToSay;
  }
}
