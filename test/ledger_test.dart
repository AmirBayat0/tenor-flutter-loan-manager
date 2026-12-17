import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tenor/main.dart';

void main() {
  late AppController app;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    app = AppController(
      store: MemoryLedgerStore(),
      clock: () => DateTime(2026, 12, 17, 12),
    );
    await app.init();
    await app.loadSampleData();
  });
  tearDown(() => app.dispose());

  test('Flat interest rounds a half cent up', () {
    expect(Money.interest(100, 50), 1);
    expect(Money.interest(100, 49), 0);
  });
  test('Portfolio balances reconcile', () {
    final p = app.portfolio;
    expect(p.received + p.writtenOff + p.outstanding, p.lent + p.interest);
    expect(p.outstanding, 458550);
  });
  test('Overpayment is rejected, settlement reverses on removal', () async {
    final s = app.queryLoans(filter: LoanFilter.overdue).single;
    RepaymentDraft payment(int amount) => RepaymentDraft(
      amount: amount,
      paidOn: app.today,
      method: PaymentMethod.cash,
    );
    await expectLater(
      app.addRepayment(s.id, payment(s.outstanding + 1)),
      throwsA(isA<LedgerException>()),
    );
    await app.addRepayment(s.id, payment(s.outstanding));
    expect(app.loan(s.id)!.status, LoanStatus.settled);
    await app.deleteRepayment(app.loan(s.id)!.repayments.first.id);
    expect(app.loan(s.id)!.outstanding, s.outstanding);
    expect(app.loan(s.id)!.status, LoanStatus.overdue);
  });
  test('Backup restores balances and history', () async {
    final backup = app.buildBackup();
    final count = app.eventCount;
    await app.clearAllData();
    await app.restoreBackup(BackupCodec.decode(backup));
    expect(app.eventCount, count);
    expect(app.buildBackup(), backup);
  });
}
