/// The rule for a NEW password (sign-up and password reset). Sign-in never applies it, so an account created under an
/// older, weaker rule can still log in.
///
/// At least 8 characters, with an uppercase letter, a lowercase letter, a number and a special symbol.
const passwordRulesText = 'Use at least 8 characters, with an uppercase letter, a lowercase letter, a number and a special symbol.';

/// Null when [password] is acceptable, otherwise the first thing it is missing, worded for the learner.
String? passwordProblem(String password) {
  if (password.length < 8) return 'Password must be at least 8 characters';
  if (!RegExp(r'[A-Z]').hasMatch(password)) return 'Add at least one uppercase letter (A-Z)';
  if (!RegExp(r'[a-z]').hasMatch(password)) return 'Add at least one lowercase letter (a-z)';
  if (!RegExp(r'[0-9]').hasMatch(password)) return 'Add at least one number (0-9)';
  if (!RegExp(r'[^A-Za-z0-9\s]').hasMatch(password)) return 'Add at least one special symbol, for example ! @ # \$ %';
  return null;
}
