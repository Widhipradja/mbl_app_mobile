import 'package:baraka_funds/screens/finance/finance_data.dart';
import 'package:baraka_funds/screens/finance/finance_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _long = 'Pembelian konsumsi dan perlengkapan untuk acara pengajian '
    'akbar bulanan beserta biaya sewa sound system dan dekorasi panggung';

FinanceTxn _txn(String title) => FinanceTxn(
      id: '1',
      title: title,
      amount: 250000,
      isIncome: false,
      category: 'Konsumsi',
      date: DateTime(2026, 11, 20),
    );

Future<Size> _size(WidgetTester t, String title) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Align(
              alignment: Alignment.topCenter,
              child: TxnRow(txn: _txn(title), showDate: true)))));
  return t.getSize(find.byType(TxnRow));
}

void main() {
  testWidgets('a long description is shown in full, not cut with "..."',
      (t) async {
    final short = await _size(t, 'Konsumsi');
    final long = await _size(t, _long);
    final text = t.widget<Text>(find.text(_long));
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    expect(long.height, greaterThan(short.height + 20)); // wrapped onto more lines
    expect(t.takeException(), isNull); // and nothing overflows
  });

  testWidgets('a short one stays on one line with the amount beside it',
      (t) async {
    await _size(t, 'Konsumsi');
    expect(find.text('Konsumsi'), findsWidgets);
    expect(find.textContaining('250.000'), findsOneWidget);
  });
}
