import 'package:flutter_test/flutter_test.dart';
import 'package:mistake_log/models/question.dart';
import 'package:mistake_log/services/question_validator.dart';

void main() {
  test('accepts each supported question structure', () {
    for (final question in [
      _question(QuestionType.mcq, options: ['A', 'B'], correctAnswer: 0),
      _question(
        QuestionType.multipleSelect,
        options: ['A', 'B'],
        correctAnswer: [0],
      ),
      _question(QuestionType.shortAnswer, correctAnswer: ['answer']),
      _question(QuestionType.numerical, correctAnswer: 3.14),
    ]) {
      expect(() => QuestionValidator.validate(question), returnsNormally);
    }
  });

  test('rejects invalid answer shapes and blank required fields', () {
    expect(
      () => QuestionValidator.validate(
        _question(QuestionType.mcq, options: ['A', 'B'], correctAnswer: 2),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.multipleSelect,
          options: ['A', 'B'],
          correctAnswer: [0, 0],
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(QuestionType.shortAnswer, correctAnswer: [' ']),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(QuestionType.numerical, correctAnswer: double.nan),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.shortAnswer,
          correctAnswer: ['answer'],
          prompt: '',
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.mcq,
          options: ['Same', ' same '],
          correctAnswer: 0,
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.mcq,
          options: ['A', 'B'],
          correctAnswer: 0,
          numericalTolerance: 0.1,
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.numerical,
          correctAnswer: 5.0,
          numericalTolerance: -0.1,
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.shortAnswer,
          options: ['A'],
          correctAnswer: ['answer'],
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => QuestionValidator.validate(
        _question(
          QuestionType.shortAnswer,
          correctAnswer: ['answer'],
          difficulty: '   ',
        ),
      ),
      throwsFormatException,
    );
  });

  test('old question maps load without difficulty and preserve map shape', () {
    final oldMap = _question(
      QuestionType.mcq,
      options: ['A', 'B'],
      correctAnswer: 0,
    ).toMap()..remove('difficulty');

    final restored = Question.fromMap(oldMap);

    expect(restored.difficulty, isNull);
    expect(restored.prompt, 'Prompt');
    expect(restored.correctAnswer, 0);
    QuestionValidator.validate(restored);
  });
}

Question _question(
  QuestionType type, {
  List<String>? options,
  required dynamic correctAnswer,
  String prompt = 'Prompt',
  double? numericalTolerance,
  String? difficulty = 'Medium',
}) => Question(
  id: 'question',
  classId: 'physics',
  conceptName: 'Topic',
  type: type,
  prompt: prompt,
  options: options,
  correctAnswer: correctAnswer,
  numericalTolerance: numericalTolerance,
  explanation: 'Explanation',
  difficulty: difficulty,
);
