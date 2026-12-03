import 'package:flutter_test/flutter_test.dart';
import 'package:m18_residences_admin/features/billing/widgets/billing_form_dialog.dart';
import 'package:m18_residences_shared/m18_residences_shared.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const room = Room(id: 1, name: 'Room 1', rent: 5000);
  final tenant = Tenant(id: 2, roomId: 1, name: 'ANA', joinDate: DateTime(2026), isActive: true);
  // The bill's reading (40 kWh) and a newer one (60 kWh) that already has the next bill.
  final billed = Reading(id: 10, tenantId: 2, roomId: 1, prevReading: 100, currReading: 140, consumption: 40, createdAt: DateTime(2026, 8));
  final newer = Reading(id: 11, tenantId: 2, roomId: 1, prevReading: 140, currReading: 200, consumption: 60, createdAt: DateTime(2026, 9));
  final bill = Bill(
    id: 7,
    tenantId: 2,
    readingId: 10,
    roomCharges: 5000,
    electricCharges: 680,
    electricityRate: 17,
    totalAmount: 5680,
    paid: false,
    createdAt: DateTime(2026, 9, 2),
    reading: billed,
  );

  /// Opens the form for [bill] (or a new bill), returns what it saved (null when cancelled).
  Future<BillFormResult? Function()> open(WidgetTester tester, {Bill? bill, int defaultRate = 18}) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    BillFormResult? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showAppModal<BillFormResult>(
              context,
              builder: (_) => BillingFormDialog(
                bill: bill,
                rooms: const [room],
                tenants: [tenant],
                readings: [billed, newer],
                showActiveOnly: true,
                selectedRoomId: null,
                selectedTenantId: null,
                defaultRate: defaultRate,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Finder field(String label) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);
  String text(WidgetTester tester, String labelPrefix) => tester
      .widget<TextField>(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.labelText?.startsWith(labelPrefix) ?? false)))
      .controller!
      .text;

  testWidgets('an edited bill shows its own rate, and a rate change keeps its reading', (tester) async {
    final result = await open(tester, bill: bill);
    expect(text(tester, 'Rate'), '17', reason: "the bill's rate, not the default");

    await tester.enterText(field('Rate'), '20');
    await tester.pump();
    // 40 kWh of the bill's own reading × 20, not the newer reading's 60 kWh.
    expect(text(tester, 'Electric Charges'), '800');

    await tester.tap(find.widgetWithText(FilledButton, 'Update Bill'));
    await tester.pumpAndSettle();
    final request = result()!.request;
    expect((request.readingId, request.electricCharges, request.electricityRate), (10, 800, 20));
  });

  testWidgets('a bill without a known rate shows the one its charges imply', (tester) async {
    await open(
      tester,
      bill: Bill(
        id: 7,
        tenantId: 2,
        readingId: 10,
        roomCharges: 5000,
        electricCharges: 600,
        totalAmount: 5600,
        paid: false,
        createdAt: DateTime(2026, 9, 2),
      ),
    );
    expect(text(tester, 'Rate'), '15');
  });

  testWidgets('a new bill starts from the default rate', (tester) async {
    await open(tester, defaultRate: 18);
    expect(text(tester, 'Rate'), '18');
  });
}
