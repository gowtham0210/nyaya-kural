import '../data/models/learning.dart';
import '../data/repositories/content_source.dart';

/// The chapters in the order they must be learned: grouped by subject, subjects in the order they first appear.
/// Chapters without lessons are left out.
List<Chapter> pathChapters(AppContent c) {
  final groups = <String, List<Chapter>>{};
  for (final ch in c.chapters) {
    if (ch.lessons.isNotEmpty) groups.putIfAbsent(ch.subjectId, () => []).add(ch);
  }
  return [for (final g in groups.values) ...g];
}

/// The one lesson that is next: the first not yet passed, in path order. Null when every lesson is done.
Lesson? nextLesson(AppContent c, Set<String> completedLessons) {
  for (final ch in pathChapters(c)) {
    for (final l in ch.lessons) {
      if (!completedLessons.contains(l.id)) return l;
    }
  }
  return null;
}

/// The progression rule, used by every way into a lesson: a lesson can be opened once it has been passed, or when it is the
/// next one. So nothing can be skipped, and a chapter opens only when all the chapters before it are complete.
bool lessonUnlocked(AppContent c, Set<String> completedLessons, String lessonId) =>
    completedLessons.contains(lessonId) || nextLesson(c, completedLessons)?.id == lessonId;

/// A chapter is open when at least one of its lessons is.
bool chapterUnlocked(AppContent c, Set<String> completedLessons, Chapter chapter) =>
    chapter.lessons.any((l) => lessonUnlocked(c, completedLessons, l.id));

/// What a learner is told on tapping something that is still locked.
const lockedLessonMessage = 'Finish the lessons before this one to unlock it';

/// The chapter Home's "Continue learning" card should show: the one holding the next lesson, or the last chapter once
/// everything is finished (the card then offers to review its last lesson). Null only when no chapter has lessons.
Chapter? continueChapter(AppContent c, Set<String> completedLessons) {
  final next = nextLesson(c, completedLessons);
  if (next != null) return c.chapter(next.chapterId);
  final chapters = pathChapters(c);
  return chapters.isEmpty ? null : chapters.last;
}
