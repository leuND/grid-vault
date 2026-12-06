import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/money.dart';

void main() {
  group('Rupiah formatting and parsing', () {
    test('formats and parses Indonesian thousands separators exactly', () {
      expect(formatRupiah(1000000), '1.000.000');
      expect(formatRupiah(-100000), '-100.000');
      expect(formatRupiah(-100), '-100');
      expect(formatRupiah(-1), '-1');
      expect(parseRupiah('1.000.000'), 1000000);
      expect(parseRupiah('9007199254740993'), 9007199254740993);
    });

    test('rejects empty, decimal, malformed and negative amounts', () {
      expect(parseRupiah(''), isNull);
      expect(parseRupiah('1.5'), isNull);
      expect(parseRupiah('1.00.000'), isNull);
      expect(parseRupiah('-100'), isNull);
    });
  });

  group('Rupiah calculations', () {
    test(
      'sums commitments and computes the remainder without floating point',
      () {
        expect(sumRupiah([1000000, 250000]), 1250000);
        expect(availableRupiah(9007199254740993, [2]), 9007199254740991);
      },
    );

    test(
      'rejects invalid totals, overflow and commitments exceeding funds',
      () {
        expect(sumRupiah([10, null]), isNull);
        expect(sumRupiah([0x7fffffffffffffff, 1]), isNull);
        expect(availableRupiah(100, [101]), isNull);
        expect(availableRupiah(-1, [0]), isNull);
      },
    );

    test('RupiahInputFormatter ignores values that overflow 64-bit int', () {
      final formatter = RupiahInputFormatter();
      const previous = TextEditingValue(
        text: '1.000',
        selection: TextSelection.collapsed(offset: 5),
      );
      const overflowInput = TextEditingValue(
        text: '99999999999999999999',
        selection: TextSelection.collapsed(offset: 20),
      );
      expect(formatter.formatEditUpdate(previous, overflowInput), previous);
    });

    test(
      'RupiahInputFormatter lands before separator when backspacing after dot',
      () {
        final formatter = RupiahInputFormatter();
        const afterDot = TextEditingValue(
          text: '1.000',
          selection: TextSelection.collapsed(offset: 2),
        );
        const backspacedDot = TextEditingValue(
          text: '1000',
          selection: TextSelection.collapsed(offset: 1),
        );

        final steppedBeforeDot = formatter.formatEditUpdate(
          afterDot,
          backspacedDot,
        );
        expect(steppedBeforeDot.text, '1.000');
        expect(
          steppedBeforeDot.selection,
          const TextSelection.collapsed(offset: 1),
        );

        const backspacedDigit = TextEditingValue(
          text: '.000',
          selection: TextSelection.collapsed(offset: 0),
        );
        final afterDeletingDigit = formatter.formatEditUpdate(
          steppedBeforeDot,
          backspacedDigit,
        );
        expect(afterDeletingDigit.text, '0');
        expect(
          afterDeletingDigit.selection,
          const TextSelection.collapsed(offset: 0),
        );

        const typingBefore = TextEditingValue(
          text: '000',
          selection: TextSelection.collapsed(offset: 0),
        );
        const typedOne = TextEditingValue(
          text: '1000',
          selection: TextSelection.collapsed(offset: 1),
        );
        final inserted = formatter.formatEditUpdate(typingBefore, typedOne);
        expect(inserted.text, '1.000');
        expect(inserted.selection, const TextSelection.collapsed(offset: 2));
      },
    );
  });
}
