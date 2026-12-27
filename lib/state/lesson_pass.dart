/// The pass mark of a lesson ("level") quiz: at least half of the marks available.
///
/// Every question is worth one mark (questions carry no mark value of their own), so the marks available are the number of
/// questions in that lesson. The requirement is always derived from the lesson, never a fixed number, and rounds up: 3 questions
/// need 2 marks, 5 need 3. The backend applies the same rule (`utils/passmark.js`) and has the final say on its side.
const lessonPassPercent = 50;
const lessonMarkPerQuestion = 1;

/// Marks available for a lesson with [questionCount] questions.
int lessonTotalMarks(int questionCount) => questionCount * lessonMarkPerQuestion;

/// The least marks that pass when [totalMarks] are available.
int lessonRequiredMarks(int totalMarks, {int percent = lessonPassPercent}) => (totalMarks * percent + 99) ~/ 100;

/// True when [scored] marks out of [totalMarks] reach the pass mark. A lesson with nothing to answer never passes.
bool lessonPassed({required int scored, required int totalMarks, int percent = lessonPassPercent}) => totalMarks > 0 && scored >= lessonRequiredMarks(totalMarks, percent: percent);
