import 'map_helpers.dart';

class UserProfile {
  final String name;
  final String email;
  final String phone;

  const UserProfile({
    required this.name,
    required this.email,
    required this.phone,
  });

  Map<String, dynamic> toMap() => {
    'name': name,
    'email': email,
    'phone': phone,
  };

  Map<String, dynamic> toJson() => toMap();

  factory UserProfile.fromMap(Map<String, dynamic> map, {String? id}) =>
      UserProfile(
        name: mapString(map['name']),
        email: mapString(map['email']),
        phone: mapString(map['phone']),
      );

  factory UserProfile.fromJson(Map<String, dynamic> json) =>
      UserProfile.fromMap(json);
}
