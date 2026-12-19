import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/learning/data/services/audio_playback.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';

String practiceVoiceLabel(BuildContext context, String voice) =>
    switch (voice) {
      'cmn' => context.copy.practiceMandarin,
      'yue' => context.copy.practiceCantonese,
      'uk' => context.copy.practiceUkEnglish,
      _ => context.copy.practiceUsEnglish,
    };

class PracticeAudio extends StatefulWidget {
  const PracticeAudio({
    super.key,
    required this.voices,
    required this.load,
    this.preferredVoice,
    this.onVoiceChanged,
    this.unavailableMessage,
    this.rate = 1,
    this.repetitions = 1,
    this.autoplay = false,
  });

  final List<PracticeVoice> voices;
  final Future<Uint8List> Function(PracticeVoice) load;
  final PracticeVoice? preferredVoice;
  final ValueChanged<PracticeVoice>? onVoiceChanged;
  final String? unavailableMessage;
  final double rate;
  final int repetitions;
  final bool autoplay;

  @override
  State<PracticeAudio> createState() => _PracticeAudioState();
}

class _PracticeAudioState extends State<PracticeAudio> {
  final _playback = AudioPlayback();
  late PracticeVoice _voice = widget.voices.contains(widget.preferredVoice)
      ? widget.preferredVoice!
      : widget.voices.first;
  bool _playing = false;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.autoplay && _playback.supported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _generation == 0) _play();
      });
    }
  }

  @override
  void dispose() {
    _playback.stop();
    super.dispose();
  }

  Future<void> _play() async {
    final generation = ++_generation;
    setState(() {
      _playing = true;
      _failed = false;
    });
    try {
      final bytes = await widget.load(_voice);
      for (var i = 0; i < widget.repetitions; i++) {
        if (i > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (!mounted || _generation != generation) return;
        await _playback.play(bytes, rate: widget.rate);
      }
    } catch (_) {
      if (mounted && _generation == generation) setState(() => _failed = true);
    } finally {
      if (mounted && _generation == generation) {
        setState(() => _playing = false);
      }
    }
  }

  void _stop() {
    _generation++;
    _playback.stop();
    setState(() => _playing = false);
  }

  void _selectVoice(PracticeVoice voice) {
    setState(() => _voice = voice);
    widget.onVoiceChanged?.call(voice);
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (_playback.supported)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.voices.length > 1)
                SegmentedButton<PracticeVoice>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 12),
                    ),
                    minimumSize: WidgetStatePropertyAll(Size(0, 48)),
                  ),
                  segments: [
                    for (final voice in widget.voices)
                      ButtonSegment(
                        value: voice,
                        label: Text(practiceVoiceLabel(context, voice.name)),
                      ),
                  ],
                  selected: {_voice},
                  onSelectionChanged: _playing
                      ? null
                      : (selection) => _selectVoice(selection.single),
                ),
              FilledButton.tonalIcon(
                onPressed: _playing ? _stop : _play,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: Icon(_playing ? Icons.stop : Icons.volume_up_outlined),
                label: Text(
                  _playing ? copy.practiceStopAudio : copy.practicePlayAudio,
                ),
              ),
            ],
          ),
        if (_failed || !_playback.supported)
          Semantics(
            liveRegion: true,
            child: Text(
              widget.unavailableMessage ?? copy.practiceAudioUnavailable,
            ),
          ),
      ],
    );
  }
}
