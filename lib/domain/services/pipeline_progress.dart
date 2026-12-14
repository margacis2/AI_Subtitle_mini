/// Weighted, event-driven pipeline progress calculator.
/// Never emits hardcoded stage jumps (e.g. 25% -> 50%); overall progress only
/// advances when real stage work (FFmpeg time, Whisper chunks, translated cues)
/// completes.
enum PipelineStage {
  inspection,
  extraction,
  transcription,
  translation,
  formatting,
}

class PipelineStageWeights {
  final Map<PipelineStage, double> weights;

  PipelineStageWeights._(this.weights);

  factory PipelineStageWeights.forPipeline({
    required bool needsExtraction,
    required bool needsTranslation,
  }) {
    final raw = <PipelineStage, double>{
      PipelineStage.inspection: 0.03,
      PipelineStage.extraction: needsExtraction ? 0.15 : 0.0,
      PipelineStage.transcription: 0.62,
      PipelineStage.translation: needsTranslation ? 0.17 : 0.0,
      PipelineStage.formatting: 0.03,
    };

    final sum = raw.values.fold<double>(0.0, (a, b) => a + b);
    final normalized = <PipelineStage, double>{};
    for (final entry in raw.entries) {
      normalized[entry.key] = sum > 0 ? (entry.value / sum) : 0.0;
    }
    return PipelineStageWeights._(normalized);
  }

  double operator [](PipelineStage stage) => weights[stage] ?? 0.0;
}

class PipelineProgressTracker {
  final PipelineStageWeights weights;
  final Map<PipelineStage, double> _stageProgress = {
    for (final s in PipelineStage.values) s: 0.0,
  };
  PipelineStage _currentStage = PipelineStage.inspection;
  bool _currentIndeterminate = true;

  PipelineProgressTracker({
    required bool needsExtraction,
    required bool needsTranslation,
  }) : weights = PipelineStageWeights.forPipeline(
          needsExtraction: needsExtraction,
          needsTranslation: needsTranslation,
        );

  PipelineStage get currentStage => _currentStage;
  bool get isCurrentStageIndeterminate => _currentIndeterminate;

  void beginStage(PipelineStage stage, {bool indeterminate = false}) {
    _currentStage = stage;
    _currentIndeterminate = indeterminate;
  }

  void updateStage(PipelineStage stage, double fraction) {
    _currentStage = stage;
    _currentIndeterminate = false;
    final clamped = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    // Keep progress monotonic within a stage.
    if (clamped > (_stageProgress[stage] ?? 0.0)) {
      _stageProgress[stage] = clamped;
    }
  }

  void completeStage(PipelineStage stage) {
    _currentStage = stage;
    _currentIndeterminate = false;
    _stageProgress[stage] = 1.0;
  }

  double get overallProgress {
    double total = 0.0;
    for (final stage in PipelineStage.values) {
      total += weights[stage] * (_stageProgress[stage] ?? 0.0);
    }
    return total.clamp(0.0, 1.0);
  }
}
