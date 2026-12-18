import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'attendance.dart';

enum CustomerCategory {
  retail('retail', 'Retail'),
  wholesale('wholesale', 'Wholesale'),
  industrial('industrial', 'Industrial'),
  distributor('distributor', 'Distributor');

  const CustomerCategory(this.code, this.label);
  final String code;
  final String label;
}

enum VisitPurpose {
  orderFollowUp('order_follow_up', 'Order follow-up'),
  newOrder('new_order', 'New order'),
  collection('collection', 'Payment collection'),
  relationship('relationship', 'Relationship visit'),
  other('other', 'Other');

  const VisitPurpose(this.code, this.label);
  final String code;
  final String label;
}

enum VisitOutcome {
  orderPlaced('order_placed', 'Order placed'),
  followUp('follow_up', 'Follow up'),
  notInterested('not_interested', 'Not interested'),
  paymentCollected('payment_collected', 'Payment collected');

  const VisitOutcome(this.code, this.label);
  final String code;
  final String label;
}

class FieldCustomer {
  FieldCustomer.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      name = row['name'] as String,
      contact = row['contact_name'] as String?,
      phone = row['phone'] as String,
      email = row['email'] as String?,
      category = CustomerCategory.values.firstWhere(
        (value) => value.code == row['category'],
      ),
      address = row['address'] as String,
      location = _point(row),
      notes = row['notes'] as String?,
      active = row['is_active'] as bool,
      due = row['due'] == true,
      lastVisited = _time(row['last_visited_at']),
      distance = (row['distance_m'] as num?)?.toDouble(),
      visits = _items(row['visits'], FieldVisit.fromJson);

  final String id;
  final String name;
  final String? contact;
  final String phone;
  final String? email;
  final CustomerCategory category;
  final String address;
  final LatLng location;
  final String? notes;
  final bool active;
  final bool due;
  final DateTime? lastVisited;
  final double? distance;
  final List<FieldVisit> visits;
}

class CustomerCriteria {
  const CustomerCriteria({
    this.category,
    this.status,
    this.sort = 'name',
    this.maxDistance,
  });

  final CustomerCategory? category;
  final String? status;
  final String sort;
  final double? maxDistance;
  bool get needsLocation => sort == 'nearest' || maxDistance != null;
}

class CustomerResults {
  CustomerResults.fromJson(Map<String, dynamic> row)
    : items = _items(row['items'], FieldCustomer.fromJson),
      hasMore = row['has_more'] as bool;
  final List<FieldCustomer> items;
  final bool hasMore;
}

class VisitProximity {
  VisitProximity.fromJson(Map<String, dynamic> row)
    : distance = (row['distance_m'] as num).toDouble(),
      accuracy = (row['accuracy_m'] as num).toDouble(),
      radius = (row['radius_m'] as num).toInt();
  final double distance;
  final double accuracy;
  final int radius;
  bool get isFar => distance > radius;
}

class FieldVisit {
  FieldVisit.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      customerId = row['customer_id'] as String,
      customerName = row['customer_name'] as String,
      address = row['customer_address'] as String,
      phone = row['customer_phone'] as String,
      customerLocation = LatLng(
        (row['customer_latitude'] as num).toDouble(),
        (row['customer_longitude'] as num).toDouble(),
      ),
      workDate = DateTime.parse(row['work_date'] as String),
      startedAt = DateTime.parse(row['started_at'] as String),
      endedAt = _time(row['completed_at']),
      utcOffset = Duration(seconds: row['utc_offset_seconds'] as int),
      location = _point(row),
      distance = (row['distance_m'] as num).toDouble(),
      accuracy = (row['accuracy_m'] as num).toDouble(),
      purpose = VisitPurpose.values.firstWhere(
        (value) => value.code == row['purpose'],
      ),
      outcome = VisitOutcome.values
          .where((value) => value.code == row['outcome'])
          .firstOrNull,
      notes = row['notes'] as String?,
      reason = row['exception_reason'] as String?,
      photos = _items(row['photos'], VisitPhoto.fromJson);

  final String id;
  final String customerId;
  final String customerName;
  final String address;
  final String phone;
  final LatLng customerLocation;
  final DateTime workDate;
  final DateTime startedAt;
  final DateTime? endedAt;
  final Duration utcOffset;
  final LatLng location;
  final double distance;
  final double accuracy;
  final VisitPurpose purpose;
  final VisitOutcome? outcome;
  final String? notes;
  final String? reason;
  final List<VisitPhoto> photos;
  bool get active => endedAt == null;
  int get seconds => (endedAt ?? DateTime.now())
      .difference(startedAt)
      .inSeconds
      .clamp(0, 0x7fffffff);
}

class VisitPhoto {
  VisitPhoto.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      path = row['file_path'] as String,
      capturedAt = DateTime.parse(row['captured_at'] as String),
      location = _point(row),
      accuracy = (row['accuracy_m'] as num).toDouble(),
      caption = row['caption'] as String?;
  final String id;
  final String path;
  final DateTime capturedAt;
  final LatLng location;
  final double accuracy;
  final String? caption;
}

class CapturedVisitPhoto {
  const CapturedVisitPhoto({
    required this.id,
    required this.bytes,
    required this.capturedAt,
    required this.fix,
    required this.caption,
  });
  final String id;
  final Uint8List bytes;
  final DateTime capturedAt;
  final AttendanceFix fix;
  final String caption;
}

class VisitHistory {
  VisitHistory.fromJson(Map<String, dynamic> row)
    : items = _items(row['items'], FieldVisit.fromJson),
      hasMore = row['has_more'] as bool,
      count = row['count'] as int,
      seconds = row['work_seconds'] as int,
      orders = row['orders'] as int;

  final List<FieldVisit> items;
  final bool hasMore;
  final int count;
  final int seconds;
  final int orders;
}

DateTime? _time(Object? value) =>
    value == null ? null : DateTime.parse(value as String);
LatLng _point(Map<String, dynamic> row) => LatLng(
  (row['latitude'] as num).toDouble(),
  (row['longitude'] as num).toDouble(),
);
List<T> _items<T>(Object? value, T Function(Map<String, dynamic>) decode) =>
    (value as List? ?? []).cast<Map<String, dynamic>>().map(decode).toList();
