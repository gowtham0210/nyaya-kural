/// A mobile-number account is stored on the server under a generated address ("91XXXXXXXXXX@phone.invalid") because
/// the backend identifies accounts by email. That address is an internal sign-in id, not something the learner gave,
/// so it must never be shown as their email.
bool isPlaceholderEmail(String? email) {
  final e = (email ?? '').trim().toLowerCase();
  return e.endsWith('@phone.invalid') || e.endsWith('.invalid');
}

/// The email to show for a profile: the real address, or '' when there is none (or only the generated one).
String displayEmail(String? email) => isPlaceholderEmail(email) ? '' : (email ?? '').trim();
