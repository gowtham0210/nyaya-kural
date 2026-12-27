import '../data/models/learning.dart';
import '../data/repositories/content_source.dart';

/// The chapter Home's "Continue learning" card should show.
///
/// 1. The first chapter that has been started but not finished, in path order.
/// 2. Otherwise the first chapter not started yet (so finishing a chapter moves Home on to the next one).
/// 3. When every chapter is finished, the last one (the card then offers to review its last lesson).
///
/// Returns null only when the content has no chapter with lessons.
Chapter? continueChapter(AppContent c, Set<String> completedLessons) {
  final chapters = [for (final ch in c.chapters) if (ch.lessons.isNotEmpty) ch];
  if (chapters.isEmpty) return null;
  int done(Chapter ch) => ch.lessons.where((l) => completedLessons.contains(l.id)).length;
  for (final ch in chapters) {
    final d = done(ch);
    if (d > 0 && d < ch.lessons.length) return ch;
  }
  for (final ch in chapters) {
    if (done(ch) == 0) return ch;
  }
  return chapters.last;
}
