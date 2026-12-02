import 'package:material_ui/material_ui.dart';

import 'design.dart';

Map<String, String> exerciseFormatLabels(BuildContext context) {
  final c = context.copy;
  return {
    'single_choice': c.exerciseChoice,
    'multiple_choice': c.exerciseMultipleChoice,
    'true_false': c.exerciseTrueFalse,
    'fill_blank': c.exerciseFillBlank,
    'matching': c.exerciseMatching,
    'ordering': c.exerciseOrdering,
    'short_answer': c.exerciseShortAnswer,
    'error_correction': c.exerciseCorrection,
    'long_answer': c.exerciseLongAnswer,
    'classification': c.exerciseClassification,
    'numeric_answer': c.exerciseNumeric,
    'word_bank': c.exerciseWordBank,
    'dictation': c.dictation,
    'table_completion': c.exerciseTable,
    'multi_step': c.exerciseSteps,
    'select_text': c.exerciseSelectText,
    'label_diagram': c.exerciseDiagram,
    'image_choice': c.exerciseImageChoice,
    'drawing': c.exerciseDrawing,
    'handwriting': c.exerciseHandwriting,
    'graph_plotting': c.exercisePlotting,
    'listening': c.exerciseListening,
    'read_aloud': c.exerciseReadAloud,
    'spoken_answer': c.exerciseSpokenAnswer,
  };
}
