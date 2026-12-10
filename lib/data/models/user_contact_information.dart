class UserContactInformation {
  String? id;
  String location;
  String cityState;
  String country;
  String contactNumber;
  String website;
  bool? isDeleted;
  String? createdAt;
  String? updatedAt;

  UserContactInformation({
    this.id,
    required this.location,
    required this.cityState,
    required this.country,
    required this.contactNumber,
    required this.website,
    this.isDeleted,
    this.createdAt,
    this.updatedAt,
  });

  factory UserContactInformation.fromJson(Map<String, dynamic> json) => UserContactInformation(
    id: json['id'],
    location: json['location'],
    cityState: json['cityState'],
    country: json['country'],
    contactNumber: json['contactNumber'],
    website: json['website'],
    isDeleted: json['isDeleted'] ?? false,
    createdAt: json['createdAt'],
    updatedAt: json['updatedAt'] ?? '',
  );

  Map<String, dynamic> toJson() => {
    'location': location,
    'cityState': cityState,
    'country': country,
    'contactNumber': contactNumber,
    'website': website,
    'isDeleted': isDeleted,
  };
}
