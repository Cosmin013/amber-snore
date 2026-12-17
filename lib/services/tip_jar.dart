import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// One tip size offered on the Donations page.
class TipOption {
  const TipOption(this.productId, this.label, this.caption);

  /// Product ID; create a consumable with this exact ID in Google Play
  /// Console and App Store Connect.
  final String productId;
  final String label;
  final String caption;
}

enum TipJarStatus {
  /// Still asking the store for prices.
  loading,

  /// Prices loaded; tips can be bought.
  ready,

  /// No store on this device, or the user isn't signed in / offline.
  storeUnavailable,

  /// The store answered but none of the tip products exist yet.
  notConfigured,
}

/// One-off tips through Google Play / App Store billing. Tips are consumable
/// purchases that unlock nothing, so the same tip can be given again.
class TipJar extends ChangeNotifier {
  TipJar({InAppPurchase? store}) : _storeOverride = store;

  static final TipJar instance = TipJar();

  static const options = [
    TipOption('tip_small', 'Small tip', 'A cup of tea for the developer'),
    TipOption(
        'tip_medium', 'Kind tip', 'Covers a month of keeping amber going'),
    TipOption('tip_large', 'Generous tip', 'Helps fund new features'),
  ];

  final InAppPurchase? _storeOverride;
  InAppPurchase get _store => _storeOverride ?? InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  TipJarStatus status = TipJarStatus.loading;

  /// Store details for each available tip, in the order of [options].
  List<(TipOption, ProductDetails)> tips = const [];

  /// Product ID of the tip being bought, while the store sheet is open.
  String? buying;

  /// Set after a tip goes through; the page shows a thank-you.
  bool thanked = false;

  /// Last purchase problem to show the user, if any.
  String? error;

  /// Starts listening for purchase updates. Called when the Support page
  /// opens (not at app start, so the store is only contacted when someone
  /// wants to tip). A tip still pending when the app closes is completed the
  /// next time the page opens; the store refunds one left for 3 days.
  void start() {
    _sub ??= _store.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) => debugPrint('Purchase stream error: $e'),
    );
  }

  /// Loads tip prices from the store.
  Future<void> load() async {
    start();
    _set(() {
      status = TipJarStatus.loading;
      error = null;
    });
    try {
      if (!await _store.isAvailable()) {
        _set(() => status = TipJarStatus.storeUnavailable);
        return;
      }
      final res = await _store
          .queryProductDetails(options.map((o) => o.productId).toSet());
      if (res.error != null) debugPrint('Tip products: ${res.error}');
      final byId = {for (final p in res.productDetails) p.id: p};
      final found = [
        for (final o in options)
          if (byId[o.productId] case final p?) (o, p),
      ];
      _set(() {
        tips = found;
        status =
            found.isEmpty ? TipJarStatus.notConfigured : TipJarStatus.ready;
      });
    } catch (e) {
      debugPrint('Could not load tips: $e');
      _set(() => status = TipJarStatus.storeUnavailable);
    }
  }

  /// Opens the store's payment sheet for [product].
  Future<void> buy(ProductDetails product) async {
    if (buying != null) return;
    _set(() {
      buying = product.id;
      error = null;
    });
    try {
      final started = await _store.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!started) _set(() => buying = null);
    } catch (e) {
      _set(() {
        buying = null;
        error = 'Could not start the payment. Please try again.';
      });
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      final isTip = options.any((o) => o.productId == p.productID);
      switch (p.status) {
        case PurchaseStatus.pending:
          continue;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (isTip) _set(() => thanked = true);
        case PurchaseStatus.error:
          if (isTip) {
            _set(() => error = 'The payment didn’t go through. '
                'You have not been charged.');
          }
        case PurchaseStatus.canceled:
          break;
      }
      if (isTip && p.productID == buying) _set(() => buying = null);
      // Always finish the transaction, or the store refunds / retries it.
      if (p.pendingCompletePurchase) {
        try {
          await _store.completePurchase(p);
        } catch (e) {
          debugPrint('Could not complete purchase: $e');
        }
      }
    }
  }

  void dismissThanks() => _set(() => thanked = false);

  bool _disposed = false;

  void _set(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}
