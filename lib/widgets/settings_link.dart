import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

/// A Settings row that opens [uri] in another app (the browser, the email
/// app), or shows [failMessage] if none can.
class SettingsLink extends StatelessWidget {
  const SettingsLink({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.uri,
    required this.failMessage,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Uri uri;
  final String failMessage;

  static const titleStyle = TextStyle(
      fontSize: 15, fontWeight: FontWeight.w600, color: AmberColors.text);
  static const subtitleStyle =
      TextStyle(fontSize: 13, color: AmberColors.textMuted);

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(SnackBar(content: Text(failMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: AmberColors.accent),
      title: Text(title, style: titleStyle),
      subtitle: subtitle == null ? null : Text(subtitle!, style: subtitleStyle),
      trailing: const Icon(Icons.open_in_new, color: AmberColors.textMuted),
      onTap: () => _open(context),
    );
  }
}
