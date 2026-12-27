import '../data/models/learning.dart';
import '../data/repositories/content_source.dart';
import 'progress_state.dart';

/// How far a learner is through one subject, worked out from the lessons they have completed.
///
/// A subject's "units" and its lesson path (chapters of lessons) are two views of the same course, but the content does not
/// say which lesson belongs to which unit. So the units are filled in order, in proportion to the lessons done: with five
/// units and five lessons, each finished lesson completes the next unit. A subject with no lessons keeps whatever the
/// content says (its units and its mastery as given).
class SubjectProgress {
  const SubjectProgress({required this.mastery, required this.units, required this.lessonsDone, required this.lessonsTotal});

  /// Share of the subject's lessons completed, 0 to 1.
  final double mastery;
  final List<StudyUnit> units;
  final int lessonsDone;
  final int lessonsTotal;

  int get doneUnits => units.where((u) => u.complete).length;
}

SubjectProgress subjectProgress(AppContent c, Progress prog, Subject s) {
  final lessons = [for (final ch in c.chapters) if (ch.subjectId == s.id) ...ch.lessons];
  if (lessons.isEmpty) {
    return SubjectProgress(mastery: s.mastery, units: s.units, lessonsDone: 0, lessonsTotal: 0);
  }
  final done = lessons.where((l) => prog.completedLessons.contains(l.id)).length;
  final n = s.units.length;
  final doneUnits = n == 0 ? 0 : (done * n ~/ lessons.length);
  return SubjectProgress(
    mastery: done / lessons.length,
    units: [
      for (final (i, u) in s.units.indexed) StudyUnit(u.id, u.title, u.chapter, complete: i < doneUnits, current: i == doneUnits && doneUnits < n),
    ],
    lessonsDone: done,
    lessonsTotal: lessons.length,
  );
}
