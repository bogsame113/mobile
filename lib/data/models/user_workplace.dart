class UserWorkplace {
  String? id;
  String? position;
  String? companyName;
  String? companyLogo;
  String? location;
  String? description;
  String? timeFrom;
  String? timeTo;
  bool? isEnded;
  bool? isDeleted;
  String? createdAt;
  String? updatedAt;

  UserWorkplace({
    this.id,
    this.position,
    this.companyName,
    this.companyLogo,
    this.location,
    this.description,
    this.timeFrom,
    this.timeTo,
    this.isEnded,
    this.isDeleted,
    this.createdAt,
    this.updatedAt,
  });

  factory UserWorkplace.fromJson(Map<String, dynamic> json) => UserWorkplace(
    id: json['id'] ?? json['Id'],
    position: json['position'] ?? json['Position'],
    companyName: json['companyName'] ?? json['CompanyName'],
    companyLogo: json['companyLogo'] ?? json['CompanyLogo'] ?? '',
    location: json['location'] ?? json['Location'],
    description: json['description'] ?? json['Description'] ?? '',
    timeFrom: json['timeFrom'] ?? json['TimeFrom'],
    timeTo: json['timeTo'] ?? json['TimeTo'],
    isEnded: json['isEnded'] ?? json['IsEnded'],
    isDeleted: json['isDeleted'] ?? json['IsDeleted'] ?? false,
    createdAt: json['createdAt'] ?? json['CreatedAt'],
    updatedAt: json['updatedAt'] ?? json['UpdatedAt'] ?? '',
  );

  Map<String, dynamic> toJson() {
    final data = <String, dynamic>{
      'Position': position,
      'CompanyName': companyName,
      'CompanyLogo': companyLogo,
      'Location': location,
      'Description': description,
      'TimeFrom': timeFrom,
      'TimeTo': timeTo,
      'IsEnded': isEnded,
      'IsDeleted': isDeleted ?? false,
    };
    if (id != null) data['Id'] = id;
    if (createdAt != null) data['CreatedAt'] = createdAt;
    if (updatedAt != null) data['UpdatedAt'] = updatedAt;
    return data;
  }
}
