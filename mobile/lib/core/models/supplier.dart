class Supplier {
  final String id;
  final String name;
  final String? phone;
  final String? email;

  Supplier({required this.id, required this.name, this.phone, this.email});

  factory Supplier.fromJson(Map<String, dynamic> json) => Supplier(
        id: json['id'],
        name: json['name'],
        phone: json['phone'],
        email: json['email'],
      );
}
