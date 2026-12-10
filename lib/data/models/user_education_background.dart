class UserEducationBackground {
  String? id;
  String degree;
  String schoolName;
  String? schoolLogo;
  String? location;
  String? description;
  String timeFrom;
  String timeTo;
  bool isGraduated;
  bool? isDeleted;
  String? createdAt;
  String? updatedAt;

  UserEducationBackground({
    this.id,
    required this.degree,
    required this.schoolName,
    this.schoolLogo,
    this.location,
    this.description,
    required this.timeFrom,
    required this.timeTo,
    required this.isGraduated,
    this.isDeleted,
    this.createdAt,
    this.updatedAt,
  });

  factory UserEducationBackground.fromJson(Map<String, dynamic> json) =>
      UserEducationBackground(
        id: json['id'] ?? json['Id'],
        degree: json['degree'] ?? json['Degree'] ?? '',
        schoolName: json['schoolName'] ?? json['SchoolName'] ?? '',
        schoolLogo: json['schoolLogo'] ?? json['SchoolLogo'] ?? '',
        location: json['location'] ?? json['Location'],
        description: json['description'] ?? json['Description'] ?? '',
        timeFrom: json['timeFrom'] ?? json['TimeFrom'] ?? '',
        timeTo: json['timeTo'] ?? json['TimeTo'] ?? '',
        isGraduated: json['isGraduated'] ?? json['IsGraduated'] ?? false,
        isDeleted: json['isDeleted'] ?? json['IsDeleted'] ?? false,
        createdAt: json['createdAt'] ?? json['CreatedAt'],
        updatedAt: json['updatedAt'] ?? json['UpdatedAt'] ?? '',
      );

  Map<String, dynamic> toJson() {
    final data = <String, dynamic>{
      'degree': degree,
      'schoolName': schoolName,
      'schoolLogo': schoolLogo,
      'location': location,
      'description': description,
      'timeFrom': timeFrom,
      'timeTo': timeTo,
      'isGraduated': isGraduated,
      'isDeleted': isDeleted ?? false,
    };

    if (id != null) data['id'] = id;
    if (createdAt != null) data['createdAt'] = createdAt;
    if (updatedAt != null) data['updatedAt'] = updatedAt;

    return data;
  }
}
