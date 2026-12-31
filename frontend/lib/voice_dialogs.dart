import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';

// SpeechToText is process-wide. Keep a single instance and release its callbacks
// when the modal closes so a reopened assistant does not use a stale state object.
final _recognizer = stt.SpeechToText();

Future<String?> showVoiceInput(BuildContext context) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _VoiceInputDialog(),
    );

Future<void> showSpokenReply(BuildContext context, String text) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SpokenReplyDialog(text: text),
    );

class _VoiceInputDialog extends StatefulWidget {
  const _VoiceInputDialog();

  @override
  State<_VoiceInputDialog> createState() => _VoiceInputDialogState();
}

class _VoiceInputDialogState extends State<_VoiceInputDialog>
    with WidgetsBindingObserver {
  bool _ready = false;
  bool _working = false;
  bool _listening = false;
  bool _acceptResults = false;
  String? _error;
  String _words = '';
  final Map<String, String> _languages = {'': 'Phone default'};
  String _language = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _status(String status) {
    if (!mounted) return;
    if (status == 'listening') {
      setState(() => _listening = true);
    } else if (status == 'done' || status == 'notListening') {
      setState(() => _listening = false);
    }
  }

  Future<void> _prepare() async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final available = await _recognizer.initialize(
        options: [stt.SpeechToText.androidNoBluetooth],
      );
      if (!mounted) return;
      if (!available) {
        setState(() => _error =
            'Speech recognition is unavailable. Allow microphone access in Android settings and check your speech service.');
        return;
      }
      _recognizer.statusListener = _status;
      _recognizer.errorListener = (error) {
        if (!mounted) return;
        setState(() {
          _listening = false;
          _error = 'Speech recognition ended. Try again or use the keyboard.';
        });
      };

      final locales = await _recognizer.locales();
      if (!mounted) return;
      const supported = {
        'en': 'English',
        'te': 'Telugu',
        'hi': 'Hindi',
        'ta': 'Tamil',
      };
      for (final locale in locales) {
        final code =
            locale.localeId.replaceAll('_', '-').toLowerCase().split('-').first;
        if (supported.containsKey(code)) {
          _languages[locale.localeId] =
              '${supported[code]} (${locale.localeId})';
        }
      }
      final englishIndia = _languages.keys
          .where((id) => id.replaceAll('_', '-').toLowerCase() == 'en-in');
      setState(() {
        _language = englishIndia.isEmpty ? '' : englishIndia.first;
        _ready = true;
      });
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Unable to initialize speech recognition. Check permissions and the Android speech service.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _start() async {
    if (!_ready || _working || _listening) return;
    setState(() {
      _working = true;
      _acceptResults = true;
      _words = '';
      _error = null;
    });
    try {
      await _recognizer.listen(
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          localeId: _language.isEmpty ? null : _language,
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 4),
        ),
        onResult: (result) {
          if (!mounted || !_acceptResults) return;
          setState(() {
            _words = result.recognizedWords;
            if (result.finalResult) _listening = false;
          });
        },
      );
      if (!mounted || !_acceptResults) {
        await _recognizer.cancel();
        return;
      }
      setState(() => _listening = _recognizer.isListening);
    } catch (_) {
      if (mounted)
        setState(() {
          _listening = false;
          _acceptResults = false;
          _error = 'Could not start listening. Please try again.';
        });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _stop({bool cancel = false}) async {
    if (cancel) _acceptResults = false;
    try {
      if (cancel) {
        await _recognizer.cancel();
      } else {
        await _recognizer.stop();
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Unable to stop listening normally.');
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _acceptResults) {
      _stop(cancel: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _acceptResults = false;
    _recognizer.statusListener = null;
    _recognizer.errorListener = null;
    // Do not keep the microphone active after leaving the dialog.
    _recognizer.cancel().catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Speak your question'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
                'Your phone’s speech recognition service may process audio online. '
                'Use fictional data. You can review the text before sending it to MediAI.'),
            const SizedBox(height: 12),
            if (!_ready)
              FilledButton.icon(
                onPressed: _working ? null : _prepare,
                icon: const Icon(Icons.mic_none),
                label: const Text('Enable microphone'),
              )
            else ...[
              const Text('Speech language',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              DropdownButton<String>(
                isExpanded: true,
                value: _language,
                items: [
                  for (final entry in _languages.entries)
                    DropdownMenuItem(
                        value: entry.key,
                        child:
                            Text(entry.value, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _working || _listening
                    ? null
                    : (value) {
                        if (value != null) setState(() => _language = value);
                      },
              ),
              FilledButton.icon(
                onPressed: _working
                    ? null
                    : _listening
                        ? () => _stop()
                        : _start,
                icon: Icon(_listening ? Icons.stop : Icons.mic),
                label: Text(_listening ? 'Stop listening' : 'Start listening'),
              ),
              const SizedBox(height: 8),
              if (_listening)
                Text('Listening… Speak now.',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold)),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_words.isEmpty
                    ? 'Recognized words will appear here.'
                    : _words),
              ),
            ],
            if (_working) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _working || _listening || _words.trim().isEmpty
                ? null
                : () {
                    _acceptResults = false;
                    Navigator.pop(context, _words.trim());
                  },
            child: const Text('Use text'),
          ),
        ],
      );
}

class _SpokenReplyDialog extends StatefulWidget {
  final String text;
  const _SpokenReplyDialog({required this.text});

  @override
  State<_SpokenReplyDialog> createState() => _SpokenReplyDialogState();
}

class _SpokenReplyDialogState extends State<_SpokenReplyDialog>
    with WidgetsBindingObserver {
  final _tts = FlutterTts();
  bool _playing = false;
  String? _error;
  int _session = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  String _language(String text) {
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(text)) return 'te-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return 'hi-IN';
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) return 'ta-IN';
    return 'en-IN';
  }

  bool _current(int session) => mounted && session == _session;

  Future<void> _play() async {
    if (_playing) return;
    final session = ++_session;
    setState(() {
      _playing = true;
      _error = null;
    });
    try {
      final language = _language(widget.text);
      final available = await _tts.isLanguageAvailable(language);
      if (!_current(session)) return;
      if (available != true) {
        throw StateError(
            'The voice for $language is not installed. Use the written reply or install that voice in Android text-to-speech settings.');
      }
      await _tts.setLanguage(language);
      if (!_current(session)) return;
      await _tts.setSpeechRate(0.42);
      if (!_current(session)) return;
      await _tts.awaitSpeakCompletion(true);
      if (!_current(session)) return;
      // Keep the spoken reply below a typical Android utterance length.
      // Do not silently truncate medical information.
      if (widget.text.length > 3500) {
        throw StateError(
            'This reply is too long for one voice playback. Please read the full written response.');
      }
      final result = await _tts.speak(widget.text);
      if (result == 0 && _current(session))
        throw StateError('Playback did not start.');
    } catch (e) {
      if (_current(session))
        setState(() => _error = e is StateError
            ? e.message
            : 'Unable to play speech. Check voice settings.');
    } finally {
      if (_current(session)) setState(() => _playing = false);
    }
  }

  Future<void> _stop() async {
    final session = ++_session;
    try {
      await _tts.stop();
    } catch (_) {}
    if (_current(session)) setState(() => _playing = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _playing) _stop();
  }

  @override
  void dispose() {
    ++_session;
    WidgetsBinding.instance.removeObserver(this);
    _tts.stop().catchError((Object _) => null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Listen to reply'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Your phone reads the written AI reply aloud. Its speech engine may use online services. '
                'Use test data and listen in private. This is not medical advice.'),
            const SizedBox(height: 12),
            if (_playing) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
          FilledButton.icon(
            onPressed: _playing ? _stop : _play,
            icon: Icon(_playing ? Icons.stop : Icons.volume_up_outlined),
            label: Text(_playing ? 'Stop' : 'Play reply'),
          ),
        ],
      );
}
