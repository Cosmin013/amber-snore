import 'package:material_ui/material_ui.dart';

import '../services/tip_jar.dart';
import '../theme.dart';
import '../widgets/amber_background.dart';
import '../widgets/amber_icons.dart';

/// "Support amber": optional one-off tips through the app store.
class DonationsScreen extends StatefulWidget {
  const DonationsScreen({super.key, this.tipJar});

  /// Defaults to [TipJar.instance]; tests pass their own.
  final TipJar? tipJar;

  @override
  State<DonationsScreen> createState() => _DonationsScreenState();
}

class _DonationsScreenState extends State<DonationsScreen> {
  late final TipJar _jar = widget.tipJar ?? TipJar.instance;

  @override
  void initState() {
    super.initState();
    _jar.dismissThanks();
    _jar.load();
  }

  @override
  Widget build(BuildContext context) {
    final store = Theme.of(context).platform == TargetPlatform.iOS
        ? 'the App Store'
        : 'Google Play';
    return AmberBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Support amber')),
        body: ListenableBuilder(
          listenable: _jar,
          builder: (context, _) => ListView(
            padding: EdgeInsets.fromLTRB(
                24, 8, 24, MediaQuery.paddingOf(context).bottom + 24),
            children: [
              // Room for the rings, which reach 49 px past the logo.
              const SizedBox(height: 60),
              const Center(
                child: AmberRings(
                  rings: [
                    (diameter: 120, opacity: 0.35),
                    (diameter: 170, opacity: 0.16),
                  ],
                  child: AmberMark(size: 72),
                ),
              ),
              const SizedBox(height: 64),
              Text('Keep amber free',
                  textAlign: TextAlign.center,
                  style: displayStyle(26, color: AmberColors.accent)),
              const SizedBox(height: 10),
              const Text(
                'No ads, no account, and your recordings never leave this '
                'phone. If amber helps you sleep better, a tip keeps it going.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 15, height: 1.45, color: AmberColors.textSoft),
              ),
              const SizedBox(height: 28),
              if (_jar.thanked) ...[
                _ThankYou(onClose: _jar.dismissThanks),
                const SizedBox(height: 16),
              ],
              ..._body(store),
              if (_jar.error != null) ...[
                const SizedBox(height: 12),
                Text(_jar.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 24),
              Text(
                'Tips are one-off payments through $store. They don’t unlock '
                'anything: every feature stays free for everyone.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12, height: 1.4, color: AmberColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(String store) {
    switch (_jar.status) {
      case TipJarStatus.loading:
        return const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      case TipJarStatus.storeUnavailable:
      case TipJarStatus.notConfigured:
        return [
          _Notice(
            text: _jar.status == TipJarStatus.storeUnavailable
                ? 'Tips aren’t available right now. Check that you’re online '
                    'and signed in to $store.'
                : 'Tips aren’t available in this version of the app yet.',
            onRetry: _jar.load,
          ),
        ];
      case TipJarStatus.ready:
        return [
          for (final (option, product) in _jar.tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _TipCard(
                label: option.label,
                caption: option.caption,
                price: product.price,
                busy: _jar.buying == product.id,
                enabled: _jar.buying == null,
                onPressed: () => _jar.buy(product),
              ),
            ),
        ];
    }
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({
    required this.label,
    required this.caption,
    required this.price,
    required this.busy,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final String caption;
  final String price;
  final bool busy;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      decoration: amberCard(),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AmberColors.text)),
                const SizedBox(height: 2),
                Text(caption,
                    style: const TextStyle(
                        fontSize: 13, color: AmberColors.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: enabled ? onPressed : null,
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size(92, 44),
                textStyle: displayStyle(15),
              ),
              child: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AmberColors.button),
                    )
                  : Text(price, semanticsLabel: 'Tip $price'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: amberCard(),
      child: Column(
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 14, height: 1.4, color: AmberColors.textSoft)),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _ThankYou extends StatelessWidget {
  const _ThankYou({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
        decoration: BoxDecoration(
          color: AmberColors.accent.withValues(alpha: 0.12),
          border: Border.all(color: AmberColors.accent.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const MoonIcon(size: 22, filled: true),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Thank you! Your tip keeps amber going.',
                  style: displayStyle(15,
                      weight: FontWeight.w500, color: AmberColors.text)),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: onClose,
              icon: const Icon(Icons.close,
                  size: 18, color: AmberColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
