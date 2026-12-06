import 'package:flutter/services.dart';

String formatRupiah(int amount) {
  final negative = amount < 0;
  final digits = negative ? amount.toString().substring(1) : amount.toString();
  final formatted = StringBuffer();
  if (negative) {
    formatted.write('-');
  }
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) {
      formatted.write('.');
    }
    formatted.write(digits[index]);
  }
  return formatted.toString();
}

int? parseRupiah(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d+(?:\.\d{3})*$').hasMatch(value)) return null;
  return int.tryParse(value.replaceAll('.', ''));
}

int? sumRupiah(Iterable<int?> amounts) {
  const maxInt = 0x7fffffffffffffff;
  var total = 0;
  for (final amount in amounts) {
    if (amount == null || amount < 0 || amount > maxInt - total) return null;
    total += amount;
  }
  return total;
}

int? availableRupiah(int? funds, Iterable<int?> commitments) {
  if (funds == null || funds < 0) return null;
  final reserved = sumRupiah(commitments);
  if (reserved == null || reserved > funds) return null;
  return funds - reserved;
}

class RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;

    final oldWasGrouped = oldValue.text.contains('.');
    final isDigitsOnly = RegExp(r'^\d+$').hasMatch(newValue.text);
    final isValidGroupedValue = parseRupiah(newValue.text) != null;
    if (!isDigitsOnly && !isValidGroupedValue && !oldWasGrouped) {
      return newValue;
    }
    if (!RegExp(r'^[\d.]+$').hasMatch(newValue.text)) return newValue;

    final cursor = newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, cursor)
        .replaceAll('.', '')
        .length;
    final digits = newValue.text.replaceAll('.', '');
    final parsed = int.tryParse(digits);
    if (parsed == null) return oldValue;
    final formatted = formatRupiah(parsed);
    var formattedCursor = 0;
    var digitsSeen = 0;
    while (formattedCursor < formatted.length &&
        digitsSeen < digitsBeforeCursor) {
      if (formatted[formattedCursor] != '.') digitsSeen++;
      formattedCursor++;
    }
    if (digitsBeforeCursor > 0 &&
        newValue.text.length >= oldValue.text.length &&
        formattedCursor < formatted.length &&
        formatted[formattedCursor] == '.') {
      formattedCursor++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formattedCursor),
    );
  }
}
