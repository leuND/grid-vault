class CycleRules {
  const CycleRules({this.cycle2PayoutDay = 14, this.h1RuleEnabled = true});

  final int cycle2PayoutDay;
  final bool h1RuleEnabled;
}

class CycleStatus {
  const CycleStatus({
    required this.cycleNumber,
    required this.isH1Day,
    required this.nextPayoutDate,
    required this.daysRemaining,
  });

  final int cycleNumber;
  final bool isH1Day;
  final DateTime nextPayoutDate;
  final int daysRemaining;
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

int _utcDayDifference(DateTime from, DateTime to) {
  final fromUtc = DateTime.utc(from.year, from.month, from.day);
  final toUtc = DateTime.utc(to.year, to.month, to.day);
  return toUtc.difference(fromUtc).inDays;
}

CycleStatus computeCycleStatus(
  DateTime now, {
  CycleRules rules = const CycleRules(),
}) {
  final today = DateTime(now.year, now.month, now.day);
  final monthEndDay = daysInMonth(today.year, today.month);
  final payoutDay = rules.cycle2PayoutDay.clamp(2, 27);

  if (rules.h1RuleEnabled) {
    if (today.day == monthEndDay) {
      final nextMonth = DateTime(today.year, today.month + 1, 1);
      final nextPayout = DateTime(nextMonth.year, nextMonth.month, payoutDay);
      return CycleStatus(
        cycleNumber: 1,
        isH1Day: true,
        nextPayoutDate: nextPayout,
        daysRemaining: _utcDayDifference(today, nextPayout),
      );
    }
    if (today.day < payoutDay) {
      final nextPayout = DateTime(today.year, today.month, payoutDay);
      return CycleStatus(
        cycleNumber: 1,
        isH1Day: false,
        nextPayoutDate: nextPayout,
        daysRemaining: _utcDayDifference(today, nextPayout),
      );
    }
    final nextPayout = DateTime(today.year, today.month, monthEndDay);
    return CycleStatus(
      cycleNumber: 2,
      isH1Day: today.day == payoutDay,
      nextPayoutDate: nextPayout,
      daysRemaining: _utcDayDifference(today, nextPayout),
    );
  }

  final cycle2Start = (payoutDay + 2).clamp(3, monthEndDay);
  if (today.day < cycle2Start) {
    final nextPayout = DateTime(today.year, today.month, cycle2Start);
    return CycleStatus(
      cycleNumber: 1,
      isH1Day: false,
      nextPayoutDate: nextPayout,
      daysRemaining: _utcDayDifference(today, nextPayout),
    );
  }
  final nextPayout = DateTime(today.year, today.month + 1, 1);
  return CycleStatus(
    cycleNumber: 2,
    isH1Day: false,
    nextPayoutDate: nextPayout,
    daysRemaining: _utcDayDifference(today, nextPayout),
  );
}

int? dailyAllowanceRupiah(int? moneyLeft, CycleStatus status) {
  if (moneyLeft == null || moneyLeft < 0 || status.daysRemaining <= 0) {
    return null;
  }
  return moneyLeft ~/ status.daysRemaining;
}

String formatShortMonthDay(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}';
}
