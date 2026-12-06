import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/cycle_dates.dart';

void main() {
  group('computeCycleStatus with H-1 rule enabled', () {
    test('detects Cycle 1 on Dec 6 and counts 8 days to Dec 14', () {
      final status = computeCycleStatus(DateTime(2026, 12, 6, 16, 0));

      expect(status.cycleNumber, 1);
      expect(status.isH1Day, isFalse);
      expect(status.nextPayoutDate, DateTime(2026, 12, 14));
      expect(status.daysRemaining, 8);
      expect(dailyAllowanceRupiah(1322005, status), 165250);
    });

    test('treats Dec 14 as Cycle 2 H-1 payout day to Dec 31', () {
      final status = computeCycleStatus(DateTime(2026, 12, 14));

      expect(status.cycleNumber, 2);
      expect(status.isH1Day, isTrue);
      expect(status.nextPayoutDate, DateTime(2026, 12, 31));
      expect(status.daysRemaining, 17);
    });

    test('treats Dec 31 as Cycle 1 H-1 payout day wrapping into Jan 14', () {
      final status = computeCycleStatus(DateTime(2026, 12, 31));

      expect(status.cycleNumber, 1);
      expect(status.isH1Day, isTrue);
      expect(status.nextPayoutDate, DateTime(2027, 1, 14));
      expect(status.daysRemaining, 14);
    });

    test('handles leap-year and non-leap-year February month ends', () {
      final nonLeap = computeCycleStatus(DateTime(2026, 2, 28));
      expect(nonLeap.cycleNumber, 1);
      expect(nonLeap.isH1Day, isTrue);
      expect(nonLeap.nextPayoutDate, DateTime(2026, 3, 14));
      expect(nonLeap.daysRemaining, 14);

      final leapFeb28 = computeCycleStatus(DateTime(2028, 2, 28));
      expect(leapFeb28.cycleNumber, 2);
      expect(leapFeb28.isH1Day, isFalse);
      expect(leapFeb28.nextPayoutDate, DateTime(2028, 2, 29));
      expect(leapFeb28.daysRemaining, 1);

      final leapFeb29 = computeCycleStatus(DateTime(2028, 2, 29));
      expect(leapFeb29.cycleNumber, 1);
      expect(leapFeb29.isH1Day, isTrue);
      expect(leapFeb29.nextPayoutDate, DateTime(2028, 3, 14));
      expect(leapFeb29.daysRemaining, 14);
    });
  });

  group('computeCycleStatus with H-1 rule disabled', () {
    const rules = CycleRules(cycle2PayoutDay: 14, h1RuleEnabled: false);

    test('keeps Dec 14 in Cycle 1 until Dec 16', () {
      final status = computeCycleStatus(DateTime(2026, 12, 14), rules: rules);

      expect(status.cycleNumber, 1);
      expect(status.isH1Day, isFalse);
      expect(status.nextPayoutDate, DateTime(2026, 12, 16));
      expect(status.daysRemaining, 2);
    });

    test('keeps Dec 31 in Cycle 2 with 1 day to Jan 1', () {
      final status = computeCycleStatus(DateTime(2026, 12, 31), rules: rules);

      expect(status.cycleNumber, 2);
      expect(status.isH1Day, isFalse);
      expect(status.nextPayoutDate, DateTime(2027, 1, 1));
      expect(status.daysRemaining, 1);
    });
  });

  test('dailyAllowanceRupiah returns null on invalid balances', () {
    final status = computeCycleStatus(DateTime(2026, 12, 6));
    expect(dailyAllowanceRupiah(null, status), isNull);
    expect(dailyAllowanceRupiah(-1, status), isNull);
  });
}
