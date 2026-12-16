class StaffMember {
  final String id;
  final String name;
  final String email;
  final String role;
  final bool isActive;
  final String? staffRoleId;
  final String? staffRoleName;

  StaffMember({required this.id, required this.name, required this.email, required this.role, required this.isActive, this.staffRoleId, this.staffRoleName});

  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
        id: json['id'],
        name: json['name'],
        email: json['email'],
        role: json['role'],
        isActive: json['isActive'] ?? true,
        staffRoleId: json['staffRoleId'],
        staffRoleName: json['staffRole']?['name'],
      );
}
