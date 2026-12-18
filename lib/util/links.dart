/// The app's source code, opened from Settings → Source code.
// TODO: replace with the real repository address.
const sourceCodeUrl = 'https://github.com/OWNER/REPO';

/// Where Settings → Send feedback addresses its email.
// TODO: replace with the app's email address.
const feedbackEmail = 'feedback@example.com';

/// An email to [feedbackEmail] with the subject filled in. Spaces are
/// encoded as %20: mail apps show a `+` literally.
final feedbackMailUri = Uri(
  scheme: 'mailto',
  path: feedbackEmail,
  query: 'subject=${Uri.encodeComponent('Amber feedback')}',
);
