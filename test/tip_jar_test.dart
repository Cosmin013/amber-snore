import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snoring_app/screens/donations_screen.dart';
import 'package:snoring_app/services/tip_jar.dart';
import 'package:snoring_app/theme.dart';

/// A store with only some of the tip products set up.
class FakeStore implements InAppPurchase {
  FakeStore(
      {this.available = true, this.ids = const {'tip_large', 'tip_small'}});

  final bool available;
  final Set<String> ids;
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final bought = <String>[];
  final completed = <String>[];

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
          Set<String> wanted) async =>
      ProductDetailsResponse(
        productDetails: [
          for (final id in wanted.intersection(ids))
            ProductDetails(
              id: id,
              title: id,
              description: '',
              price: id == 'tip_small' ? '€1.99' : '€9.99',
              rawPrice: 0,
              currencyCode: 'EUR',
            ),
        ],
        notFoundIDs: wanted.difference(ids).toList(),
      );

  @override
  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async {
    bought.add(purchaseParam.productDetails.id);
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async =>
      completed.add(purchase.productID);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  PurchaseDetails purchase(String id, PurchaseStatus status) => PurchaseDetails(
        productID: id,
        verificationData: PurchaseVerificationData(
            localVerificationData: '', serverVerificationData: '', source: ''),
        transactionDate: null,
        status: status,
      )..pendingCompletePurchase = status != PurchaseStatus.pending;
}

void main() {
  test('lists configured tips in page order', () async {
    final jar = TipJar(store: FakeStore());
    await jar.load();
    expect(jar.status, TipJarStatus.ready);
    expect([for (final (o, _) in jar.tips) o.productId],
        ['tip_small', 'tip_large']);
  });

  test('reports a missing store and missing products', () async {
    final offline = TipJar(store: FakeStore(available: false));
    await offline.load();
    expect(offline.status, TipJarStatus.storeUnavailable);

    final empty = TipJar(store: FakeStore(ids: {}));
    await empty.load();
    expect(empty.status, TipJarStatus.notConfigured);
  });

  test('thanks the user and completes the purchase', () async {
    final store = FakeStore();
    final jar = TipJar(store: store);
    await jar.load();
    await jar.buy(jar.tips.first.$2);
    expect(store.bought, ['tip_small']);
    expect(jar.buying, 'tip_small');

    store.updates.add([store.purchase('tip_small', PurchaseStatus.pending)]);
    await pumpEventQueue();
    expect(jar.thanked, isFalse);
    expect(store.completed, isEmpty);

    store.updates.add([store.purchase('tip_small', PurchaseStatus.purchased)]);
    await pumpEventQueue();
    expect(jar.thanked, isTrue);
    expect(jar.buying, isNull);
    expect(store.completed, ['tip_small']);
  });

  test('a failed payment shows an error and is still completed', () async {
    final store = FakeStore();
    final jar = TipJar(store: store);
    await jar.load();
    await jar.buy(jar.tips.last.$2);
    store.updates.add([store.purchase('tip_large', PurchaseStatus.error)]);
    await pumpEventQueue();
    expect(jar.thanked, isFalse);
    expect(jar.error, isNotNull);
    expect(jar.buying, isNull);
    expect(store.completed, ['tip_large']);
  });

  testWidgets('donations page shows store prices', (tester) async {
    final jar = TipJar(store: FakeStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: DonationsScreen(tipJar: jar),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Small tip'), findsOneWidget);
    expect(find.text('€1.99'), findsOneWidget);
    expect(find.text('€9.99'), findsOneWidget);
    expect(find.text('Kind tip'), findsNothing);

    await tester.tap(find.text('€1.99'));
    await tester.pump();
    expect((jar.tips.first.$1.productId), 'tip_small');
    expect(jar.buying, 'tip_small');
  });
}
