import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/domain/practice_grader.dart';
import 'package:mistake_log/models/mistake.dart';
import 'package:mistake_log/models/practice_item.dart';

PracticeItem _item({
  required MistakeQuestionType type,
  List<String> options = const [],
  List<int> correct = const [],
  List<String> accepted = const [],
  double? numericalAnswer,
  double? numericalTolerance,
  String? modelAnswer,
}) => PracticeItem(
  id: 'q1',
  subjectId: 'mathematics',
  topic: 'Algebra',
  prompt: 'Question',
  type: type,
  options: options,
  correctOptionIndexes: correct,
  acceptedAnswers: accepted,
  numericalAnswer: numericalAnswer,
  numericalTolerance: numericalTolerance,
  modelAnswer: modelAnswer,
);

void main() {
  group('multiple choice', () {
    final item = _item(
      type: MistakeQuestionType.multipleChoice,
      options: const ['2', '4', '6'],
      correct: const [1],
    );

    test('grades the selected index', () {
      expect(PracticeGrader.grade(item, 1), isTrue);
      expect(PracticeGrader.grade(item, 0), isFalse);
      expect(PracticeGrader.grade(item, null), isFalse);
      expect(PracticeGrader.grade(item, '1'), isFalse);
    });

    test('checks submit readiness', () {
      expect(PracticeGrader.canSubmit(item, 0), isTrue);
      expect(PracticeGrader.canSubmit(item, null), isFalse);
    });

    test('falls back to self-assessment without a valid correct option', () {
      final incomplete = _item(
        type: MistakeQuestionType.multipleChoice,
        options: const ['2', '4'],
      );
      expect(incomplete.isSelfAssessed, isTrue);
      expect(PracticeGrader.grade(incomplete, 0), isNull);
      expect(PracticeGrader.canSubmit(incomplete, null), isTrue);
    });
  });

  group('multiple select', () {
    final item = _item(
      type: MistakeQuestionType.multipleSelect,
      options: const ['A', 'B', 'C', 'D'],
      correct: const [0, 2],
    );

    test('requires the exact set of correct options', () {
      expect(PracticeGrader.grade(item, [0, 2]), isTrue);
      expect(PracticeGrader.grade(item, [2, 0]), isTrue);
      expect(PracticeGrader.grade(item, [0]), isFalse);
      expect(PracticeGrader.grade(item, [0, 1, 2]), isFalse);
      expect(PracticeGrader.grade(item, '0,2'), isFalse);
      expect(PracticeGrader.grade(item, const <int>[]), isFalse);
    });

    test('checks submit readiness', () {
      expect(PracticeGrader.canSubmit(item, [0]), isTrue);
      expect(PracticeGrader.canSubmit(item, const <int>[]), isFalse);
      expect(PracticeGrader.canSubmit(item, null), isFalse);
    });
  });

  group('short answer', () {
    final item = _item(
      type: MistakeQuestionType.shortAnswer,
      accepted: const ['call stack', 'stack'],
    );

    test('ignores case and extra spacing', () {
      expect(PracticeGrader.grade(item, '  Call   Stack '), isTrue);
      expect(PracticeGrader.grade(item, 'STACK'), isTrue);
      expect(PracticeGrader.grade(item, 'queue'), isFalse);
      expect(PracticeGrader.grade(item, ''), isFalse);
    });

    test('checks submit readiness', () {
      expect(PracticeGrader.canSubmit(item, 'stack'), isTrue);
      expect(PracticeGrader.canSubmit(item, '   '), isFalse);
      expect(PracticeGrader.canSubmit(item, null), isFalse);
    });

    test('falls back to self-assessment without accepted answers', () {
      final incomplete = _item(type: MistakeQuestionType.shortAnswer);
      expect(incomplete.isSelfAssessed, isTrue);
      expect(PracticeGrader.grade(incomplete, 'anything'), isNull);
      expect(PracticeGrader.canSubmit(incomplete, ''), isTrue);
    });
  });

  group('numerical', () {
    final item = _item(
      type: MistakeQuestionType.numerical,
      numericalAnswer: 9.8,
      numericalTolerance: 0.1,
    );

    test('accepts answers inside the tolerance', () {
      expect(PracticeGrader.grade(item, '9.8'), isTrue);
      expect(PracticeGrader.grade(item, ' 9.85 '), isTrue);
      expect(PracticeGrader.grade(item, 9.7), isTrue);
      expect(PracticeGrader.grade(item, '9.91'), isFalse);
      expect(PracticeGrader.grade(item, 'abc'), isFalse);
      expect(PracticeGrader.grade(item, ''), isFalse);
    });

    test('uses a small default tolerance when none is saved', () {
      final exact = _item(
        type: MistakeQuestionType.numerical,
        numericalAnswer: 3,
      );
      expect(PracticeGrader.grade(exact, '3.0005'), isTrue);
      expect(PracticeGrader.grade(exact, '3.01'), isFalse);
    });

    test('checks submit readiness and falls back when answer is missing', () {
      expect(PracticeGrader.canSubmit(item, '9.8'), isTrue);
      expect(PracticeGrader.canSubmit(item, '  '), isFalse);
      final incomplete = _item(type: MistakeQuestionType.numerical);
      expect(incomplete.isSelfAssessed, isTrue);
      expect(PracticeGrader.grade(incomplete, '1'), isNull);
    });
  });

  test('open-ended and image-based questions always self-assess', () {
    final open = _item(
      type: MistakeQuestionType.openEnded,
      modelAnswer: 'Because the slope is constant.',
    );
    final image = _item(type: MistakeQuestionType.imageBased);

    expect(open.isSelfAssessed, isTrue);
    expect(image.isSelfAssessed, isTrue);
    expect(PracticeGrader.grade(open, 'my answer'), isNull);
    expect(PracticeGrader.grade(image, null), isNull);
    expect(PracticeGrader.canSubmit(open, ''), isTrue);
    expect(PracticeGrader.canSubmit(image, null), isTrue);
    expect(open.expectedAnswerText, 'Because the slope is constant.');
    expect(open.displayPrompt, 'Question');
    expect(image.expectedAnswerText, 'No model answer saved yet.');
  });

  test('answer labels are readable for feedback', () {
    final mcq = _item(
      type: MistakeQuestionType.multipleChoice,
      options: const ['2', '4'],
      correct: const [0],
    );
    expect(PracticeGrader.answerLabel(mcq, 1), '4');
    expect(PracticeGrader.answerLabel(mcq, null), 'No answer');
    expect(PracticeGrader.answerLabel(mcq, 7), 'Option 8');
    final multi = _item(
      type: MistakeQuestionType.multipleSelect,
      options: const ['A', 'B', 'C'],
      correct: const [0, 2],
    );
    expect(PracticeGrader.answerLabel(multi, [2, 0]), 'C, A');
    expect(PracticeGrader.answerLabel(multi, const <int>[]), 'No answer');
    expect(PracticeGrader.answerLabel(mcq, '  hello  '), 'hello');
  });
}
