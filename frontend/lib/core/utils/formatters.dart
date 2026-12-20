import 'package:intl/intl.dart';

class AppFormatters {
  static final NumberFormat _decimal = NumberFormat('#,##,###');
  static final NumberFormat _compact = NumberFormat.compact();

  static String number(num? value) {
    if (value == null) return '0';
    return _decimal.format(value.round());
  }

  static String compact(num? value) {
    if (value == null) return '0';
    return _compact.format(value);
  }
}
