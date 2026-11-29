enum ReminderLead {
  morningOf('morning of'),
  eveningBefore('evening before'),
  both('both');

  const ReminderLead(this.label);
  final String label;

  bool get morning => this == morningOf || this == both;
  bool get evening => this == eveningBefore || this == both;

  static ReminderLead fromName(String? name) => ReminderLead.values.firstWhere(
    (e) => e.name == name,
    orElse: () => ReminderLead.morningOf,
  );
}
